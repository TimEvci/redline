import { stat } from "node:fs/promises";
import { join } from "node:path";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import type { CallToolResult } from "@modelcontextprotocol/sdk/types.js";
import { z } from "zod";
import pkg from "../../package.json" with { type: "json" };
import { createClient, RedlineError, type ReviewedItem } from "./client.ts";
import type { Config } from "./config.ts";
import { agentFromClientName, resolveOrigin } from "./origin.ts";
import { readImageInfo } from "./store.ts";
import type { Mark, Rect } from "./types.ts";

const MAX_IMAGE_BYTES = 3.5 * 1024 * 1024;
const MAX_IMAGE_SIDE = 7000;
const PREVIEW_SIDE = 2000;
const PROGRESS_EVERY_MS = 10_000;
const TOP_ELEMENTS = 3;

const REQUEST_REVIEW_DESCRIPTION = `Redline lets a human review your work. The human opens your image on an iPad and draws on it with Apple Pencil. When they tap Send, you get the annotated image and the marks back.

Use it when you need visual feedback on a UI, a screenshot, a rendered plan or a design.

This call blocks until the human sends. It can take many minutes. If it times out, call get_review with the same id to keep waiting.

Pass link when you have a URL back to your conversation, so the human can jump to it.

Give exactly one of image_path, url or markdown_path. Prefer markdown_path for plans and specs: Redline renders the Markdown file, and each step maps to source lines such as plan.md:14-18. Prefer url for a web page. Redline opens the page in a headless browser, takes a full-page screenshot and maps each mark to the DOM elements under it. Use image_path for anything else.

How to read the result:
- The image shows the human's drawing on top of your image. Read their handwriting from the image.
- Red means change this.
- A cross means remove this.
- An arrow means move this.
- The text lists steps in the order the reviewer made them: "Step 1", "Step 2" and so on. A step is one mark plus what the reviewer said, or only what they said. Work through them in that order.
- A "voice" step has no mark. It is what the reviewer said between marks. Treat it as an instruction at that point in the order.
- A "mark" step lists the page elements it covers, best match first, as selector, role, text and score. Elements only appear for url and markdown_path reviews. For markdown_path, each element line starts with file:lines, the source lines to edit.
- The reviewer may speak while they draw. What they said appears as "said:" lines under the step. Spoken words explain the marks.
- A step may also have a "wrote:" line. It is the app's on-device reading of the reviewer's handwriting in that step. It can be wrong. Check it against the image.
- The speech is a raw on-device transcript. It often mishears code words, names and selectors. Clean it up from context: the page elements under the step, names in the code and files you work on, and the text in the image. Before you act, restate your reading of each step in one line, so the reviewer can catch a wrong guess.
- Legacy: older app versions had a right margin for notes. A "margin" step is a note written there, and a circled number points to the margin note with that number.
- The text also gives file paths for the annotated image and review.json, which has every stroke.`;

const text = (value: string): CallToolResult => ({ content: [{ type: "text", text: value }] });
const toolError = (value: string): CallToolResult => ({ ...text(value), isError: true });

const rect = (r: Rect) => `${r.x},${r.y} ${r.w}x${r.h}`;

const describeMark = (mark: Mark) => {
  const lines = [
    mark.bbox === null
      ? `Step ${mark.step}: voice`
      : `Step ${mark.step}: ${mark.kind}, bbox ${rect(mark.bbox)}, ${mark.strokeIds.length} stroke(s)`,
  ];
  for (const e of mark.elements.slice(0, TOP_ELEMENTS)) {
    const where = e.source ? `${e.source.file}:${e.source.lineStart}\u2013${e.source.lineEnd}` : e.selector;
    lines.push(`  - ${where} (${e.role}) "${e.text}" score ${e.score.toFixed(2)}`);
  }
  if (mark.handwriting) lines.push(`  wrote: "${mark.handwriting}"`);
  for (const said of mark.speech) lines.push(`  said: "${said}"`);
  return lines.join("\n");
};

type ProgressExtra = {
  _meta?: { progressToken?: string | number };
  sendNotification: (n: {
    method: "notifications/progress";
    params: { progressToken: string | number; progress: number; message: string };
  }) => Promise<void>;
};

const progressTicker = (extra: ProgressExtra, message: string) => {
  const token = extra._meta?.progressToken;
  let last = 0;
  return (elapsedMs: number) => {
    if (token === undefined || elapsedMs - last < PROGRESS_EVERY_MS) return;
    last = elapsedMs;
    extra
      .sendNotification({
        method: "notifications/progress",
        params: { progressToken: token, progress: Math.round(elapsedMs / 1000), message },
      })
      .catch(() => undefined);
  };
};

const sips = async (src: string, dest: string) => {
  const proc = Bun.spawn(["sips", "-Z", String(PREVIEW_SIDE), src, "--out", dest], {
    stdout: "ignore",
    stderr: "ignore",
  });
  return (await proc.exited) === 0;
};

const imageFor = async (annotated: string, outDir: string) => {
  const info = readImageInfo(new Uint8Array(await Bun.file(annotated).slice(0, 32).arrayBuffer()));
  const size = (await stat(annotated)).size;
  const tooBig = size > MAX_IMAGE_BYTES || (info ? Math.max(info.size.w, info.size.h) > MAX_IMAGE_SIDE : false);
  if (!tooBig) return { path: annotated, resized: false, ok: true };
  const preview = join(outDir, "annotated-preview.png");
  const ok = (await sips(annotated, preview)) && (await stat(preview)).size <= MAX_IMAGE_BYTES;
  return { path: preview, resized: true, ok };
};

export const startMcp = async (config: Config) => {
  const client = createClient(config);
  const server = new McpServer({ name: "redline", version: pkg.version });

  const reviewResult = async (item: ReviewedItem): Promise<CallToolResult> => {
    const outDir = client.itemDir(item.id);
    const files = await client.downloadReview(item.id, item, outDir);
    const image = await imageFor(files.annotated, outDir);
    const { marks, strokes, unplacedSpeech } = item.review;
    const lines = [
      `Review ${item.id} "${item.title}" is done: ${strokes.length} stroke(s), ${marks.length} step(s).`,
      ...[...marks].sort((a, b) => a.step - b.step).map(describeMark),
      ...(unplacedSpeech.length > 0
        ? ["Spoken notes (not tied to a mark):", ...unplacedSpeech.map((t) => `  - "${t}"`)]
        : []),
      `Annotated image: ${files.annotated}`,
      `Review data: ${files.review}`,
    ];
    if (image.resized && image.ok) lines.push(`The image below is a downscaled preview: ${image.path}`);
    if (!image.ok) lines.push("The annotated image is too large to return inline. Open the file at the path above.");
    const content: CallToolResult["content"] = [{ type: "text", text: lines.join("\n") }];
    if (image.ok) {
      const data = Buffer.from(await Bun.file(image.path).arrayBuffer()).toString("base64");
      content.push({ type: "image", data, mimeType: "image/png" });
    }
    return { content };
  };

  const guarded = async (work: () => Promise<CallToolResult>) =>
    work().catch((e: unknown) => {
      if (e instanceof RedlineError) return toolError(e.message);
      console.error(e);
      return toolError(e instanceof Error ? e.message : String(e));
    });

  server.registerTool(
    "request_review",
    {
      description: REQUEST_REVIEW_DESCRIPTION,
      inputSchema: {
        image_path: z.string().optional().describe("Path to a PNG or JPEG file on this machine."),
        url: z.string().optional().describe("A web page URL. Redline captures it and maps marks to DOM elements."),
        markdown_path: z
          .string()
          .optional()
          .describe("Path to a Markdown file. Redline renders it and maps marks to source lines."),
        title: z.string().describe("Short title the human sees in their inbox."),
        note: z.string().optional().describe("What you want the human to look at."),
        project: z.string().optional().describe("Project name. Default: the git repo or folder name of this process."),
        agent: z.string().optional().describe("Your name, for example Claude Code. Default: the MCP client name."),
        branch: z.string().optional().describe("Git branch. Default: the current branch."),
        link: z.string().optional().describe("A URL back to your conversation, so the human can jump to it."),
        timeout_s: z
          .number()
          .positive()
          .max(7200)
          .default(1800)
          .describe("Seconds to wait for the human. Default 1800, max 7200."),
      },
    },
    (args, extra) =>
      guarded(async () => {
        if ([args.image_path, args.url, args.markdown_path].filter(Boolean).length !== 1) {
          return toolError("Give exactly one of image_path, url or markdown_path.");
        }
        const origin = resolveOrigin({
          cwd: process.cwd(),
          env: process.env,
          agent: agentFromClientName(server.server.getClientVersion()?.name),
          overrides: {
            ...(args.project ? { project: args.project } : {}),
            ...(args.agent ? { agent: args.agent } : {}),
            ...(args.branch ? { branch: args.branch } : {}),
            ...(args.link ? { link: args.link } : {}),
          },
        });
        const item = await client.createReview({
          ...(args.url
            ? { url: args.url }
            : args.markdown_path
              ? { markdownPath: args.markdown_path }
              : { imagePath: args.image_path }),
          title: args.title,
          ...(args.note ? { note: args.note } : {}),
          ...origin,
        });
        const done = await client.waitForReview(item.id, {
          timeoutS: args.timeout_s,
          signal: extra.signal,
          onTick: progressTicker(extra, `Waiting for review ${item.id}`),
        });
        if (!done) return text(`No review yet for ${item.id}. Call get_review to keep waiting.`);
        return reviewResult(done);
      }),
  );

  server.registerTool(
    "get_review",
    {
      description:
        "Get the review for an id from request_review. Waits up to wait_s seconds for the human to send. Returns the same result as request_review, or says it is still pending.",
      inputSchema: {
        id: z.string().describe("The review id."),
        wait_s: z.number().min(0).max(7200).default(0).describe("Seconds to wait. Default 0, max 7200."),
      },
    },
    (args, extra) =>
      guarded(async () => {
        const done = await client.waitForReview(args.id, {
          timeoutS: args.wait_s,
          signal: extra.signal,
          onTick: progressTicker(extra, `Waiting for review ${args.id}`),
        });
        if (!done) return text("Still pending");
        return reviewResult(done);
      }),
  );

  server.registerTool(
    "list_reviews",
    {
      description: "List review requests, newest first, one per line: id, status, title, createdAt, project, agent.",
      inputSchema: {
        status: z.enum(["pending", "done"]).optional().describe("Only items with this status."),
        project: z.string().optional().describe("Only items for this project (exact match)."),
        agent: z.string().optional().describe("Only items from this agent (exact match)."),
      },
    },
    (args) =>
      guarded(async () => {
        const items = await client.listItems({
          ...(args.status ? { status: args.status } : {}),
          ...(args.project ? { project: args.project } : {}),
          ...(args.agent ? { agent: args.agent } : {}),
        });
        if (items.length === 0) return text("No reviews.");
        return text(
          items
            .map((i) => `${i.id}  ${i.status}  ${i.title}  ${i.createdAt}  ${i.project ?? "-"}  ${i.agent ?? "-"}`)
            .join("\n"),
        );
      }),
  );

  await server.connect(new StdioServerTransport());
  console.error(`redline mcp ready, talking to ${config.url}`);
};

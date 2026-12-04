import { afterAll, beforeAll, expect, test } from "bun:test";
import { existsSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, join } from "node:path";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { startServer } from "../src/api.ts";
import { readImageInfo } from "../src/store.ts";
import type { Item, Rect, Review } from "../src/types.ts";
import { makePng } from "./fixtures.ts";

const home = mkdtempSync(join(tmpdir(), "redline-mcp-"));
const server = startServer({ home, port: 0, host: "127.0.0.1", basePath: "/redline" });
const url = `http://127.0.0.1:${server.port}/redline`;
const png = makePng(400, 400);
const src = join(home, "shot.png");
writeFileSync(src, png);

const page = `<!doctype html><html><head><title>MCP Fixture</title><style>
  body { margin: 0; }
  button { position: absolute; left: 40px; top: 40px; width: 200px; height: 80px; padding: 0; }
</style></head><body><button id="save-btn">Save</button></body></html>`;
const fixture = Bun.serve({
  port: 0,
  hostname: "127.0.0.1",
  fetch: () => new Response(page, { headers: { "content-type": "text/html" } }),
});

const transport = new StdioClientTransport({
  command: "bun",
  args: [join(import.meta.dir, "../src/cli.ts"), "mcp"],
  env: { ...(process.env as Record<string, string>), REDLINE_HOME: home, REDLINE_URL: url },
  stderr: "ignore",
});
const client = new Client({ name: "test", version: "0.0.0" });

beforeAll(async () => {
  await client.connect(transport);
});

afterAll(async () => {
  await client.close();
  fixture.stop(true);
  server.stop(true);
  rmSync(home, { recursive: true, force: true });
});

const stroke = (id: string, bbox: Rect) => ({ id, tool: "pen", color: "#f00", width: 3, bbox });

const waitForPending = async (title: string): Promise<Item> => {
  for (let i = 0; i < 300; i++) {
    const items = (await (await fetch(`${url}/api/items?status=pending`)).json()) as Item[];
    const found = items.find((item) => item.title === title);
    if (found) return found;
    await Bun.sleep(100);
  }
  throw new Error(`no pending item titled ${title}`);
};

const postReview = async (
  item: Item,
  strokes: Record<string, unknown>[],
  speech: unknown[] = [],
  extra: Record<string, unknown> = {},
) => {
  const res = await fetch(`${url}/api/items/${item.id}/review`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      annotatedPng: png.toString("base64"),
      imageSize: item.imageSize,
      canvasSize: { w: 200, h: 200 },
      strokes,
      speech,
      ...extra,
    }),
  });
  expect(res.status).toBe(200);
  return (await res.json()) as Review;
};

type Content = { type: string; text?: string; data?: string; mimeType?: string };
const contentOf = (result: unknown) => (result as { content: Content[] }).content;
const textOf = (result: unknown) => contentOf(result).find((c) => c.type === "text")?.text ?? "";

test("lists the three tools", async () => {
  const { tools } = await client.listTools();
  expect(tools.map((t) => t.name).sort()).toEqual(["get_review", "list_reviews", "request_review"]);
  const request = tools.find((t) => t.name === "request_review");
  expect(request?.description).toContain("Apple Pencil");
  expect(request?.description).toContain("Prefer url");
  expect(request?.description).toContain("markdown_path");
  expect(request?.description).toContain("said:");
});

test("request_review blocks until a review and returns text and image", async () => {
  const call = client.callTool({
    name: "request_review",
    arguments: { image_path: src, title: "Shot", timeout_s: 30 },
  });
  const item = await waitForPending("Shot");
  await postReview(item, [
    stroke("a", { x: 20, y: 20, w: 60, h: 60 }),
    stroke("note", { x: 420, y: 300, w: 60, h: 20 }),
  ]);
  const result = await call;

  const text = textOf(result);
  expect(text).toContain(item.id);
  expect(text).toContain("2 step(s)");
  expect(text).toContain("margin");
  const outDir = join(home, "items", item.id);
  expect(text).toContain(join(outDir, "annotated.png"));
  expect(existsSync(join(outDir, "review.json"))).toBe(true);

  const image = contentOf(result).find((c) => c.type === "image");
  expect(image?.mimeType).toBe("image/png");
  const bytes = Buffer.from(image?.data ?? "", "base64");
  expect([...bytes.subarray(0, 4)]).toEqual([0x89, 0x50, 0x4e, 0x47]);
}, 40_000);

test("request_review rejects both image_path and url", async () => {
  const result = await client.callTool({
    name: "request_review",
    arguments: { image_path: src, url: "http://127.0.0.1:1/", title: "Both" },
  });
  expect(result.isError).toBe(true);
  expect(textOf(result)).toContain("exactly one");
});

test("request_review rejects none or several sources", async () => {
  const md = join(home, "plan.md");
  writeFileSync(md, "# Plan\n");
  const several = await client.callTool({
    name: "request_review",
    arguments: { image_path: src, markdown_path: md, title: "Two" },
  });
  expect(several.isError).toBe(true);
  expect(textOf(several)).toContain("exactly one");
  const none = await client.callTool({ name: "request_review", arguments: { title: "None" } });
  expect(none.isError).toBe(true);
  expect(textOf(none)).toContain("markdown_path");
});

test("request_review with markdown_path shows source lines", async () => {
  const md = join(home, "spec.md");
  writeFileSync(md, "# Spec\n\nFirst paragraph.\n\n## Rollout\n\nShip it.\n");
  const call = client.callTool({
    name: "request_review",
    arguments: { markdown_path: md, title: "Spec", timeout_s: 60 },
  });
  const item = await waitForPending("Spec");
  const elements = (await (await fetch(`${url}/api/items/${item.id}/elements`)).json()) as {
    text: string;
    rect: Rect;
  }[];
  const rollout = elements.find((e) => e.text === "Rollout");
  await postReview(item, [stroke("h", rollout?.rect ?? { x: 0, y: 0, w: 1, h: 1 })]);
  const text = textOf(await call);
  expect(text).toContain("spec.md:5\u20135");
  expect(text).not.toContain(`${home}/spec.md`);
}, 70_000);

test("request_review reports a missing image as a tool error", async () => {
  const result = await client.callTool({
    name: "request_review",
    arguments: { image_path: join(home, "nope.png"), title: "Missing" },
  });
  expect(result.isError).toBe(true);
  expect(textOf(result)).toContain("Image not found");
});

test("request_review on timeout returns text, then get_review picks up the review", async () => {
  const first = await client.callTool({
    name: "request_review",
    arguments: { image_path: src, title: "Slow", timeout_s: 1 },
  });
  expect(first.isError).toBeFalsy();
  const item = await waitForPending("Slow");
  expect(textOf(first)).toBe(`No review yet for ${item.id}. Call get_review to keep waiting.`);

  const pending = await client.callTool({ name: "get_review", arguments: { id: item.id, wait_s: 1 } });
  expect(textOf(pending)).toBe("Still pending");

  const listed = await client.callTool({ name: "list_reviews", arguments: { status: "pending" } });
  expect(textOf(listed)).toContain(`${item.id}  pending  Slow  ${item.createdAt}`);

  const waiting = client.callTool({ name: "get_review", arguments: { id: item.id, wait_s: 30 } });
  await postReview(item, [stroke("a", { x: 20, y: 20, w: 60, h: 60 })]);
  const done = await waiting;
  expect(textOf(done)).toContain("1 step(s)");
  expect(contentOf(done).some((c) => c.type === "image")).toBe(true);

  const doneList = await client.callTool({ name: "list_reviews", arguments: { status: "done" } });
  expect(textOf(doneList)).toContain(`${item.id}  done  Slow`);
}, 40_000);

test("request_review with a url maps marks to page elements", async () => {
  const pageUrl = `http://127.0.0.1:${fixture.port}/`;
  const call = client.callTool({ name: "request_review", arguments: { url: pageUrl, title: "Page", timeout_s: 60 } });
  const item = await waitForPending("Page");
  expect(item.source?.url).toBe(pageUrl);
  await postReview(item, [stroke("onSave", { x: 100, y: 100, w: 200, h: 100 })]);
  const text = textOf(await call);
  expect(text).toContain("Step 1: mark");
  expect(text).toContain("#save-btn");
  expect(text).toContain("(button)");
  expect(text).toContain('"Save"');
}, 70_000);

test("request_review lists steps in the order given", async () => {
  const call = client.callTool({
    name: "request_review",
    arguments: { image_path: src, title: "Steps", timeout_s: 30 },
  });
  const item = await waitForPending("Steps");
  await postReview(
    item,
    [stroke("low", { x: 20, y: 150, w: 40, h: 40 }), stroke("high", { x: 20, y: 20, w: 40, h: 40 })],
    [],
    {
      steps: [
        { strokeIds: ["low"], speech: ["first thing"] },
        { strokeIds: ["high"], speech: ["second thing"] },
      ],
      notes: ["overall note"],
    },
  );
  const text = textOf(await call);
  const first = text.indexOf("Step 1: mark");
  const second = text.indexOf("Step 2: mark");
  expect(first).toBeGreaterThan(-1);
  expect(second).toBeGreaterThan(first);
  expect(text.indexOf('said: "first thing"')).toBeLessThan(second);
  expect(text.indexOf('said: "second thing"')).toBeGreaterThan(second);
  expect(text).toContain('"overall note"');
  expect(text).not.toContain("Mark 1");
}, 40_000);

test("a step with handwriting prints a wrote line before its said lines", async () => {
  const call = client.callTool({
    name: "request_review",
    arguments: { image_path: src, title: "Wrote", timeout_s: 30 },
  });
  const item = await waitForPending("Wrote");
  await postReview(item, [stroke("a", { x: 20, y: 20, w: 40, h: 40 })], [], {
    steps: [{ strokeIds: ["a"], speech: ["this one"], text: "make it blue" }],
  });
  const text = textOf(await call);
  const wrote = text.indexOf('wrote: "make it blue"');
  expect(wrote).toBeGreaterThan(-1);
  expect(text.indexOf('said: "this one"')).toBeGreaterThan(wrote);
}, 40_000);

test("a voice step prints as Step N: voice with its said lines", async () => {
  const call = client.callTool({
    name: "request_review",
    arguments: { image_path: src, title: "Voice", timeout_s: 30 },
  });
  const item = await waitForPending("Voice");
  await postReview(item, [stroke("a", { x: 20, y: 20, w: 40, h: 40 })], [], {
    steps: [
      { strokeIds: ["a"], speech: ["this one"] },
      { strokeIds: [], speech: ["and make the page calmer"] },
    ],
  });
  const text = textOf(await call);
  expect(text).toContain("1 stroke(s), 2 step(s)");
  const voice = text.indexOf("Step 2: voice\n");
  expect(voice).toBeGreaterThan(text.indexOf("Step 1: mark"));
  expect(text.indexOf('said: "and make the page calmer"')).toBeGreaterThan(voice);
  expect(text).not.toContain("Step 2: voice,");
  expect(text).not.toContain("Spoken notes");
}, 40_000);

test.skipIf(!Bun.which("sips"))(
  "request_review downscales an annotated image with a side over 7000 px",
  async () => {
    const wide = makePng(7001, 8);
    const widePath = join(home, "wide.png");
    writeFileSync(widePath, wide);
    const call = client.callTool({
      name: "request_review",
      arguments: { image_path: widePath, title: "Wide", timeout_s: 30 },
    });
    const item = await waitForPending("Wide");
    const res = await fetch(`${url}/api/items/${item.id}/review`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        annotatedPng: wide.toString("base64"),
        imageSize: item.imageSize,
        canvasSize: { w: 200, h: 200 },
        strokes: [stroke("a", { x: 20, y: 0, w: 60, h: 8 })],
      }),
    });
    expect(res.status).toBe(200);
    const result = await call;
    const preview = join(home, "items", item.id, "annotated-preview.png");
    expect(existsSync(preview)).toBe(true);
    expect(textOf(result)).toContain(preview);
    const image = contentOf(result).find((c) => c.type === "image");
    const bytes = new Uint8Array(Buffer.from(image?.data ?? "", "base64"));
    expect(readImageInfo(bytes)?.size.w).toBe(2000);
  },
  40_000,
);

test("spoken notes show as said lines and unplaced notes get their own list", async () => {
  const call = client.callTool({
    name: "request_review",
    arguments: { image_path: src, title: "Spoken", timeout_s: 30 },
  });
  const item = await waitForPending("Spoken");
  const t = Date.UTC(2026, 0, 1, 12, 0, 0);
  const iso = (s: number) => new Date(t + s * 1000).toISOString();
  await postReview(
    item,
    [{ ...stroke("a", { x: 20, y: 20, w: 60, h: 60 }), createdAt: iso(10) }],
    [
      { text: "make this bigger", start: iso(9), end: iso(11) },
      { text: "also think about dark mode", start: iso(90), end: iso(92) },
    ],
  );
  const text = textOf(await call);
  expect(text).toContain('said: "make this bigger"');
  expect(text).toContain("Spoken notes (not tied to a mark):");
  expect(text).toContain('"also think about dark mode"');
}, 40_000);

test("request_review tags the item with the MCP client name and the project", async () => {
  const auto = client.callTool({
    name: "request_review",
    arguments: { image_path: src, title: "Tagged", timeout_s: 1 },
  });
  const item = await waitForPending("Tagged");
  expect(item.agent).toBe("test");
  expect(item.project).toBe(basename(process.cwd()));
  await auto;

  const explicit = client.callTool({
    name: "request_review",
    arguments: {
      image_path: src,
      title: "Explicit",
      timeout_s: 1,
      project: "P",
      agent: "A",
      branch: "b",
      link: "https://example.com/c",
    },
  });
  expect(await waitForPending("Explicit")).toMatchObject({
    project: "P",
    agent: "A",
    branch: "b",
    link: "https://example.com/c",
  });
  await explicit;

  const filtered = textOf(await client.callTool({ name: "list_reviews", arguments: { project: "P", agent: "A" } }));
  expect(filtered).toContain("Explicit");
  expect(filtered).toContain("  P  A");
  expect(filtered).not.toContain("Tagged");
  expect((await client.listTools()).tools.find((t) => t.name === "request_review")?.description).toContain("link");
}, 30_000);

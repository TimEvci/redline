import { afterAll, expect, test } from "bun:test";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import { createClient } from "../src/client.ts";
import { renderMarkdown } from "../src/markdown.ts";
import type { Rect, Review } from "../src/types.ts";

const markdown = [
  "# Plan",
  "",
  "Intro paragraph.",
  "",
  "## Rollout",
  "",
  "- first step",
  "- second step",
  "",
  "```ts",
  "const a = 1;",
  "```",
  "",
  "| a | b |",
  "|---|---|",
  "| 1 | 2 |",
  "| 3 | 4 |",
  "",
  "> quoted",
  "",
].join("\n");

const home = mkdtempSync(join(tmpdir(), "redline-md-test-"));
const server = startServer({ home, port: 0, host: "127.0.0.1", basePath: "" });
const base = `http://127.0.0.1:${server.port}`;
const planPath = join(home, "plan.md");
writeFileSync(planPath, markdown);

afterAll(() => {
  server.stop(true);
  rmSync(home, { recursive: true, force: true });
});

const spans = (html: string, tag: string) =>
  [...html.matchAll(new RegExp(`<${tag} data-line-start="(\\d+)" data-line-end="(\\d+)"`, "g"))].map((m) => [
    Number(m[1]),
    Number(m[2]),
  ]);

test("renderMarkdown stamps source lines on every block", () => {
  const { html, title } = renderMarkdown(markdown);
  expect(title).toBe("Plan");
  expect(spans(html, "h1")).toEqual([[1, 1]]);
  expect(spans(html, "p")).toEqual([[3, 3]]);
  expect(spans(html, "h2")).toEqual([[5, 5]]);
  expect(spans(html, "li")).toEqual([
    [7, 7],
    [8, 8],
  ]);
  expect(spans(html, "pre")).toEqual([[10, 12]]);
  expect(spans(html, "table")).toEqual([[14, 17]]);
  expect(spans(html, "tr")).toEqual([
    [14, 14],
    [16, 16],
    [17, 17],
  ]);
  expect(spans(html, "blockquote")).toEqual([[19, 19]]);
  expect(html).not.toMatch(/https?:\/\//);
});

test("a stroke over the Rollout heading maps to its source line", async () => {
  const client = createClient({ url: base, home });
  const item = await client.createReview({ markdownPath: planPath });
  expect(item.title).toBe("Plan");
  const elements = (await (await fetch(`${base}/api/items/${item.id}/elements`)).json()) as {
    text: string;
    rect: Rect;
    source?: { file: string };
  }[];
  const heading = elements.find((e) => e.text === "Rollout");
  if (!heading) throw new Error("no Rollout element");
  for (const e of elements) {
    expect(e.source?.file).toBe("plan.md");
    expect(e.source?.file.startsWith("/")).toBe(false);
  }

  const res = await fetch(`${base}/api/items/${item.id}/review`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      annotatedPng: Buffer.from(await (await fetch(`${base}/api/items/${item.id}/image`)).arrayBuffer()).toString(
        "base64",
      ),
      imageSize: item.imageSize,
      canvasSize: { w: 880, h: 800 },
      strokes: [
        {
          id: "s1",
          tool: "pen",
          color: "#f00",
          width: 3,
          bbox: { x: heading.rect.x, y: heading.rect.y, w: heading.rect.w, h: heading.rect.h },
        },
      ],
    }),
  });
  expect(res.status).toBe(200);
  const review = ((await (await fetch(`${base}/api/items/${item.id}`)).json()) as { review: Review }).review;
  const top = review.marks[0]?.elements[0];
  expect(top?.source).toEqual({ file: "plan.md", lineStart: 5, lineEnd: 5 });
}, 60_000);

test("a missing markdown file is a clear error", async () => {
  const client = createClient({ url: base, home });
  await expect(client.createReview({ markdownPath: join(home, "nope.md") })).rejects.toThrow("not found");
  await expect(client.createReview({ markdownPath: planPath, url: "http://x/" })).rejects.toThrow("one of");
});

test("a long document paginates into portrait sheets without cutting a block", async () => {
  const items = Array.from({ length: 45 }, (_, i) => `- point number ${i + 1}`);
  const code = ["```", ...Array.from({ length: 45 }, (_, i) => `line ${i + 1}`), "```"];
  const long = ["# Long", "", ...items, "", ...code, "", "Closing words.", ""].join("\n");
  const path = join(home, "long.md");
  writeFileSync(path, long);
  const client = createClient({ url: base, home });
  const item = await client.createReview({ markdownPath: path });
  expect(item).toMatchObject({ kind: "document", pages: 3 });
  expect(item.imageSize).toEqual({ w: 1760, h: 2 * (32 + 3 * 1088) });
  const elements = (await (await fetch(`${base}/api/items/${item.id}/elements`)).json()) as {
    text: string;
    rect: Rect;
    source?: { lineStart: number; lineEnd: number };
  }[];
  const sheet = 1088 * 2;
  for (const e of elements) {
    const first = Math.floor((e.rect.y - 64) / sheet);
    const last = Math.floor((e.rect.y + e.rect.h - 1 - 64) / sheet);
    expect(last).toBe(first);
  }
  const last = elements.find((e) => e.text === "point number 45");
  expect(last?.source).toMatchObject({ lineStart: 47, lineEnd: 47 });
  const closing = elements.find((e) => e.text === "Closing words.");
  expect(closing?.source).toMatchObject({ lineStart: 97, lineEnd: 97 });
  const ranges = [
    ...new Set(
      elements.flatMap((e) =>
        e.source && e.text.startsWith("line ") ? [`${e.source.lineStart}-${e.source.lineEnd}`] : [],
      ),
    ),
  ].map((x) => x.split("-").map(Number) as [number, number]);
  expect(ranges.length).toBeGreaterThan(1);
  expect(ranges[0]?.[0]).toBe(49);
  expect(ranges.at(-1)?.[1]).toBe(95);
  for (let i = 1; i < ranges.length; i++) expect(ranges[i]?.[0]).toBe((ranges[i - 1]?.[1] ?? 0) + 1);
}, 60_000);

test("a 12-sheet document stays under the GPU texture limit", async () => {
  const sheet = (i: number) =>
    `## Part ${i}\n\n${Array.from({ length: 40 }, (_, j) => `- point ${i}.${j}`).join("\n")}\n`;
  const path = join(home, "twelve.md");
  writeFileSync(path, Array.from({ length: 12 }, (_, i) => sheet(i + 1)).join("\n"));
  const item = await createClient({ url: base, home }).createReview({ markdownPath: path });
  expect(item.pages).toBeGreaterThanOrEqual(12);
  expect(item.imageSize.h).toBeLessThanOrEqual(16384);
  const elements = (await (await fetch(`${base}/api/items/${item.id}/elements`)).json()) as { rect: Rect }[];
  expect(Math.max(...elements.map((e) => e.rect.y + e.rect.h))).toBeLessThanOrEqual(item.imageSize.h);
}, 120_000);

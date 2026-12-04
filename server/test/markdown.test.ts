import { afterAll, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import { createClient } from "../src/client.ts";
import { balanceLines, renderMarkdown } from "../src/markdown.ts";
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

const svg = (w: number, h: number) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}"><rect width="${w}" height="${h}" fill="#c33"/></svg>`;

test("images resolve relative to the markdown file and stay on their sheet", async () => {
  const dir = join(home, "imgs");
  mkdirSync(join(dir, "assets"), { recursive: true });
  writeFileSync(join(dir, "assets", "shot.svg"), svg(200, 300));
  writeFileSync(join(dir, "tall.svg"), svg(400, 3000));
  const md = ["# Images", "", "![Shot](assets/shot.svg)", "", "![Tall](tall.svg)", "", "After the images.", ""];
  const path = join(dir, "doc.md");
  writeFileSync(path, md.join("\n"));
  const item = await createClient({ url: base, home }).createReview({ markdownPath: path });
  const elements = (await (await fetch(`${base}/api/items/${item.id}/elements`)).json()) as {
    role: string;
    text: string;
    rect: Rect;
    source?: { lineStart: number; lineEnd: number };
  }[];
  const shot = elements.find((e) => e.text === "Shot");
  expect(shot?.rect).toMatchObject({ w: 400, h: 600 });
  expect(shot?.source).toMatchObject({ lineStart: 3, lineEnd: 3 });
  const tall = elements.find((e) => e.text === "Tall");
  expect(tall?.rect.h).toBe(912 * 2);
  expect(tall?.source).toMatchObject({ lineStart: 5, lineEnd: 5 });
  const sheet = 1088 * 2;
  for (const e of elements) {
    const first = Math.floor((e.rect.y - 64) / sheet);
    expect(Math.floor((e.rect.y + e.rect.h - 1 - 64) / sheet)).toBe(first);
    expect(e.rect.y + e.rect.h - 64 - first * sheet).toBeLessThanOrEqual(sheet - 2 * 32 - 2 * 72);
  }
  expect(item.pages).toBe(3);
}, 60_000);

test("a heading moves to the next sheet with the block after it", async () => {
  const dir = join(home, "keep");
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "big.svg"), svg(200, 700));
  writeFileSync(join(dir, "small.svg"), svg(200, 400));
  const path = join(dir, "doc.md");
  writeFileSync(path, ["# Doc", "", "![Big](big.svg)", "", "## Next", "", "![Small](small.svg)", ""].join("\n"));
  const item = await createClient({ url: base, home }).createReview({ markdownPath: path });
  const elements = (await (await fetch(`${base}/api/items/${item.id}/elements`)).json()) as {
    text: string;
    rect: Rect;
  }[];
  const sheetOf = (text: string) => Math.floor(((elements.find((e) => e.text === text)?.rect.y ?? -1) - 64) / 2176);
  expect(sheetOf("Big")).toBe(0);
  expect(sheetOf("Small")).toBe(1);
  expect(sheetOf("Next")).toBe(1);
}, 60_000);

type Placed = { text: string; role: string; rect: Rect };

const placed = async (id: string) => (await (await fetch(`${base}/api/items/${id}/elements`)).json()) as Placed[];

const SHEET = 1088 * 2;
const sheetIndex = (y: number) => Math.floor((y - 64) / SHEET);
const insideContent = (r: Rect) => {
  const top = 64 + sheetIndex(r.y) * SHEET + 2 * 72;
  return r.y >= top && r.y + r.h <= top + 912 * 2;
};

test("a tall image shrinks to share its sheet with the heading", async () => {
  const dir = join(home, "tallhead");
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "tall.svg"), svg(400, 3000));
  const filler = Array.from({ length: 12 }, (_, i) => `Filler paragraph ${i + 1}.\n`);
  const path = join(dir, "doc.md");
  writeFileSync(path, [...filler, "## Tall", "", "![Tall](tall.svg)", ""].join("\n"));
  const item = await createClient({ url: base, home }).createReview({ markdownPath: path });
  const elements = await placed(item.id);
  const heading = elements.find((e) => e.text === "Tall" && e.role === "heading");
  const image = elements.find((e) => e.text === "Tall" && e.role === "img");
  if (!heading || !image) throw new Error("heading or image missing");
  expect(sheetIndex(heading.rect.y)).toBe(sheetIndex(image.rect.y));
  expect(image.rect.h).toBeLessThan(912 * 2);
  expect(image.rect.h).toBeGreaterThanOrEqual(800 * 2);
  expect(insideContent(image.rect)).toBe(true);
  expect(item.pages).toBe(2);
}, 60_000);

test("a paragraph holding an image and a caption stays inside one sheet", async () => {
  const dir = join(home, "caption");
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, "tall.svg"), svg(400, 3000));
  const path = join(dir, "doc.md");
  writeFileSync(path, ["Intro line.", "", "![Tall](tall.svg)  ", "caption words", ""].join("\n"));
  const item = await createClient({ url: base, home }).createReview({ markdownPath: path });
  const paragraph = (await placed(item.id)).find((e) => e.role === "p" && e.text.includes("caption words"));
  if (!paragraph) throw new Error("paragraph missing");
  expect(insideContent(paragraph.rect)).toBe(true);
}, 60_000);

test("long code lines and wide table cells wrap inside the page", async () => {
  const long = "x".repeat(200);
  const path = join(home, "wide.md");
  writeFileSync(
    path,
    ["```", `const s = "${long}";`, "```", "", "| a | b |", "|---|---|", `| 1 | ${long} |`, ""].join("\n"),
  );
  const item = await createClient({ url: base, home }).createReview({ markdownPath: path });
  const elements = (await (await fetch(`${base}/api/items/${item.id}/elements`)).json()) as { rect: Rect }[];
  expect(elements.length).toBeGreaterThan(2);
  for (const e of elements) expect(e.rect.x + e.rect.w).toBeLessThanOrEqual((32 + 72 + 672) * 2);
}, 60_000);

test("balanceLines closes and reopens spans at each line break", () => {
  expect(balanceLines('<span class="a">x\ny</span>\nz')).toBe('<span class="a">x</span>\n<span class="a">y</span>\nz');
});

test("code with a known language is highlighted and mermaid is left for the browser", () => {
  const { html } = renderMarkdown(
    [
      "```ts",
      "const a = 1;",
      "```",
      "",
      "```nope",
      "x",
      "```",
      "",
      "```mermaid",
      "graph TD",
      "  A --> B",
      "```",
      "",
    ].join("\n"),
  );
  expect(html).toContain('<pre data-line-start="1" data-line-end="3"><code class="hljs language-ts">');
  expect(html).toContain('<span class="hljs-keyword">const</span>');
  expect(html).toMatch(/<pre data-line-start="5" data-line-end="7"><code class="language-nope">x/);
  expect(html).toContain('<pre class="mermaid" data-line-start="9" data-line-end="12">graph TD\n  A --&gt; B</pre>');
  expect(html).toContain("mermaid.min.js");
  expect(renderMarkdown("# x\n").html).not.toContain("mermaid.min.js");
});

test("a mermaid diagram renders as a graph that maps to its fence", async () => {
  const path = join(home, "graph.md");
  writeFileSync(path, ["# Graph", "", "```mermaid", "graph TD", "  A[Agent] --> B[Redline]", "```", ""].join("\n"));
  const item = await createClient({ url: base, home }).createReview({ markdownPath: path });
  const elements = (await (await fetch(`${base}/api/items/${item.id}/elements`)).json()) as {
    text: string;
    source?: { lineStart: number; lineEnd: number };
  }[];
  const node = elements.find((e) => e.text === "Redline");
  expect(item.imageSize.h).toBe(2 * (32 + 1088 * (item.pages ?? 0)));
  expect(node?.source).toMatchObject({ lineStart: 3, lineEnd: 6 });
  expect(elements.some((e) => e.text.includes("-->"))).toBe(false);
  expect(elements.some((e) => e.text.includes("font-family"))).toBe(false);
}, 60_000);

test("a long highlighted block splits across sheets with its colors and lines", async () => {
  const body = Array.from({ length: 60 }, (_, i) =>
    i === 37 ? "/* a comment" : i === 38 ? "   still comment */" : `const v${i} = ${i};`,
  );
  const path = join(home, "hl.md");
  writeFileSync(path, ["# HL", "", "```ts", ...body, "```", ""].join("\n"));
  const item = await createClient({ url: base, home }).createReview({ markdownPath: path });
  const elements = (await (await fetch(`${base}/api/items/${item.id}/elements`)).json()) as {
    role: string;
    text: string;
    source?: { lineStart: number; lineEnd: number };
  }[];
  const blocks = elements.filter((e) => e.role === "code");
  expect(blocks.length).toBeGreaterThan(1);
  expect(elements.some((e) => e.role === "span")).toBe(false);
  expect(blocks[0]?.source?.lineStart).toBe(3);
  expect(blocks.at(-1)?.source?.lineEnd).toBe(64);
  for (let i = 1; i < blocks.length; i++) {
    expect(blocks[i]?.source?.lineStart).toBe((blocks[i - 1]?.source?.lineEnd ?? 0) + 1);
  }
  for (const b of blocks.slice(1)) {
    const first = (b.source?.lineStart ?? 0) - 4;
    expect(b.text.startsWith((body[first] ?? "?").trim())).toBe(true);
  }
}, 60_000);

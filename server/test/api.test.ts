import { afterAll, describe, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import { readImageInfo } from "../src/store.ts";
import type { Item, Review } from "../src/types.ts";
import { makeJpegHeader, makePng } from "./fixtures.ts";

const home = mkdtempSync(join(tmpdir(), "redline-test-"));
const server = startServer({ home, port: 0, host: "127.0.0.1", basePath: "/redline" });
const origin = `http://127.0.0.1:${server.port}`;
const png = makePng(40, 30);

afterAll(() => {
  server.stop(true);
  rmSync(home, { recursive: true, force: true });
});

const reviewBody = (
  strokes = [{ id: "s1", tool: "pen", color: "#ff0000", width: 3, bbox: { x: 1, y: 2, w: 3, h: 4 } }],
) => ({
  annotatedPng: png.toString("base64"),
  imageSize: { w: 40, h: 30 },
  canvasSize: { w: 400, h: 300 },
  strokes,
});

const post = (url: string, body: unknown) =>
  fetch(url, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });

describe("image headers", () => {
  test("png", () => {
    expect(readImageInfo(makePng(123, 45))).toEqual({ ext: "png", mime: "image/png", size: { w: 123, h: 45 } });
  });
  test("jpeg", () => {
    expect(readImageInfo(makeJpegHeader(640, 480))).toEqual({
      ext: "jpg",
      mime: "image/jpeg",
      size: { w: 640, h: 480 },
    });
  });
  test("rejects other data", () => {
    expect(readImageInfo(new TextEncoder().encode("GIF89a not an image at all"))).toBeNull();
    expect(readImageInfo(new Uint8Array([0xff, 0xd8, 0xff]))).toBeNull();
  });
});

for (const prefix of ["/redline", ""]) {
  describe(`loop with prefix "${prefix}"`, () => {
    const base = `${origin}${prefix}`;

    test("full loop", async () => {
      const health = await (await fetch(`${base}/api/health`)).json();
      expect(health).toMatchObject({ ok: true, name: "redline" });

      const created = await post(`${base}/api/items`, { title: "  Hello  ", note: "n", image: png.toString("base64") });
      expect(created.status).toBe(201);
      const item = (await created.json()) as Item;
      expect(item).toMatchObject({
        title: "Hello",
        note: "n",
        status: "pending",
        imageSize: { w: 40, h: 30 },
        imageUrl: `/api/items/${item.id}/image`,
      });
      expect(item.annotatedUrl).toBeUndefined();

      const listed = (await (await fetch(`${base}/api/items`)).json()) as Item[];
      expect(listed.map((i) => i.id)).toContain(item.id);
      const pending = (await (await fetch(`${base}/api/items?status=pending`)).json()) as Item[];
      expect(pending.map((i) => i.id)).toContain(item.id);
      const doneList = (await (await fetch(`${base}/api/items?status=done`)).json()) as Item[];
      expect(doneList.map((i) => i.id)).not.toContain(item.id);

      const img = await fetch(`${base}/api/items/${item.id}/image`);
      expect(img.headers.get("content-type")).toBe("image/png");
      expect(Buffer.from(await img.arrayBuffer()).equals(png)).toBe(true);
      expect((await fetch(`${base}/api/items/${item.id}/annotated`)).status).toBe(404);

      expect((await post(`${base}/api/items/${item.id}/review`, { nope: 1 })).status).toBe(400);
      expect((await post(`${base}/api/items/20200101-000000-abcd/review`, reviewBody())).status).toBe(404);

      const stroke = { id: "s1", tool: "pen", color: "#ff0000", width: 3, bbox: { x: 1, y: 2, w: 3, h: 4 } };
      const many = Array.from({ length: 5001 }, (_, i) => ({ ...stroke, id: `s${i}` }));
      expect((await post(`${base}/api/items/${item.id}/review`, reviewBody(many))).status).toBe(400);

      const ok = await post(`${base}/api/items/${item.id}/review`, reviewBody());
      expect(ok.status).toBe(200);
      expect(await ok.json()).toMatchObject({
        itemId: item.id,
        marks: [{ strokeIds: ["s1"], kind: "mark", elements: [] }],
        strokes: [{ id: "s1" }],
      });

      const done = (await (await fetch(`${base}/api/items?status=done`)).json()) as Item[];
      const found = done.find((i) => i.id === item.id);
      expect(found).toMatchObject({ status: "done", annotatedUrl: `/api/items/${item.id}/annotated` });
      expect(found?.reviewedAt).toBeString();

      const detail = (await (await fetch(`${base}/api/items/${item.id}`)).json()) as Item & { review?: Review };
      expect(detail.review?.strokes).toHaveLength(1);

      const ann = await fetch(`${base}/api/items/${item.id}/annotated`);
      expect(ann.status).toBe(200);
      expect(ann.headers.get("content-type")).toBe("image/png");

      expect((await post(`${base}/api/items/${item.id}/review`, reviewBody())).status).toBe(409);

      expect((await fetch(`${base}/api/items/${item.id}`, { method: "DELETE" })).status).toBe(204);
      expect(existsSync(join(home, "items", item.id))).toBe(false);
      expect((await fetch(`${base}/api/items/${item.id}`)).status).toBe(404);
      expect((await fetch(`${base}/api/items/${item.id}`, { method: "DELETE" })).status).toBe(404);
    });
  });
}

describe("validation", () => {
  const base = `${origin}/redline`;
  test("bad item bodies", async () => {
    const image = png.toString("base64");
    expect((await post(`${base}/api/items`, { title: "", image })).status).toBe(400);
    expect((await post(`${base}/api/items`, { title: "x".repeat(201), image })).status).toBe(400);
    expect((await post(`${base}/api/items`, { title: "t", note: "x".repeat(4001), image })).status).toBe(400);
    expect((await post(`${base}/api/items`, { title: "t" })).status).toBe(400);
    const notImage = await post(`${base}/api/items`, {
      title: "t",
      image: Buffer.from("hello world").toString("base64"),
    });
    expect(notImage.status).toBe(400);
  });

  test("jpeg is accepted and served as jpeg", async () => {
    const jpg = makeJpegHeader(10, 20);
    const res = await post(`${base}/api/items`, { title: "j", image: jpg.toString("base64") });
    expect(res.status).toBe(201);
    const item = (await res.json()) as Item;
    expect(item.imageSize).toEqual({ w: 10, h: 20 });
    expect((await fetch(`${base}/api/items/${item.id}/image`)).headers.get("content-type")).toBe("image/jpeg");
  });

  test("elements round trip", async () => {
    const image = png.toString("base64");
    const elements = [{ selector: "#a", role: "button", text: "Go", rect: { x: 1, y: 2, w: 10, h: 5 } }];
    const res = await post(`${base}/api/items`, { title: "e", image, elements, url: "http://example.test/" });
    expect(res.status).toBe(201);
    const item = (await res.json()) as Item;
    expect(item).toMatchObject({ hasElements: true, source: { url: "http://example.test/" } });
    expect(await (await fetch(`${base}/api/items/${item.id}/elements`)).json()).toEqual(elements);

    const plain = (await (await post(`${base}/api/items`, { title: "p", image })).json()) as Item;
    expect(plain.hasElements).toBe(false);
    expect(await (await fetch(`${base}/api/items/${plain.id}/elements`)).json()).toEqual([]);
    expect((await fetch(`${base}/api/items/20200101-000000-abcd/elements`)).status).toBe(404);
  });

  test("bad elements are rejected", async () => {
    const image = png.toString("base64");
    const one = { selector: "#a", role: "r", text: "t", rect: { x: 0, y: 0, w: 1, h: 1 } };
    const bad = [
      "nope",
      [{ selector: "#a" }],
      [{ ...one, rect: { x: 1, y: 2, w: "3", h: 4 } }],
      Array.from({ length: 5001 }, () => one),
    ];
    for (const elements of bad) {
      expect((await post(`${base}/api/items`, { title: "t", image, elements })).status).toBe(400);
    }
    expect((await post(`${base}/api/items`, { title: "t", image, url: 5 })).status).toBe(400);
  });

  test("bad ids and unknown routes", async () => {
    expect((await fetch(`${base}/api/items/..%2F..%2Fetc`)).status).toBe(404);
    expect((await fetch(`${base}/api/nothing`)).status).toBe(404);
    expect((await fetch(`${base}/api/items?status=weird`)).status).toBe(400);
  });
});

describe("speech", () => {
  const base = `${origin}/redline`;
  const at = (s: number) => new Date(Date.UTC(2026, 0, 1, 12, 0, s)).toISOString();
  const pen = (id: string, x: number, createdAt: string) => ({
    id,
    tool: "pen",
    color: "#f00",
    width: 3,
    bbox: { x, y: 2, w: 3, h: 4 },
    createdAt,
  });
  const newItem = async () => {
    const res = await post(`${base}/api/items`, { title: "s", image: png.toString("base64") });
    return ((await res.json()) as Item).id;
  };

  test("speech lands on marks and the rest is unplaced", async () => {
    const id = await newItem();
    const speech = [
      { text: "  stray  ", start: at(50), end: at(51) },
      { text: "move this", start: at(1), end: at(3) },
    ];
    const res = await post(`${base}/api/items/${id}/review`, {
      ...reviewBody([pen("s1", 1, at(2))]),
      speech,
    });
    expect(res.status).toBe(200);
    const review = (await res.json()) as Review;
    expect(review.marks[0]?.speech).toEqual(["move this"]);
    expect(review.unplacedSpeech).toEqual(["stray"]);
    expect(review.speech.map((s) => s.text)).toEqual(["move this", "stray"]);
    const detail = (await (await fetch(`${base}/api/items/${id}`)).json()) as Item & { review?: Review };
    expect(detail.review?.marks[0]?.speech).toEqual(["move this"]);
  });

  test("a review without speech has empty fields", async () => {
    const id = await newItem();
    const res = await post(`${base}/api/items/${id}/review`, reviewBody());
    expect(res.status).toBe(200);
    const review = (await res.json()) as Review;
    expect(review.speech).toEqual([]);
    expect(review.unplacedSpeech).toEqual([]);
    expect(review.marks[0]?.speech).toEqual([]);
  });

  test("an old review file without speech fields still loads", async () => {
    const id = await newItem();
    await post(`${base}/api/items/${id}/review`, reviewBody());
    const file = join(home, "items", id, "review.json");
    const old = JSON.parse(readFileSync(file, "utf8")) as Record<string, unknown>;
    delete old.speech;
    delete old.unplacedSpeech;
    old.marks = [{ strokeIds: ["s1"], bbox: { x: 1, y: 2, w: 3, h: 4 }, kind: "mark", elements: [] }];
    writeFileSync(file, JSON.stringify(old));
    const detail = (await (await fetch(`${base}/api/items/${id}`)).json()) as Item & { review?: Review };
    expect(detail.review?.speech).toEqual([]);
    expect(detail.review?.unplacedSpeech).toEqual([]);
    expect(detail.review?.marks[0]?.speech).toEqual([]);
  });

  test("bad speech bodies return 400", async () => {
    const id = await newItem();
    const seg = { text: "ok", start: at(1), end: at(2) };
    const bad: unknown[] = [
      "nope",
      [{ ...seg, text: "   " }],
      [{ ...seg, text: "x".repeat(2001) }],
      [{ ...seg, start: "yesterday" }],
      [{ ...seg, start: at(5), end: at(1) }],
      [{ text: "ok", start: at(1) }],
      Array.from({ length: 1001 }, () => seg),
    ];
    for (const speech of bad) {
      expect((await post(`${base}/api/items/${id}/review`, { ...reviewBody(), speech })).status).toBe(400);
    }
    expect((await post(`${base}/api/items/${id}/review`, { ...reviewBody(), speech: [seg] })).status).toBe(200);
  });
});

describe("steps", () => {
  const base = `${origin}/redline`;
  const pen = (id: string, x: number, y: number) => ({
    id,
    tool: "pen",
    color: "#f00",
    width: 3,
    bbox: { x, y, w: 5, h: 5 },
  });
  const newItem = async () => {
    const res = await post(`${base}/api/items`, { title: "s", image: png.toString("base64") });
    return ((await res.json()) as Item).id;
  };
  const strokes = [pen("a", 10, 10), pen("b", 900, 900), pen("c", 500, 10), pen("d", 10, 500)];
  const big = (body: Record<string, unknown>) => ({ ...reviewBody(strokes), imageSize: { w: 1000, h: 1000 }, ...body });

  test("steps keep their order, grouping and speech", async () => {
    const id = await newItem();
    const res = await post(`${base}/api/items/${id}/review`, {
      ...big({}),
      speech: [{ text: "raw", start: "2026-01-01T00:00:00Z", end: "2026-01-01T00:00:01Z" }],
      steps: [
        { strokeIds: ["b"], speech: ["edited line", "second line"] },
        { strokeIds: ["a", "c"], speech: [] },
      ],
      notes: ["a loose note"],
    });
    expect(res.status).toBe(200);
    const review = (await res.json()) as Review;
    expect(review.marks.map((m) => m.step)).toEqual([1, 2, 3]);
    expect(review.marks.map((m) => m.strokeIds)).toEqual([["b"], ["a", "c"], ["d"]]);
    expect(review.marks[0]?.speech).toEqual(["edited line", "second line"]);
    expect(review.marks[1]?.bbox).toEqual({ x: 10, y: 10, w: 495, h: 5 });
    expect(review.marks[1]?.speech).toEqual([]);
    expect(review.marks[2]?.speech).toEqual([]);
    expect(review.unplacedSpeech).toEqual(["a loose note"]);
    expect(review.speech.map((s) => s.text)).toEqual(["raw"]);
  });

  test("a step with speech and no strokes is a voice mark", async () => {
    const id = await newItem();
    const res = await post(`${base}/api/items/${id}/review`, {
      ...big({}),
      steps: [
        { strokeIds: [], speech: ["start with the header"] },
        { strokeIds: ["a"], speech: [] },
        { strokeIds: [], speech: ["then the footer", "and the spacing"] },
      ],
      notes: ["an old note"],
    });
    expect(res.status).toBe(200);
    const review = (await res.json()) as Review;
    expect(review.marks.slice(0, 3).map((m) => [m.step, m.kind, m.bbox])).toEqual([
      [1, "voice", null],
      [2, "mark", { x: 10, y: 10, w: 5, h: 5 }],
      [3, "voice", null],
    ]);
    expect(review.marks[2]).toMatchObject({
      strokeIds: [],
      elements: [],
      speech: ["then the footer", "and the spacing"],
    });
    expect(review.marks.map((m) => m.step)).toEqual([1, 2, 3, 4, 5, 6]);
    expect(review.unplacedSpeech).toEqual(["an old note"]);
  });

  test("a voice-only review is accepted", async () => {
    const id = await newItem();
    const res = await post(`${base}/api/items/${id}/review`, {
      ...reviewBody([]),
      steps: [{ strokeIds: [], speech: ["looks good, ship it"] }],
    });
    expect(res.status).toBe(200);
    const review = (await res.json()) as Review;
    expect(review.marks).toEqual([
      { step: 1, strokeIds: [], bbox: null, kind: "voice", elements: [], speech: ["looks good, ship it"] },
    ]);
  });

  test("step text is trimmed and returned as handwriting", async () => {
    const id = await newItem();
    const res = await post(`${base}/api/items/${id}/review`, {
      ...big({}),
      steps: [
        { strokeIds: ["a"], speech: [], text: "  bigger  " },
        { strokeIds: ["b"], speech: [], text: "   " },
        { strokeIds: ["c"], speech: [] },
      ],
    });
    expect(res.status).toBe(200);
    const review = (await res.json()) as Review;
    expect(review.marks[0]?.handwriting).toBe("bigger");
    expect("handwriting" in (review.marks[1] ?? {})).toBe(false);
    expect("handwriting" in (review.marks[2] ?? {})).toBe(false);
  });

  test("step text that is not a string returns 400", async () => {
    const id = await newItem();
    for (const text of [5, null]) {
      const steps = [{ strokeIds: ["a"], speech: [], text }];
      expect((await post(`${base}/api/items/${id}/review`, { ...big({}), steps })).status).toBe(400);
    }
  });

  test("long step text is cut to 500 characters without splitting an emoji", async () => {
    const id = await newItem();
    const steps = [{ strokeIds: ["a"], speech: [], text: "\u{1F600}".repeat(600) }];
    const res = await post(`${base}/api/items/${id}/review`, { ...big({}), steps });
    expect(res.status).toBe(200);
    const review = (await res.json()) as Review;
    expect(review.marks[0]?.handwriting).toBe("\u{1F600}".repeat(500));
  });

  test("bad steps return 400", async () => {
    const id = await newItem();
    const bad: unknown[] = [
      [{ strokeIds: ["nope"], speech: [] }],
      [
        { strokeIds: ["a"], speech: [] },
        { strokeIds: ["a", "b"], speech: [] },
      ],
      [{ strokeIds: [], speech: [] }],
      [{ strokeIds: ["a"], speech: ["  "] }],
      [{ strokeIds: ["a"], speech: ["x".repeat(2001)] }],
      "steps",
    ];
    for (const steps of bad) {
      expect((await post(`${base}/api/items/${id}/review`, { ...big({}), steps })).status).toBe(400);
    }
    expect((await post(`${base}/api/items/${id}/review`, { ...big({}), notes: [1] })).status).toBe(400);
  });

  test("without steps the marks are numbered by position", async () => {
    const id = await newItem();
    const res = await post(`${base}/api/items/${id}/review`, {
      ...reviewBody([pen("low", 10, 500), pen("high", 10, 10)]),
      imageSize: { w: 1000, h: 1000 },
    });
    const review = (await res.json()) as Review;
    expect(review.marks.map((m) => [m.step, m.strokeIds])).toEqual([
      [1, ["high"]],
      [2, ["low"]],
    ]);
  });

  test("an old review file without step gets one on read", async () => {
    const id = await newItem();
    await post(`${base}/api/items/${id}/review`, reviewBody());
    const file = join(home, "items", id, "review.json");
    const old = JSON.parse(readFileSync(file, "utf8")) as { marks: Record<string, unknown>[] };
    for (const m of old.marks) delete m.step;
    writeFileSync(file, JSON.stringify(old));
    const detail = (await (await fetch(`${base}/api/items/${id}`)).json()) as Item & { review?: Review };
    expect(detail.review?.marks.map((m) => m.step)).toEqual([1]);
  });
});

const base = `${origin}/redline`;
const create = async (title: string, image = makePng(600, 400)) =>
  (await (await post(`${base}/api/items`, { title, image: image.toString("base64") })).json()) as Item;

describe("caching", () => {
  test("image and annotated files get a strong immutable ETag and a 304", async () => {
    const item = await create("etag");
    const res = await fetch(`${base}${item.imageUrl}`);
    const tag = res.headers.get("etag") ?? "";
    expect(tag).toMatch(/^"[^"]+"$/);
    expect(res.headers.get("cache-control")).toBe("private, max-age=31536000, immutable");
    const again = await fetch(`${base}${item.imageUrl}`, { headers: { "if-none-match": tag } });
    expect(again.status).toBe(304);
  });

  test("list and detail honour If-None-Match until the state changes", async () => {
    const item = await create("poll");
    const list = await fetch(`${base}/api/items`);
    const tag = list.headers.get("etag") ?? "";
    expect(tag.startsWith("W/")).toBe(true);
    expect((await fetch(`${base}/api/items`, { headers: { "if-none-match": tag } })).status).toBe(304);
    const detail = await fetch(`${base}/api/items/${item.id}`);
    const detailTag = detail.headers.get("etag") ?? "";
    expect((await fetch(`${base}/api/items/${item.id}`, { headers: { "if-none-match": detailTag } })).status).toBe(304);
    await post(`${base}/api/items/${item.id}/review`, reviewBody());
    expect((await fetch(`${base}/api/items`, { headers: { "if-none-match": tag } })).status).toBe(200);
    const changed = await fetch(`${base}/api/items/${item.id}`, { headers: { "if-none-match": detailTag } });
    expect(changed.status).toBe(200);
  });

  test("large JSON is gzipped only when accepted", async () => {
    for (let i = 0; i < 25; i++) await create(`bulk ${i}`, makePng(4, 4));
    const plain = await fetch(`${base}/api/items`, { headers: { "accept-encoding": "identity" } });
    expect(plain.headers.get("content-encoding")).toBeNull();
    const raw = await plain.text();
    expect(raw.length).toBeGreaterThan(4096);
    const zipped = await fetch(`${base}/api/items`, { headers: { "accept-encoding": "gzip" }, decompress: false });
    expect(zipped.headers.get("content-encoding")).toBe("gzip");
    const body = new Uint8Array(await zipped.arrayBuffer());
    expect(new TextDecoder().decode(Bun.gunzipSync(body))).toBe(raw);
    const small = await fetch(`${base}/api/health`, { headers: { "accept-encoding": "gzip" }, decompress: false });
    expect(small.headers.get("content-encoding")).toBeNull();
  });
});

describe("thumbnails", () => {
  test("thumbUrl is on the item", async () => {
    const item = await create("thumburl");
    expect(item.thumbUrl).toBe(`/api/items/${item.id}/thumb`);
  });

  test("w buckets up, caches on disk and serves a smaller JPEG", async () => {
    const item = await create("thumb", makePng(1600, 1000));
    const res = await fetch(`${base}${item.thumbUrl}?w=300`);
    expect(res.status).toBe(200);
    expect(res.headers.get("cache-control")).toBe("private, max-age=31536000, immutable");
    expect(res.headers.get("etag")).toBeTruthy();
    const bytes = new Uint8Array(await res.arrayBuffer());
    if (Bun.which("sips")) {
      const info = readImageInfo(bytes);
      expect(info).toMatchObject({ ext: "jpg", size: { w: 480 } });
      expect(existsSync(join(home, "items", item.id, "thumbs", "480.jpg"))).toBe(true);
      const small = await fetch(`${base}${item.thumbUrl}?w=1`);
      expect(readImageInfo(new Uint8Array(await small.arrayBuffer()))?.size.w).toBe(240);
    } else {
      expect(bytes.length).toBeGreaterThan(0);
    }
    expect((await fetch(`${base}/api/items/20200101-000000-aaaa/thumb`)).status).toBe(404);
  });
});

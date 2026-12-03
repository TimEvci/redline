import { afterAll, expect, test } from "bun:test";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createStore } from "../src/store.ts";
import { bucketWidth, documentCrop } from "../src/thumb.ts";
import { makePng } from "./fixtures.ts";

const home = mkdtempSync(join(tmpdir(), "redline-store-"));
afterAll(() => rmSync(home, { recursive: true, force: true }));

test("list sees an item written by another process and one that gets reviewed", async () => {
  const a = createStore(home);
  const b = createStore(home);
  const first = await a.create("one", "", makePng(4, 4));
  expect((await a.list()).map((i) => i.id)).toEqual([first?.id ?? ""]);
  const second = await b.create("two", "", makePng(4, 4));
  expect(await a.list()).toHaveLength(2);
  const strokes = [{ id: "s", tool: "pen", color: "#f00", width: 2, bbox: { x: 0, y: 0, w: 2, h: 2 } }];
  const size = { w: 4, h: 4 };
  await b.review(second?.id ?? "", { annotatedPng: "x", imageSize: size, canvasSize: size, strokes }, makePng(4, 4));
  expect((await a.list({ status: "done" })).map((i) => i.id)).toEqual([second?.id ?? ""]);
  await b.remove(second?.id ?? "");
  expect(await a.list()).toHaveLength(1);
  writeFileSync(join(home, "items", "junk.txt"), "x");
  expect(await a.list()).toHaveLength(1);
});

test("bucketWidth clamps and rounds up", () => {
  expect([1, 120, 241, 480, 500, 900, 5000].map(bucketWidth)).toEqual([240, 240, 480, 480, 720, 1200, 1200]);
});

test("document crop frames the top of the first sheet at 16:10", () => {
  const crop = documentCrop({ w: 1760, h: 14000 });
  expect(crop).toEqual({ x: 64, y: 64, w: 1632, h: 1020 });
});

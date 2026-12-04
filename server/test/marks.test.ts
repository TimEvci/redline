import { describe, expect, test } from "bun:test";
import { computeMarks, marksFromSteps } from "../src/marks.ts";
import type { Element, Rect, Stroke } from "../src/types.ts";

const size = { w: 1000, h: 1000 };
const stroke = (id: string, bbox: Rect): Stroke => ({ id, tool: "pen", color: "#f00", width: 3, bbox });
const el = (selector: string, rect: Rect): Element => ({ selector, role: "div", text: "", rect });

const card = el("#card", { x: 100, y: 100, w: 600, h: 400 });
const button = el("#save", { x: 500, y: 400, w: 120, h: 50 });
const title = el("#title", { x: 100, y: 20, w: 400, h: 60 });

describe("grouping", () => {
  test("two crossing strokes make one mark", () => {
    const marks = computeMarks(
      [stroke("a", { x: 500, y: 400, w: 120, h: 50 }), stroke("b", { x: 540, y: 380, w: 40, h: 90 })],
      [],
      size,
    );
    expect(marks).toHaveLength(1);
    expect(marks[0]?.strokeIds).toEqual(["a", "b"]);
    expect(marks[0]?.bbox).toEqual({ x: 500, y: 380, w: 120, h: 90 });
  });

  test("far strokes make two marks, ordered top then left", () => {
    const marks = computeMarks(
      [stroke("low", { x: 100, y: 800, w: 50, h: 50 }), stroke("high", { x: 600, y: 100, w: 50, h: 50 })],
      [],
      size,
    );
    expect(marks.map((m) => m.strokeIds)).toEqual([["high"], ["low"]]);
  });

  test("strokes within the gap join, beyond it do not", () => {
    const near = computeMarks(
      [stroke("a", { x: 0, y: 0, w: 10, h: 10 }), stroke("b", { x: 50, y: 0, w: 10, h: 10 })],
      [],
      size,
    );
    expect(near).toHaveLength(1);
    const far = computeMarks(
      [stroke("a", { x: 0, y: 0, w: 10, h: 10 }), stroke("b", { x: 100, y: 0, w: 10, h: 10 })],
      [],
      size,
    );
    expect(far).toHaveLength(2);
  });
});

describe("kind", () => {
  test("a stroke wholly in the right margin is a margin mark without elements", () => {
    const [mark] = computeMarks([stroke("m", { x: 1010, y: 100, w: 80, h: 40 })], [card], size);
    expect(mark?.kind).toBe("margin");
    expect(mark?.elements).toEqual([]);
  });

  test("a stroke that starts inside the image is a mark", () => {
    const [mark] = computeMarks([stroke("m", { x: 900, y: 100, w: 200, h: 40 })], [], size);
    expect(mark?.kind).toBe("mark");
  });
});

describe("matching", () => {
  test("a stroke over a button ranks the button above the containing card", () => {
    const [mark] = computeMarks([stroke("s", { x: 505, y: 405, w: 110, h: 40 })], [card, button, title], size);
    expect(mark?.elements.map((e) => e.selector)).toEqual(["#save", "#card"]);
    expect(mark?.elements[0]?.score).toBeGreaterThan(mark?.elements[1]?.score ?? 1);
  });

  test("a zero-height strike-through still matches", () => {
    const [mark] = computeMarks([stroke("s", { x: 100, y: 40, w: 300, h: 0 })], [title, card], size);
    expect(mark?.elements[0]?.selector).toBe("#title");
  });

  test("elements below the score threshold are dropped", () => {
    const big = el("#big", { x: 190, y: 190, w: 800, h: 800 });
    const [mark] = computeMarks([stroke("s", { x: 0, y: 0, w: 200, h: 200 })], [big], size);
    expect(mark?.elements).toEqual([]);
  });

  test("keeps the top three and rounds scores", () => {
    const stack = ["a", "b", "c", "d"].map((n, i) => el(n, { x: 100, y: 100, w: 100 + i * 10, h: 100 + i * 10 }));
    const [mark] = computeMarks([stroke("s", { x: 100, y: 100, w: 100, h: 100 })], stack, size);
    expect(mark?.elements).toHaveLength(3);
    for (const e of mark?.elements ?? []) expect(e.score).toBe(Math.round(e.score * 100) / 100);
  });

  test("clips the mark to the image", () => {
    const edge = el("#edge", { x: 950, y: 100, w: 50, h: 50 });
    const [mark] = computeMarks([stroke("s", { x: 950, y: 100, w: 400, h: 50 })], [edge], size);
    expect(mark?.elements[0]?.selector).toBe("#edge");
    expect(mark?.elements[0]?.score).toBe(1);
  });
});

describe("steps", () => {
  test("a step with no strokes is a voice mark in the given order", () => {
    const strokes = [stroke("a", { x: 0, y: 0, w: 10, h: 10 }), stroke("b", { x: 500, y: 500, w: 10, h: 10 })];
    const marks = marksFromSteps(
      [
        { strokeIds: [], speech: ["first"] },
        { strokeIds: ["a"], speech: [] },
      ],
      strokes,
      [],
      { w: 1000, h: 1000 },
    );
    expect(marks.map((m) => [m.step, m.kind, m.bbox, m.strokeIds])).toEqual([
      [1, "voice", null, []],
      [2, "mark", { x: 0, y: 0, w: 10, h: 10 }, ["a"]],
      [3, "mark", { x: 500, y: 500, w: 10, h: 10 }, ["b"]],
    ]);
    expect(marks[0]?.speech).toEqual(["first"]);
  });

  test("step text becomes handwriting and an absent text adds no key", () => {
    const strokes = [stroke("a", { x: 0, y: 0, w: 10, h: 10 }), stroke("b", { x: 500, y: 500, w: 10, h: 10 })];
    const marks = marksFromSteps(
      [
        { strokeIds: ["a"], speech: [], text: "make it blue" },
        { strokeIds: ["b"], speech: [] },
      ],
      strokes,
      [],
      { w: 1000, h: 1000 },
    );
    expect(marks[0]?.handwriting).toBe("make it blue");
    expect(marks[1] && "handwriting" in marks[1]).toBe(false);
  });
});

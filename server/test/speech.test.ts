import { describe, expect, test } from "bun:test";
import { computeMarks } from "../src/marks.ts";
import { attachSpeech } from "../src/speech.ts";
import type { Rect, SpeechSegment, Stroke } from "../src/types.ts";

const size = { w: 1000, h: 1000 };
const at = (s: number) => new Date(Date.UTC(2026, 0, 1, 12, 0, 0) + s * 1000).toISOString();
const stroke = (id: string, bbox: Rect, t?: number): Stroke => ({
  id,
  tool: "pen",
  color: "#f00",
  width: 3,
  bbox,
  ...(t === undefined ? {} : { createdAt: at(t) }),
});
const say = (text: string, start: number, end: number): SpeechSegment => ({ text, start: at(start), end: at(end) });
const run = (strokes: Stroke[], speech: SpeechSegment[]) =>
  attachSpeech(computeMarks(strokes, [], size), strokes, speech);

const top = { x: 100, y: 100, w: 100, h: 50 };
const bottom = { x: 100, y: 600, w: 100, h: 50 };
const margin = { x: 1100, y: 300, w: 100, h: 50 };

describe("attachSpeech", () => {
  test("one segment lands on the one mark", () => {
    const strokes = [stroke("a", top, 10)];
    const { marks, unplacedSpeech } = run(strokes, [say("make it blue", 9, 12)]);
    expect(marks[0]?.speech).toEqual(["make it blue"]);
    expect(unplacedSpeech).toEqual([]);
  });

  test("two marks drawn in sequence get their own segments", () => {
    const strokes = [stroke("a", top, 10), stroke("b", bottom, 40)];
    const { marks, unplacedSpeech } = run(strokes, [say("second", 39, 42), say("first", 9, 12)]);
    expect(marks.map((m) => m.speech)).toEqual([["first"], ["second"]]);
    expect(unplacedSpeech).toEqual([]);
  });

  test("the most strokes in the window wins", () => {
    const strokes = [stroke("a", top, 10), stroke("b", bottom, 11), stroke("c", { ...bottom, x: 150 }, 12)];
    const { marks } = run(strokes, [say("busy", 10, 12)]);
    expect(marks.map((m) => m.speech)).toEqual([[], ["busy"]]);
  });

  test("a tie goes to the stroke closest to the segment midpoint", () => {
    const strokes = [stroke("a", top, 10), stroke("b", bottom, 16)];
    const { marks } = run(strokes, [say("closer to b", 12, 18)]);
    expect(marks.map((m) => m.speech)).toEqual([[], ["closer to b"]]);
  });

  test("a segment with no strokes nearby is unplaced", () => {
    const strokes = [stroke("a", top, 10)];
    const { marks, unplacedSpeech } = run(strokes, [say("late", 30, 32)]);
    expect(marks[0]?.speech).toEqual([]);
    expect(unplacedSpeech).toEqual(["late"]);
  });

  test("the window reaches 3 seconds on each side", () => {
    const strokes = [stroke("a", top, 10)];
    expect(run(strokes, [say("in", 13, 14)]).unplacedSpeech).toEqual([]);
    expect(run(strokes, [say("out", 13.1, 14)]).unplacedSpeech).toEqual(["out"]);
  });

  test("margin marks are valid targets", () => {
    const strokes = [stroke("a", top, 10), stroke("m", margin, 30)];
    const { marks } = run(strokes, [say("note text", 29, 31)]);
    expect(marks.find((m) => m.kind === "margin")?.speech).toEqual(["note text"]);
    expect(marks.find((m) => m.kind === "mark")?.speech).toEqual([]);
  });

  test("strokes without createdAt are ignored for timing", () => {
    const strokes = [stroke("a", top), stroke("b", bottom, 50)];
    const { marks, unplacedSpeech } = run(strokes, [say("none", 9, 12), say("later", 49, 51)]);
    expect(marks.map((m) => m.speech)).toEqual([[], ["later"]]);
    expect(unplacedSpeech).toEqual(["none"]);
  });

  test("segments on one mark keep time order", () => {
    const strokes = [stroke("a", top, 10)];
    const { marks } = run(strokes, [say("two", 11, 12), say("one", 8, 9)]);
    expect(marks[0]?.speech).toEqual(["one", "two"]);
  });
});

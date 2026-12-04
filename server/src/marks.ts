import type { Element, Mark, MatchedElement, Rect, Size, StepInput, Stroke } from "./types.ts";

const MIN_SCORE = 0.05;
const MAX_ELEMENTS = 3;

const inflate = (r: Rect, g: number): Rect => ({ x: r.x - g, y: r.y - g, w: r.w + 2 * g, h: r.h + 2 * g });

const intersects = (a: Rect, b: Rect) => a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;

const union = (rects: Rect[]): Rect => {
  const x = Math.min(...rects.map((r) => r.x));
  const y = Math.min(...rects.map((r) => r.y));
  const right = Math.max(...rects.map((r) => r.x + r.w));
  const bottom = Math.max(...rects.map((r) => r.y + r.h));
  return { x, y, w: right - x, h: bottom - y };
};

const intersectionArea = (a: Rect, b: Rect) => {
  const w = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
  const h = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y);
  return w > 0 && h > 0 ? w * h : 0;
};

const groupStrokes = (strokes: Stroke[], gap: number): Stroke[][] => {
  const parent = strokes.map((_, i) => i);
  const find = (i: number): number => {
    let root = i;
    while (parent[root] !== root) root = parent[root] ?? root;
    parent[i] = root;
    return root;
  };
  const inflated = strokes.map((s) => inflate(s.bbox, gap));
  for (let i = 0; i < strokes.length; i++) {
    for (let j = i + 1; j < strokes.length; j++) {
      const a = inflated[i];
      const b = inflated[j];
      if (a && b && intersects(a, b)) parent[find(j)] = find(i);
    }
  }
  const groups = new Map<number, Stroke[]>();
  strokes.forEach((s, i) => {
    const root = find(i);
    groups.set(root, [...(groups.get(root) ?? []), s]);
  });
  return [...groups.values()];
};

const matchElements = (bbox: Rect, imageSize: Size, elements: Element[]): MatchedElement[] => {
  const x = Math.max(0, bbox.x);
  const y = Math.max(0, bbox.y);
  const right = Math.min(imageSize.w, bbox.x + bbox.w);
  const bottom = Math.min(imageSize.h, bbox.y + bbox.h);
  const w = right - x;
  if (w <= 0) return [];
  const clipped: Rect = { x, y, w, h: Math.max(1, bottom - y) };
  const markArea = clipped.w * clipped.h;
  return elements
    .flatMap((el) => {
      const inter = intersectionArea(clipped, el.rect);
      const area = el.rect.w * el.rect.h;
      if (inter <= 0 || area <= 0) return [];
      const score = (inter / area + inter / markArea) / 2;
      return score >= MIN_SCORE ? [{ el, score, area }] : [];
    })
    .sort((a, b) => b.score - a.score || a.area - b.area)
    .slice(0, MAX_ELEMENTS)
    .map(({ el, score }) => ({ ...el, score: Math.round(score * 100) / 100 }));
};

type PlacedMark = Mark & { bbox: Rect };

const buildMark = (
  group: Stroke[],
  elements: Element[],
  imageSize: Size,
  speech: string[],
  step: number,
  handwriting?: string,
): PlacedMark => {
  const bbox = union(group.map((s) => s.bbox));
  const kind = bbox.x >= imageSize.w ? "margin" : "mark";
  return {
    step,
    strokeIds: group.map((s) => s.id),
    bbox,
    kind,
    elements: kind === "margin" ? [] : matchElements(bbox, imageSize, elements),
    speech,
    ...(handwriting ? { handwriting } : {}),
  };
};

export const computeMarks = (strokes: Stroke[], elements: Element[], imageSize: Size, firstStep = 1): Mark[] => {
  const gap = Math.max(24, imageSize.w * 0.02);
  return groupStrokes(strokes, gap)
    .map((group) => buildMark(group, elements, imageSize, [], 0))
    .sort((a, b) => a.bbox.y - b.bbox.y || a.bbox.x - b.bbox.x)
    .map((m, i) => ({ ...m, step: firstStep + i }));
};

export const marksFromSteps = (steps: StepInput[], strokes: Stroke[], elements: Element[], imageSize: Size): Mark[] => {
  const byId = new Map(strokes.map((s) => [s.id, s]));
  const used = new Set(steps.flatMap((s) => s.strokeIds));
  const given = steps.map(
    (step, i): Mark =>
      step.strokeIds.length === 0
        ? { step: i + 1, strokeIds: [], bbox: null, kind: "voice", elements: [], speech: step.speech }
        : buildMark(
            step.strokeIds.flatMap((id) => byId.get(id) ?? []),
            elements,
            imageSize,
            step.speech,
            i + 1,
            step.text,
          ),
  );
  const leftover = strokes.filter((s) => !used.has(s.id));
  return [...given, ...computeMarks(leftover, elements, imageSize, given.length + 1)];
};

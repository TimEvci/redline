export type Size = { w: number; h: number };
export type Rect = { x: number; y: number; w: number; h: number };
export type Status = "pending" | "done";

export type Origin = { project?: string; agent?: string; branch?: string; link?: string };

export type Item = Origin & {
  id: string;
  title: string;
  note: string;
  createdAt: string;
  status: Status;
  imageSize: Size;
  imageUrl: string;
  thumbUrl: string;
  annotatedUrl?: string;
  reviewedAt?: string;
  source?: Source;
  hasElements: boolean;
  kind?: "document";
  pages?: number;
};

export type Source = { url: string };

export type ItemRecord = Origin & {
  id: string;
  title: string;
  note: string;
  createdAt: string;
  imageSize: Size;
  source?: Source;
  kind?: "document";
  pages?: number;
};

export type ElementSource = { file: string; lineStart: number; lineEnd: number };
export type Element = { selector: string; role: string; text: string; rect: Rect; source?: ElementSource };
export type MatchedElement = Element & { score: number };

export type Stroke = {
  id: string;
  tool: string;
  color: string;
  width: number;
  bbox: Rect;
  createdAt?: string;
};

export type SpeechSegment = { text: string; start: string; end: string };

export type StepInput = { strokeIds: string[]; speech: string[]; text?: string };

export type ReviewBody = {
  annotatedPng: string;
  imageSize: Size;
  canvasSize: Size;
  strokes: Stroke[];
  speech?: SpeechSegment[];
  steps?: StepInput[];
  notes?: string[];
};

export type Mark = {
  step: number;
  strokeIds: string[];
  bbox: Rect | null;
  kind: "mark" | "margin" | "voice";
  elements: MatchedElement[];
  speech: string[];
  handwriting?: string;
};

export type Review = {
  itemId: string;
  reviewedAt: string;
  imageSize: Size;
  canvasSize: Size;
  strokes: Stroke[];
  marks: Mark[];
  speech: SpeechSegment[];
  unplacedSpeech: string[];
};

export type NewItemBody = Origin & {
  title: string;
  note: string;
  image: string;
  elements?: Element[];
  url?: string;
  kind?: "document";
  pages?: number;
};

export const isRecord = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v);
const isNum = (v: unknown): v is number => typeof v === "number" && Number.isFinite(v);
export const isSize = (v: unknown): v is Size => isRecord(v) && isNum(v.w) && isNum(v.h);
export const isRect = (v: unknown): v is Rect => isRecord(v) && isNum(v.x) && isNum(v.y) && isNum(v.w) && isNum(v.h);
const isElementSource = (v: unknown): v is ElementSource =>
  isRecord(v) && typeof v.file === "string" && Number.isInteger(v.lineStart) && Number.isInteger(v.lineEnd);
export const isElement = (v: unknown): v is Element =>
  isRecord(v) &&
  (v.source === undefined || isElementSource(v.source)) &&
  typeof v.selector === "string" &&
  typeof v.role === "string" &&
  typeof v.text === "string" &&
  isRect(v.rect);

export const isStroke = (v: unknown): v is Stroke =>
  isRecord(v) &&
  typeof v.id === "string" &&
  v.id.length > 0 &&
  typeof v.tool === "string" &&
  typeof v.color === "string" &&
  isNum(v.width) &&
  isRect(v.bbox) &&
  (v.createdAt === undefined || typeof v.createdAt === "string");

export const SPEECH_MAX = 1000;
export const SPEECH_TEXT_MAX = 2000;

const parseSpeech = (v: unknown): SpeechSegment[] | null => {
  if (!Array.isArray(v) || v.length > SPEECH_MAX) return null;
  const out: SpeechSegment[] = [];
  for (const seg of v) {
    if (!isRecord(seg) || typeof seg.text !== "string" || typeof seg.start !== "string" || typeof seg.end !== "string")
      return null;
    const text = seg.text.trim();
    const start = Date.parse(seg.start);
    const end = Date.parse(seg.end);
    if (text.length === 0 || text.length > SPEECH_TEXT_MAX) return null;
    if (!Number.isFinite(start) || !Number.isFinite(end) || start > end) return null;
    out.push({ text, start: seg.start, end: seg.end });
  }
  return out;
};

export const STEPS_MAX = 500;
export const NOTES_MAX = 200;

const parseLines = (v: unknown, max: number): string[] | null => {
  if (!Array.isArray(v) || v.length > max) return null;
  const out: string[] = [];
  for (const line of v) {
    if (typeof line !== "string") return null;
    const text = line.trim();
    if (text.length === 0 || text.length > SPEECH_TEXT_MAX) return null;
    out.push(text);
  }
  return out;
};

const HANDWRITING_MAX = 500;

const parseSteps = (v: unknown, strokes: Stroke[]): StepInput[] | null => {
  if (!Array.isArray(v) || v.length > STEPS_MAX) return null;
  const known = new Set(strokes.map((s) => s.id));
  const seen = new Set<string>();
  const out: StepInput[] = [];
  for (const step of v) {
    if (!isRecord(step) || !Array.isArray(step.strokeIds)) return null;
    const speech = parseLines(step.speech ?? [], SPEECH_MAX);
    if (!speech) return null;
    if (step.strokeIds.length === 0 && speech.length === 0) return null;
    const strokeIds: string[] = [];
    for (const id of step.strokeIds) {
      if (typeof id !== "string" || !known.has(id) || seen.has(id)) return null;
      seen.add(id);
      strokeIds.push(id);
    }
    let text: string | undefined;
    if (step.text !== undefined) {
      if (typeof step.text !== "string") return null;
      const trimmed = step.text.trim();
      if (trimmed.length > HANDWRITING_MAX) return null;
      if (trimmed.length > 0) text = trimmed;
    }
    out.push({ strokeIds, speech, ...(text ? { text } : {}) });
  }
  return out;
};

export const STROKES_MAX = 5000;

export const parseReviewBody = (v: unknown): ReviewBody | null => {
  if (!isRecord(v)) return null;
  const { annotatedPng, imageSize, canvasSize, strokes } = v;
  const speech = v.speech === undefined ? undefined : parseSpeech(v.speech);
  if (speech === null) return null;
  if (typeof annotatedPng !== "string" || annotatedPng.length === 0) return null;
  if (!isSize(imageSize) || !isSize(canvasSize)) return null;
  if (!Array.isArray(strokes) || strokes.length > STROKES_MAX || !strokes.every(isStroke)) return null;
  const steps = v.steps === undefined ? undefined : parseSteps(v.steps, strokes);
  if (steps === null) return null;
  const notes = v.notes === undefined ? undefined : parseLines(v.notes, NOTES_MAX);
  if (notes === null) return null;
  return {
    annotatedPng,
    imageSize,
    canvasSize,
    strokes,
    ...(speech ? { speech } : {}),
    ...(steps ? { steps } : {}),
    ...(notes ? { notes } : {}),
  };
};

export const TITLE_MAX = 200;
export const URL_MAX = 2000;
export const ELEMENTS_MAX = 5000;
export const NOTE_MAX = 4000;

export const PROJECT_MAX = 80;
export const AGENT_MAX = 80;
export const BRANCH_MAX = 200;
export const LINK_MAX = 2000;

const BLOCKED_SCHEMES = new Set(["javascript:", "data:", "file:", "vbscript:", "blob:"]);
const SCHEME_RE = /^[a-z][a-z0-9+.-]*:$/;

export const isValidLink = (link: string) => {
  if (link.length === 0 || link.length > LINK_MAX) return false;
  const parsed = URL.parse(link);
  if (!parsed) return false;
  if (parsed.protocol === "http:" || parsed.protocol === "https:") return parsed.hostname.length > 0;
  return SCHEME_RE.test(parsed.protocol) && !BLOCKED_SCHEMES.has(parsed.protocol);
};

const originFields = [
  ["project", PROJECT_MAX],
  ["agent", AGENT_MAX],
  ["branch", BRANCH_MAX],
] as const;

export const parseOrigin = (v: Record<string, unknown>): Origin | null => {
  const out: Origin = {};
  for (const [key, max] of originFields) {
    const raw = v[key];
    if (raw === undefined) continue;
    if (typeof raw !== "string") return null;
    const value = raw.trim();
    if (value.length === 0 || value.length > max) return null;
    out[key] = value;
  }
  if (v.link !== undefined) {
    if (typeof v.link !== "string") return null;
    const link = v.link.trim();
    if (!isValidLink(link)) return null;
    out.link = link;
  }
  return out;
};

export const parseNewItemBody = (v: unknown): NewItemBody | null => {
  if (!isRecord(v)) return null;
  if (typeof v.title !== "string" || typeof v.image !== "string" || v.image.length === 0) return null;
  if (v.note !== undefined && typeof v.note !== "string") return null;
  const title = v.title.trim();
  const note = v.note ?? "";
  if (title.length === 0 || title.length > TITLE_MAX || note.length > NOTE_MAX) return null;
  if (v.url !== undefined && (typeof v.url !== "string" || v.url.length === 0 || v.url.length > URL_MAX)) return null;
  if (v.elements !== undefined) {
    if (!Array.isArray(v.elements) || v.elements.length > ELEMENTS_MAX || !v.elements.every(isElement)) return null;
  }
  if (v.kind !== undefined && v.kind !== "document") return null;
  if (v.pages !== undefined && (!Number.isInteger(v.pages) || (v.pages as number) < 1 || (v.pages as number) > 1000)) {
    return null;
  }
  const origin = parseOrigin(v);
  if (!origin) return null;
  return {
    ...origin,
    title,
    note,
    image: v.image,
    ...(v.elements ? { elements: v.elements } : {}),
    ...(v.url ? { url: v.url } : {}),
    ...(v.kind ? { kind: v.kind } : {}),
    ...(typeof v.pages === "number" ? { pages: v.pages } : {}),
  };
};

export const isItemRecord = (v: unknown): v is ItemRecord =>
  isRecord(v) &&
  typeof v.id === "string" &&
  typeof v.title === "string" &&
  typeof v.note === "string" &&
  typeof v.createdAt === "string" &&
  isSize(v.imageSize) &&
  (["project", "agent", "branch", "link"] as const).every((k) => v[k] === undefined || typeof v[k] === "string") &&
  (v.source === undefined || (isRecord(v.source) && typeof v.source.url === "string"));

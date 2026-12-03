import { existsSync, statSync } from "node:fs";
import { mkdir, readdir, readFile, rm, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { computeMarks, marksFromSteps } from "./marks.ts";
import { attachSpeech } from "./speech.ts";
import { ensureThumb } from "./thumb.ts";
import {
  type Element,
  type Item,
  type ItemRecord,
  isItemRecord,
  type Origin,
  type Review,
  type ReviewBody,
  type Size,
  type Status,
} from "./types.ts";

const ID_RE = /^\d{8}-\d{6}-[0-9a-f]{4}$/;

export const isValidId = (id: string) => ID_RE.test(id);

export type ImageInfo = { ext: "png" | "jpg"; mime: "image/png" | "image/jpeg"; size: Size };

const PNG_MAGIC = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

export const readImageInfo = (b: Uint8Array): ImageInfo | null => {
  if (b.length >= 24 && PNG_MAGIC.every((v, i) => b[i] === v)) {
    const dv = new DataView(b.buffer, b.byteOffset, b.byteLength);
    const w = dv.getUint32(16);
    const h = dv.getUint32(20);
    if (w === 0 || h === 0) return null;
    return { ext: "png", mime: "image/png", size: { w, h } };
  }
  if (b.length >= 4 && b[0] === 0xff && b[1] === 0xd8) {
    const dv = new DataView(b.buffer, b.byteOffset, b.byteLength);
    let i = 2;
    while (i + 4 <= b.length) {
      if (b[i] !== 0xff) {
        i++;
        continue;
      }
      const marker = b[i + 1] ?? 0;
      if (marker === 0xff) {
        i++;
        continue;
      }
      if (marker === 0xd8 || marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
        i += 2;
        continue;
      }
      const len = dv.getUint16(i + 2);
      const isSof = marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc;
      if (isSof) {
        if (i + 9 > b.length) return null;
        const h = dv.getUint16(i + 5);
        const w = dv.getUint16(i + 7);
        if (w === 0 || h === 0) return null;
        return { ext: "jpg", mime: "image/jpeg", size: { w, h } };
      }
      i += 2 + len;
    }
  }
  return null;
};

export const isPngBytes = (b: Uint8Array) => b.length >= 8 && PNG_MAGIC.every((v, i) => b[i] === v);

const pad = (n: number) => String(n).padStart(2, "0");

export const newId = (now = new Date()) => {
  const stamp = `${now.getFullYear()}${pad(now.getMonth() + 1)}${pad(now.getDate())}-${pad(now.getHours())}${pad(now.getMinutes())}${pad(now.getSeconds())}`;
  const rand = Array.from(crypto.getRandomValues(new Uint8Array(2)), (b) => b.toString(16).padStart(2, "0")).join("");
  return `${stamp}-${rand}`;
};

const pickOrigin = (v: Origin): Origin => ({
  ...(v.project ? { project: v.project } : {}),
  ...(v.agent ? { agent: v.agent } : {}),
  ...(v.branch ? { branch: v.branch } : {}),
  ...(v.link ? { link: v.link } : {}),
});

export type ItemFilter = { status?: Status; project?: string; agent?: string };
export type Facet = { name: string; pending: number; total: number };
export type Facets = { projects: Facet[]; agents: Facet[] };

const tally = (items: Item[], key: "project" | "agent"): Facet[] => {
  const counts = new Map<string, Facet>();
  for (const item of items) {
    const name = item[key];
    if (!name) continue;
    const facet = counts.get(name) ?? { name, pending: 0, total: 0 };
    facet.total += 1;
    if (item.status === "pending") facet.pending += 1;
    counts.set(name, facet);
  }
  return [...counts.values()].sort((a, b) => b.pending - a.pending || a.name.localeCompare(b.name));
};

export type ItemDetail = Item & { review?: Review };

export const createStore = (home: string) => {
  const itemsDir = join(home, "items");
  const dir = (id: string) => join(itemsDir, id);
  const imageName = (ext: string) => `image.${ext}`;

  const imageFile = async (id: string) => {
    for (const ext of ["png", "jpg"] as const) {
      const file = join(dir(id), imageName(ext));
      if (existsSync(file)) return { file, mime: ext === "png" ? "image/png" : "image/jpeg" };
    }
    return null;
  };

  const readRecord = async (id: string): Promise<ItemRecord | null> => {
    if (!isValidId(id)) return null;
    const file = join(dir(id), "item.json");
    if (!existsSync(file)) return null;
    const data: unknown = JSON.parse(await readFile(file, "utf8"));
    return isItemRecord(data) ? data : null;
  };

  const readReview = async (id: string): Promise<Review | null> => {
    const file = join(dir(id), "review.json");
    if (!existsSync(file)) return null;
    const raw = JSON.parse(await readFile(file, "utf8")) as Review;
    return {
      ...raw,
      marks: raw.marks.map((m, i) => ({ ...m, step: m.step ?? i + 1, speech: m.speech ?? [] })),
      speech: raw.speech ?? [],
      unplacedSpeech: raw.unplacedSpeech ?? [],
    };
  };

  type Entry = { stamp: number; item: Item; review: Review | null };
  const index = new Map<string, Entry>();

  const stampOf = (id: string) => {
    try {
      return statSync(dir(id)).mtimeMs;
    } catch {
      return null;
    }
  };

  const entryFor = async (id: string): Promise<Entry | null> => {
    const stamp = stampOf(id);
    if (stamp === null) {
      index.delete(id);
      return null;
    }
    const cached = index.get(id);
    if (cached && cached.stamp === stamp) return cached;
    const rec = await readRecord(id);
    if (!rec) {
      index.delete(id);
      return null;
    }
    const review = await readReview(id);
    const entry = { stamp, item: toItem(rec, review), review };
    index.set(id, entry);
    return entry;
  };

  const toItem = (rec: ItemRecord, review: Review | null): Item => ({
    id: rec.id,
    title: rec.title,
    note: rec.note,
    createdAt: rec.createdAt,
    status: review ? "done" : "pending",
    imageSize: rec.imageSize,
    imageUrl: `/api/items/${rec.id}/image`,
    thumbUrl: `/api/items/${rec.id}/thumb`,
    hasElements: existsSync(join(dir(rec.id), "elements.json")),
    ...(rec.source ? { source: rec.source } : {}),
    ...(rec.kind ? { kind: rec.kind } : {}),
    ...(rec.pages ? { pages: rec.pages } : {}),
    ...pickOrigin(rec),
    ...(review ? { annotatedUrl: `/api/items/${rec.id}/annotated`, reviewedAt: review.reviewedAt } : {}),
  });

  return {
    async create(
      title: string,
      note: string,
      bytes: Uint8Array,
      extra: { elements?: Element[]; url?: string; kind?: "document"; pages?: number } & Origin = {},
    ): Promise<Item | null> {
      const info = readImageInfo(bytes);
      if (!info) return null;
      const id = newId();
      await mkdir(dir(id), { recursive: true, mode: 0o700 });
      await writeFile(join(dir(id), imageName(info.ext)), bytes, { mode: 0o600 });
      const rec: ItemRecord = {
        id,
        title,
        note,
        createdAt: new Date().toISOString(),
        imageSize: info.size,
        ...pickOrigin(extra),
        ...(extra.url ? { source: { url: extra.url } } : {}),
        ...(extra.kind ? { kind: extra.kind } : {}),
        ...(extra.pages ? { pages: extra.pages } : {}),
      };
      if (extra.elements)
        await writeFile(join(dir(id), "elements.json"), JSON.stringify(extra.elements), { mode: 0o600 });
      await writeFile(join(dir(id), "item.json"), JSON.stringify(rec, null, 2), { mode: 0o600 });
      index.delete(id);
      return toItem(rec, null);
    },

    async list(filter: ItemFilter = {}): Promise<Item[]> {
      if (!existsSync(itemsDir)) return [];
      const ids = (await readdir(itemsDir)).filter(isValidId);
      const live = new Set(ids);
      for (const id of index.keys()) if (!live.has(id)) index.delete(id);
      const entries = await Promise.all(ids.map(entryFor));
      const items: Item[] = [];
      for (const entry of entries) {
        if (!entry) continue;
        const { item } = entry;
        if (filter.status && item.status !== filter.status) continue;
        if (filter.project !== undefined && item.project !== filter.project) continue;
        if (filter.agent !== undefined && item.agent !== filter.agent) continue;
        items.push(item);
      }
      return items.sort((a, b) => b.createdAt.localeCompare(a.createdAt) || b.id.localeCompare(a.id));
    },

    async facets(): Promise<Facets> {
      const items = await this.list();
      return { projects: tally(items, "project"), agents: tally(items, "agent") };
    },

    async get(id: string): Promise<ItemDetail | null> {
      if (!isValidId(id)) return null;
      const entry = await entryFor(id);
      if (!entry) return null;
      return { ...entry.item, ...(entry.review ? { review: entry.review } : {}) };
    },

    async image(id: string) {
      if (!isValidId(id)) return null;
      return imageFile(id);
    },

    async thumb(id: string, width: number) {
      const rec = await readRecord(id);
      const img = rec ? await imageFile(id) : null;
      if (!rec || !img) return null;
      const out = await ensureThumb({
        source: img.file,
        dir: join(dir(id), "thumbs"),
        width,
        size: rec.imageSize,
        document: rec.kind === "document",
      });
      return out ? { file: out, mime: "image/jpeg" } : img;
    },

    async elements(id: string): Promise<Element[] | null> {
      if (!(await readRecord(id))) return null;
      const file = join(dir(id), "elements.json");
      if (!existsSync(file)) return [];
      return JSON.parse(await readFile(file, "utf8")) as Element[];
    },

    async annotated(id: string) {
      if (!isValidId(id)) return null;
      const file = join(dir(id), "annotated.png");
      return existsSync(file) ? file : null;
    },

    async review(id: string, body: ReviewBody, png: Uint8Array): Promise<Review | "missing" | "exists"> {
      const rec = await readRecord(id);
      if (!rec) return "missing";
      if (existsSync(join(dir(id), "review.json"))) return "exists";
      const elementsFile = join(dir(id), "elements.json");
      const elements: Element[] = existsSync(elementsFile) ? JSON.parse(await readFile(elementsFile, "utf8")) : [];
      const speech = [...(body.speech ?? [])].sort((a, b) => Date.parse(a.start) - Date.parse(b.start));
      const placed = body.steps
        ? {
            marks: marksFromSteps(body.steps, body.strokes, elements, body.imageSize),
            unplacedSpeech: body.notes ?? [],
          }
        : attachSpeech(computeMarks(body.strokes, elements, body.imageSize), body.strokes, speech);
      const review: Review = {
        itemId: id,
        reviewedAt: new Date().toISOString(),
        imageSize: body.imageSize,
        canvasSize: body.canvasSize,
        strokes: body.strokes,
        marks: placed.marks,
        speech,
        unplacedSpeech: placed.unplacedSpeech,
      };
      await writeFile(join(dir(id), "annotated.png"), png, { mode: 0o600 });
      await writeFile(join(dir(id), "review.json"), JSON.stringify(review, null, 2), { mode: 0o600 });
      index.delete(id);
      return review;
    },

    async remove(id: string): Promise<boolean> {
      if (!isValidId(id) || !existsSync(dir(id))) return false;
      await rm(dir(id), { recursive: true, force: true });
      index.delete(id);
      return true;
    },
  };
};

export type Store = ReturnType<typeof createStore>;

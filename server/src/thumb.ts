import { mkdir, rename, rm } from "node:fs/promises";
import { dirname, join } from "node:path";
import type { Size } from "./types.ts";

export const THUMB_BUCKETS = [240, 480, 720, 1200] as const;
const MIN_W = 120;
const MAX_W = 1200;
const CARD_ASPECT = 16 / 10;
const SHEET_SHARE = 816 / 880;
const SHEET_MARGIN = 32 / 880;

export const bucketWidth = (raw: number): number => {
  const w = Math.min(MAX_W, Math.max(MIN_W, Math.ceil(raw)));
  return THUMB_BUCKETS.find((b) => b >= w) ?? MAX_W;
};

export const hasSips = () => Bun.which("sips") !== null;

export const documentCrop = (size: Size) => {
  const w = Math.round(size.w * SHEET_SHARE);
  const x = Math.round(size.w * SHEET_MARGIN);
  const y = x;
  const h = Math.min(size.h - y, Math.round(w / CARD_ASPECT));
  return { x, y, w: Math.min(w, size.w - x), h: Math.max(1, h) };
};

const inflight = new Map<string, Promise<string | null>>();

type ThumbJob = { source: string; dir: string; width: number; size: Size; document: boolean };

const run = async ({ source, dir, width, size, document }: ThumbJob): Promise<string | null> => {
  if (!hasSips()) return null;
  const out = join(dir, `${width}.jpg`);
  if (await Bun.file(out).exists()) return out;
  await mkdir(dirname(out), { recursive: true, mode: 0o700 });
  const tmp = `${out}.${crypto.randomUUID()}.tmp`;
  const crop = document ? documentCrop(size) : null;
  const args = [
    "sips",
    ...(crop
      ? ["--cropToHeightWidth", String(crop.h), String(crop.w), "--cropOffset", String(crop.y), String(crop.x)]
      : []),
    "--resampleWidth",
    String(width),
    "-s",
    "format",
    "jpeg",
    "-s",
    "formatOptions",
    "72",
    source,
    "--out",
    tmp,
  ];
  const proc = Bun.spawn(args, { stdout: "ignore", stderr: "ignore" });
  if ((await proc.exited) !== 0 || !(await Bun.file(tmp).exists())) {
    await rm(tmp, { force: true });
    return null;
  }
  await rename(tmp, out);
  return out;
};

export const ensureThumb = (job: ThumbJob): Promise<string | null> => {
  const key = join(job.dir, String(job.width));
  const pending = inflight.get(key) ?? run(job).finally(() => inflight.delete(key));
  inflight.set(key, pending);
  return pending;
};

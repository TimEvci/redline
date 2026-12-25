import { mkdir, mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { basename, dirname, isAbsolute, join, relative, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { capture } from "./capture.ts";
import type { Config } from "./config.ts";
import { renderMarkdown } from "./markdown.ts";
import { type Item, isRecord, type Origin, type Review } from "./types.ts";

export class RedlineError extends Error {}
export class UnreachableError extends RedlineError {}

const OUTAGE_GRACE_MS = 120_000;

export type ReviewedItem = Item & { review: Review };
export type CreateReviewInput = Origin & {
  imagePath?: string;
  markdownPath?: string;
  url?: string;
  title?: string;
  note?: string;
  width?: number;
};
export type ListFilter = { status?: Item["status"]; project?: string; agent?: string };
export type WaitOptions = { timeoutS: number; onTick?: (elapsedMs: number) => void; signal?: AbortSignal };

const POLL_MS = 1000;
const FIRST_POLL_MS = 50;
const MARKDOWN_WIDTH = 880;

const errorText = async (res: Response) => {
  const body: unknown = await res.json().catch(() => null);
  return isRecord(body) && typeof body.error === "string" ? body.error : `HTTP ${res.status}`;
};

const message = (e: unknown) => (e instanceof Error ? e.message : String(e));

export const createClient = (config: Pick<Config, "url" | "home">) => {
  const api = async (path: string, init?: RequestInit) => {
    try {
      return await fetch(`${config.url}${path}`, init);
    } catch {
      throw new UnreachableError(
        `Cannot reach Redline at ${config.url}. Start it with \`redline serve\` or set REDLINE_URL.`,
      );
    }
  };

  const sourceName = (path: string) => {
    const rel = relative(process.cwd(), resolve(path));
    return rel === "" || rel.startsWith("..") || isAbsolute(rel) ? basename(path) : rel;
  };

  const loadMarkdown = async (markdownPath: string) => {
    const path = resolve(markdownPath);
    const file = Bun.file(path);
    if (!(await file.exists())) throw new RedlineError(`Markdown file not found: ${markdownPath}`);
    const { html, title } = renderMarkdown(await file.text(), pathToFileURL(`${dirname(path)}/`).href);
    const dir = await mkdtemp(join(tmpdir(), "redline-md-"));
    try {
      const page = join(dir, "page.html");
      await Bun.write(page, html);
      const shot = await capture(`file://${page}`, {
        width: MARKDOWN_WIDTH,
        sourceFile: sourceName(markdownPath),
      }).catch((e: unknown) => {
        throw new RedlineError(message(e));
      });
      return {
        image: shot.png,
        title: title ?? basename(markdownPath),
        elements: shot.elements,
        document: { kind: "document" as const, pages: shot.pages ?? 1 },
      };
    } finally {
      await rm(dir, { recursive: true, force: true });
    }
  };

  const loadSource = async ({ imagePath, markdownPath, url, width }: CreateReviewInput) => {
    if ([imagePath, markdownPath, url].filter(Boolean).length > 1) {
      throw new RedlineError("Give one of an image path, a markdown path or a url.");
    }
    if (markdownPath) {
      return loadMarkdown(markdownPath);
    }
    if (url) {
      if (width !== undefined && !(width > 0)) throw new RedlineError("width must be a positive number");
      const shot = await capture(url, width === undefined ? {} : { width }).catch((e: unknown) => {
        throw new RedlineError(message(e));
      });
      return { image: shot.png, title: shot.title || url, elements: shot.elements, url };
    }
    if (!imagePath) throw new RedlineError("Give an image path, a markdown path or a url.");
    const file = Bun.file(resolve(imagePath));
    if (!(await file.exists())) throw new RedlineError(`Image not found: ${imagePath}`);
    return { image: new Uint8Array(await file.arrayBuffer()), title: basename(imagePath) };
  };

  const createReview = async (input: CreateReviewInput): Promise<Item> => {
    const source = await loadSource(input);
    const res = await api("/api/items", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        title: input.title ?? source.title,
        note: input.note ?? "",
        ...(input.project !== undefined ? { project: input.project } : {}),
        ...(input.agent !== undefined ? { agent: input.agent } : {}),
        ...(input.branch !== undefined ? { branch: input.branch } : {}),
        ...(input.link !== undefined ? { link: input.link } : {}),
        image: Buffer.from(source.image).toString("base64"),
        ...("document" in source ? source.document : {}),
        ...("elements" in source ? { elements: source.elements, ...("url" in source ? { url: source.url } : {}) } : {}),
      }),
    });
    if (!res.ok) throw new RedlineError(`Request failed: ${await errorText(res)}`);
    return (await res.json()) as Item;
  };

  const getItem = async (id: string): Promise<Item & { review?: Review }> => {
    const res = await api(`/api/items/${id}`);
    if (res.status === 404) throw new RedlineError(`No review found with id ${id}.`);
    if (!res.ok) throw new RedlineError(`Lookup failed: ${await errorText(res)}`);
    return (await res.json()) as Item & { review?: Review };
  };

  const waitForReview = async (id: string, opts: WaitOptions): Promise<ReviewedItem | null> => {
    const started = Date.now();
    const deadline = started + opts.timeoutS * 1000;
    let downSince: number | null = null;
    let poll = FIRST_POLL_MS;
    for (;;) {
      const current = await getItem(id).catch((e: unknown) => {
        if (!(e instanceof UnreachableError)) throw e;
        downSince ??= Date.now();
        if (Date.now() - downSince > OUTAGE_GRACE_MS) throw e;
        return null;
      });
      if (current) downSince = null;
      if (current?.status === "done" && current.review) return { ...current, review: current.review };
      const remaining = deadline - Date.now();
      if (remaining <= 0 || opts.signal?.aborted) return null;
      opts.onTick?.(Date.now() - started);
      await Bun.sleep(Math.min(poll, remaining));
      poll = Math.min(poll * 1.25, POLL_MS);
    }
  };

  const downloadReview = async (id: string, item: ReviewedItem, outDir: string) => {
    const out = resolve(outDir);
    await mkdir(out, { recursive: true });
    const annotated = join(out, "annotated.png");
    const review = join(out, "review.json");
    const png = await api(`/api/items/${id}/annotated`);
    if (!png.ok) throw new RedlineError(`Download failed: ${await errorText(png)}`);
    // Why: out can be the server's own item folder; streaming would truncate the file the server is still sending.
    await Bun.write(annotated, await png.bytes());
    await Bun.write(review, JSON.stringify(item.review, null, 2));
    return { annotated, review };
  };

  const listItems = async (filter: ListFilter = {}): Promise<Item[]> => {
    const query = new URLSearchParams(Object.entries(filter).flatMap(([k, v]) => (v === undefined ? [] : [[k, v]])));
    const res = await api(query.size > 0 ? `/api/items?${query}` : "/api/items");
    if (!res.ok) throw new RedlineError(`List failed: ${await errorText(res)}`);
    return (await res.json()) as Item[];
  };

  const itemDir = (id: string) => join(config.home, "items", id);

  return { createReview, getItem, waitForReview, downloadReview, listItems, itemDir };
};

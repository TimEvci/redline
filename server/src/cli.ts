#!/usr/bin/env bun
import { mkdir } from "node:fs/promises";
import { basename, join, resolve } from "node:path";
import pkg from "../../package.json" with { type: "json" };
import { startServer } from "./api.ts";
import { capture } from "./capture.ts";
import { loadConfig } from "./config.ts";
import { type Element, type Item, isRecord, type Review } from "./types.ts";

const USAGE = `redline ${pkg.version}

Usage:
  redline serve
  redline request <image> [--title T] [--note N] [--timeout SECONDS] [--out DIR]
  redline request --url <url> [--width W] [--title T] [--note N] [--timeout SECONDS] [--out DIR]
  redline list [--json]
  redline --help | --version

Env: REDLINE_HOME, REDLINE_PORT, REDLINE_HOST, REDLINE_BASE_PATH, REDLINE_URL`;

const config = loadConfig();

const flag = (args: string[], name: string) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};

const die = (message: string, code = 1): never => {
  console.error(message);
  process.exit(code);
};

const unreachable = () =>
  die(`Cannot reach Redline at ${config.url}. Start it with "redline serve", or set REDLINE_URL.`);

const api = async (path: string, init?: RequestInit) => {
  try {
    return await fetch(`${config.url}${path}`, init);
  } catch {
    return unreachable();
  }
};

const errorText = async (res: Response) => {
  const body: unknown = await res.json().catch(() => null);
  return isRecord(body) && typeof body.error === "string" ? body.error : `HTTP ${res.status}`;
};

const serve = () => {
  const server = startServer(config);
  console.log(`redline listening on http://${server.hostname}:${server.port}${config.basePath}`);
};

type Source = { image: Uint8Array; title: string; elements?: Element[]; url?: string };

const loadSource = async (args: string[]): Promise<Source> => {
  const url = flag(args, "--url");
  const imagePath = args[0];
  const hasImage = imagePath !== undefined && !imagePath.startsWith("--");
  if (url && hasImage) return die("Give an image path or --url, not both.");
  if (url) {
    const width = flag(args, "--width");
    if (width !== undefined && !(Number(width) > 0)) return die("--width must be a positive number");
    const shot = await capture(url, width === undefined ? {} : { width: Number(width) }).catch((e: unknown) =>
      die(e instanceof Error ? e.message : String(e)),
    );
    return { image: shot.png, title: shot.title || url, elements: shot.elements, url };
  }
  if (!hasImage) return die("Usage: redline request <image> | --url <url> [--title T] [--note N]");
  const file = Bun.file(resolve(imagePath));
  if (!(await file.exists())) return die(`Image not found: ${imagePath}`);
  return { image: new Uint8Array(await file.arrayBuffer()), title: basename(imagePath) };
};

const request = async (args: string[]) => {
  const source = await loadSource(args);
  const timeout = Number(flag(args, "--timeout") ?? 3600);
  if (!Number.isFinite(timeout) || timeout <= 0) return die("--timeout must be a positive number");

  const created = await api("/api/items", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      title: flag(args, "--title") ?? source.title,
      note: flag(args, "--note") ?? "",
      image: Buffer.from(source.image).toString("base64"),
      ...(source.elements ? { elements: source.elements } : {}),
      ...(source.url ? { url: source.url } : {}),
    }),
  });
  if (!created.ok) return die(`Request failed: ${await errorText(created)}`);
  const item = (await created.json()) as Item;
  console.error(`id: ${item.id}`);

  const deadline = Date.now() + timeout * 1000;
  while (Date.now() < deadline) {
    const res = await api(`/api/items/${item.id}`);
    if (res.ok) {
      const current = (await res.json()) as Item & { review?: Review };
      if (current.status === "done" && current.review) {
        const out = resolve(flag(args, "--out") ?? join(config.home, "items", item.id));
        await mkdir(out, { recursive: true });
        const annotated = join(out, "annotated.png");
        const reviewFile = join(out, "review.json");
        const png = await api(`/api/items/${item.id}/annotated`);
        if (!png.ok) return die(`Download failed: ${await errorText(png)}`);
        await Bun.write(annotated, png);
        await Bun.write(reviewFile, JSON.stringify(current.review, null, 2));
        console.log(
          JSON.stringify({
            id: item.id,
            title: current.title,
            annotated,
            review: reviewFile,
            strokes: current.review.strokes.length,
            marks: current.review.marks.length,
          }),
        );
        return;
      }
    }
    await Bun.sleep(1000);
  }
  return die(`Timed out after ${timeout}s waiting for ${item.id}.`, 2);
};

const list = async (args: string[]) => {
  const res = await api("/api/items");
  if (!res.ok) return die(`List failed: ${await errorText(res)}`);
  const items = (await res.json()) as Item[];
  if (args.includes("--json")) console.log(JSON.stringify(items, null, 2));
  else for (const i of items) console.log(`${i.id}  ${i.status}  ${i.title}`);
};

const [cmd, ...rest] = process.argv.slice(2);
if (cmd === "serve") serve();
else if (cmd === "request") await request(rest);
else if (cmd === "list") await list(rest);
else if (cmd === "--version" || cmd === "-v") console.log(pkg.version);
else if (cmd === undefined || cmd === "--help" || cmd === "-h") console.log(USAGE);
else die(`Unknown command: ${cmd}\n\n${USAGE}`);

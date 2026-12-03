import { chmodSync, mkdirSync } from "node:fs";
import pkg from "../../package.json" with { type: "json" };
import { guardRequest, localHosts } from "./guard.ts";
import {
  type ApnsConfig,
  createDeviceStore,
  createPusher,
  type DeviceStore,
  normalizeToken,
  type Pusher,
  parseDeviceBody,
} from "./push.ts";
import { createStore, isPngBytes, type Store } from "./store.ts";
import { bucketWidth } from "./thumb.ts";
import { parseNewItemBody, parseReviewBody, type Status } from "./types.ts";

const json = (data: unknown, status = 200) => Response.json(data, { status });
const fail = (error: string, status: number) => json({ error }, status);

const IMMUTABLE = "private, max-age=31536000, immutable";
const GZIP_MIN_BYTES = 4096;

const matches = (req: Request, tag: string) =>
  (req.headers.get("if-none-match") ?? "")
    .split(",")
    .map((t) => t.trim().replace(/^W\//, ""))
    .includes(tag.replace(/^W\//, ""));

const notModified = (tag: string, cache?: string) =>
  new Response(null, { status: 304, headers: { etag: tag, ...(cache ? { "cache-control": cache } : {}) } });

const listTag = (items: { id: string; status: string; reviewedAt?: string }[], query: string) =>
  `W/"${Bun.hash(`${query}|${items.map((i) => `${i.id}:${i.status}:${i.reviewedAt ?? ""}`).join(",")}`).toString(36)}"`;

const fileResponse = async (req: Request, file: string, mime: string) => {
  const f = Bun.file(file);
  const tag = `"${f.size.toString(36)}-${Math.floor(f.lastModified).toString(36)}"`;
  if (matches(req, tag)) return notModified(tag, IMMUTABLE);
  return new Response(f, { headers: { "content-type": mime, etag: tag, "cache-control": IMMUTABLE } });
};

const withGzip = async (req: Request, res: Response) => {
  if (!res.headers.get("content-type")?.includes("application/json")) return res;
  if (res.headers.has("content-encoding") || !/\bgzip\b/.test(req.headers.get("accept-encoding") ?? "")) return res;
  const body = new Uint8Array(await res.arrayBuffer());
  const headers = new Headers(res.headers);
  headers.append("vary", "accept-encoding");
  if (body.byteLength < GZIP_MIN_BYTES) return new Response(body, { status: res.status, headers });
  headers.set("content-encoding", "gzip");
  return new Response(Bun.gzipSync(body), { status: res.status, headers });
};

const decodeBase64 = (s: string) => new Uint8Array(Buffer.from(s, "base64"));

const stripBase = (path: string, basePath: string) => {
  if (basePath && (path === basePath || path.startsWith(`${basePath}/`))) return path.slice(basePath.length) || "/";
  return path;
};

const readJson = (req: Request) => req.json().catch(() => null) as Promise<unknown>;

export type HandlerOptions = {
  basePath: string;
  devices: DeviceStore;
  pusher: Pusher | null;
  allowedHosts?: ReadonlySet<string>;
};

export const createHandler = (
  store: Store,
  { basePath, devices, pusher, allowedHosts = localHosts() }: HandlerOptions,
) => {
  const route = async (req: Request, path: string, url: URL): Promise<Response> => {
    const { method } = req;
    if (method === "GET" && path === "/api/health")
      return json({ ok: true, name: "redline", version: pkg.version, push: pusher !== null });

    if (path === "/api/items") {
      if (method === "GET") {
        const s = url.searchParams.get("status");
        if (s !== null && s !== "pending" && s !== "done") return fail("bad status", 400);
        const project = url.searchParams.get("project");
        const agent = url.searchParams.get("agent");
        const items = await store.list({
          ...(s === null ? {} : { status: s as Status }),
          ...(project === null ? {} : { project }),
          ...(agent === null ? {} : { agent }),
        });
        const tag = listTag(items, url.search);
        if (matches(req, tag)) return notModified(tag);
        return Response.json(items, { headers: { etag: tag } });
      }
      if (method === "POST") {
        const body = parseNewItemBody(await readJson(req));
        if (!body) return fail("bad body", 400);
        const item = await store.create(body.title, body.note, decodeBase64(body.image), {
          ...(body.project ? { project: body.project } : {}),
          ...(body.agent ? { agent: body.agent } : {}),
          ...(body.branch ? { branch: body.branch } : {}),
          ...(body.link ? { link: body.link } : {}),
          ...(body.elements ? { elements: body.elements } : {}),
          ...(body.url ? { url: body.url } : {}),
          ...(body.kind ? { kind: body.kind } : {}),
          ...(body.pages ? { pages: body.pages } : {}),
        });
        if (!item) return fail("image must be PNG or JPEG", 400);
        if (pusher) {
          void pusher
            .notify({
              id: item.id,
              title: item.title,
              note: item.note,
              ...(item.project ? { project: item.project } : {}),
              ...(item.agent ? { agent: item.agent } : {}),
              ...(item.branch ? { branch: item.branch } : {}),
            })
            .then((results) => {
              for (const r of results.filter((x) => x.status !== 200)) {
                console.error(`push failed for ${r.name ?? r.token.slice(0, 8)}: ${r.status} ${r.reason ?? ""}`);
              }
            });
        }
        return json(item, 201);
      }
    }

    if (method === "GET" && path === "/api/facets") return json(await store.facets());

    if (method === "POST" && path === "/api/devices") {
      const body = parseDeviceBody(await readJson(req));
      if (!body) return fail("bad body", 400);
      devices.upsert(body);
      return new Response(null, { status: 204 });
    }

    const d = path.match(/^\/api\/devices\/([^/]+)$/);
    if (d && method === "DELETE") {
      const token = normalizeToken(d[1] ?? "");
      if (!token) return fail("bad token", 400);
      devices.remove(token);
      return new Response(null, { status: 204 });
    }

    const m = path.match(/^\/api\/items\/([^/]+)(?:\/(image|annotated|thumb|review|elements))?$/);
    if (m) {
      const id = m[1] ?? "";
      const sub = m[2];
      if (!sub && method === "GET") {
        const item = await store.get(id);
        if (!item) return fail("not found", 404);
        const tag = listTag([item], "");
        if (matches(req, tag)) return notModified(tag);
        return Response.json(item, { headers: { etag: tag } });
      }
      if (!sub && method === "DELETE") {
        return (await store.remove(id)) ? new Response(null, { status: 204 }) : fail("not found", 404);
      }
      if (sub === "image" && method === "GET") {
        const img = await store.image(id);
        return img ? fileResponse(req, img.file, img.mime) : fail("not found", 404);
      }
      if (sub === "thumb" && method === "GET") {
        const raw = Number(url.searchParams.get("w") ?? 480);
        const thumb = await store.thumb(id, bucketWidth(Number.isFinite(raw) ? raw : 480));
        return thumb ? fileResponse(req, thumb.file, thumb.mime) : fail("not found", 404);
      }
      if (sub === "elements" && method === "GET") {
        const elements = await store.elements(id);
        return elements ? json(elements) : fail("not found", 404);
      }
      if (sub === "annotated" && method === "GET") {
        const file = await store.annotated(id);
        return file ? fileResponse(req, file, "image/png") : fail("not found", 404);
      }
      if (sub === "review" && method === "POST") {
        if (!(await store.get(id))) return fail("not found", 404);
        const body = parseReviewBody(await readJson(req));
        if (!body) return fail("bad body", 400);
        const png = decodeBase64(body.annotatedPng);
        if (!isPngBytes(png)) return fail("annotatedPng must be a PNG", 400);
        const result = await store.review(id, body, png);
        if (result === "missing") return fail("not found", 404);
        if (result === "exists") return fail("already reviewed", 409);
        return json(result);
      }
    }

    return fail("not found", 404);
  };

  return async (req: Request): Promise<Response> => {
    const url = new URL(req.url);
    const path = stripBase(url.pathname, basePath);
    const denied = guardRequest(req, allowedHosts);
    const raw =
      denied ??
      (await route(req, path, url).catch((e: unknown) => {
        console.error(e);
        return fail("server error", 500);
      }));
    const res = await withGzip(req, raw);
    console.log(`${new Date().toISOString()} ${req.method} ${url.pathname} ${res.status}`);
    return res;
  };
};

export type ServerOptions = {
  home: string;
  port: number;
  host: string;
  basePath: string;
  apns?: ApnsConfig;
  allowedHosts?: Set<string>;
};

export const startServer = (opts: ServerOptions) => {
  mkdirSync(opts.home, { recursive: true, mode: 0o700 });
  chmodSync(opts.home, 0o700);
  const devices = createDeviceStore(opts.home);
  const pusher = opts.apns ? createPusher(opts.apns, devices) : null;
  return Bun.serve({
    port: opts.port,
    hostname: opts.host,
    maxRequestBodySize: 200 * 1024 * 1024,
    fetch: createHandler(createStore(opts.home), {
      basePath: opts.basePath,
      devices,
      pusher,
      allowedHosts: opts.allowedHosts ?? localHosts(),
    }),
  });
};

import pkg from "../../package.json" with { type: "json" };
import { createStore, isPngBytes, type Store } from "./store.ts";
import { parseNewItemBody, parseReviewBody, type Status } from "./types.ts";

const json = (data: unknown, status = 200) => Response.json(data, { status });
const fail = (error: string, status: number) => json({ error }, status);

const decodeBase64 = (s: string) => new Uint8Array(Buffer.from(s, "base64"));

const stripBase = (path: string, basePath: string) => {
  if (basePath && (path === basePath || path.startsWith(`${basePath}/`))) return path.slice(basePath.length) || "/";
  return path;
};

const readJson = (req: Request) => req.json().catch(() => null) as Promise<unknown>;

export const createHandler = (store: Store, { basePath }: { basePath: string }) => {
  const route = async (req: Request, path: string, url: URL): Promise<Response> => {
    const { method } = req;
    if (method === "GET" && path === "/api/health") return json({ ok: true, name: "redline", version: pkg.version });

    if (path === "/api/items") {
      if (method === "GET") {
        const s = url.searchParams.get("status");
        if (s !== null && s !== "pending" && s !== "done") return fail("bad status", 400);
        return json(await store.list(s === null ? undefined : (s as Status)));
      }
      if (method === "POST") {
        const body = parseNewItemBody(await readJson(req));
        if (!body) return fail("bad body", 400);
        const item = await store.create(body.title, body.note, decodeBase64(body.image), {
          ...(body.elements ? { elements: body.elements } : {}),
          ...(body.url ? { url: body.url } : {}),
        });
        if (!item) return fail("image must be PNG or JPEG", 400);
        return json(item, 201);
      }
    }

    const m = path.match(/^\/api\/items\/([^/]+)(?:\/(image|annotated|review|elements))?$/);
    if (m) {
      const id = m[1] ?? "";
      const sub = m[2];
      if (!sub && method === "GET") {
        const item = await store.get(id);
        return item ? json(item) : fail("not found", 404);
      }
      if (!sub && method === "DELETE") {
        return (await store.remove(id)) ? new Response(null, { status: 204 }) : fail("not found", 404);
      }
      if (sub === "image" && method === "GET") {
        const img = await store.image(id);
        return img
          ? new Response(Bun.file(img.file), { headers: { "content-type": img.mime } })
          : fail("not found", 404);
      }
      if (sub === "elements" && method === "GET") {
        const elements = await store.elements(id);
        return elements ? json(elements) : fail("not found", 404);
      }
      if (sub === "annotated" && method === "GET") {
        const file = await store.annotated(id);
        return file
          ? new Response(Bun.file(file), { headers: { "content-type": "image/png" } })
          : fail("not found", 404);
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
    const res = await route(req, path, url).catch((e: unknown) => {
      console.error(e);
      return fail("server error", 500);
    });
    console.log(`${new Date().toISOString()} ${req.method} ${url.pathname} ${res.status}`);
    return res;
  };
};

export type ServerOptions = { home: string; port: number; host: string; basePath: string };

export const startServer = (opts: ServerOptions) =>
  Bun.serve({
    port: opts.port,
    hostname: opts.host,
    maxRequestBodySize: 200 * 1024 * 1024,
    fetch: createHandler(createStore(opts.home), { basePath: opts.basePath }),
  });

import { expect, spyOn, test } from "bun:test";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import { createClient } from "../src/client.ts";
import { makePng } from "./fixtures.ts";

test("waitForReview survives a server restart", async () => {
  const home = mkdtempSync(join(tmpdir(), "redline-client-"));
  const opts = { home, port: 0, host: "127.0.0.1", basePath: "" };
  const first = startServer(opts);
  const port = first.port;
  const url = `http://127.0.0.1:${port}`;
  const created = await fetch(`${url}/api/items`, {
    method: "POST",
    headers: { "content-type": "application/json", connection: "close" },
    body: JSON.stringify({ title: "Restart", image: Buffer.from(makePng(4, 4)).toString("base64") }),
  });
  const { id } = (await created.json()) as { id: string };

  const ticks = { count: 0 };
  const waiting = createClient({ url, home }).waitForReview(id, { timeoutS: 20, onTick: () => ticks.count++ });
  const ticksPast = async (n: number) => {
    const target = ticks.count + n;
    while (ticks.count < target) await Bun.sleep(25);
  };
  await ticksPast(1);
  first.stop(true);
  await ticksPast(2);

  const second = startServer({ ...opts, port: port ?? 0 });
  await fetch(`${url}/api/items/${id}/review`, {
    method: "POST",
    headers: { "content-type": "application/json", connection: "close" },
    body: JSON.stringify({
      annotatedPng: Buffer.from(makePng(4, 4)).toString("base64"),
      imageSize: { w: 4, h: 4 },
      canvasSize: { w: 4, h: 4 },
      strokes: [{ id: "s1", tool: "pen", color: "#FF0000", width: 4, bbox: { x: 1, y: 1, w: 2, h: 2 } }],
    }),
  });

  const done = await waiting;
  second.stop(true);
  expect(done?.status).toBe("done");
}, 30_000);

test("waitForReview polls fast at first and settles at one poll a second", async () => {
  let polls = 0;
  const server = Bun.serve({
    port: 0,
    hostname: "127.0.0.1",
    fetch: () => Response.json(++polls === 20 ? { status: "done", review: {} } : { status: "pending" }),
  });
  const waits: number[] = [];
  const sleep = spyOn(Bun, "sleep").mockImplementation(async (ms) => {
    waits.push(Number(ms));
  });
  const client = createClient({ url: `http://127.0.0.1:${server.port}`, home: tmpdir() });
  const done = await client.waitForReview("x", { timeoutS: 60 });
  sleep.mockRestore();
  server.stop(true);
  expect(done?.status).toBe("done");
  expect(waits[0]).toBeLessThanOrEqual(100);
  expect(waits).toEqual([...waits].sort((a, b) => a - b));
  expect(waits.at(-1)).toBe(1000);
});

test("downloadReview into the server's own item folder keeps the annotated image whole", async () => {
  const home = mkdtempSync(join(tmpdir(), "redline-client-"));
  const server = startServer({ home, port: 0, host: "127.0.0.1", basePath: "" });
  const url = `http://127.0.0.1:${server.port}`;
  const created = await fetch(`${url}/api/items`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ title: "Big", image: Buffer.from(makePng(4, 4)).toString("base64") }),
  });
  const { id } = (await created.json()) as { id: string };
  const annotated = Buffer.concat([makePng(4, 4), crypto.getRandomValues(new Uint8Array(4 * 1024 * 1024))]);
  await fetch(`${url}/api/items/${id}/review`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      annotatedPng: annotated.toString("base64"),
      imageSize: { w: 4, h: 4 },
      canvasSize: { w: 4, h: 4 },
      strokes: [{ id: "s1", tool: "pen", color: "#FF0000", width: 4, bbox: { x: 1, y: 1, w: 2, h: 2 } }],
    }),
  });

  const client = createClient({ url, home });
  const done = await client.waitForReview(id, { timeoutS: 5 });
  if (!done) throw new Error("review missing");
  const files = await client.downloadReview(id, done, client.itemDir(id));
  const saved = new Uint8Array(await Bun.file(files.annotated).arrayBuffer());
  server.stop(true);
  expect(saved.length).toBe(annotated.length);
  expect(Buffer.from(saved).equals(annotated)).toBe(true);
}, 30_000);

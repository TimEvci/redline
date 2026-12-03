import { expect, test } from "bun:test";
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

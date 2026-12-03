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
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ title: "Restart", image: Buffer.from(makePng(4, 4)).toString("base64") }),
  });
  const { id } = (await created.json()) as { id: string };

  const waiting = createClient({ url, home }).waitForReview(id, { timeoutS: 20 });
  await Bun.sleep(300);
  first.stop(true);
  await Bun.sleep(1500);

  const second = startServer({ ...opts, port: port ?? 0 });
  await fetch(`${url}/api/items/${id}/review`, {
    method: "POST",
    headers: { "content-type": "application/json" },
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

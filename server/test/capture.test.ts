import { afterAll, expect, test } from "bun:test";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import { capture } from "../src/capture.ts";
import { readImageInfo } from "../src/store.ts";
import type { Item, Review } from "../src/types.ts";

const page = `<!doctype html>
<html><head><title>Fixture</title><style>
  body { margin: 0; font: 16px/1 sans-serif; }
  h1 { position: absolute; left: 20px; top: 10px; width: 300px; height: 40px; margin: 0; }
  button { position: absolute; left: 400px; top: 100px; width: 120px; height: 40px; padding: 0; }
  p { position: absolute; left: 20px; top: 200px; width: 500px; height: 60px; margin: 0; }
  .card { position: absolute; left: 20px; top: 300px; width: 400px; height: 200px; background: #eee; }
  .card button { left: 20px; top: 20px; }
  .hidden { visibility: hidden; position: absolute; top: 0; left: 0; width: 50px; height: 50px; }
</style></head><body>
  <h1 id="title">Fixture heading</h1>
  <button data-testid="save">Save</button>
  <p>Some paragraph text</p>
  <div class="card"><button>Cancel</button></div>
  <div class="hidden">ghost</div>
</body></html>`;

const fixture = Bun.serve({
  port: 0,
  hostname: "127.0.0.1",
  fetch: () => new Response(page, { headers: { "content-type": "text/html" } }),
});
const home = mkdtempSync(join(tmpdir(), "redline-capture-"));
const server = startServer({ home, port: 0, host: "127.0.0.1", basePath: "" });
const base = `http://127.0.0.1:${server.port}`;

afterAll(() => {
  fixture.stop(true);
  server.stop(true);
  rmSync(home, { recursive: true, force: true });
});

const near = (actual: number | undefined, expected: number) =>
  expect(Math.abs((actual ?? Number.NaN) - expected)).toBeLessThanOrEqual(2);

test("capture builds an element map and review marks match it", async () => {
  const url = `http://127.0.0.1:${fixture.port}/`;
  const shot = await capture(url, { width: 800, scale: 2 });
  expect(readImageInfo(shot.png)?.size.w).toBe(1600);
  expect(shot.title).toBe("Fixture");

  const heading = shot.elements.find((e) => e.selector === "#title");
  expect(heading).toMatchObject({ role: "heading", text: "Fixture heading" });
  near(heading?.rect.x, 40);
  near(heading?.rect.y, 20);
  near(heading?.rect.w, 600);
  near(heading?.rect.h, 80);

  const save = shot.elements.find((e) => e.selector === '[data-testid="save"]');
  expect(save).toMatchObject({ role: "button", text: "Save" });
  near(save?.rect.x, 800);
  near(save?.rect.y, 200);
  near(save?.rect.w, 240);
  near(save?.rect.h, 80);

  const para = shot.elements.find((e) => e.role === "p");
  expect(para?.text).toBe("Some paragraph text");
  near(para?.rect.y, 400);

  const cancel = shot.elements.find((e) => e.text === "Cancel");
  expect(cancel?.selector).toBe("body > div:nth-of-type(1) > button:nth-of-type(1)");
  near(cancel?.rect.x, 80);
  near(cancel?.rect.y, 640);

  expect(shot.elements.some((e) => e.text === "ghost")).toBe(false);

  const created = await fetch(`${base}/api/items`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      title: shot.title,
      note: "",
      image: Buffer.from(shot.png).toString("base64"),
      elements: shot.elements,
      url,
    }),
  });
  expect(created.status).toBe(201);
  const item = (await created.json()) as Item;
  expect(item).toMatchObject({ hasElements: true, source: { url } });
  const imageSize = item.imageSize;

  const saveRect = save?.rect ?? { x: 0, y: 0, w: 0, h: 0 };
  const stroke = (id: string, bbox: { x: number; y: number; w: number; h: number }) => ({
    id,
    tool: "pen",
    color: "#f00",
    width: 3,
    bbox,
  });
  const reviewed = await fetch(`${base}/api/items/${item.id}/review`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      annotatedPng: Buffer.from(shot.png).toString("base64"),
      imageSize,
      canvasSize: { w: 800, h: 600 },
      strokes: [
        stroke("margin", { x: imageSize.w + 20, y: 900, w: 100, h: 40 }),
        stroke("onSave", { x: saveRect.x + 10, y: saveRect.y + 10, w: saveRect.w - 20, h: saveRect.h - 20 }),
      ],
    }),
  });
  expect(reviewed.status).toBe(200);
  const review = (await reviewed.json()) as Review;
  expect(review.marks).toHaveLength(2);
  expect(review.marks[0]?.kind).toBe("mark");
  expect(review.marks[0]?.elements[0]?.selector).toBe('[data-testid="save"]');
  expect(review.marks[1]?.kind).toBe("margin");
}, 60_000);

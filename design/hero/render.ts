import { mkdir, mkdtemp, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { chromium } from "playwright-core";

const root = join(import.meta.dir, "..", "..");
const shot = join(import.meta.dir, "ipad-review.png");
const icon = join(root, "ios", "Redline", "Assets.xcassets", "AppIcon.appiconset", "AppIcon.png");
const out = join(root, "docs", "images", "hero.png");

const fileUrl = (path: string) => `file://${path}`;

const html = `<!doctype html>
<html><head><meta charset="utf-8"><style>
  * { box-sizing: border-box; margin: 0; }
  body { width: 1200px; height: 630px; overflow: hidden; position: relative; font-family: -apple-system, "SF Pro Text", "Helvetica Neue", sans-serif;
    background: radial-gradient(900px 500px at 15% 0%, #ffffff 0%, #f2f2f4 70%); color: #16171a; }
  .brand { position: absolute; left: 56px; top: 44px; display: flex; align-items: center; gap: 16px; }
  .brand img { width: 56px; height: 56px; border-radius: 13px; box-shadow: 0 4px 14px rgba(0,0,0,.2); }
  .brand span { font-family: "New York", "Iowan Old Style", Georgia, serif; font-weight: 700; font-size: 44px; letter-spacing: -0.5px; }
  .tag { position: absolute; left: 56px; top: 120px; width: 280px; font-size: 20px; line-height: 1.35; color: #565861; }
  .tag b { color: #e0352b; font-weight: 600; }
  .ipad { position: absolute; left: 330px; top: 60px; width: 330px; height: 510px; border-radius: 40px; background: #1a1b1e; padding: 14px;
    box-shadow: 0 30px 60px rgba(0,0,0,.28), 0 0 0 2px #2f3035 inset; transform: rotate(0deg); }
  .ipad .screen { width: 100%; height: 100%; border-radius: 28px; overflow: hidden; background: #ececee; }
  .ipad img { width: 100%; display: block; }
  .term { position: absolute; left: 660px; top: 90px; width: 500px; height: 470px; border-radius: 16px; background: #111214; color: #ededef;
    box-shadow: 0 24px 50px rgba(0,0,0,.25); overflow: hidden; }
  .bar { height: 34px; background: #1a1b1e; display: flex; align-items: center; gap: 8px; padding: 0 14px; }
  .bar i { width: 11px; height: 11px; border-radius: 50%; background: #3a3b40; }
  pre { font-family: "SF Mono", Menlo, monospace; font-size: 13px; line-height: 1.55; padding: 14px 18px; white-space: pre; }
  .p { color: #f2513f; } .d { color: #878991; } .k { color: #6db48f; } .s { color: #d6a24e; } .e { color: #9db7ff; }
</style></head><body>
  <div class="brand"><img src="${fileUrl(icon)}"><span>Redline</span></div>
  <div class="tag">Draw on your agent's work with Apple Pencil. Get <b>marks mapped to DOM elements</b> back.</div>
  <div class="ipad"><div class="screen"><img src="${fileUrl(shot)}"></div></div>
  <div class="term"><div class="bar"><i></i><i></i><i></i></div><pre>
<span class="p">$</span> redline request \\
    --url http://localhost:3000/pricing \\
    --title "Pricing page: highlight the Team plan"
<span class="d">id: 20261203-141546-24e6</span>

<span class="d"># you draw on the iPad, then tap Send</span>

{"id":"20261203-141546-24e6",
 "annotated":".../annotated.png",
 "review":".../review.json",
 "strokes":11,"marks":2}

<span class="k">Mark 1</span>: mark, bbox 1073,838 21x40
  - <span class="e">… &gt; ul &gt; li:nth-of-type(2)</span> (li)
    "100 GB storage" <span class="s">0.51</span>
<span class="k">Mark 2</span>: mark, bbox 1273,856 261x77
  - <span class="e">… &gt; ul &gt; li:nth-of-type(3)</span> (li)
    "Priority support" <span class="s">0.52</span>
</pre></div>
</body></html>`;

await mkdir(join(root, "docs", "images"), { recursive: true });
const htmlPath = join(await mkdtemp(join(tmpdir(), "redline-hero-")), "hero.html");
await writeFile(htmlPath, html);
const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 2 });
  await page.goto(fileUrl(htmlPath));
  await page.waitForLoadState("load");
  await writeFile(out, await page.screenshot());
} finally {
  await browser.close();
}
console.log(`rendered ${out}`);

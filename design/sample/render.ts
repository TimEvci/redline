import { mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { chromium } from "playwright-core";
import { SAMPLE_HEIGHT, SAMPLE_WIDTH, samplePage } from "./page.ts";

const root = join(import.meta.dir, "..", "..");
const imageSet = join(root, "ios", "Redline", "Assets.xcassets", "SampleReview.imageset");

await mkdir(imageSet, { recursive: true });
const browser = await chromium.launch();
try {
  const page = await browser.newPage({
    viewport: { width: SAMPLE_WIDTH, height: SAMPLE_HEIGHT },
    deviceScaleFactor: 1,
  });
  await page.setContent(samplePage());
  const png = await page.screenshot({ clip: { x: 0, y: 0, width: SAMPLE_WIDTH, height: SAMPLE_HEIGHT } });
  await writeFile(join(imageSet, "SampleReview.png"), png);
} finally {
  await browser.close();
}

await writeFile(
  join(imageSet, "Contents.json"),
  `${JSON.stringify(
    {
      images: [{ filename: "SampleReview.png", idiom: "universal", scale: "1x" }],
      info: { author: "xcode", version: 1 },
    },
    null,
    2,
  )}\n`,
);
console.log(`rendered the sample review to ${imageSet}`);

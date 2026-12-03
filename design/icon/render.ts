import { mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { chromium } from "playwright-core";
import { iconSvg, type Variant } from "./icon.ts";

const root = join(import.meta.dir, "..", "..");
const svgDir = join(root, "design", "icon");
const iconSet = join(root, "ios", "Redline", "Assets.xcassets", "AppIcon.appiconset");

const variants: { variant: Variant; file: string; appearance?: string }[] = [
  { variant: "default", file: "AppIcon.png" },
  { variant: "dark", file: "AppIcon-Dark.png", appearance: "dark" },
  { variant: "tinted", file: "AppIcon-Tinted.png", appearance: "tinted" },
];

await mkdir(iconSet, { recursive: true });
const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 1024, height: 1024 }, deviceScaleFactor: 1 });
  for (const { variant, file } of variants) {
    const svg = iconSvg(variant);
    await writeFile(join(svgDir, `icon-${variant}.svg`), svg);
    await page.setContent(`<html><body style="margin:0;background:transparent">${svg}</body></html>`);
    const png = await page.screenshot({
      omitBackground: variant !== "default",
      clip: { x: 0, y: 0, width: 1024, height: 1024 },
    });
    await writeFile(join(iconSet, file), png);
  }
} finally {
  await browser.close();
}

const images = variants.map(({ file, appearance }) => ({
  filename: file,
  idiom: "universal",
  platform: "ios",
  size: "1024x1024",
  ...(appearance ? { appearances: [{ appearance: "luminosity", value: appearance }] } : {}),
}));
await writeFile(
  join(iconSet, "Contents.json"),
  `${JSON.stringify({ images, info: { author: "xcode", version: 1 } }, null, 2)}\n`,
);
await writeFile(
  join(iconSet, "..", "Contents.json"),
  `${JSON.stringify({ info: { author: "xcode", version: 1 } }, null, 2)}\n`,
);
console.log(`rendered ${variants.length} icons to ${iconSet}`);

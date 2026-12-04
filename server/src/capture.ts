import { chromium } from "playwright-core";
import type { Element as PageElement } from "./types.ts";

export type CaptureOptions = { width?: number; scale?: number; sourceFile?: string };
export type Capture = { png: Uint8Array; elements: PageElement[]; title: string; pages?: number };

const NETWORK_IDLE_CAP_MS = 15_000;
const ELEMENTS_CAP = 3000;
const MAX_IMAGE_PX = 16000;

const MISSING_BROWSER = "Chromium not found. Run: bunx playwright install chromium";

const collectElements = ({ scale, cap, file }: { scale: number; cap: number; file: string }): PageElement[] => {
  const MEANINGFUL =
    "a,button,input,select,textarea,label,img,svg[role],h1,h2,h3,h4,h5,h6,p,li,td,th,[role],[aria-label],[data-testid]";
  const SKIP = new Set(["HTML", "BODY", "HEAD", "SCRIPT", "STYLE", "NOSCRIPT", "META", "LINK", "TITLE"]);
  const INPUT_ROLES: Record<string, string> = {
    checkbox: "checkbox",
    radio: "radio",
    button: "button",
    submit: "button",
    reset: "button",
    range: "slider",
    search: "searchbox",
    number: "spinbutton",
  };

  const collapse = (s: string) => s.replace(/\s+/g, " ").trim();

  const roleOf = (el: Element): string => {
    const explicit = el.getAttribute("role");
    if (explicit) return explicit;
    const tag = el.tagName.toLowerCase();
    if (tag === "a") return "link";
    if (tag === "button") return "button";
    if (/^h[1-6]$/.test(tag)) return "heading";
    if (tag === "img") return "img";
    if (tag === "input") return INPUT_ROLES[(el.getAttribute("type") ?? "text").toLowerCase()] ?? "textbox";
    return tag;
  };

  const svgText = (el: Element) => {
    const copy = el.cloneNode(true);
    if (!(copy instanceof Element)) return "";
    for (const style of Array.from(copy.querySelectorAll("style"))) style.remove();
    return copy.textContent;
  };

  const textOf = (el: Element): string => {
    // biome-ignore lint/performance/useDomNodeTextContent: innerText skips hidden text, which the map must not report
    const rendered = el instanceof HTMLElement ? el.innerText : svgText(el);
    const raw = el.getAttribute("aria-label") || el.getAttribute("alt") || rendered || "";
    return collapse(raw).slice(0, 80);
  };

  const idIsUsable = (id: string) => /^[A-Za-z_][\w-]*$/.test(id) && document.querySelectorAll(`#${id}`).length === 1;

  const selectorOf = (el: Element): string => {
    if (el.id && idIsUsable(el.id)) return `#${el.id}`;
    const testId = el.getAttribute("data-testid");
    if (testId) return `[data-testid="${testId.replace(/["\\]/g, "\\$&")}"]`;
    const parts: string[] = [];
    let node: Element | null = el;
    while (node && node !== document.body && node !== document.documentElement) {
      if (node !== el && node.id && idIsUsable(node.id)) {
        parts.unshift(`#${node.id}`);
        return parts.join(" > ");
      }
      const tag = node.tagName.toLowerCase();
      const siblings = Array.from(node.parentElement?.children ?? []).filter((c) => c.tagName === node?.tagName);
      parts.unshift(`${tag}:nth-of-type(${siblings.indexOf(node) + 1})`);
      node = node.parentElement;
    }
    parts.unshift("body");
    return parts.join(" > ");
  };

  const hasOwnText = (el: Element) =>
    Array.from(el.childNodes).some((n) => n.nodeType === Node.TEXT_NODE && (n.textContent ?? "").trim() !== "");

  const isVisible = (el: Element, rect: DOMRect) => {
    if (rect.width <= 0 || rect.height <= 0) return false;
    const style = getComputedStyle(el);
    return style.visibility !== "hidden" && style.display !== "none" && Number(style.opacity) > 0;
  };

  const out: PageElement[] = [];
  for (const el of Array.from(document.querySelectorAll("*"))) {
    if (out.length >= cap) break;
    if (SKIP.has(el.tagName) || el.matches('span[class^="hljs-"]')) continue;
    if (!el.matches(MEANINGFUL) && !hasOwnText(el)) continue;
    const rect = el.getBoundingClientRect();
    if (!isVisible(el, rect)) continue;
    const block = el.closest("[data-line-start]");
    const lineStart = Number(block?.getAttribute("data-line-start"));
    const lineEnd = Number(block?.getAttribute("data-line-end"));
    out.push({
      ...(block && Number.isInteger(lineStart) && Number.isInteger(lineEnd)
        ? { source: { file, lineStart, lineEnd } }
        : {}),
      selector: selectorOf(el),
      role: roleOf(el),
      text: textOf(el),
      rect: {
        x: Math.round((rect.x + window.scrollX) * scale),
        y: Math.round((rect.y + window.scrollY) * scale),
        w: Math.round(rect.width * scale),
        h: Math.round(rect.height * scale),
      },
    });
  }
  return out;
};

export const capture = async (url: string, opts: CaptureOptions = {}): Promise<Capture> => {
  const width = opts.width ?? 1280;
  const maxScale = opts.scale ?? 2;
  const browser = await chromium.launch({ headless: true }).catch((e: unknown) => {
    const message = e instanceof Error ? e.message : String(e);
    if (/Executable doesn't exist|playwright install/i.test(message)) throw new Error(MISSING_BROWSER);
    throw e;
  });
  try {
    const open = async (deviceScale: number) => {
      const context = await browser.newContext({ viewport: { width, height: 800 }, deviceScaleFactor: deviceScale });
      const page = await context.newPage();
      await page.goto(url, { waitUntil: "load" });
      await page.waitForLoadState("networkidle", { timeout: NETWORK_IDLE_CAP_MS }).catch(() => undefined);
      await page
        .waitForFunction(() => !document.documentElement.hasAttribute("data-redline-pending"), undefined, {
          timeout: NETWORK_IDLE_CAP_MS,
        })
        .catch(() => undefined);
      const height = await page.evaluate(() =>
        Math.max(document.documentElement.scrollHeight, document.body?.scrollHeight ?? 0),
      );
      return { page, height };
    };
    const first = await open(maxScale);
    const scale = Math.min(maxScale, MAX_IMAGE_PX / first.height);
    const { page } = scale < maxScale ? await open(scale) : first;
    const title = await page.title();
    const elements = await page.evaluate(collectElements, { scale, cap: ELEMENTS_CAP, file: opts.sourceFile ?? "" });
    const png = await page.screenshot({ fullPage: true, type: "png" });
    const sheets = await page.locator(".sheet").count();
    return { png: new Uint8Array(png), elements, title, ...(sheets > 0 ? { pages: sheets } : {}) };
  } finally {
    await browser.close();
  }
};

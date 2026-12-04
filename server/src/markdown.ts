import hljs from "highlight.js/lib/common";
import { Lexer, Parser, type Token, type Tokens } from "marked";

export type RenderedMarkdown = { html: string; title: string | null };

const STYLE = `
:root { color-scheme: light; }
* { box-sizing: border-box; }
body { margin: 0; padding: 32px 32px 0; background: #EDEAE2; color: #1f2328; font: 16px/1.6 -apple-system, "Helvetica Neue", Arial, sans-serif; }
#src { position: absolute; left: -10000px; top: 0; width: 672px; visibility: hidden; }
.sheet { width: 816px; height: 1056px; margin: 0 auto 32px; padding: 72px; background: #fff; overflow: hidden; box-shadow: 0 1px 3px rgba(60, 50, 30, 0.18), 0 6px 20px rgba(60, 50, 30, 0.1); }
.page { display: flow-root; width: 672px; height: 912px; overflow: hidden; }
.page > :first-child { margin-top: 0; }
h1, h2, h3, h4, h5, h6 { font-family: Charter, Georgia, "Times New Roman", serif; line-height: 1.25; margin: 1.6em 0 0.5em; font-weight: 700; }
h1 { font-size: 2em; }
h2 { font-size: 1.5em; }
h3 { font-size: 1.25em; }
p, ul, ol, pre, blockquote, table { margin: 0 0 1em; }
ul, ol { padding-left: 1.5em; }
li { margin: 0.25em 0; }
a { color: #0a58ca; }
code { font: 0.9em ui-monospace, Menlo, Consolas, monospace; background: #f3f4f6; padding: 0.1em 0.35em; border-radius: 4px; }
pre { background: #f3f4f6; padding: 14px 18px; border-radius: 8px; overflow: hidden; font-size: 14px; line-height: 1.5; white-space: pre-wrap; overflow-wrap: anywhere; }
pre code { background: none; padding: 0; font-size: 1em; }
blockquote { margin-left: 0; padding: 0.1em 1.2em; border-left: 4px solid #d0d7de; color: #57606a; }
table { border-collapse: collapse; width: 100%; }
th, td { border: 1px solid #d0d7de; padding: 6px 10px; text-align: left; }
td { overflow-wrap: anywhere; }
th { background: #f6f8fa; }
hr { border: 0; border-top: 1px solid #d0d7de; margin: 2em 0; }
img { max-width: 100%; max-height: 912px; vertical-align: bottom; }
/* Why: Mermaid appends an absolute tooltip div to the body. It adds 6 px to the page height. */
.mermaidTooltip { display: none !important; }
pre.mermaid { background: none; padding: 0; text-align: center; white-space: normal; }
pre.mermaid svg { max-width: 100%; max-height: 912px; height: auto; }
.hljs-comment, .hljs-quote { color: #6e7781; font-style: italic; }
.hljs-keyword, .hljs-selector-tag, .hljs-type, .hljs-doctag { color: #cf222e; }
.hljs-string, .hljs-regexp, .hljs-addition, .hljs-selector-attr { color: #0a3069; }
.hljs-number, .hljs-literal, .hljs-variable, .hljs-template-variable, .hljs-attr, .hljs-attribute { color: #0550ae; }
.hljs-title, .hljs-section, .hljs-function, .hljs-selector-id, .hljs-selector-class { color: #8250df; }
.hljs-built_in, .hljs-symbol, .hljs-name, .hljs-tag, .hljs-meta { color: #116329; }
.hljs-deletion { color: #82071e; }
`;

const PAGINATE = String.raw`
addEventListener("load", async () => {
  if (window.mermaid) {
    mermaid.initialize({ startOnLoad: false, theme: "neutral" });
    await mermaid.run({ querySelector: "pre.mermaid", suppressErrors: true }).catch(() => undefined);
  }
  const H = 912;
  const stack = document.getElementById("stack");
  const src = document.getElementById("src");
  let page;
  const newPage = () => {
    const sheet = document.createElement("div");
    sheet.className = "sheet";
    const p = document.createElement("div");
    p.className = "page";
    sheet.append(p);
    stack.append(sheet);
    return p;
  };
  const fits = () => page.scrollHeight <= H;
  const num = (el, k) => Number(el.getAttribute("data-line-" + k));
  const flow = (node, units, bodyOf, cont) => {
    units.forEach((u) => u.remove());
    const shells = [node];
    let cur = node;
    let n = 0;
    for (const u of units) {
      bodyOf(cur).append(u);
      if (fits() || n === 0) { n++; continue; }
      u.remove();
      cur = cont(cur);
      shells.push(cur);
      page = newPage();
      page.append(cur);
      bodyOf(cur).append(u);
      n = 1;
    }
    return shells;
  };
  const splitList = (node) => {
    const cont = (cur) => {
      const c = cur.cloneNode(false);
      if (c.tagName === "OL") c.start = cur.start + cur.children.length;
      return c;
    };
    flow(node, [...node.children], (e) => e, cont);
  };
  const splitTable = (node) => {
    const body = (t) => t.tBodies[0];
    const cont = (cur) => {
      const c = cur.cloneNode(false);
      if (cur.tHead) c.append(cur.tHead.cloneNode(true));
      c.append(document.createElement("tbody"));
      return c;
    };
    const shells = flow(node, [...body(node).rows], body, cont);
    shells.forEach((t, i) => {
      const rows = [...body(t).rows];
      if (i > 0) t.setAttribute("data-line-start", String(num(rows[0], "start")));
      t.setAttribute("data-line-end", String(num(rows[rows.length - 1], "end")));
    });
  };
  const splitCode = (node) => {
    const code = node.querySelector("code");
    const lines = code.innerHTML.replace(/\n$/, "").split("\n");
    const start = num(node, "start");
    const end = num(node, "end");
    let cur = node;
    let from = 0;
    const close = (to, last) => {
      cur.setAttribute("data-line-start", String(from === 0 ? start : start + 1 + from));
      cur.setAttribute("data-line-end", String(last ? end : start + to));
    };
    code.innerHTML = "";
    for (let i = 0; i < lines.length; i++) {
      const c = cur.querySelector("code");
      c.innerHTML = lines.slice(from, i + 1).join("\n");
      if (fits() || i === from) continue;
      c.innerHTML = lines.slice(from, i).join("\n");
      close(i, false);
      from = i;
      cur = node.cloneNode(true);
      page = newPage();
      page.append(cur);
      cur.querySelector("code").innerHTML = lines[i];
    }
    close(lines.length, true);
  };
  const split = (node) => {
    const tag = node.tagName;
    if (tag === "UL" || tag === "OL") splitList(node);
    else if (tag === "TABLE" && node.tBodies[0]) splitTable(node);
    else if (tag === "PRE" && node.querySelector("code")) splitCode(node);
  };
  const isHeading = (el) => /^H[1-6]$/.test(el.tagName);
  const mediaOf = (node) => (node.matches("img, svg") ? [node] : [...node.querySelectorAll("img, svg")]);
  const splittable = (node) =>
    node.tagName === "UL" || node.tagName === "OL" || (node.tagName === "TABLE" && node.tBodies[0]) || (node.tagName === "PRE" && node.querySelector("code"));
  const shrinkable = (node) => !splittable(node) && mediaOf(node).length > 0;
  const shrink = (node) => {
    // Why: the last block's bottom margin is not visible, so it must not shrink the media.
    const spill = () => Math.ceil(node.getBoundingClientRect().bottom - page.getBoundingClientRect().top - H);
    const media = mediaOf(node);
    const before = media.map((m) => m.style.maxHeight);
    const height = (m) => m.getBoundingClientRect().height;
    for (let i = 0; i < 4 && spill() > 0; i++) {
      const over = spill();
      const tallest = media.reduce((a, m) => (height(m) > height(a) ? m : a), media[0]);
      const target = Math.max(160, Math.floor(height(tallest) - over));
      if (target >= height(tallest)) break;
      tallest.style.maxHeight = target + "px";
    }
    if (spill() <= 0) return true;
    media.forEach((m, i) => { m.style.maxHeight = before[i]; });
    return false;
  };
  const place = (node) => {
    page.append(node);
    if (fits()) return;
    const media = shrinkable(node);
    if (page.children.length > 1 && (node.offsetHeight <= H || media)) {
      node.remove();
      const last = page;
      const prev = page.lastElementChild;
      const carry = page.children.length > 1 && isHeading(prev) ? prev : null;
      page = newPage();
      if (carry) page.append(carry);
      page.append(node);
      if (fits()) return;
      if (media && shrink(node)) return;
      if (carry) {
        last.append(carry);
        if (fits()) return;
      }
    }
    if (media && page.children.length === 1 && shrink(node)) return;
    split(node);
  };
  page = newPage();
  for (const node of [...src.children]) place(node);
  src.remove();
  document.documentElement.removeAttribute("data-redline-pending");
});
`;

const isTable = (t: Token): t is Tokens.Table => t.type === "table";
const isList = (t: Token): t is Tokens.List => t.type === "list";
const isCode = (t: Token): t is Tokens.Code => t.type === "code";

const MERMAID_SRC = import.meta.resolve("mermaid/dist/mermaid.min.js");

const escapeHtml = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

const stamp = (html: string, start: number, end: number, tag: string) =>
  html.replace(new RegExp(`<${tag}(?=[\\s>])`), `<${tag} data-line-start="${start}" data-line-end="${end}"`);

type Span = { start: number; end: number };

const langOf = (token: Tokens.Code) => token.lang?.trim().split(/\s+/)[0]?.toLowerCase() ?? "";

export const balanceLines = (html: string) => {
  const open: string[] = [];
  return html
    .split("\n")
    .map((line) => {
      const head = open.join("");
      for (const [tag] of line.matchAll(/<span[^>]*>|<\/span>/g)) {
        if (tag === "</span>") open.pop();
        else open.push(tag);
      }
      return head + line + "</span>".repeat(open.length);
    })
    .join("\n");
};

const renderCode = (token: Tokens.Code, span: Span) => {
  const lines = `data-line-start="${span.start}" data-line-end="${span.end}"`;
  const lang = langOf(token);
  if (lang === "mermaid") return `<pre class="mermaid" ${lines}>${escapeHtml(token.text)}</pre>\n`;
  if (!lang || !hljs.getLanguage(lang)) return null;
  const code = balanceLines(hljs.highlight(token.text, { language: lang, ignoreIllegals: true }).value);
  return `<pre ${lines}><code class="hljs language-${escapeHtml(lang)}">${code}\n</code></pre>\n`;
};

const lineSpan = (source: string, offset: number, raw: string): Span => {
  const trimmed = raw.replace(/\n+$/, "");
  const start = source.slice(0, offset).split("\n").length;
  return { start, end: start + trimmed.split("\n").length - 1 };
};

const renderTable = (source: string, offset: number, token: Tokens.Table, parse: (t: Token[]) => string) => {
  const table = lineSpan(source, offset, token.raw);
  const html = stamp(parse([token]), table.start, table.end, "table");
  let row = 0;
  return html.replace(/<tr(?=[\s>])/g, () => {
    const line = row === 0 ? table.start : table.start + 1 + row;
    row++;
    return `<tr data-line-start="${line}" data-line-end="${line}"`;
  });
};

const renderList = (source: string, offset: number, token: Tokens.List, parse: (t: Token[]) => string) => {
  let cursor = offset;
  const items = token.items.map((item, i) => {
    const at = source.indexOf(item.raw, cursor);
    cursor = at < 0 ? cursor : at + item.raw.length;
    const span = lineSpan(source, at < 0 ? offset : at, item.raw);
    const single: Tokens.List = {
      ...token,
      items: [item],
      start: token.ordered ? (Number(token.start) || 1) + i : "",
    };
    return stamp(parse([single]), span.start, span.end, "li").replace(/^<(ul|ol)[^>]*>\n?|<\/(ul|ol)>\n?$/g, "");
  });
  const tag = token.ordered ? "ol" : "ul";
  return `<${tag}>\n${items.join("")}</${tag}>\n`;
};

export const renderMarkdown = (markdown: string, baseUrl?: string): RenderedMarkdown => {
  const source = markdown.replace(/\r\n?/g, "\n");
  const tokens = new Lexer().lex(source);
  const parse = (t: Token[]) => Parser.parse(t);
  let offset = 0;
  let title: string | null = null;
  let mermaid = false;
  const body = tokens.map((token) => {
    const at = offset;
    offset += token.raw.length;
    if (token.type === "space" || token.type === "def") return "";
    if (token.type === "heading" && token.depth === 1 && title === null) title = token.text.trim();
    if (isTable(token)) return renderTable(source, at, token, parse);
    if (isList(token)) return renderList(source, at, token, parse);
    const span = lineSpan(source, at, token.raw);
    const code = isCode(token) ? renderCode(token, span) : null;
    if (isCode(token) && langOf(token) === "mermaid") mermaid = true;
    if (code) return code;
    const html = parse([token]);
    const tag = /^<([a-z][a-z0-9]*)/i.exec(html)?.[1];
    if (!tag) return `<div data-line-start="${span.start}" data-line-end="${span.end}">${html}</div>`;
    return stamp(html, span.start, span.end, tag);
  });
  const html = `<!doctype html>
<html lang="en" data-redline-pending><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
${baseUrl ? `<base href="${escapeHtml(baseUrl)}">` : ""}<title>${escapeHtml(title ?? "Markdown")}</title><style>${STYLE}</style></head>
<body><div id="stack"></div><div id="src">
${body.join("")}</div>${mermaid ? `<script src="${MERMAID_SRC}"></script>` : ""}<script>${PAGINATE}</script></body></html>`;
  return { html, title };
};

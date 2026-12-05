import { expect, test } from "bun:test";
import { existsSync, lstatSync, readFileSync } from "node:fs";
import { resolve } from "node:path";

const ROOT = resolve(import.meta.dir, "../..");
const BINARY_RE = /\.(png|jpg|jpeg|gif|ttf|otf|svg|lock)$/i;

const trackedFiles = () => {
  const out = Bun.spawnSync(["git", "ls-files"], { cwd: ROOT }).stdout.toString().trim();
  return out ? out.split("\n") : [];
};

const read = (rel: string) => readFileSync(resolve(ROOT, rel), "utf8");

const section = (markdown: string, heading: string) => {
  const part = markdown.split(`\n## ${heading}\n`)[1];
  return part ? (part.split("\n## ")[0] ?? "") : "";
};

test("no personal data in tracked files", () => {
  const hits: string[] = [];
  for (const rel of trackedFiles()) {
    if (BINARY_RE.test(rel)) continue;
    const abs = resolve(ROOT, rel);
    if (!existsSync(abs) || !lstatSync(abs).isFile()) continue;
    const lines = readFileSync(abs, "utf8").split("\n");
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i] ?? "";
      const loc = `${rel}:${i + 1}`;
      for (const m of line.matchAll(/[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}/g)) {
        const email = m[0].toLowerCase();
        if (email.endsWith("@example.com") || email.startsWith("git@") || /@\d+(?:\.\d+)?x\./.test(email)) continue;
        hits.push(`${loc}: email ${m[0]}`);
      }
      for (const m of line.matchAll(/\b(?:\d{1,3}\.){3}\d{1,3}\b/g)) {
        if (m[0] !== "127.0.0.1" && m[0] !== "0.0.0.0") hits.push(`${loc}: IPv4 ${m[0]}`);
      }
      for (const m of line.matchAll(/(?:^|[^a-zA-Z0-9_./-])(\/(?:Users|home)\/[a-zA-Z0-9._-]+)/g)) {
        hits.push(`${loc}: home path ${m[1]}`);
      }
      for (const m of line.matchAll(/[a-zA-Z0-9.-]+\.ts\.net\b/gi)) {
        const host = m[0].toLowerCase();
        if (host !== "example.ts.net" && !host.endsWith(".example.ts.net")) hits.push(`${loc}: tailnet ${m[0]}`);
      }
      for (const m of line.matchAll(/DEVELOPMENT_TEAM\s*[:=]\s*([^\s;#]+)/g)) {
        if (m[1] !== "YOURTEAMID") hits.push(`${loc}: DEVELOPMENT_TEAM ${m[1]}`);
      }
    }
  }
  expect(hits).toEqual([]);
});

test("code comments start with Why: or biome-ignore", () => {
  const hits: string[] = [];
  for (const rel of trackedFiles()) {
    if (!/^(server|design|scripts)\/.*\.ts$|^ios\/.*\.swift$/.test(rel)) continue;
    const abs = resolve(ROOT, rel);
    if (!existsSync(abs) || !lstatSync(abs).isFile()) continue;
    const lines = readFileSync(abs, "utf8").split("\n");
    let continuesWhy = false;
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i] ?? "";
      const ownLine = /^\s*\/\//.test(line);
      const slash = line.match(/^\s*\/\/(.*)$/) ?? line.match(/\s\/\/(.*)$/);
      if (slash) {
        const body = (slash[1] ?? "").trim();
        const ok: boolean = body.startsWith("Why:") || body.startsWith("biome-ignore") || (ownLine && continuesWhy);
        if (!ok) hits.push(`${rel}:${i + 1}: ${line.trim()}`);
        continuesWhy = ownLine && ok;
      } else {
        continuesWhy = false;
      }
      const block = line.match(/(?:^|\s)\/\*([\s\S]*?)(?:\*\/|$)/);
      if (block) {
        const body = (block[1] ?? "").trim();
        if (!body.startsWith("Why:") && !body.startsWith("biome-ignore")) {
          hits.push(`${rel}:${i + 1}: ${line.trim()}`);
        }
      }
    }
  }
  expect(hits).toEqual([]);
});

test("env vars in server/src match docs/reference.md Configuration table", () => {
  const srcVars = new Set<string>();
  for (const rel of trackedFiles()) {
    if (!/^server\/src\/[^/]+\.ts$/.test(rel)) continue;
    for (const m of read(rel).matchAll(/\bREDLINE_[A-Z_]+\b/g)) {
      if (!m[0].endsWith("_")) srcVars.add(m[0]);
    }
  }
  const configSection = section(read("docs/reference.md"), "Configuration");
  const docVars = new Set<string>();
  for (const m of configSection.matchAll(/`(REDLINE_[A-Z_]+)`/g)) {
    if (m[1]) docVars.add(m[1]);
  }
  expect([...srcVars].sort()).toEqual([...docVars].sort());
});

const normalizeRoute = (route: string) => route.replace(/:[a-zA-Z0-9_-]+/g, ":param");

const extractApiRoutes = (src: string) => {
  const routes = new Set<string>();
  for (const m of src.matchAll(/["'](\/api\/[^"']+)["']/g)) {
    if (m[1]) routes.add(normalizeRoute(m[1]));
  }
  for (const m of src.matchAll(/\/\^(\\\/api\\\/[^$]+)\$\//g)) {
    const raw = (m[1] ?? "").replace(/\\\//g, "/").replace(/\(\[\^\/\]\+\)/g, ":param");
    const optGroup = raw.match(/^(.*)\(\?:\/\(([^)]+)\)\)\?$/);
    if (optGroup?.[1] && optGroup[2]) {
      routes.add(normalizeRoute(optGroup[1]));
      for (const sub of optGroup[2].split("|")) routes.add(normalizeRoute(`${optGroup[1]}/${sub}`));
    } else {
      routes.add(normalizeRoute(raw));
    }
  }
  return routes;
};

test("API routes in server/src/api.ts match docs/reference.md HTTP API table", () => {
  const codeRoutes = extractApiRoutes(read("server/src/api.ts"));
  const httpSection = section(read("docs/reference.md"), "HTTP API");
  const docRoutes = new Set<string>();
  for (const m of httpSection.matchAll(/`(?:GET|POST|PUT|PATCH|DELETE)\s+(\/api\/[^`?\s]+)/g)) {
    if (m[1]) docRoutes.add(normalizeRoute(m[1]));
  }
  expect([...docRoutes].sort()).toEqual([...codeRoutes].sort());
});

test("CLI subcommands and flags in docs match USAGE in server/src/cli.ts", () => {
  const cliSrc = read("server/src/cli.ts");
  const usageMatch = cliSrc.match(/const USAGE = `([\s\S]*?)`;/);
  expect(usageMatch).not.toBeNull();
  const usage = usageMatch?.[1] ?? "";
  const inUsage = (flag: string) => new RegExp(`${flag}(?![a-z0-9-])`).test(usage);
  const docPaths = ["README.md", "docs/reference.md", ".agents/skills/redline/SKILL.md"];
  const missing: string[] = [];

  for (const docPath of docPaths.filter((d) => existsSync(resolve(ROOT, d)))) {
    const txt = read(docPath);
    for (const m of txt.matchAll(/```[\s\S]*?```|`[^`\n]+`/g)) {
      const snippet = m[0];
      const isBlock = snippet.startsWith("```");
      const lines = isBlock
        ? snippet
            .split("\n")
            .slice(1, -1)
            .join("\n")
            .replace(/\\\n\s*/g, " ")
            .split("\n")
        : [snippet.slice(1, -1)];
      for (const line of lines) {
        for (const sub of line.matchAll(/(?:^|[\s`(&|;])redline\s+([a-z][a-z0-9-]*)/g)) {
          const name = sub[1] ?? "";
          if (!new RegExp(`\\bredline\\s+${name}\\b`).test(usage)) {
            missing.push(`${docPath}: subcommand "redline ${name}"`);
          }
        }
        for (const seg of line.split(/&&|\|\||[|;]/)) {
          const isRedline = /(?:^|[\s(])redline\b/.test(seg);
          const bareFlag = !isBlock && /^--[a-z]/.test(seg.trim());
          if (!isRedline && !bareFlag) continue;
          for (const fl of seg.matchAll(/(?:^|[\s([])(--[a-z][a-z0-9-]*)/g)) {
            const name = fl[1] ?? "";
            if (!inUsage(name)) missing.push(`${docPath}: flag "${name}"`);
          }
        }
      }
    }
  }
  expect(missing).toEqual([]);
});

test("README images, relative links and anchors resolve", () => {
  const txt = read("README.md");
  const slugs = new Set(
    [...txt.matchAll(/^#{1,6} (.+)$/gm)].map((m) =>
      (m[1] ?? "")
        .toLowerCase()
        .replace(/[^a-z0-9 -]/g, "")
        .replace(/ /g, "-"),
    ),
  );
  const targets = [...txt.matchAll(/(?:src|srcset|href)="([^"]+)"/g), ...txt.matchAll(/\]\(([^)\s]+)\)/g)].map(
    (m) => m[1] ?? "",
  );
  const missing = targets.filter((target) => {
    if (/^https?:/.test(target)) return false;
    if (target.startsWith("#")) return !slugs.has(target.slice(1));
    return !existsSync(resolve(ROOT, target.split("#")[0] ?? ""));
  });
  expect(targets.length).toBeGreaterThan(0);
  expect(missing).toEqual([]);
});

test("backticked repo paths in docs exist", () => {
  const docPaths = [
    "AGENTS.md",
    "DESIGN.md",
    "docs/architecture.md",
    "docs/decisions.md",
    "docs/reference.md",
    ".agents/skills/redline/SKILL.md",
  ];
  const allowedMissing = new Set(["ios/Local.xcconfig", "ios/Redline.xcodeproj"]);
  const missing: string[] = [];

  for (const docPath of docPaths.filter((d) => existsSync(resolve(ROOT, d)))) {
    const txt = read(docPath);
    for (const m of txt.matchAll(/`([^`\n]+)`/g)) {
      for (const raw of (m[1] ?? "").split(/\s+/)) {
        const cleaned = raw.replace(/^["'(]+|["'),.:;]+$/g, "");
        if (!/^(server|ios|docs|design|scripts|\.agents|\.github)\//.test(cleaned)) continue;
        if (/[*<>]/.test(cleaned)) continue;
        const normalized = cleaned.replace(/\/+$/, "");
        if (allowedMissing.has(normalized)) continue;
        if (!existsSync(resolve(ROOT, normalized))) missing.push(`${docPath}: ${cleaned}`);
      }
    }
  }
  expect(missing).toEqual([]);
});

test("Swift views use theme fonts and colors outside Theme.swift", () => {
  const badFont = /\.font\(\.(?:body|title\d*|headline|subheadline|footnote|caption\d*|callout|largeTitle)\b/;
  const named =
    "red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown|white|gray|black|primary|secondary";
  const badColor = new RegExp(
    `\\b(?:Color|UIColor)\\((?:red|white|hue):|\\bColor\\(hex\\b|\\bUIColor\\.system[A-Z]|\\b(?:Color|UIColor)\\.(?:${named})\\b|\\.(?:foregroundStyle|foregroundColor|tint|background|fill|stroke)\\(\\.(?:${named})\\b`,
  );
  const hits: string[] = [];

  for (const rel of trackedFiles()) {
    if (!/^ios\/.*\.swift$/.test(rel) || rel === "ios/Redline/Theme.swift") continue;
    const abs = resolve(ROOT, rel);
    if (!existsSync(abs) || !lstatSync(abs).isFile()) continue;
    const lines = readFileSync(abs, "utf8").split("\n");
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i] ?? "";
      if (badFont.test(line) || badColor.test(line)) hits.push(`${rel}:${i + 1}: ${line.trim()}`);
    }
  }
  expect(hits).toEqual([]);
});

test("the agent skill does not link itself or use a wrong checkout path", () => {
  const txt = read(".agents/skills/redline/SKILL.md");
  const forbidden = [
    /\bln\s+-\w*s/,
    /\bln\s+--symbolic/,
    /~\/redline\b/,
    /~\/\.claude\/skills\/[\w-]/,
    /~\/\.agents\/skills\/[\w-]/,
  ];
  const hits = forbidden.filter((re) => re.test(txt)).map(String);
  expect(hits).toEqual([]);
  expect(txt).toContain("Never edit `~/.agents` or `~/.claude/skills`");
  expect(txt).toContain("claude mcp add redline -- redline mcp");
});

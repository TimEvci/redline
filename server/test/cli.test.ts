import { afterAll, expect, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import type { Item } from "../src/types.ts";
import { makePng } from "./fixtures.ts";

const home = mkdtempSync(join(tmpdir(), "redline-cli-"));
const server = startServer({ home, port: 0, host: "127.0.0.1", basePath: "/redline" });
const url = `http://127.0.0.1:${server.port}/redline`;
const cli = join(import.meta.dir, "../src/cli.ts");
const png = makePng(20, 20);
const src = join(home, "shot.png");
writeFileSync(src, png);

afterAll(() => {
  server.stop(true);
  rmSync(home, { recursive: true, force: true });
});

const run = (args: string[], env: Record<string, string> = {}) =>
  Bun.spawn(["bun", cli, ...args], {
    env: { ...process.env, REDLINE_HOME: home, REDLINE_URL: url, ...env },
    stdout: "pipe",
    stderr: "pipe",
  });

const readId = async (stream: ReadableStream<Uint8Array>) => {
  const reader = stream.getReader();
  const decoder = new TextDecoder();
  let text = "";
  while (!/id: \S+/.test(text)) {
    const r = await reader.read();
    if (r.done) break;
    text += decoder.decode(r.value);
  }
  reader.releaseLock();
  return text.match(/id: (\S+)/)?.[1] ?? "";
};

test("request waits for a review and writes files", async () => {
  const proc = run(["request", src, "--title", "Shot", "--timeout", "20"]);
  const id = await readId(proc.stderr);
  expect(id).toMatch(/^\d{8}-\d{6}-[0-9a-f]{4}$/);

  const res = await fetch(`${url}/api/items/${id}/review`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      annotatedPng: png.toString("base64"),
      imageSize: { w: 20, h: 20 },
      canvasSize: { w: 200, h: 200 },
      strokes: [{ id: "a", tool: "pen", color: "#f00", width: 2, bbox: { x: 0, y: 0, w: 5, h: 5 } }],
    }),
  });
  expect(res.status).toBe(200);

  const out = await new Response(proc.stdout).text();
  expect(await proc.exited).toBe(0);
  const line = JSON.parse(out.trim().split("\n").pop() ?? "{}");
  expect(line).toMatchObject({ id, title: "Shot", strokes: 1, speech: 0 });
  expect(line.annotated).toBe(join(home, "items", id, "annotated.png"));
  expect(existsSync(line.annotated)).toBe(true);
  expect(existsSync(line.review)).toBe(true);
}, 30000);

test("request exits 2 on timeout", async () => {
  const proc = run(["request", src, "--timeout", "1"]);
  expect(await proc.exited).toBe(2);
  expect(await new Response(proc.stderr).text()).toContain("Timed out");
}, 15000);

test("request exits 1 when the server is down", async () => {
  const proc = run(["request", src], { REDLINE_URL: "http://127.0.0.1:1" });
  expect(await proc.exited).toBe(1);
  expect(await new Response(proc.stderr).text()).toContain("http://127.0.0.1:1");
});

test("list prints one line per item", async () => {
  const items = (await (await fetch(`${url}/api/items`)).json()) as Item[];
  const proc = run(["list"]);
  const out = await new Response(proc.stdout).text();
  expect(await proc.exited).toBe(0);
  expect(items.length).toBeGreaterThan(0);
  for (const i of items) expect(out).toContain(`${i.id}  ${i.status}  ${i.title}`);
});

const waitForItem = async (title: string) => {
  for (let i = 0; i < 100; i++) {
    const items = (await (await fetch(`${url}/api/items`)).json()) as Item[];
    const found = items.find((item) => item.title === title);
    if (found) return found;
    await Bun.sleep(100);
  }
  throw new Error(`no item titled ${title}`);
};

test("request fills project and agent from the cwd and env, and flags override them", async () => {
  const cwd = join(home, "my-project");
  mkdirSync(cwd);
  const env = {
    ...process.env,
    REDLINE_HOME: home,
    REDLINE_URL: url,
    REDLINE_AGENT: "EnvAgent",
    REDLINE_LINK: "https://example.com/env",
  };
  const auto = Bun.spawn(["bun", cli, "request", src, "--title", "Auto", "--timeout", "1"], {
    cwd,
    env,
    stdout: "ignore",
    stderr: "ignore",
  });
  expect(await waitForItem("Auto")).toMatchObject({
    project: "my-project",
    agent: "EnvAgent",
    link: "https://example.com/env",
  });
  await auto.exited;

  const flags = Bun.spawn(
    [
      "bun",
      cli,
      "request",
      src,
      "--title",
      "Flags",
      "--timeout",
      "1",
      "--project",
      "Other",
      "--agent",
      "FlagAgent",
      "--branch",
      "feat/y",
      "--link",
      "claude://s/1",
    ],
    { cwd, env, stdout: "ignore", stderr: "ignore" },
  );
  const item = await waitForItem("Flags");
  expect(item).toMatchObject({ project: "Other", agent: "FlagAgent", branch: "feat/y", link: "claude://s/1" });
  await flags.exited;

  const listed = run(["list"]);
  const out = await new Response(listed.stdout).text();
  expect(out).toContain(`${item.id}  pending  Flags  Other  FlagAgent`);
}, 30000);

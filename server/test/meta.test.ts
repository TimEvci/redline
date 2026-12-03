import { afterAll, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import type { Item } from "../src/types.ts";
import { makePng } from "./fixtures.ts";

const png = makePng(40, 30).toString("base64");
const homes: string[] = [];
const servers: ReturnType<typeof startServer>[] = [];

const boot = () => {
  const home = mkdtempSync(join(tmpdir(), "redline-meta-"));
  const server = startServer({ home, port: 0, host: "127.0.0.1", basePath: "" });
  homes.push(home);
  servers.push(server);
  const base = `http://127.0.0.1:${server.port}`;
  const create = (body: Record<string, unknown>) =>
    fetch(`${base}/api/items`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ title: "T", image: png, ...body }),
    });
  const finish = (id: string) =>
    fetch(`${base}/api/items/${id}/review`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        annotatedPng: png,
        imageSize: { w: 40, h: 30 },
        canvasSize: { w: 400, h: 300 },
        strokes: [],
      }),
    });
  const count = async (query: string) => ((await (await fetch(`${base}/api/items${query}`)).json()) as Item[]).length;
  return { home, base, create, finish, count };
};

afterAll(() => {
  for (const s of servers) s.stop(true);
  for (const h of homes) rmSync(h, { recursive: true, force: true });
});

test("origin fields round trip through create, list, detail and item.json", async () => {
  const { home, base, create } = boot();
  const res = await create({ project: "  app ", agent: "Codex", branch: "feat/x", link: "https://example.com/c/1" });
  expect(res.status).toBe(201);
  const item = (await res.json()) as Item;
  expect(item).toMatchObject({ project: "app", agent: "Codex", branch: "feat/x", link: "https://example.com/c/1" });
  const saved = JSON.parse(readFileSync(join(home, "items", item.id, "item.json"), "utf8"));
  expect(saved).toMatchObject({ project: "app", agent: "Codex", branch: "feat/x" });
  const listed = (await (await fetch(`${base}/api/items`)).json()) as Item[];
  expect(listed.find((i) => i.id === item.id)).toMatchObject({ project: "app", agent: "Codex" });
  const detail = (await (await fetch(`${base}/api/items/${item.id}`)).json()) as Item;
  expect(detail.link).toBe("https://example.com/c/1");
});

test("unset fields are omitted", async () => {
  const { create } = boot();
  const item = (await (await create({})).json()) as Item;
  for (const key of ["project", "agent", "branch", "link"]) expect(item).not.toHaveProperty(key);
});

test("custom scheme links are accepted", async () => {
  const { create } = boot();
  expect((await create({ link: "claude://session/abc" })).status).toBe(201);
  expect((await create({ link: "t3code://thread/1" })).status).toBe(201);
});

test("bad origin fields return 400", async () => {
  const { create } = boot();
  const bad: Record<string, unknown>[] = [
    { project: "" },
    { project: "   " },
    { project: "p".repeat(81) },
    { project: 5 },
    { agent: "a".repeat(81) },
    { branch: "b".repeat(201) },
    { link: "not a url" },
    { link: "/relative/path" },
    { link: "javascript:alert(1)" },
    { link: "file:///etc/passwd" },
    { link: `https://example.com/${"a".repeat(2000)}` },
    { link: 3 },
  ];
  for (const body of bad) expect((await create(body)).status).toBe(400);
  expect((await create({ project: "p".repeat(80), branch: "b".repeat(200) })).status).toBe(201);
});

test("old items without the fields still load", async () => {
  const { home, base } = boot();
  const id = "20200101-000000-abcd";
  mkdirSync(join(home, "items", id), { recursive: true });
  writeFileSync(join(home, "items", id, "image.png"), makePng(10, 10));
  writeFileSync(
    join(home, "items", id, "item.json"),
    JSON.stringify({ id, title: "Old", note: "", createdAt: "2020-01-01T00:00:00.000Z", imageSize: { w: 10, h: 10 } }),
  );
  const item = (await (await fetch(`${base}/api/items/${id}`)).json()) as Item;
  expect(item).toMatchObject({ id, title: "Old", status: "pending" });
  expect(item).not.toHaveProperty("project");
});

test("filters combine with status, and facets count pending and total", async () => {
  const { base, create, finish, count } = boot();
  const a1 = (await (await create({ project: "alpha", agent: "Codex" })).json()) as Item;
  await create({ project: "alpha", agent: "Claude Code" });
  await create({ project: "beta", agent: "Codex" });
  await create({ project: "zeta" });
  await create({ project: "zeta" });
  await create({});
  expect((await finish(a1.id)).status).toBe(200);

  expect(await count("")).toBe(6);
  expect(await count("?project=alpha")).toBe(2);
  expect(await count("?project=alpha&status=pending")).toBe(1);
  expect(await count("?project=alpha&status=done")).toBe(1);
  expect(await count("?agent=Codex")).toBe(2);
  expect(await count("?project=alpha&agent=Codex")).toBe(1);
  expect(await count("?project=Alpha")).toBe(0);

  expect(await (await fetch(`${base}/api/facets`)).json()).toEqual({
    projects: [
      { name: "zeta", pending: 2, total: 2 },
      { name: "alpha", pending: 1, total: 2 },
      { name: "beta", pending: 1, total: 1 },
    ],
    agents: [
      { name: "Claude Code", pending: 1, total: 1 },
      { name: "Codex", pending: 1, total: 2 },
    ],
  });
});

test("facets are empty on a fresh home", async () => {
  const { base } = boot();
  expect(await (await fetch(`${base}/api/facets`)).json()).toEqual({ projects: [], agents: [] });
});

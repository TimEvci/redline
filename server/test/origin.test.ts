import { afterAll, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { basename, join } from "node:path";
import { agentFromClientName, agentFromEnv, parseGit, projectFromPath, readGit, resolveOrigin } from "../src/origin.ts";

const root = realpathSync(mkdtempSync(join(tmpdir(), "redline-origin-")));
afterAll(() => rmSync(root, { recursive: true, force: true }));

const sh = (cwd: string, ...args: string[]) => {
  const res = Bun.spawnSync(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", ...args], { cwd });
  if (res.exitCode !== 0) throw new Error(res.stderr.toString());
};

const makeRepo = (name: string) => {
  const dir = join(root, name);
  mkdirSync(dir, { recursive: true });
  sh(dir, "init", "-q", "-b", "main");
  writeFileSync(join(dir, "a.txt"), "a");
  sh(dir, "add", ".");
  sh(dir, "commit", "-q", "-m", "init");
  return dir;
};

test("parseGit drops a detached HEAD and empty output", () => {
  expect(parseGit("/x/app\n", "main\n")).toEqual({ root: "/x/app", branch: "main" });
  expect(parseGit("/x/app", "HEAD")).toEqual({ root: "/x/app" });
  expect(parseGit(null, null)).toEqual({});
});

test("projectFromPath keeps only the last segment", () => {
  expect(projectFromPath("/a/b/app")).toBe("app");
  expect(projectFromPath("/")).toBeUndefined();
});

test("a repo gives its top folder name and branch, even from a subfolder", () => {
  const repo = makeRepo("my-app");
  mkdirSync(join(repo, "src/deep"), { recursive: true });
  const info = readGit(join(repo, "src/deep"));
  expect(info.root).toBe(repo);
  expect(info.branch).toBe("main");
  const origin = resolveOrigin({ cwd: join(repo, "src/deep"), env: {} });
  expect(origin).toEqual({ project: "my-app", branch: "main" });
  expect(JSON.stringify(origin)).not.toContain(root);
});

test("a detached HEAD omits the branch", () => {
  const repo = makeRepo("detached");
  sh(repo, "checkout", "-q", "--detach");
  expect(resolveOrigin({ cwd: repo, env: {} })).toEqual({ project: "detached" });
});

test("outside a repo the project is the folder name", () => {
  const dir = join(root, "plain-folder");
  mkdirSync(dir);
  expect(readGit(dir)).toEqual({});
  expect(resolveOrigin({ cwd: dir, env: {} })).toEqual({ project: basename(dir) });
});

test("agent detection prefers REDLINE_AGENT, then known tools", () => {
  expect(agentFromEnv({ REDLINE_AGENT: " Mine ", CLAUDECODE: "1" })).toBe("Mine");
  expect(agentFromEnv({ CLAUDECODE: "1" })).toBe("Claude Code");
  expect(agentFromEnv({ GEMINI_CLI: "1" })).toBe("Gemini CLI");
  expect(agentFromEnv({ CURSOR_AGENT: "1" })).toBe("Cursor");
  expect(agentFromEnv({ CODEX_THREAD_ID: "abc" })).toBe("Codex");
  expect(agentFromEnv({ CLAUDECODE: "0" })).toBeUndefined();
  expect(agentFromEnv({})).toBeUndefined();
});

test("MCP client names map to display names, else stay raw", () => {
  expect(agentFromClientName("claude-code")).toBe("Claude Code");
  expect(agentFromClientName("cursor-vscode")).toBe("Cursor");
  expect(agentFromClientName("some-client")).toBe("some-client");
  expect(agentFromClientName(undefined)).toBeUndefined();
});

test("link only comes from REDLINE_LINK, and overrides win", () => {
  const dir = join(root, "plain-folder");
  mkdirSync(dir, { recursive: true });
  expect(resolveOrigin({ cwd: dir, env: { REDLINE_LINK: "claude://session/1" } }).link).toBe("claude://session/1");
  expect(resolveOrigin({ cwd: dir, env: { REDLINE_LINK: "not a url" } }).link).toBeUndefined();
  const merged = resolveOrigin({
    cwd: dir,
    env: { REDLINE_AGENT: "A" },
    overrides: { project: "P", agent: "B" },
  });
  expect(merged).toEqual({ project: "P", agent: "B" });
});

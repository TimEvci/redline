import { afterAll, expect, test } from "bun:test";
import { mkdtempSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import { withEnvFile } from "../src/envfile.ts";
import { createDeviceStore } from "../src/push.ts";

const root = mkdtempSync(join(tmpdir(), "redline-modes-"));
afterAll(() => rmSync(root, { recursive: true, force: true }));

const mode = (path: string) => statSync(path).mode & 0o777;

test("server start makes the home private and devices.json owner-only", () => {
  const home = join(root, "home");
  const server = startServer({ home, port: 0, host: "127.0.0.1", basePath: "/redline" });
  server.stop(true);
  expect(mode(home)).toBe(0o700);
  createDeviceStore(home).upsert({ token: "a".repeat(64), environment: "sandbox" });
  expect(mode(join(home, "devices.json"))).toBe(0o600);
});

test("env file readable by others warns on stderr", () => {
  const home = join(root, "envhome");
  startServer({ home, port: 0, host: "127.0.0.1", basePath: "/redline" }).stop(true);
  const file = join(home, "env");
  writeFileSync(file, "A=1\n", { mode: 0o644 });
  const lines: string[] = [];
  const original = console.error;
  console.error = (...args: unknown[]) => void lines.push(args.join(" "));
  try {
    withEnvFile({ REDLINE_HOME: home });
  } finally {
    console.error = original;
  }
  expect(lines.join("\n")).toContain("readable by other users");
});

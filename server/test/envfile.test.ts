import { afterAll, expect, test } from "bun:test";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { loadConfig } from "../src/config.ts";
import { parseEnvFile } from "../src/envfile.ts";

const home = mkdtempSync(join(tmpdir(), "redline-env-"));
afterAll(() => rmSync(home, { recursive: true, force: true }));

test("parseEnvFile skips comments and blanks, unquotes, expands home", () => {
  const out = parseEnvFile(
    [
      "# note",
      "",
      "A=1",
      'B="two words"',
      "C='x'",
      "export D=4",
      "E=$HOME/keys/k.p8",
      "F=~/k",
      "G=a~b",
      "bad line",
    ].join("\n"),
    "/h",
  );
  expect(out).toEqual({ A: "1", B: "two words", C: "x", D: "4", E: "/h/keys/k.p8", F: "/h/k", G: "a~b" });
});

test("loadConfig reads <home>/env and real env wins", () => {
  writeFileSync(join(home, "env"), "REDLINE_PORT=5001\nREDLINE_BASE_PATH=/redline\nREDLINE_APNS_KEY_ID=K\n");
  const config = loadConfig({ REDLINE_HOME: home, REDLINE_BASE_PATH: "/other" });
  expect(config.port).toBe(5001);
  expect(config.basePath).toBe("/other");
});

test("loadConfig works without an env file", () => {
  const empty = mkdtempSync(join(tmpdir(), "redline-noenv-"));
  expect(loadConfig({ REDLINE_HOME: empty }).port).toBe(4848);
  rmSync(empty, { recursive: true, force: true });
});

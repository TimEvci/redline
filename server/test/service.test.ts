import { expect, test } from "bun:test";
import { join } from "node:path";
import { buildPlist, plistPath, serviceLabel } from "../src/service.ts";

const base = { label: "dev.example.redline", bun: "/opt/bun", cli: "/srv/cli.ts", logPath: "/srv/home/server.log" };

test("plist has program args, only set env vars, and keep-alive", () => {
  const plist = buildPlist({
    ...base,
    env: { REDLINE_HOME: "/srv/home", REDLINE_PORT: "5000", REDLINE_APNS_KEY_ID: "secret" },
  });
  expect(plist).toContain("<string>/opt/bun</string>\n    <string>/srv/cli.ts</string>\n    <string>serve</string>");
  expect(plist).toContain("<key>REDLINE_HOME</key>");
  expect(plist).toContain("<key>REDLINE_PORT</key>");
  expect(plist).not.toContain("REDLINE_BASE_PATH");
  expect(plist).not.toContain("secret");
  expect(plist).toContain("/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin");
  expect(plist).toContain("<key>ThrottleInterval</key>\n  <integer>10</integer>");
  expect(plist).toContain("<key>KeepAlive</key>\n  <true/>");
  expect(plist.match(/<string>\/srv\/home\/server\.log<\/string>/g)?.length).toBe(2);
});

test("plist escapes xml", () => {
  expect(buildPlist({ ...base, env: { REDLINE_BASE_PATH: "/a&b" } })).toContain("/a&amp;b");
});

test("label and path", () => {
  expect(serviceLabel({})).toBe("dev.tevci.redline");
  expect(serviceLabel({ REDLINE_SERVICE_LABEL: "x.y" })).toBe("x.y");
  expect(plistPath("x.y", "/h")).toBe(join("/h", "Library", "LaunchAgents", "x.y.plist"));
});

test("install --dry-run prints the plist and writes nothing", async () => {
  const proc = Bun.spawn(["bun", join(import.meta.dir, "../src/cli.ts"), "service", "install", "--dry-run"], {
    env: { ...process.env, REDLINE_SERVICE_LABEL: "dev.example.dryrun", REDLINE_HOME: "/tmp/redline-dry" },
    stdout: "pipe",
  });
  const out = await new Response(proc.stdout).text();
  expect(await proc.exited).toBe(0);
  expect(out).toContain("<string>dev.example.dryrun</string>");
  expect(out).toContain("<string>serve</string>");
});

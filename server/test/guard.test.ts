import { describe, expect, test } from "bun:test";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import { loadConfig } from "../src/config.ts";
import { guardRequest, hostnameOf, localHosts } from "../src/guard.ts";

const req = (host: string, init: RequestInit & { headers?: Record<string, string> } = {}) =>
  new Request("http://127.0.0.1/api/items", { ...init, headers: { host, ...init.headers } });

describe("guardRequest", () => {
  const allowed = new Set([...localHosts(), "mac.example.ts.net"]);

  test("local and configured hosts pass, with or without a port", () => {
    for (const host of ["localhost:4848", "127.0.0.1", "[::1]:4848", "mac.example.ts.net", "MAC.example.ts.net"]) {
      expect(guardRequest(req(host), allowed)).toBeNull();
    }
  });

  test("an unknown host is refused, which blocks DNS rebinding", async () => {
    const res = guardRequest(req("evil.example.com"), allowed);
    expect(res?.status).toBe(403);
    expect(await res?.json()).toEqual({ error: "unknown host" });
  });

  test("a cross-site write is refused", () => {
    const res = guardRequest(
      req("localhost", {
        method: "POST",
        headers: { "content-type": "application/json", "sec-fetch-site": "cross-site" },
      }),
      allowed,
    );
    expect(res?.status).toBe(403);
  });

  test("a POST without a JSON content type is refused, so simple cross-site forms fail", () => {
    expect(guardRequest(req("localhost", { method: "POST", body: "{}" }), allowed)?.status).toBe(415);
    expect(
      guardRequest(req("localhost", { method: "POST", headers: { "content-type": "text/plain" } }), allowed)?.status,
    ).toBe(415);
    expect(
      guardRequest(
        req("localhost", { method: "POST", headers: { "content-type": "application/json; charset=utf-8" } }),
        allowed,
      ),
    ).toBeNull();
  });

  test("reads need no content type", () => {
    expect(
      guardRequest(req("localhost", { method: "GET", headers: { "sec-fetch-site": "cross-site" } }), allowed),
    ).toBeNull();
  });

  test("hostnameOf strips ports and brackets", () => {
    expect(hostnameOf("[::1]:80")).toBe("::1");
    expect(hostnameOf("Example.COM:443")).toBe("example.com");
    expect(hostnameOf(null)).toBeNull();
  });
});

test("config adds REDLINE_ALLOWED_HOSTS and the REDLINE_PUBLIC_URL host", () => {
  const home = mkdtempSync(join(tmpdir(), "redline-guard-"));
  const config = loadConfig({
    REDLINE_HOME: home,
    REDLINE_ALLOWED_HOSTS: "a.example.com, B.example.com",
    REDLINE_PUBLIC_URL: "https://mac.example.ts.net/redline",
  });
  for (const h of ["localhost", "a.example.com", "b.example.com", "mac.example.ts.net"]) {
    expect(config.allowedHosts.has(h)).toBe(true);
  }
});

test("the server refuses a rebound host and a text/plain POST", async () => {
  const home = mkdtempSync(join(tmpdir(), "redline-guard-"));
  const server = startServer({ home, port: 0, host: "127.0.0.1", basePath: "" });
  const base = `http://127.0.0.1:${server.port}`;
  try {
    expect((await fetch(`${base}/api/items`, { headers: { host: "evil.example.com" } })).status).toBe(403);
    expect((await fetch(`${base}/api/items`, { method: "POST", body: "{}" })).status).toBe(415);
    expect((await fetch(`${base}/api/items`)).status).toBe(200);
  } finally {
    server.stop(true);
  }
});

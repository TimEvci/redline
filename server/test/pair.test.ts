import { expect, test } from "bun:test";
import { discoverUrl, pairLink, qrText } from "../src/pair.ts";

const status = { Self: { DNSName: "mac.example.ts.net." } };
const serve = (handlers: Record<string, { Proxy: string }>, key = "mac.example.ts.net:443") => ({
  TCP: { "443": { HTTPS: true } },
  Web: { [key]: { Handlers: handlers } },
});

test("finds the mount path that proxies to the port", () => {
  const s = serve({
    "/": { Proxy: "http://127.0.0.1:3000" },
    "/ink": { Proxy: "http://127.0.0.1:4747" },
    "/redline": { Proxy: "http://127.0.0.1:4848" },
  });
  expect(discoverUrl(s, status, 4848)).toBe("https://mac.example.ts.net/redline");
});

test("accepts localhost and a root mount", () => {
  expect(discoverUrl(serve({ "/": { Proxy: "http://localhost:4848" } }), status, 4848)).toBe(
    "https://mac.example.ts.net",
  );
});

test("keeps a non-443 port", () => {
  const s = serve({ "/r/": { Proxy: "http://127.0.0.1:4848" } }, "mac.example.ts.net:8443");
  expect(discoverUrl(s, status, 4848)).toBe("https://mac.example.ts.net:8443/r");
});

test("returns null when nothing matches", () => {
  expect(discoverUrl(serve({ "/x": { Proxy: "http://127.0.0.1:4849" } }), status, 4848)).toBeNull();
  expect(discoverUrl({}, status, 4848)).toBeNull();
  expect(discoverUrl(null, status, 4848)).toBeNull();
  expect(discoverUrl(serve({ "/": { Proxy: "http://127.0.0.1:4848" } }), {}, 4848)).toBeNull();
});

test("pairLink percent-encodes the url and the qr renders", async () => {
  const link = pairLink("https://mac.example.ts.net/redline");
  expect(link).toBe("redline://connect?url=https%3A%2F%2Fmac.example.ts.net%2Fredline");
  expect((await qrText(link)).split("\n").length).toBeGreaterThan(10);
});

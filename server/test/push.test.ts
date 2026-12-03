import { afterAll, beforeAll, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createServer, type Http2Server, type ServerHttp2Stream } from "node:http2";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { startServer } from "../src/api.ts";
import { buildJwt, buildPayload } from "../src/push.ts";
import { makePng } from "./fixtures.ts";

const ECDSA = { name: "ECDSA", namedCurve: "P-256" } as const;

const makeKey = async () => {
  const pair = await crypto.subtle.generateKey(ECDSA, true, ["sign", "verify"]);
  const der = Buffer.from(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  const lines =
    der
      .toString("base64")
      .match(/.{1,64}/g)
      ?.join("\n") ?? "";
  return { pem: `-----BEGIN PRIVATE KEY-----\n${lines}\n-----END PRIVATE KEY-----\n`, publicKey: pair.publicKey };
};

const verifyJwt = async (jwt: string, publicKey: CryptoKey) => {
  const [header = "", claims = "", sig = ""] = jwt.split(".");
  const ok = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    publicKey,
    Buffer.from(sig, "base64url"),
    new TextEncoder().encode(`${header}.${claims}`),
  );
  return {
    ok,
    header: JSON.parse(Buffer.from(header, "base64url").toString()),
    claims: JSON.parse(Buffer.from(claims, "base64url").toString()),
  };
};

const GOOD = "a".repeat(64);
const GONE = "b".repeat(64);

type Seen = { path: string; headers: Record<string, string | string[] | undefined>; body: unknown };

test("jwt is ES256 with kid, iss and iat and verifies with the public key", async () => {
  const { pem, publicKey } = await makeKey();
  const jwt = await buildJwt(pem, "KEY1234567", "TEAM123456", 1_700_000_000_000);
  const { ok, header, claims } = await verifyJwt(jwt, publicKey);
  expect(ok).toBe(true);
  expect(header).toEqual({ alg: "ES256", kid: "KEY1234567" });
  expect(claims).toEqual({ iss: "TEAM123456", iat: 1_700_000_000 });
});

test("payload moves the note into the body and shows agent and project", () => {
  const p = buildPayload({
    id: "x",
    title: "T",
    note: "n".repeat(300),
    project: "app",
    agent: "Codex",
    branch: "feat/x",
  });
  expect(p.aps.alert).toEqual({
    title: "Review requested · Codex",
    body: `T — ${"n".repeat(100)}`,
    subtitle: "app · feat/x",
  });
  expect(p).toMatchObject({ itemId: "x", project: "app", agent: "Codex" });
});

test("payload without origin keeps a plain title and no subtitle", () => {
  const p = buildPayload({ id: "x", title: "T" });
  expect(p.aps.alert).toEqual({ title: "Review requested", body: "T" });
  expect(p).not.toHaveProperty("project");
  expect(p).not.toHaveProperty("agent");
  expect(buildPayload({ id: "x", title: "T", project: "app" }).aps.alert.subtitle).toBe("app");
});

test("end to end: a new item pushes to every device and drops a gone device", async () => {
  const { pem, publicKey } = await makeKey();
  const home = mkdtempSync(join(tmpdir(), "redline-push-"));
  const keyPath = join(home, "key.p8");
  writeFileSync(keyPath, pem);

  const seen: Seen[] = [];
  const apns: Http2Server = createServer();
  apns.on("stream", (stream: ServerHttp2Stream, headers) => {
    const chunks: Buffer[] = [];
    stream.on("data", (c: Buffer) => chunks.push(c));
    stream.on("end", () => {
      const path = String(headers[":path"]);
      seen.push({ path, headers, body: JSON.parse(Buffer.concat(chunks).toString()) });
      if (path.endsWith(GONE)) {
        stream.respond({ ":status": 410 });
        stream.end(JSON.stringify({ reason: "Unregistered" }));
      } else {
        stream.respond({ ":status": 200 });
        stream.end();
      }
    });
  });
  await new Promise<void>((r) => apns.listen(0, "127.0.0.1", r));
  const apnsPort = (apns.address() as AddressInfo).port;

  const server = startServer({
    home,
    port: 0,
    host: "127.0.0.1",
    basePath: "",
    apns: {
      keyPath,
      keyId: "KEY1234567",
      teamId: "TEAM123456",
      topic: "dev.example.app",
      host: `http://127.0.0.1:${apnsPort}`,
    },
  });
  const base = `http://127.0.0.1:${server.port}`;
  const post = (path: string, body: unknown) =>
    fetch(`${base}${path}`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(body),
    });

  try {
    expect(((await (await fetch(`${base}/api/health`)).json()) as { push: boolean }).push).toBe(true);
    expect((await post("/api/devices", { token: GOOD, environment: "sandbox", name: "iPad" })).status).toBe(204);
    expect((await post("/api/devices", { token: GOOD, environment: "sandbox", name: "iPad" })).status).toBe(204);
    expect((await post("/api/devices", { token: GONE, environment: "production" })).status).toBe(204);
    expect((await post("/api/devices", { token: "short", environment: "sandbox" })).status).toBe(400);
    expect((await post("/api/devices", { token: GOOD, environment: "mars" })).status).toBe(400);

    const devicesFile = join(home, "devices.json");
    const stored = () => JSON.parse(readFileSync(devicesFile, "utf8")) as { token: string; updatedAt: string }[];
    expect(
      stored()
        .map((d) => d.token)
        .sort(),
    ).toEqual([GOOD, GONE]);
    expect(stored()[0]?.updatedAt).toBeString();

    const created = await post("/api/items", {
      title: "Check the header",
      note: "Look at spacing",
      project: "app",
      agent: "Codex",
      branch: "main",
      image: makePng(10, 10).toString("base64"),
    });
    expect(created.status).toBe(201);
    const item = (await created.json()) as { id: string };

    const deadline = Date.now() + 5000;
    while (seen.length < 2 && Date.now() < deadline) await Bun.sleep(20);
    expect(seen).toHaveLength(2);

    const good = seen.find((s) => s.path === `/3/device/${GOOD}`);
    expect(good).toBeDefined();
    expect(good?.headers).toMatchObject({
      ":method": "POST",
      "apns-topic": "dev.example.app",
      "apns-push-type": "alert",
      "apns-priority": "10",
      "apns-collapse-id": item.id,
    });
    expect(good?.body).toEqual({
      aps: {
        alert: {
          title: "Review requested · Codex",
          body: "Check the header — Look at spacing",
          subtitle: "app · main",
        },
        sound: "default",
        "thread-id": "reviews",
        "mutable-content": 1,
      },
      itemId: item.id,
      project: "app",
      agent: "Codex",
    });
    const auth = String(good?.headers.authorization);
    expect(auth.startsWith("bearer ")).toBe(true);
    const verified = await verifyJwt(auth.slice(7), publicKey);
    expect(verified.ok).toBe(true);
    expect(verified.claims.iss).toBe("TEAM123456");

    while (stored().length > 1 && Date.now() < deadline) await Bun.sleep(20);
    expect(stored().map((d) => d.token)).toEqual([GOOD]);

    expect((await fetch(`${base}/api/devices/${GOOD}`, { method: "DELETE" })).status).toBe(204);
    expect(stored()).toEqual([]);
  } finally {
    server.stop(true);
    apns.close();
    rmSync(home, { recursive: true, force: true });
  }
});

let offHome = "";
let offServer: ReturnType<typeof startServer>;

beforeAll(() => {
  offHome = mkdtempSync(join(tmpdir(), "redline-push-off-"));
  offServer = startServer({ home: offHome, port: 0, host: "127.0.0.1", basePath: "" });
});

afterAll(() => {
  offServer.stop(true);
  rmSync(offHome, { recursive: true, force: true });
});

test("with push off, items still work and health says push is false", async () => {
  const base = `http://127.0.0.1:${offServer.port}`;
  expect(((await (await fetch(`${base}/api/health`)).json()) as { push: boolean }).push).toBe(false);
  await fetch(`${base}/api/devices`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ token: GOOD, environment: "sandbox" }),
  });
  const res = await fetch(`${base}/api/items`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ title: "Hi", image: makePng(10, 10).toString("base64") }),
  });
  expect(res.status).toBe(201);
  expect(existsSync(join(offHome, "devices.json"))).toBe(true);
});

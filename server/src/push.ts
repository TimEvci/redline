import { chmodSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { type ClientHttp2Session, connect } from "node:http2";
import { join } from "node:path";
import { isRecord } from "./types.ts";

export type ApnsConfig = { keyPath: string; keyId: string; teamId: string; topic: string; host?: string };
export type Environment = "sandbox" | "production";
export type Device = { token: string; environment: Environment; name?: string; updatedAt: string };
export type PushItem = {
  id: string;
  title: string;
  note?: string;
  project?: string;
  agent?: string;
  branch?: string;
};
export type DeviceResult = {
  token: string;
  name?: string;
  environment: Environment;
  status: number;
  reason?: string;
};

const TOKEN_RE = /^[0-9a-f]{64,200}$/;
const ORIGINS: Record<Environment, string> = {
  sandbox: "https://api.sandbox.push.apple.com",
  production: "https://api.push.apple.com",
};
const JWT_TTL_MS = 50 * 60 * 1000;
const SESSION_IDLE_MS = 30_000;
const REQUEST_TIMEOUT_MS = 15_000;

export const normalizeToken = (raw: string) => {
  const token = raw.toLowerCase();
  return TOKEN_RE.test(token) ? token : null;
};

export const parseDeviceBody = (v: unknown): { token: string; environment: Environment; name?: string } | null => {
  if (!isRecord(v) || typeof v.token !== "string") return null;
  const token = normalizeToken(v.token);
  if (!token) return null;
  if (v.environment !== "sandbox" && v.environment !== "production") return null;
  if (v.name !== undefined && (typeof v.name !== "string" || v.name.length > 100)) return null;
  return { token, environment: v.environment, ...(v.name ? { name: v.name } : {}) };
};

const isDevice = (v: unknown): v is Device =>
  isRecord(v) &&
  typeof v.token === "string" &&
  (v.environment === "sandbox" || v.environment === "production") &&
  typeof v.updatedAt === "string" &&
  (v.name === undefined || typeof v.name === "string");

export const createDeviceStore = (home: string) => {
  const file = join(home, "devices.json");
  const read = (): Device[] => {
    if (!existsSync(file)) return [];
    const data: unknown = JSON.parse(readFileSync(file, "utf8"));
    return Array.isArray(data) ? data.filter(isDevice) : [];
  };
  const write = (devices: Device[]) => {
    mkdirSync(home, { recursive: true, mode: 0o700 });
    writeFileSync(file, JSON.stringify(devices, null, 2), { mode: 0o600 });
    chmodSync(file, 0o600);
  };
  return {
    list: read,
    upsert(input: { token: string; environment: Environment; name?: string }) {
      const device: Device = { ...input, updatedAt: new Date().toISOString() };
      write([...read().filter((d) => d.token !== input.token), device]);
    },
    remove(token: string) {
      const all = read();
      const rest = all.filter((d) => d.token !== token);
      if (rest.length !== all.length) write(rest);
    },
  };
};

export type DeviceStore = ReturnType<typeof createDeviceStore>;

const b64url = (data: string | Uint8Array) => Buffer.from(data).toString("base64url");

const importKey = (pem: string) => {
  const der = Buffer.from(pem.replace(/-----[A-Z ]+-----/g, "").replace(/\s+/g, ""), "base64");
  return crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
};

export const buildJwt = async (pem: string, keyId: string, teamId: string, nowMs = Date.now()) => {
  const header = b64url(JSON.stringify({ alg: "ES256", kid: keyId }));
  const claims = b64url(JSON.stringify({ iss: teamId, iat: Math.floor(nowMs / 1000) }));
  const signingInput = `${header}.${claims}`;
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    await importKey(pem),
    new TextEncoder().encode(signingInput),
  );
  return `${signingInput}.${b64url(new Uint8Array(signature))}`;
};

const NOTE_PREVIEW = 100;

export const buildPayload = (item: PushItem) => {
  const where = item.project ? `${item.project}${item.branch ? ` · ${item.branch}` : ""}` : item.branch;
  return {
    aps: {
      alert: {
        title: item.agent ? `Review requested · ${item.agent}` : "Review requested",
        body: item.note ? `${item.title} — ${item.note.slice(0, NOTE_PREVIEW)}` : item.title,
        ...(where ? { subtitle: where } : {}),
      },
      sound: "default",
      "thread-id": "reviews",
      "mutable-content": 1,
    },
    itemId: item.id,
    ...(item.project ? { project: item.project } : {}),
    ...(item.agent ? { agent: item.agent } : {}),
  };
};

type ApnsResponse = { status: number; reason?: string };

const messageOf = (e: unknown) => (e instanceof Error ? e.message : String(e));

export const createPusher = (config: ApnsConfig, devices: DeviceStore) => {
  const sessions = new Map<string, ClientHttp2Session>();
  let cached: { jwt: string; at: number } | null = null;

  const jwt = async () => {
    if (cached && Date.now() - cached.at < JWT_TTL_MS) return cached.jwt;
    const token = await buildJwt(readFileSync(config.keyPath, "utf8"), config.keyId, config.teamId);
    cached = { jwt: token, at: Date.now() };
    return token;
  };

  const sessionFor = (origin: string) => {
    const existing = sessions.get(origin);
    if (existing && !existing.closed && !existing.destroyed) return existing;
    const session = connect(origin);
    const drop = () => {
      if (sessions.get(origin) === session) sessions.delete(origin);
    };
    session.on("error", drop);
    session.on("close", drop);
    session.setTimeout(SESSION_IDLE_MS, () => session.close());
    session.unref();
    sessions.set(origin, session);
    return session;
  };

  const send = (origin: string, token: string, headers: Record<string, string>, body: string) =>
    new Promise<ApnsResponse>((resolve, reject) => {
      const req = sessionFor(origin).request({ ":method": "POST", ":path": `/3/device/${token}`, ...headers });
      let status = 0;
      let text = "";
      req.setTimeout(REQUEST_TIMEOUT_MS, () => req.close());
      req.setEncoding("utf8");
      req.on("response", (h) => {
        status = Number(h[":status"] ?? 0);
      });
      req.on("data", (chunk: string) => {
        text += chunk;
      });
      req.on("error", reject);
      req.on("close", () => {
        if (status === 0) return reject(new Error("no response from APNs"));
        try {
          const parsed: unknown = text ? JSON.parse(text) : null;
          const reason = isRecord(parsed) && typeof parsed.reason === "string" ? parsed.reason : undefined;
          resolve({ status, ...(reason ? { reason } : {}) });
        } catch {
          resolve({ status });
        }
      });
      req.end(body);
    });

  const notifyOne = async (device: Device, item: PushItem): Promise<DeviceResult> => {
    const base = {
      token: device.token,
      environment: device.environment,
      ...(device.name ? { name: device.name } : {}),
    };
    try {
      const res = await send(
        config.host ?? ORIGINS[device.environment],
        device.token,
        {
          authorization: `bearer ${await jwt()}`,
          "apns-topic": config.topic,
          "apns-push-type": "alert",
          "apns-priority": "10",
          "apns-collapse-id": item.id,
          "content-type": "application/json",
        },
        JSON.stringify(buildPayload(item)),
      );
      if (res.status === 410 || (res.status === 400 && res.reason === "BadDeviceToken")) devices.remove(device.token);
      return { ...base, ...res };
    } catch (e) {
      return { ...base, status: 0, reason: messageOf(e) };
    }
  };

  return {
    async notify(item: PushItem): Promise<DeviceResult[]> {
      try {
        return await Promise.all(devices.list().map((d) => notifyOne(d, item)));
      } catch (e) {
        console.error("push failed:", messageOf(e));
        return [];
      }
    },
    close() {
      for (const s of sessions.values()) s.close();
      sessions.clear();
    },
  };
};

export type Pusher = ReturnType<typeof createPusher>;

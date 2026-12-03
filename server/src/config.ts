import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { withEnvFile } from "./envfile.ts";
import { hostnameOf, localHosts } from "./guard.ts";
import type { ApnsConfig } from "./push.ts";

export type Config = {
  home: string;
  port: number;
  host: string;
  basePath: string;
  url: string;
  apns?: ApnsConfig;
  allowedHosts: Set<string>;
};

const normalizeBase = (p: string) => {
  const trimmed = p.trim().replace(/\/+$/, "");
  if (trimmed === "") return "";
  return trimmed.startsWith("/") ? trimmed : `/${trimmed}`;
};

export const loadConfig = (source: Record<string, string | undefined> = process.env): Config => {
  const env = withEnvFile(source);
  const port = Number(env.REDLINE_PORT ?? 4848);
  const host = env.REDLINE_HOST ?? "127.0.0.1";
  const { REDLINE_APNS_KEY_PATH: keyPath, REDLINE_APNS_KEY_ID: keyId, REDLINE_APNS_TEAM_ID: teamId } = env;
  const apns: ApnsConfig | undefined =
    keyPath && keyId && teamId
      ? {
          keyPath: resolve(keyPath),
          keyId,
          teamId,
          topic: env.REDLINE_APNS_TOPIC || "dev.tevci.redline",
          ...(env.REDLINE_APNS_HOST ? { host: env.REDLINE_APNS_HOST } : {}),
        }
      : undefined;
  const allowedHosts = localHosts();
  for (const h of (env.REDLINE_ALLOWED_HOSTS ?? "").split(",")) if (h.trim()) allowedHosts.add(h.trim().toLowerCase());
  const publicHost = env.REDLINE_PUBLIC_URL ? hostnameOf(URL.parse(env.REDLINE_PUBLIC_URL)?.host ?? null) : null;
  if (publicHost) allowedHosts.add(publicHost);
  return {
    allowedHosts,
    ...(apns ? { apns } : {}),
    home: resolve(env.REDLINE_HOME ?? join(homedir(), ".redline")),
    port,
    host,
    basePath: normalizeBase(env.REDLINE_BASE_PATH ?? ""),
    url: (env.REDLINE_URL ?? `http://127.0.0.1:${port}`).replace(/\/+$/, ""),
  };
};

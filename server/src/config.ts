import { homedir } from "node:os";
import { join, resolve } from "node:path";

export type Config = { home: string; port: number; host: string; basePath: string; url: string };

const normalizeBase = (p: string) => {
  const trimmed = p.trim().replace(/\/+$/, "");
  if (trimmed === "") return "";
  return trimmed.startsWith("/") ? trimmed : `/${trimmed}`;
};

export const loadConfig = (env: Record<string, string | undefined> = process.env): Config => {
  const port = Number(env.REDLINE_PORT ?? 4848);
  const host = env.REDLINE_HOST ?? "127.0.0.1";
  return {
    home: resolve(env.REDLINE_HOME ?? join(homedir(), ".redline")),
    port,
    host,
    basePath: normalizeBase(env.REDLINE_BASE_PATH ?? ""),
    url: (env.REDLINE_URL ?? `http://127.0.0.1:${port}`).replace(/\/+$/, ""),
  };
};

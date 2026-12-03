import { existsSync } from "node:fs";
import QRCode from "qrcode";
import { isRecord } from "./types.ts";

export const TAILSCALE_APP_BINARY = "/Applications/Tailscale.app/Contents/MacOS/Tailscale";

export const serveHint = (port: number) =>
  `tailscale serve --bg --https=443 --set-path /redline http://127.0.0.1:${port}`;

const proxyPort = (proxy: string) => {
  const m = proxy.match(/^https?:\/\/(?:127\.0\.0\.1|localhost|\[::1\]):(\d+)(?:\/|$)/);
  return m ? Number(m[1]) : null;
};

export const discoverUrl = (serveStatus: unknown, status: unknown, port: number): string | null => {
  if (!isRecord(serveStatus) || !isRecord(status) || !isRecord(status.Self)) return null;
  const dns = status.Self.DNSName;
  if (typeof dns !== "string" || dns === "") return null;
  const host = dns.replace(/\.$/, "");
  const web = serveStatus.Web;
  if (!isRecord(web)) return null;
  for (const [hostPort, site] of Object.entries(web)) {
    if (!isRecord(site) || !isRecord(site.Handlers)) continue;
    const sitePort = hostPort.match(/:(\d+)$/)?.[1];
    const authority = sitePort && sitePort !== "443" ? `${host}:${sitePort}` : host;
    for (const [path, handler] of Object.entries(site.Handlers)) {
      if (!isRecord(handler) || typeof handler.Proxy !== "string") continue;
      if (proxyPort(handler.Proxy) !== port) continue;
      return `https://${authority}${path === "/" ? "" : path.replace(/\/+$/, "")}`;
    }
  }
  return null;
};

export const pairLink = (url: string) => `redline://connect?url=${encodeURIComponent(url)}`;

export const qrText = (text: string) => QRCode.toString(text, { type: "terminal", small: true });

export const findTailscale = () =>
  Bun.which("tailscale") ?? (existsSync(TAILSCALE_APP_BINARY) ? TAILSCALE_APP_BINARY : null);

const tailscaleJson = async (bin: string, args: string[]): Promise<unknown> => {
  const proc = Bun.spawn([bin, ...args], { stdout: "pipe", stderr: "ignore" });
  const text = await new Response(proc.stdout).text();
  if ((await proc.exited) !== 0) return null;
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
};

export const discoverFromTailscale = async (port: number): Promise<string | null> => {
  const bin = findTailscale();
  if (!bin) return null;
  const [serve, status] = await Promise.all([
    tailscaleJson(bin, ["serve", "status", "--json"]),
    tailscaleJson(bin, ["status", "--json"]),
  ]);
  return discoverUrl(serve, status, port);
};

export const checkHealth = async (url: string): Promise<boolean> => {
  try {
    const res = await fetch(`${url.replace(/\/+$/, "")}/api/health`, { signal: AbortSignal.timeout(5000) });
    return res.ok;
  } catch {
    return false;
  }
};

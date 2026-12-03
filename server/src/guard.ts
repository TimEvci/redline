const LOCAL_HOSTS = ["localhost", "127.0.0.1", "::1"];
const WRITE_METHODS = new Set(["POST", "PUT", "PATCH", "DELETE"]);

export const localHosts = () => new Set(LOCAL_HOSTS);

export const hostnameOf = (hostHeader: string | null) => {
  if (!hostHeader) return null;
  try {
    return new URL(`http://${hostHeader}`).hostname.replace(/^\[|\]$/g, "").toLowerCase();
  } catch {
    return null;
  }
};

const deny = (error: string, status: number) => Response.json({ error }, { status });

export const guardRequest = (req: Request, allowedHosts: ReadonlySet<string>): Response | null => {
  const host = hostnameOf(req.headers.get("host"));
  if (!host || !allowedHosts.has(host)) return deny("unknown host", 403);
  if (!WRITE_METHODS.has(req.method)) return null;
  if (req.headers.get("sec-fetch-site") === "cross-site") return deny("cross-site request", 403);
  if (req.method === "POST" && !(req.headers.get("content-type") ?? "").toLowerCase().startsWith("application/json"))
    return deny("content-type must be application/json", 415);
  return null;
};

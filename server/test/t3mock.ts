import { createHash, createHmac, randomBytes } from "node:crypto";

// Why: this mock follows the public T3 Code contract at pingdotgg/t3code@54795a9af05d5ac01742f124503e6d0e29efd837
// (docs/user/outside-agents.md, apps/server/src/mcp/toolkits/attachment, apps/server/src/auth/McpOAuth.ts,
// packages/contracts/src/orchestratorMcp.ts). It proves Redline's client matches that reading, not that T3 accepts it.
export const T3_SHA = "54795a9af05d5ac01742f124503e6d0e29efd837";

type Json = null | boolean | number | string | Json[] | { [key: string]: Json };
type JsonObject = { [key: string]: Json };

export type MockItem = {
  position: number;
  itemId: string;
  runId: string | null;
  messageId: string | null;
  type: "user_message" | "assistant_message";
  text: string;
  attachments: string[];
};

type MockThread = {
  threadId: string;
  projectId: string;
  title: string;
  archived: boolean;
  waitingForInput: boolean;
  items: MockItem[];
};
type Pending = {
  attachmentId: string;
  name: string;
  mimeType: string;
  sizeBytes: number;
  owner: string;
  sha256?: string;
};
type Run = { runId: string; threadId: string; waits: number };

const IMAGE_MIME = new Set(["image/gif", "image/jpeg", "image/png", "image/webp"]);
const MAX_IMAGE_BYTES = 10 * 1024 * 1024;
const LOOPBACK = new Set(["localhost", "127.0.0.1", "[::1]"]);
const b64url = (b: Buffer) => b.toString("base64url");

export type Responder = (input: { thread: MockThread; message: string; uploads: Pending[] }) => string;

export const createT3Mock = (options: {
  responder: Responder;
  maxChars?: number;
  waitDelayMs?: number;
  port?: number;
  projects?: { id: string; title: string }[];
}) => {
  const key = randomBytes(32);
  const sign = (payload: string) => b64url(createHmac("sha256", key).update(payload).digest());
  const tokens = new Map<string, string>();
  const codes = new Map<string, { clientId: string; redirectUri: string; challenge: string; used: boolean }>();
  const sessions = new Map<string, string>();
  const pending = new Map<string, Pending>();
  const runs = new Map<string, Run>();
  const threads = new Map<string, MockThread>();
  const projects = options.projects ?? [{ id: "proj-trail", title: "Trail guide" }];
  const log: { tool: string; args: Json }[] = [];
  const faults: {
    dropSendReplyFor: Set<string>;
    expireSessionBeforeSendTo: Set<string>;
    failReads: Map<string, number>;
    waitingFor: string | null;
    failWaitFor: string | null;
    rejectSendFor: string | null;
  } = {
    dropSendReplyFor: new Set(),
    expireSessionBeforeSendTo: new Set(),
    failReads: new Map(),
    waitingFor: null,
    failWaitFor: null,
    rejectSendFor: null,
  };
  let counter = 0;
  const id = (prefix: string) => `${prefix}-${++counter}`;
  let origin = "";

  const addThread = (title: string, assistantText?: string, projectId = projects[0]?.id ?? "proj-trail") => {
    const thread: MockThread = {
      threadId: id("thread"),
      projectId,
      title,
      archived: false,
      waitingForInput: false,
      items: [],
    };
    if (assistantText) addItem(thread, "assistant_message", assistantText, null, null);
    threads.set(thread.threadId, thread);
    return thread;
  };
  const addItem = (
    thread: MockThread,
    type: MockItem["type"],
    text: string,
    runId: string | null,
    messageId: string | null,
    attachments: string[] = [],
  ) => {
    const item = { position: thread.items.length, itemId: id("item"), runId, messageId, type, text, attachments };
    thread.items.push(item);
    return item;
  };

  const failures: string[] = [];
  // Why: T3's ToolFailures.ts says a failed call's MCP result keeps the message and drops the code.
  const failure = (code: string, message: string) => {
    failures.push(code);
    return { content: [{ type: "text", text: message }], isError: true };
  };
  const ok = (value: JsonObject) => ({
    content: [{ type: "text", text: JSON.stringify(value) }],
    structuredContent: value,
  });

  const timeline = (thread: MockThread, item: MockItem, offset: number, maxChars: number): JsonObject => {
    const text = item.text.slice(offset, offset + maxChars);
    const truncated = item.text.length > offset + maxChars;
    return {
      position: item.position,
      visibility: "local",
      sourceThreadId: thread.threadId,
      itemId: item.itemId,
      runId: item.runId,
      messageId: item.messageId,
      createdBy: item.type === "user_message" ? "agent" : null,
      creationSource: item.type === "user_message" ? "mcp" : null,
      type: item.type,
      status: "completed",
      title: null,
      text,
      textTruncated: truncated,
      ...(truncated ? { nextTextOffset: offset + maxChars } : {}),
      updatedAt: new Date(0).toISOString(),
    };
  };

  type ToolResult = JsonObject | ReturnType<typeof failure>;
  const tools: Record<string, (args: JsonObject, owner: string) => ToolResult | Promise<ToolResult>> = {
    t3_project_list: () => ok({ projects, nextCursor: null }),
    t3_thread_list: (args) => {
      if (typeof args.projectId !== "string" && args.allProjects !== true) {
        return failure("invalid_request", "Pass projectId or allProjects outside a thread.");
      }
      const list = [...threads.values()].filter((t) => args.allProjects === true || t.projectId === args.projectId);
      return ok({
        projectId: typeof args.projectId === "string" ? args.projectId : null,
        currentThreadId: null,
        threads: list.map((t) => ({
          threadId: t.threadId,
          projectId: t.projectId,
          title: t.title,
          status: t.waitingForInput ? "waiting" : "idle",
          model: "gpt-5.5",
          link: `t3://thread/${t.threadId}`,
          ...(t.waitingForInput ? { waitingForInput: true } : {}),
        })),
        nextCursor: null,
        total: list.length,
      });
    },
    t3_attachment_prepare_upload: (args, owner) => {
      const upload = args.upload as JsonObject | undefined;
      const name = upload?.name;
      const mimeType = upload?.mimeType;
      const sizeBytes = upload?.sizeBytes;
      if (
        typeof name !== "string" ||
        typeof mimeType !== "string" ||
        typeof sizeBytes !== "number" ||
        (upload?.type !== undefined && upload.type !== "image") ||
        !IMAGE_MIME.has(mimeType) ||
        sizeBytes < 1 ||
        sizeBytes > MAX_IMAGE_BYTES
      ) {
        return failure("invalid_request", "Invalid upload input.");
      }
      const attachmentId = id("pending");
      const expiresAt = Date.now() + 600_000;
      const payload = b64url(Buffer.from(JSON.stringify({ attachmentId, name, mimeType, sizeBytes, expiresAt })));
      const relativeUrl = `/api/attachments/upload/${payload}.${sign(payload)}`;
      pending.set(attachmentId, { attachmentId, name, mimeType, sizeBytes, owner });
      return ok({ attachmentId, relativeUrl, expiresAt, uploadUrl: `${origin}${relativeUrl}` });
    },
    t3_thread_send_attachments: (args, owner) => {
      const thread = typeof args.threadId === "string" ? threads.get(args.threadId) : undefined;
      if (!thread) return failure("not_found", "Thread not found.");
      if (thread.archived) return failure("invalid_request", "Unarchive the target thread before sending attachments.");
      const list = Array.isArray(args.attachments) ? (args.attachments as JsonObject[]) : [];
      if (list.length < 1 || list.length > 8) return failure("invalid_request", "Send 1 to 8 attachments.");
      const message = typeof args.message === "string" ? args.message : "";
      if (message.length > 120000) return failure("invalid_request", "Message too long.");
      const uploads: Pending[] = [];
      for (const a of list) {
        const p = typeof a.id === "string" ? pending.get(a.id) : undefined;
        if ("source" in a) return failure("invalid_request", "source is not accepted from MCP callers.");
        if (!p || p.owner !== owner || !p.sha256) {
          return failure(
            "invalid_request",
            "Attachments must be pending uploads or already belong to the target thread.",
          );
        }
        if (a.type !== "image" || a.name !== p.name || a.mimeType !== p.mimeType || a.sizeBytes !== p.sizeBytes) {
          return failure("orchestration_error", "Attachment does not match its upload.");
        }
        uploads.push(p);
      }
      for (const p of uploads) pending.delete(p.attachmentId);
      const runId = id("run");
      const messageId = id("message");
      addItem(
        thread,
        "user_message",
        message,
        runId,
        messageId,
        uploads.map((u) => u.attachmentId),
      );
      runs.set(runId, { runId, threadId: thread.threadId, waits: 0 });
      addItem(thread, "assistant_message", options.responder({ thread, message, uploads }), runId, id("message"));
      return ok({ threadId: thread.threadId, messageId, runId, status: "queued" });
    },
    t3_thread_wait: async (args) => {
      const run = typeof args.runId === "string" ? runs.get(args.runId) : undefined;
      if (!run || run.threadId !== args.threadId) return failure("not_found", "Run not found.");
      if (faults.failWaitFor === run.threadId) {
        faults.failWaitFor = null;
        return failure("unavailable", "The wait was interrupted.");
      }
      if (faults.waitingFor === run.threadId) {
        return ok({ threadId: run.threadId, runId: run.runId, status: "waiting", timedOut: false });
      }
      if (options.waitDelayMs) await Bun.sleep(options.waitDelayMs);
      run.waits += 1;
      const done = run.waits > 1;
      return ok({ threadId: run.threadId, runId: run.runId, status: done ? "completed" : "running", timedOut: !done });
    },
    t3_thread_read: (args) => {
      const thread = typeof args.threadId === "string" ? threads.get(args.threadId) : undefined;
      if (!thread) return failure("not_found", "Thread not found.");
      const maxChars = Math.min(Number(args.maxCharsPerItem ?? options.maxChars ?? 20000), 20000);
      const base = {
        thread: {
          threadId: thread.threadId,
          projectId: thread.projectId,
          title: thread.title,
          archived: thread.archived,
        },
        recentRuns: [],
      };
      if (typeof args.itemId === "string") {
        const item = thread.items.find((i) => i.itemId === args.itemId);
        if (!item) return failure("not_found", "Item not found.");
        const page = [timeline(thread, item, Number(args.textOffset ?? 0), maxChars)];
        return ok({ ...base, items: page, nextPosition: null, hasMore: false, earlierPosition: null });
      }
      const limit = Math.min(Number(args.limit ?? 20), 100);
      const before = typeof args.beforePosition === "number" ? args.beforePosition : Number.POSITIVE_INFINITY;
      const older = thread.items.filter((i) => i.position < before).reverse();
      const page = older.slice(0, limit);
      const last = page[page.length - 1];
      return ok({
        ...base,
        items: page.map((i) => timeline(thread, i, 0, maxChars)),
        nextPosition: null,
        hasMore: false,
        earlierPosition: older.length > limit && last ? last.position : null,
      });
    },
  };

  const metadataUrl = () => `${origin}/.well-known/oauth-protected-resource/mcp`;
  const challenge = () => ({
    status: 401,
    headers: { "www-authenticate": `Bearer resource_metadata="${metadataUrl()}"` },
  });

  const parseRedirect = (value: string) => {
    if (value.includes("#")) return undefined;
    try {
      const url = new URL(value);
      const allowed = url.protocol === "https:" || (url.protocol === "http:" && LOOPBACK.has(url.hostname));
      return allowed && !url.username && !url.password ? url : undefined;
    } catch {
      return undefined;
    }
  };
  const redirectMatches = (registered: string, presented: string) => {
    const a = parseRedirect(registered);
    const b = parseRedirect(presented);
    if (!a || !b) return false;
    if (a.protocol === "https:" || b.protocol === "https:") return a.href === b.href;
    return a.hostname === b.hostname && a.pathname === b.pathname && a.search === b.search;
  };
  const clientFrom = (clientId: string) => {
    const [payload, sig] = clientId.split(".");
    if (!payload || sig !== sign(payload)) return undefined;
    return JSON.parse(Buffer.from(payload, "base64url").toString()) as { n: string; r: string[] };
  };

  const handleMcp = async (req: Request) => {
    const auth = req.headers.get("authorization") ?? "";
    const owner = auth.startsWith("Bearer ") ? tokens.get(auth.slice(7)) : undefined;
    if (!owner) return Response.json({ error: "invalid_mcp_credential" }, challenge());
    const body = (await req.json()) as JsonObject;
    if (body.method === "initialize") {
      const sessionId = id("session");
      sessions.set(sessionId, owner);
      return Response.json(
        {
          jsonrpc: "2.0",
          id: body.id ?? null,
          result: {
            protocolVersion: "2025-06-18",
            capabilities: { tools: {} },
            serverInfo: { name: "t3-mock", version: T3_SHA },
          },
        },
        { headers: { "mcp-session-id": sessionId } },
      );
    }
    const sessionId = req.headers.get("mcp-session-id") ?? "";
    if (sessions.get(sessionId) !== owner) return new Response("unknown session", { status: 404 });
    if (req.headers.get("mcp-protocol-version") !== "2025-06-18") return new Response("protocol", { status: 400 });
    if (body.id === undefined) return new Response(null, { status: 202 });
    if (body.method !== "tools/call") {
      return Response.json({ jsonrpc: "2.0", id: body.id, error: { code: -32601, message: "method not found" } });
    }
    const params = body.params as JsonObject;
    const name = String(params.name);
    const args = (params.arguments ?? {}) as JsonObject;
    if (name === "t3_thread_send_attachments" && faults.expireSessionBeforeSendTo.delete(String(args.threadId))) {
      sessions.delete(sessionId);
      return new Response("unknown session", { status: 404 });
    }
    if (name === "t3_thread_send_attachments" && faults.rejectSendFor === args.threadId) {
      faults.rejectSendFor = null;
      return new Response("gateway refused", { status: 502 });
    }
    log.push({ tool: name, args });
    const readFailures = name === "t3_thread_read" ? (faults.failReads.get(String(args.threadId)) ?? 0) : 0;
    if (readFailures > 0) {
      faults.failReads.set(String(args.threadId), readFailures - 1);
      return new Response("read failed", { status: 503 });
    }
    const tool = tools[name];
    const result = tool ? await tool(args, owner) : failure("not_found", `Unknown tool ${name}`);
    if (name === "t3_thread_send_attachments" && faults.dropSendReplyFor.delete(String(args.threadId))) {
      return new Response("gateway lost the reply", { status: 502 });
    }
    const frame = `event: message\ndata: ${JSON.stringify({ jsonrpc: "2.0", id: body.id, result })}\n\n`;
    return new Response(frame, { headers: { "content-type": "text/event-stream" } });
  };

  const handleUpload = async (req: Request, token: string) => {
    const [payload, sig] = token.split(".");
    if (!payload || sig !== sign(payload)) return new Response("Not Found", { status: 404 });
    const claims = JSON.parse(Buffer.from(payload, "base64url").toString()) as Pending & { expiresAt: number };
    const length = req.headers.get("content-length");
    if (length !== null && Number(length) !== claims.sizeBytes) {
      return new Response("Content-Length must match the upload size.", { status: 400 });
    }
    const bytes = Buffer.from(await req.arrayBuffer());
    if (bytes.length !== claims.sizeBytes) {
      return new Response(`Body was ${bytes.length} bytes, expected ${claims.sizeBytes}.`, { status: 400 });
    }
    const p = pending.get(claims.attachmentId);
    if (!p || claims.expiresAt < Date.now()) return new Response("Not Found", { status: 404 });
    p.sha256 = createHash("sha256").update(bytes).digest("hex");
    return new Response(null, { status: 204 });
  };

  const handleOAuth = async (req: Request, url: URL) => {
    if (url.pathname === "/.well-known/oauth-protected-resource/mcp") {
      return Response.json({
        resource: `${origin}/mcp`,
        authorization_servers: [origin],
        bearer_methods_supported: ["header"],
      });
    }
    if (url.pathname === "/.well-known/oauth-authorization-server") {
      return Response.json({
        issuer: origin,
        authorization_endpoint: `${origin}/oauth/mcp/authorize`,
        token_endpoint: `${origin}/oauth/mcp/token`,
        registration_endpoint: `${origin}/oauth/mcp/register`,
        revocation_endpoint: `${origin}/oauth/mcp/revoke`,
        response_types_supported: ["code"],
        grant_types_supported: ["authorization_code"],
        code_challenge_methods_supported: ["S256"],
        token_endpoint_auth_methods_supported: ["none"],
        authorization_response_iss_parameter_supported: true,
      });
    }
    if (url.pathname === "/oauth/mcp/register" && req.method === "POST") {
      const meta = (await req.json()) as { client_name?: string; redirect_uris?: string[] };
      const uris = meta.redirect_uris ?? [];
      if (uris.length === 0 || !uris.every((u) => parseRedirect(u))) {
        return Response.json({ error: "invalid_redirect_uri" }, { status: 400 });
      }
      const payload = b64url(Buffer.from(JSON.stringify({ n: meta.client_name ?? "client", r: uris })));
      const clientId = `${payload}.${sign(payload)}`;
      return Response.json(
        {
          client_id: clientId,
          client_name: meta.client_name ?? "client",
          redirect_uris: uris,
          grant_types: ["authorization_code"],
          response_types: ["code"],
          token_endpoint_auth_method: "none",
        },
        { status: 201 },
      );
    }
    if (url.pathname === "/oauth/mcp/authorize") {
      const q = url.searchParams;
      const client = clientFrom(q.get("client_id") ?? "");
      const redirectUri = q.get("redirect_uri") ?? "";
      if (!client?.r.some((r) => redirectMatches(r, redirectUri))) {
        return new Response("unverified client or redirect", { status: 400 });
      }
      const back = new URL(redirectUri);
      const challengeValue = q.get("code_challenge") ?? "";
      if (q.get("code_challenge_method") !== "S256" || !/^[A-Za-z0-9_-]{43}$/.test(challengeValue)) {
        back.searchParams.set("error", "invalid_request");
      } else {
        const code = b64url(randomBytes(24));
        codes.set(code, { clientId: q.get("client_id") ?? "", redirectUri, challenge: challengeValue, used: false });
        back.searchParams.set("code", code);
      }
      const state = q.get("state");
      if (state) back.searchParams.set("state", state);
      back.searchParams.set("iss", origin);
      return new Response(null, { status: 302, headers: { location: back.toString() } });
    }
    if (url.pathname === "/oauth/mcp/token" && req.method === "POST") {
      const form = new URLSearchParams(await req.text());
      const pendingCode = codes.get(form.get("code") ?? "");
      const verifier = form.get("code_verifier") ?? "";
      const expected = pendingCode ? b64url(createHash("sha256").update(verifier).digest()) : "";
      if (
        form.get("grant_type") !== "authorization_code" ||
        !pendingCode ||
        pendingCode.used ||
        pendingCode.clientId !== form.get("client_id") ||
        pendingCode.redirectUri !== form.get("redirect_uri") ||
        !/^[A-Za-z0-9\-._~]{43,128}$/.test(verifier) ||
        expected !== pendingCode.challenge
      ) {
        return Response.json({ error: "invalid_grant" }, { status: 400 });
      }
      pendingCode.used = true;
      const token = b64url(randomBytes(24));
      tokens.set(token, id("client"));
      return Response.json({
        access_token: token,
        token_type: "Bearer",
        expires_in: 30 * 86400,
        scope: "orchestration:read orchestration:operate",
      });
    }
    return undefined;
  };

  const server = Bun.serve({
    port: options.port ?? 0,
    hostname: "127.0.0.1",
    fetch: async (req) => {
      const url = new URL(req.url);
      if (url.pathname === "/mcp" && req.method === "POST") return handleMcp(req);
      if (url.pathname.startsWith("/api/attachments/upload/") && req.method === "POST") {
        return handleUpload(req, url.pathname.slice("/api/attachments/upload/".length));
      }
      return (await handleOAuth(req, url)) ?? new Response("Not Found", { status: 404 });
    },
  });
  origin = `http://127.0.0.1:${server.port}`;

  return {
    server,
    origin,
    threads,
    addThread,
    addItem,
    log,
    faults,
    failures,
    pending,
    stop: () => server.stop(true),
  };
};

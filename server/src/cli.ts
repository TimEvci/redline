#!/usr/bin/env bun
import { mkdir, rm } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { chromium } from "playwright-core";
import pkg from "../../package.json" with { type: "json" };
import { startServer } from "./api.ts";
import { createClient } from "./client.ts";
import { loadConfig } from "./config.ts";
import { resolveOrigin } from "./origin.ts";
import { checkHealth, discoverFromTailscale, findTailscale, pairLink, qrText, serveHint } from "./pair.ts";
import { createDeviceStore, createPusher } from "./push.ts";
import { bootout, bootstrap, buildPlist, isLoaded, plistPath, serviceLabel } from "./service.ts";
import { formatPlan, formatStep, planSetup, type Runner, runSetup } from "./setup.ts";

const USAGE = `redline ${pkg.version}

Usage:
  redline serve
  redline request <image|file.md> [--title T] [--note N] [--timeout SECONDS] [--out DIR] [ORIGIN]
  redline request --url <url> [--width W] [--title T] [--note N] [--timeout SECONDS] [--out DIR] [ORIGIN]
  redline list [--json]
  redline push-test [--title T]
  redline pair [--json]
  redline setup [--yes] [--json] [--dry-run]
  redline service install [--dry-run] | uninstall | status
  redline mcp
  redline --help | --version

ORIGIN is [--project P] [--agent A] [--branch B] [--link URL]. They override values found from git and the environment.

Env file: <REDLINE_HOME>/env (KEY=VALUE lines; real env wins)
Env: REDLINE_HOME, REDLINE_PUBLIC_URL, REDLINE_SERVICE_LABEL, REDLINE_PORT, REDLINE_HOST, REDLINE_BASE_PATH, REDLINE_URL, REDLINE_APNS_KEY_PATH, REDLINE_APNS_KEY_ID, REDLINE_APNS_TEAM_ID, REDLINE_APNS_TOPIC, REDLINE_AGENT, REDLINE_LINK`;

const config = loadConfig();

const flag = (args: string[], name: string) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};

const die = (message: string, code = 1): never => {
  console.error(message);
  process.exit(code);
};

const client = createClient(config);

const run = async <T>(work: Promise<T>) => work.catch((e: unknown) => die(e instanceof Error ? e.message : String(e)));

const serve = async () => {
  const server = startServer(config);
  if (!config.apns) console.log("push: off (set REDLINE_APNS_*)");
  console.log(`redline listening on http://${server.hostname}:${server.port}${config.basePath}`);
  const tailnet = await discoverFromTailscale(config.port).catch(() => null);
  const tailnetHost = tailnet ? URL.parse(tailnet)?.hostname : undefined;
  if (tailnetHost) config.allowedHosts.add(tailnetHost.toLowerCase());
  console.log(`allowed hosts: ${[...config.allowedHosts].join(", ")}`);
};

const request = async (args: string[]) => {
  const url = flag(args, "--url");
  const imagePath = args[0];
  const hasImage = imagePath !== undefined && !imagePath.startsWith("--");
  const isMarkdown = hasImage && /\.(md|markdown)$/i.test(imagePath);
  if (url && hasImage) return die("Give a file path or --url, not both.");
  if (!url && !hasImage) return die("Usage: redline request <image|file.md> | --url <url> [--title T] [--note N]");
  const width = flag(args, "--width");
  if (url && width !== undefined && !(Number(width) > 0)) return die("--width must be a positive number");
  const timeout = Number(flag(args, "--timeout") ?? 3600);
  if (!Number.isFinite(timeout) || timeout <= 0) return die("--timeout must be a positive number");

  const title = flag(args, "--title");
  const note = flag(args, "--note");
  const overrides = Object.fromEntries(
    (["project", "agent", "branch", "link"] as const).flatMap((k) => {
      const v = flag(args, `--${k}`);
      return v === undefined ? [] : [[k, v]];
    }),
  );
  const origin = resolveOrigin({ cwd: process.cwd(), env: process.env, overrides });
  const item = await run(
    client.createReview({
      ...(url ? { url } : isMarkdown ? { markdownPath: imagePath } : { imagePath }),
      ...(width !== undefined ? { width: Number(width) } : {}),
      ...(title !== undefined ? { title } : {}),
      ...(note !== undefined ? { note } : {}),
      ...origin,
    }),
  );
  console.error(`id: ${item.id}`);

  const done = await run(client.waitForReview(item.id, { timeoutS: timeout }));
  if (!done) return die(`Timed out after ${timeout}s waiting for ${item.id}.`, 2);
  const out = flag(args, "--out") ?? client.itemDir(item.id);
  const files = await run(client.downloadReview(item.id, done, out));
  console.log(
    JSON.stringify({
      id: item.id,
      title: done.title,
      annotated: files.annotated,
      review: files.review,
      strokes: done.review.strokes.length,
      marks: done.review.marks.length,
      speech: done.review.speech.length,
    }),
  );
};

const list = async (args: string[]) => {
  const items = await run(client.listItems());
  if (args.includes("--json")) console.log(JSON.stringify(items, null, 2));
  else for (const i of items) console.log(`${i.id}  ${i.status}  ${i.title}  ${i.project ?? "-"}  ${i.agent ?? "-"}`);
};

const pushTest = async (args: string[]) => {
  if (!config.apns) return die("push is off. Set REDLINE_APNS_KEY_PATH, REDLINE_APNS_KEY_ID and REDLINE_APNS_TEAM_ID.");
  const devices = createDeviceStore(config.home);
  if (devices.list().length === 0) return die("No devices registered. Open the app and allow notifications first.");
  const pusher = createPusher(config.apns, devices);
  const results = await pusher.notify({ id: "test", title: flag(args, "--title") ?? "Test notification" });
  pusher.close();
  for (const r of results)
    console.log(`${r.name ?? r.token.slice(0, 8)}  ${r.environment}  ${r.status}  ${r.reason ?? "ok"}`);
  if (results.some((r) => r.status !== 200)) process.exit(1);
};

const pair = async (args: string[]) => {
  const url =
    (process.env.REDLINE_PUBLIC_URL ?? "").trim().replace(/\/+$/, "") || (await discoverFromTailscale(config.port));
  if (!url) {
    return die(`No Tailscale serve path points at port ${config.port}. Run: ${serveHint(config.port)}`);
  }
  const link = pairLink(url);
  const healthy = await checkHealth(url);
  if (args.includes("--json")) {
    console.log(JSON.stringify({ url, link, healthy }));
    return;
  }
  console.log(await qrText(link));
  console.log(`Link: ${link}`);
  console.log(`URL:  ${url}`);
  if (!healthy) console.error(`Warning: ${url}/api/health did not answer. Check \`redline service status\`.`);
};

const servicePlist = () =>
  buildPlist({
    label: serviceLabel(process.env),
    bun: process.execPath,
    cli: resolve(import.meta.dir, "cli.ts"),
    logPath: join(config.home, "server.log"),
    env: process.env,
  });

const installService = async () => {
  const label = serviceLabel(process.env);
  const path = plistPath(label);
  await mkdir(dirname(path), { recursive: true });
  await mkdir(config.home, { recursive: true });
  await Bun.write(path, servicePlist());
  await bootstrap(label, path);
  for (let i = 0; i < 20 && !(await checkHealth(config.url)); i++) await Bun.sleep(500);
};

const exec = async (cmd: string[]) => (await Bun.spawn(cmd, { stdout: "ignore", stderr: "inherit" }).exited) === 0;

const publicUrl = async () =>
  (process.env.REDLINE_PUBLIC_URL ?? "").trim().replace(/\/+$/, "") || (await discoverFromTailscale(config.port));

const hasChromium = async () => {
  try {
    const browser = await chromium.launch({ headless: true });
    await browser.close();
    return true;
  } catch {
    return false;
  }
};

const setup = async (args: string[]) => {
  const json = args.includes("--json");
  const yes = args.includes("--yes");
  const opts = { yes, port: config.port };
  const runner: Runner = {
    probe: async () => ({ tailscale: findTailscale(), chromium: await hasChromium(), url: await publicUrl() }),
    installChromium: () => exec(["bunx", "playwright-core", "install", "chromium-headless-shell"]),
    installService: () =>
      installService().then(
        () => true,
        () => false,
      ),
    serve: () => exec([findTailscale() ?? "tailscale", ...serveHint(config.port).split(" ").slice(1)]),
    discover: publicUrl,
    health: checkHealth,
    confirm: async (question) => {
      if (json || !process.stdin.isTTY) return false;
      return /^y/i.test(prompt(`${question} [y/N]`) ?? "");
    },
  };
  if (args.includes("--dry-run")) {
    const plan = planSetup(await runner.probe(), opts);
    if (json) console.log(JSON.stringify({ dryRun: true, plan }));
    else console.log(formatPlan(plan));
    return;
  }
  const result = await runSetup(runner, opts, json ? undefined : (s) => console.log(formatStep(s)));
  if (json) console.log(JSON.stringify(result));
  else if (result.link) {
    console.log(await qrText(result.link));
    console.log(`Link: ${result.link}`);
  }
  if (!result.ok) process.exit(1);
};

const service = async (args: string[]) => {
  const [sub, ...flags] = args;
  const label = serviceLabel(process.env);
  const path = plistPath(label);
  const status = async () => {
    const loaded = await isLoaded(label);
    const healthy = await checkHealth(config.url);
    console.log(`label:   ${label}`);
    console.log(`loaded:  ${loaded ? "yes" : "no"}`);
    console.log(`health:  ${healthy ? "ok" : "no answer"} (${config.url})`);
    console.log(`port:    ${config.port}`);
    return loaded && healthy;
  };
  if (sub === "install") {
    if (flags.includes("--dry-run")) {
      console.log(servicePlist());
      return;
    }
    await run(installService());
    if (!(await status())) process.exit(1);
  } else if (sub === "uninstall") {
    await bootout(label);
    await rm(path, { force: true });
    console.log(`Removed ${label}`);
  } else if (sub === "status") {
    if (!(await status())) process.exit(1);
  } else die("Usage: redline service install [--dry-run] | uninstall | status");
};

const [cmd, ...rest] = process.argv.slice(2);
if (cmd === "serve") await serve();
else if (cmd === "request") await request(rest);
else if (cmd === "list") await list(rest);
else if (cmd === "push-test") await pushTest(rest);
else if (cmd === "pair") await pair(rest);
else if (cmd === "setup") await setup(rest);
else if (cmd === "service") await service(rest);
else if (cmd === "mcp") await (await import("./mcp.ts")).startMcp(config);
else if (cmd === "--version" || cmd === "-v") console.log(pkg.version);
else if (cmd === undefined || cmd === "--help" || cmd === "-h") console.log(USAGE);
else die(`Unknown command: ${cmd}\n\n${USAGE}`);

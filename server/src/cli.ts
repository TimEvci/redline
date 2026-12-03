#!/usr/bin/env bun
import pkg from "../../package.json" with { type: "json" };
import { startServer } from "./api.ts";
import { createClient } from "./client.ts";
import { loadConfig } from "./config.ts";
import { createDeviceStore, createPusher } from "./push.ts";

const USAGE = `redline ${pkg.version}

Usage:
  redline serve
  redline request <image> [--title T] [--note N] [--timeout SECONDS] [--out DIR]
  redline request --url <url> [--width W] [--title T] [--note N] [--timeout SECONDS] [--out DIR]
  redline list [--json]
  redline push-test [--title T]
  redline mcp
  redline --help | --version

Env: REDLINE_HOME, REDLINE_PORT, REDLINE_HOST, REDLINE_BASE_PATH, REDLINE_URL, REDLINE_APNS_KEY_PATH, REDLINE_APNS_KEY_ID, REDLINE_APNS_TEAM_ID, REDLINE_APNS_TOPIC`;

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

const serve = () => {
  const server = startServer(config);
  if (!config.apns) console.log("push: off (set REDLINE_APNS_*)");
  console.log(`redline listening on http://${server.hostname}:${server.port}${config.basePath}`);
};

const request = async (args: string[]) => {
  const url = flag(args, "--url");
  const imagePath = args[0];
  const hasImage = imagePath !== undefined && !imagePath.startsWith("--");
  if (url && hasImage) return die("Give an image path or --url, not both.");
  if (!url && !hasImage) return die("Usage: redline request <image> | --url <url> [--title T] [--note N]");
  const width = flag(args, "--width");
  if (url && width !== undefined && !(Number(width) > 0)) return die("--width must be a positive number");
  const timeout = Number(flag(args, "--timeout") ?? 3600);
  if (!Number.isFinite(timeout) || timeout <= 0) return die("--timeout must be a positive number");

  const title = flag(args, "--title");
  const note = flag(args, "--note");
  const item = await run(
    client.createReview({
      ...(url ? { url } : { imagePath }),
      ...(width !== undefined ? { width: Number(width) } : {}),
      ...(title !== undefined ? { title } : {}),
      ...(note !== undefined ? { note } : {}),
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
    }),
  );
};

const list = async (args: string[]) => {
  const items = await run(client.listItems());
  if (args.includes("--json")) console.log(JSON.stringify(items, null, 2));
  else for (const i of items) console.log(`${i.id}  ${i.status}  ${i.title}`);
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

const [cmd, ...rest] = process.argv.slice(2);
if (cmd === "serve") serve();
else if (cmd === "request") await request(rest);
else if (cmd === "list") await list(rest);
else if (cmd === "push-test") await pushTest(rest);
else if (cmd === "mcp") await (await import("./mcp.ts")).startMcp(config);
else if (cmd === "--version" || cmd === "-v") console.log(pkg.version);
else if (cmd === undefined || cmd === "--help" || cmd === "-h") console.log(USAGE);
else die(`Unknown command: ${cmd}\n\n${USAGE}`);

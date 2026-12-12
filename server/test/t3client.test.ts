import { afterAll, beforeAll, expect, test } from "bun:test";
import { createHash } from "node:crypto";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { makePng } from "./fixtures.ts";
import { createT3Mock } from "./t3mock.ts";

const ROOT = resolve(import.meta.dir, "../..");
// Why: the client imports CryptoKit and Network, so only macOS can build it; Linux CI skips these tests.
const swiftc = process.platform === "darwin" ? Bun.which("swiftc") : null;
const png = makePng(600, 400);
const pngSha = createHash("sha256").update(png).digest("hex");

const capture = (revision: string, elements: { id: string; text: string; y: number }[]) =>
  `\`\`\`redline-capture\n${JSON.stringify({
    captureId: "trail",
    revision,
    width: 600,
    height: 400,
    scale: 1,
    elements: elements.map((e) => ({
      id: e.id,
      selector: `[data-section="${e.id}"]`,
      role: "region",
      text: e.text,
      x: 40,
      y: e.y,
      w: 520,
      h: 120,
    })),
  })}\n\`\`\``;

const v12 = capture("12", [
  { id: "notes", text: "Trail notes", y: 20 },
  { id: "map", text: "Trail map", y: 160 },
]);
const v13Moved = capture("13", [
  { id: "map", text: "Trail map", y: 20 },
  { id: "notes", text: "Trail notes", y: 160 },
]);
const v13Split = capture("13", [
  { id: "access", text: "Access notes", y: 20 },
  { id: "safety", text: "Safety notes", y: 90 },
  { id: "map", text: "Trail map", y: 160 },
]);

const mock = createT3Mock({
  maxChars: 120,
  responder: ({ message, uploads }) => {
    const nonce = message.split("\n")[0] ?? "";
    const seen = uploads.map((u) => `${u.sizeBytes} bytes sha256 ${u.sha256}`).join(", ");
    const revision = message.includes('Request: Move "Trail map" above "Trail notes".') ? `\n\n${v13Moved}` : "";
    return `Simulated agent reply to ${nonce}. Server stored ${seen}.${revision}`;
  },
});
const current = mock.addThread("Current", `Here is the page.\n\n${v12}`);
const changed = mock.addThread("Changed", `First capture.\n\n${v12}`);
mock.addItem(changed, "assistant_message", `Updated after edits.\n\n${v13Split}`, null, null);
const lossy = mock.addThread("Lossy");
mock.faults.dropSendReplyFor.add(lossy.threadId);
const replaced = mock.addThread("Replaced", `First capture.\n\n${v12}`);
mock.addItem(
  replaced,
  "assistant_message",
  `New page.\n\n${v13Moved.replace('"captureId":"trail"', '"captureId":"trail-2"')}`,
  null,
  null,
);
const expired = mock.addThread("Expired");
mock.faults.expireSessionBeforeSendTo.add(expired.threadId);
const v12Rescaled = v12.replace('"scale":1', '"scale":2');
const rescaled = mock.addThread("Rescaled", `First capture.\n\n${v12}`);
mock.addItem(rescaled, "assistant_message", `Same revision, new scale.\n\n${v12Rescaled}`, null, null);
const asking = mock.addThread("Asking");
asking.waitingForInput = true;
const waiting = mock.addThread("Waiting");
mock.faults.waitingFor = waiting.threadId;
const waitFail = mock.addThread("WaitFail");
mock.faults.failWaitFor = waitFail.threadId;
const unreadable = mock.addThread("Unreadable");
mock.faults.dropSendReplyFor.add(unreadable.threadId);
mock.faults.failReads.set(unreadable.threadId, 1);
const twice = mock.addThread("Twice");
mock.faults.expireSessionBeforeSendTo.add(twice.threadId);
mock.faults.dropSendReplyFor.add(twice.threadId);
const reviewerTwice = mock.addThread("ReviewerTwice");
mock.faults.expireSessionBeforeSendTo.add(reviewerTwice.threadId);
mock.faults.dropSendReplyFor.add(reviewerTwice.threadId);
const gone = mock.addThread("Gone");
mock.faults.rejectSendFor = gone.threadId;

type Report = Record<string, unknown> & {
  mapped: { mapping: string; status: string; reply: string; revision: string };
  imageOnly: { mapping: string; reply: string };
  recovered: { status: string; reply: string };
  expired: { status: string; reply: string };
};
let report: Report | undefined;

beforeAll(async () => {
  if (!swiftc) return;
  const dir = mkdtempSync(join(tmpdir(), "redline-t3-"));
  const pngPath = join(dir, "review.png");
  writeFileSync(pngPath, png);
  const bin = join(dir, "t3proof");
  const sources = [
    "Redline/T3Mcp.swift",
    "Redline/T3OAuth.swift",
    "Redline/T3Review.swift",
    "Redline/T3Delivery.swift",
    "T3Proof/main.swift",
  ];
  const build = Bun.spawnSync([swiftc, "-swift-version", "6", "-o", bin, ...sources.map((s) => join(ROOT, "ios", s))]);
  if (build.exitCode !== 0) throw new Error(build.stderr.toString());
  const run = Bun.spawn([bin, mock.origin, pngPath], { stdout: "pipe", stderr: "pipe" });
  const [out, err] = await Promise.all([new Response(run.stdout).text(), new Response(run.stderr).text()]);
  if ((await run.exited) !== 0) throw new Error(err);
  report = JSON.parse(out) as Report;
}, 240_000);

afterAll(() => mock.stop());

const sends = () => mock.log.filter((l) => l.tool === "t3_thread_send_attachments");
const userMessages = (thread: typeof current) => thread.items.filter((i) => i.type === "user_message");

test.skipIf(!swiftc)("the Swift client signs in with loopback OAuth and PKCE, and asks again on 401", () => {
  expect(report?.error).toBeUndefined();
  expect(report?.unauthorized).toBe(`${mock.origin}/.well-known/oauth-protected-resource/mcp`);
  expect(report?.browserLanded).toBe("/redline/callback");
  expect(report?.tokenScope).toBe("orchestration:read orchestration:operate");
});

test.skipIf(!swiftc)("the Swift client lists authorized projects and their threads", () => {
  expect(report?.projects).toEqual(["Trail guide"]);
  expect(report?.threads).toEqual([
    "Current",
    "Changed",
    "Lossy",
    "Replaced",
    "Expired",
    "Rescaled",
    "Asking",
    "Waiting",
    "WaitFail",
    "Unreadable",
    "Twice",
    "ReviewerTwice",
    "Gone",
  ]);
});

test.skipIf(!swiftc)("a mapped review uploads exact bytes, sends to the same thread and reads the reply", () => {
  expect(report?.mapped.mapping).toBe("mapped");
  expect(report?.mapped.status).toBe("completed");
  expect(report?.mapped.reply).toContain("Simulated agent reply to Redline review nonce-mapped.");
  expect(report?.mapped.reply).toContain(`${png.length} bytes sha256 ${pngSha}`);
  expect(report?.mapped.revision).toBe("13");
  const userMessage = current.items.find((i) => i.type === "user_message" && i.text.includes("nonce-mapped"));
  expect(userMessage?.attachments.length).toBe(1);
  expect(userMessage?.text).toContain('mark m1: "Trail map" id=map selector=[data-section="map"]');
  expect(userMessage?.text).toContain('mark m2: "Trail notes" id=notes selector=[data-section="notes"]');
  expect(userMessage?.text).toContain('Request: Move "Trail map" above "Trail notes".');
  expect(
    sends().filter((s) => String(s.args && (s.args as { message: string }).message).includes("nonce-mapped")),
  ).toHaveLength(1);
});

test.skipIf(!swiftc)(
  "a stale mapping keeps the unchanged target, asks to replace the split one and sends nothing",
  () => {
    expect(report?.stale).toEqual({ kept: ["m1"], replace: ["m2"] });
    expect(changed.items.some((i) => i.type === "user_message")).toBe(false);
  },
);

test.skipIf(!swiftc)("an image without an element map is sent honestly, with no selectors or move claim", () => {
  expect(report?.imageOnly.mapping).toBe("imageOnly");
  const message = current.items.find((i) => i.text.includes("nonce-image"))?.text ?? "";
  expect(message).toContain("Image only.");
  expect(message).not.toContain("selector=");
  expect(message).not.toContain("Request: Move");
});

test.skipIf(!swiftc)("a mapped draft never drops to image-only on its own; the reviewer must choose it", () => {
  expect(report?.wrongSize).toBe("The element map does not match the image size.");
  expect(current.items.some((i) => i.text.includes("nonce-size"))).toBe(false);
  expect(report?.chosenImageOnly).toBe("imageOnly");
  const chosen = replaced.items.find((i) => i.text.includes("nonce-chosen"))?.text ?? "";
  expect(chosen).toContain("Image only.");
  expect(chosen).not.toContain("selector=");
});

test.skipIf(!swiftc)("a newer capture under another id makes every target stale", () => {
  expect(report?.replaced).toEqual({ kept: [], replace: ["m1", "m2"] });
  expect(replaced.items.some((i) => i.text.includes("nonce-replaced"))).toBe(false);
});

test.skipIf(!swiftc)("a lost send reply is resolved from thread history without a second send", () => {
  expect(report?.recovered.status).toBe("unknown");
  expect(report?.recovered.reply).toContain("Redline review nonce-lost");
  expect(userMessages(lossy)).toHaveLength(1);
});

test.skipIf(!swiftc)("a lost session before the send is retried once after the thread shows no send", () => {
  expect(report?.expired.status).toBe("completed");
  expect(report?.expired.reply).toContain("Redline review nonce-expired");
  expect(userMessages(expired)).toHaveLength(1);
});

test.skipIf(!swiftc)("a tool failure surfaces its message instead of an empty result", () => {
  expect(report?.toolFailure).toBe("Pass projectId or allProjects outside a thread.");
});

test.skipIf(!swiftc)("sign-in ends with an error when the browser fails or the reviewer cancels", () => {
  expect(report?.abortThrow).toBe("BrowserFailed()");
  expect(report?.abortCancel).toBe("CancellationError()");
});

test.skipIf(!swiftc)("the same capture revision with a new size or scale is stale for every target", () => {
  expect(report?.rescaled).toEqual({ kept: [], replace: ["m1", "m2"] });
  expect(userMessages(rescaled)).toHaveLength(0);
});

test.skipIf(!swiftc)("a thread that waits on a question is marked blocked in the picker", () => {
  expect(report?.askingBlocked).toBe(true);
  expect(report?.currentBlocked).toBe(false);
});

test.skipIf(!swiftc)("a run that waits for input ends the wait at once and says so", () => {
  expect(report?.waitingPhase).toBe("needsInput");
  expect(
    mock.log.filter(
      (l) => l.tool === "t3_thread_wait" && (l.args as { threadId: string }).threadId === waiting.threadId,
    ),
  ).toHaveLength(1);
  expect(userMessages(waiting)).toHaveLength(1);
});

test.skipIf(!swiftc)("a failed reply wait keeps the send, blocks a second send and can wait again", () => {
  expect(report?.waitFail).toEqual({ first: "stopped", canSend: false, after: "replied" });
  expect(userMessages(waitFail)).toHaveLength(1);
});

test.skipIf(!swiftc)("a lost reply with an unreadable thread is uncertain, then resolves without a second send", () => {
  expect(report?.unreadable).toEqual({ first: "uncertain", canSend: false, after: "replied" });
  expect(userMessages(unreadable)).toHaveLength(1);
});

test.skipIf(!swiftc)("a retry after a lost session that loses its reply too is uncertain, not failed", () => {
  expect(report?.twice).toBe("uncertain");
  expect(userMessages(twice)).toHaveLength(1);
});

test.skipIf(!swiftc)("the reviewer reports a lost reply on the retry after a lost session as uncertain", () => {
  expect(report?.reviewerTwice).toBe("uncertain");
  expect(userMessages(reviewerTwice)).toHaveLength(1);
});

test.skipIf(!swiftc)("the destination is fixed while preparing the image and released if preparation stops", () => {
  expect(report?.reserved).toBe(true);
  expect(report?.released).toBe(true);
});

test.skipIf(!swiftc)("the destination is fixed from upload through any retry", () => {
  expect(report?.boundAtUpload).toBe(true);
  expect(report?.refusedRedirect).toBe(true);
  expect(userMessages(changed).some((i) => i.text.includes("nonce-gone"))).toBe(false);
});

test.skipIf(!swiftc)("a refused send that is not a lost session is never retried on its own", () => {
  expect(report?.gone).toEqual({ first: "uncertain", after: "failed", canSend: true, resent: "replied" });
  expect(userMessages(gone)).toHaveLength(1);
  expect(sends().filter((s) => (s.args as { threadId: string }).threadId === gone.threadId)).toHaveLength(1);
});

test.skipIf(!swiftc)("every pending upload was claimed by a send, except the one the refused send left", () => {
  expect([...mock.pending.values()].map((p) => p.owner)).toHaveLength(1);
});

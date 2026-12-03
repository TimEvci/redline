import { pairLink } from "./pair.ts";

export const TAILSCALE_URL = "https://tailscale.com/download";

export type Facts = { tailscale: string | null; chromium: boolean; url: string | null };

export type Runner = {
  probe(): Promise<Facts>;
  installChromium(): Promise<boolean>;
  installService(): Promise<boolean>;
  serve(): Promise<boolean>;
  discover(): Promise<string | null>;
  health(url: string): Promise<boolean>;
  confirm(question: string): Promise<boolean>;
};

export type Action = "run" | "ask" | "skip" | "fail";
export type PlanItem = { name: string; action: Action; detail: string };
export type StepResult = { name: string; ok: boolean; detail: string };
export type SetupResult = { ok: boolean; steps: StepResult[]; url: string | null; link: string | null };

export const planSetup = (facts: Facts, opts: { yes: boolean; port: number }): PlanItem[] => {
  const optional = opts.yes ? "run" : "ask";
  return [
    facts.tailscale
      ? { name: "tailscale", action: "skip", detail: "found" }
      : { name: "tailscale", action: "fail", detail: `not found. Get it at ${TAILSCALE_URL}` },
    facts.chromium
      ? { name: "chromium", action: "skip", detail: "found" }
      : { name: "chromium", action: optional, detail: "install chromium-headless-shell for capture" },
    { name: "service", action: "run", detail: "install the launchd service" },
    facts.url
      ? { name: "serve", action: "skip", detail: facts.url }
      : { name: "serve", action: optional, detail: `tailscale serve /redline to port ${opts.port}` },
    { name: "health", action: "run", detail: "check the public URL" },
    { name: "pair", action: "run", detail: "print the pairing link" },
  ];
};

export const formatPlan = (plan: PlanItem[]) =>
  plan.map((p) => `${p.action.padEnd(4)}  ${p.name}: ${p.detail}`).join("\n");

export const formatStep = (s: StepResult) => `${s.ok ? "✓" : "✗"} ${s.name}: ${s.detail}`;

export const runSetup = async (
  runner: Runner,
  opts: { yes: boolean; port: number },
  onStep: (s: StepResult) => void = () => {},
): Promise<SetupResult> => {
  const steps: StepResult[] = [];
  const record = (name: string, ok: boolean, detail: string) => {
    const s = { name, ok, detail };
    steps.push(s);
    onStep(s);
    return ok;
  };
  const stop = (): SetupResult => ({ ok: false, steps, url: null, link: null });
  const facts = await runner.probe();
  const plan = planSetup(facts, opts);
  const gate = async (item: PlanItem, work: () => Promise<boolean>, done: string) => {
    if (item.action === "skip") return record(item.name, true, item.detail);
    if (item.action === "ask" && !(await runner.confirm(`${item.detail}?`)))
      return record(item.name, false, "skipped. Run again with --yes");
    const ok = await work();
    return record(item.name, ok, ok ? done : "failed");
  };
  const [tailscale, chromium, service, serve, health] = plan;
  if (!tailscale || !chromium || !service || !serve || !health) return stop();

  if (tailscale.action === "fail") {
    record(tailscale.name, false, tailscale.detail);
    return stop();
  }
  record(tailscale.name, true, tailscale.detail);
  if (!(await gate(chromium, () => runner.installChromium(), "installed"))) return stop();
  if (!(await gate(service, () => runner.installService(), "installed"))) return stop();

  let url = facts.url;
  if (!url) {
    if (!(await gate(serve, () => runner.serve(), "path added"))) return stop();
    url = await runner.discover();
    if (!url) {
      record("serve", false, "no serve path found after setup");
      return stop();
    }
  } else record(serve.name, true, serve.detail);

  if (!record(health.name, await runner.health(url), url)) return stop();
  const link = pairLink(url);
  record("pair", true, link);
  return { ok: true, steps, url, link };
};

import { expect, test } from "bun:test";
import { type Facts, formatPlan, planSetup, type Runner, runSetup } from "../src/setup.ts";

const url = "https://mac.example.ts.net/redline";
const ready: Facts = { tailscale: "/bin/tailscale", chromium: true, url };

const fakeRunner = (facts: Facts, over: Partial<Runner> = {}) => {
  const calls: string[] = [];
  let current = facts.url;
  const runner: Runner = {
    probe: async () => facts,
    installChromium: async () => {
      calls.push("chromium");
      return true;
    },
    installService: async () => {
      calls.push("service");
      return true;
    },
    serve: async () => {
      calls.push("serve");
      current = url;
      return true;
    },
    discover: async () => current,
    health: async () => {
      calls.push("health");
      return true;
    },
    confirm: async (q) => {
      calls.push(`ask:${q}`);
      return true;
    },
    ...over,
  };
  return { runner, calls };
};

test("plan skips what exists and asks for the rest unless --yes", () => {
  const facts: Facts = { tailscale: "/bin/tailscale", chromium: false, url: null };
  const asks = planSetup(facts, { yes: false, port: 4848 });
  expect(asks.map((p) => p.action)).toEqual(["skip", "ask", "run", "ask", "run", "run"]);
  const yes = planSetup(facts, { yes: true, port: 4848 });
  expect(yes.map((p) => p.action)).toEqual(["skip", "run", "run", "run", "run", "run"]);
  expect(formatPlan(yes)).toContain("tailscale serve /redline to port 4848");
});

test("missing Tailscale fails with the download link and runs nothing", async () => {
  const { runner, calls } = fakeRunner({ ...ready, tailscale: null });
  const result = await runSetup(runner, { yes: true, port: 4848 });
  expect(result.ok).toBe(false);
  expect(result.steps[0]?.detail).toContain("https://tailscale.com/download");
  expect(calls).toEqual([]);
});

test("a ready Mac runs the service, checks health and returns the link", async () => {
  const { runner, calls } = fakeRunner(ready);
  const lines: string[] = [];
  const result = await runSetup(runner, { yes: false, port: 4848 }, (s) => lines.push(`${s.name}:${s.ok}`));
  expect(calls).toEqual(["service", "health"]);
  expect(result.ok).toBe(true);
  expect(result.url).toBe(url);
  expect(result.link).toBe(`redline://connect?url=${encodeURIComponent(url)}`);
  expect(result.steps.map((s) => s.name)).toEqual(["tailscale", "chromium", "service", "serve", "health", "pair"]);
  expect(lines).toHaveLength(6);
});

test("--yes installs chromium and adds the serve path without asking", async () => {
  const { runner, calls } = fakeRunner({ tailscale: "/bin/tailscale", chromium: false, url: null });
  const result = await runSetup(runner, { yes: true, port: 4848 });
  expect(calls).toEqual(["chromium", "service", "serve", "health"]);
  expect(result.ok).toBe(true);
});

test("declining a prompt stops with a skipped step", async () => {
  const { runner, calls } = fakeRunner(
    { tailscale: "/bin/tailscale", chromium: false, url: null },
    { confirm: async () => false },
  );
  const result = await runSetup(runner, { yes: false, port: 4848 });
  expect(result.ok).toBe(false);
  expect(result.steps.at(-1)?.detail).toContain("--yes");
  expect(calls).toEqual([]);
});

test("a failed health check stops before pairing", async () => {
  const { runner } = fakeRunner(ready, { health: async () => false });
  const result = await runSetup(runner, { yes: true, port: 4848 });
  expect(result.ok).toBe(false);
  expect(result.link).toBeNull();
  expect(result.steps.at(-1)?.name).toBe("health");
});

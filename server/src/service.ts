import { homedir } from "node:os";
import { join } from "node:path";

export const DEFAULT_LABEL = "dev.tevci.redline";
const SERVICE_PATH = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin";
const PASSED_ENV = ["REDLINE_HOME", "REDLINE_PORT", "REDLINE_BASE_PATH"] as const;

export type PlistOptions = {
  label: string;
  bun: string;
  cli: string;
  logPath: string;
  env: Record<string, string | undefined>;
};

const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

export const serviceLabel = (env: Record<string, string | undefined>) => env.REDLINE_SERVICE_LABEL || DEFAULT_LABEL;

export const plistPath = (label: string, home: string = homedir()) =>
  join(home, "Library", "LaunchAgents", `${label}.plist`);

export const buildPlist = ({ label, bun, cli, logPath, env }: PlistOptions) => {
  const vars: [string, string][] = [];
  for (const key of PASSED_ENV) {
    const value = env[key];
    if (value) vars.push([key, value]);
  }
  vars.push(["PATH", SERVICE_PATH]);
  const strings = (items: string[]) => items.map((i) => `    <string>${esc(i)}</string>`).join("\n");
  const entries = vars.map(([k, v]) => `    <key>${esc(k)}</key>\n    <string>${esc(v)}</string>`).join("\n");
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${esc(label)}</string>
  <key>ProgramArguments</key>
  <array>
${strings([bun, cli, "serve"])}
  </array>
  <key>EnvironmentVariables</key>
  <dict>
${entries}
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>10</integer>
  <key>StandardOutPath</key>
  <string>${esc(logPath)}</string>
  <key>StandardErrorPath</key>
  <string>${esc(logPath)}</string>
</dict>
</plist>
`;
};

const launchctl = async (args: string[]) => {
  const proc = Bun.spawn(["launchctl", ...args], { stdout: "pipe", stderr: "pipe" });
  const [stdout, stderr] = await Promise.all([new Response(proc.stdout).text(), new Response(proc.stderr).text()]);
  return { code: await proc.exited, stdout, stderr };
};

const domain = () => `gui/${process.getuid?.() ?? 501}`;

export const isLoaded = async (label: string) => (await launchctl(["print", `${domain()}/${label}`])).code === 0;

export const bootstrap = async (label: string, plist: string) => {
  await launchctl(["bootout", `${domain()}/${label}`]);
  const r = await launchctl(["bootstrap", domain(), plist]);
  if (r.code !== 0) throw new Error(`launchctl bootstrap failed: ${r.stderr.trim() || r.code}`);
};

export const bootout = async (label: string) => (await launchctl(["bootout", `${domain()}/${label}`])).code === 0;

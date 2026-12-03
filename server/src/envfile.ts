import { existsSync, readFileSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";

const unquote = (raw: string) => {
  const v = raw.trim();
  const q = v[0];
  if ((q === '"' || q === "'") && v.length >= 2 && v.endsWith(q)) return v.slice(1, -1);
  return v;
};

const expand = (value: string, home: string) => value.replace(/^~(?=\/|$)/, home).replace(/\$\{HOME\}|\$HOME\b/g, home);

export const parseEnvFile = (text: string, home: string = homedir()): Record<string, string> => {
  const out: Record<string, string> = {};
  for (const line of text.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (trimmed === "" || trimmed.startsWith("#")) continue;
    const eq = trimmed.indexOf("=");
    if (eq <= 0) continue;
    const key = trimmed
      .slice(0, eq)
      .replace(/^export\s+/, "")
      .trim();
    if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(key)) continue;
    out[key] = expand(unquote(trimmed.slice(eq + 1)), home);
  }
  return out;
};

export const redlineHome = (env: Record<string, string | undefined>) =>
  resolve(env.REDLINE_HOME ?? join(homedir(), ".redline"));

export const withEnvFile = (env: Record<string, string | undefined>): Record<string, string | undefined> => {
  const file = join(redlineHome(env), "env");
  if (!existsSync(file)) return env;
  if (statSync(file).mode & 0o077) {
    console.error(`redline: ${file} is readable by other users. Run: chmod 600 ${file}`);
  }
  return { ...parseEnvFile(readFileSync(file, "utf8")), ...env };
};

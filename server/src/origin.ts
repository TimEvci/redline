import { basename } from "node:path";
import { AGENT_MAX, BRANCH_MAX, isValidLink, LINK_MAX, type Origin, PROJECT_MAX } from "./types.ts";

type Env = Record<string, string | undefined>;

const AGENT_ENV: readonly (readonly [key: string, label: string, expected?: string])[] = [
  ["CLAUDECODE", "Claude Code", "1"],
  ["GEMINI_CLI", "Gemini CLI", "1"],
  ["CURSOR_AGENT", "Cursor"],
  ["CODEX_THREAD_ID", "Codex"],
];

const MCP_CLIENTS: Record<string, string> = {
  "claude-code": "Claude Code",
  "cursor-vscode": "Cursor",
};

const fit = (value: string | undefined, max: number) => {
  const trimmed = value?.trim();
  return trimmed && trimmed.length <= max ? trimmed : undefined;
};

export const agentFromEnv = (env: Env) => {
  const named = fit(env.REDLINE_AGENT, AGENT_MAX);
  if (named) return named;
  for (const [key, label, expected] of AGENT_ENV) {
    const value = env[key];
    if (expected === undefined ? value : value === expected) return label;
  }
  return undefined;
};

export const agentFromClientName = (name: string | undefined) => {
  const trimmed = name?.trim();
  if (!trimmed) return undefined;
  return fit(MCP_CLIENTS[trimmed.toLowerCase()] ?? trimmed, AGENT_MAX);
};

export const projectFromPath = (path: string) => fit(basename(path), PROJECT_MAX);

export type GitInfo = { root?: string; branch?: string };

export const parseGit = (rootOut: string | null, branchOut: string | null): GitInfo => {
  const root = rootOut?.trim();
  const branch = branchOut?.trim();
  return {
    ...(root ? { root } : {}),
    ...(branch && branch !== "HEAD" ? { branch } : {}),
  };
};

const git = (cwd: string, args: string[]) => {
  try {
    const res = Bun.spawnSync(["git", ...args], { cwd, stdout: "pipe", stderr: "ignore" });
    return res.exitCode === 0 ? res.stdout.toString() : null;
  } catch {
    return null;
  }
};

export const readGit = (cwd: string) =>
  parseGit(git(cwd, ["rev-parse", "--show-toplevel"]), git(cwd, ["rev-parse", "--abbrev-ref", "HEAD"]));

export type OriginInput = { cwd: string; env: Env; agent?: string; overrides?: Origin };

export const resolveOrigin = ({ cwd, env, agent, overrides = {} }: OriginInput): Origin => {
  const info = readGit(cwd);
  const project = projectFromPath(info.root ?? cwd);
  const found = agent ?? agentFromEnv(env);
  const branch = fit(info.branch, BRANCH_MAX);
  const rawLink = fit(env.REDLINE_LINK, LINK_MAX);
  const link = rawLink && isValidLink(rawLink) ? rawLink : undefined;
  return {
    ...(project ? { project } : {}),
    ...(found ? { agent: found } : {}),
    ...(branch ? { branch } : {}),
    ...(link ? { link } : {}),
    ...overrides,
  };
};

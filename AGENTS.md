# Redline

Redline lets a coding agent ask a human for a review. The agent posts an image, the human draws on it with Apple Pencil, and the agent gets the annotated image and stroke data back.

## Layout

- `server/src/`: Bun + TypeScript server (`api.ts`, `store.ts`, `types.ts`, `config.ts`, `capture.ts` for Playwright URL capture with an element map, `marks.ts` for stroke-to-element matching), the HTTP client (`client.ts`, shared by the CLI and MCP), the MCP server (`mcp.ts`, run with `redline mcp`) and the CLI (`cli.ts`).
- `server/test/`: tests.
- `ios/`: the iPad and iPhone app.
- `docs/`: plan and decisions.

## Check

Run `bun run check`. It runs typecheck, lint and tests. All three must pass.

## Rules

- No personal data in commits: no IPs, hostnames, team ids, emails, or absolute home paths.
- No `any`. No code comments except a rare "why".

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

## Push

- `push.ts` sends APNs alerts when an item is created. It turns on when `REDLINE_APNS_KEY_PATH`, `REDLINE_APNS_KEY_ID` and `REDLINE_APNS_TEAM_ID` are set. `REDLINE_APNS_TOPIC` defaults to `dev.tevci.redline`.
- Devices live in `<home>/devices.json` (`POST /api/devices`, `DELETE /api/devices/:token`). APNs answers 410 or `BadDeviceToken` remove the device.
- `redline push-test [--title T]` sends a test push to every registered device.
- `REDLINE_APNS_HOST` points the client at a fake server in tests only.

# Redline

Redline lets a coding agent ask a human for a review. The agent posts an image, the human draws on it with Apple Pencil, and the agent gets the annotated image and stroke data back.

## Layout

- `server/src/`: Bun + TypeScript.
  - `api.ts`, `store.ts`, `types.ts`, `config.ts`, `envfile.ts`: HTTP API, file storage, types, env config.
  - `capture.ts`: Playwright URL capture with an element map. `marks.ts`: stroke-to-element matching. `speech.ts`: attaches spoken notes to marks. `origin.ts`: fills project, agent and branch for a request.
  - `client.ts`: HTTP client shared by the CLI and MCP. `cli.ts`: the CLI. `mcp.ts`: the MCP server (`redline mcp`).
  - `push.ts`: APNs and the device store. `pair.ts`: pairing link, QR and Tailscale discovery. `service.ts`: launchd service.
- `server/test/`: tests.
- `ios/`: the SwiftUI and PencilKit app. `project.yml` is the XcodeGen source.
- `design/icon/`, `design/hero/`: scripts that render the app icon and the README hero image.
- `docs/`: `architecture.md`, `decisions.md`, `images/`, and `launch/` (blog, social and video drafts).
- `.agents/skills/redline/`: the agent skill.
- `.github/workflows/check.yml`: CI runs `bun run check`.

## Check

Run `bun run check`. It runs typecheck, lint and tests. All three must pass.

## Rules

- No personal data in commits: no IPs, hostnames, team ids, emails, or absolute home paths.
- No `any`. No code comments except a rare "why".

## Push

- `push.ts` sends APNs alerts when an item is created. It turns on when `REDLINE_APNS_KEY_PATH`, `REDLINE_APNS_KEY_ID` and `REDLINE_APNS_TEAM_ID` are set. `REDLINE_APNS_TOPIC` defaults to `dev.tevci.redline`.
- Devices live in `<home>/devices.json` (`POST /api/devices`, `DELETE /api/devices/:token`). APNs answers 410 or `BadDeviceToken` remove the device.
- `redline push-test [--title T]` sends a test push to every registered device.
- The `RedlineNotifications` service extension attaches the item thumbnail to the push. The app shares the server URL with it through the App Group `group.dev.tevci.redline`.
- `REDLINE_APNS_HOST` points the client at a fake server in tests only.

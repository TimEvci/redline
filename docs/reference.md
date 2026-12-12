# Redline reference

Details that the [README](../README.md) leaves out.

## Project, agent, branch and link

Each review carries a project, an agent, a branch and a link, so the app can filter. Redline fills them in. It never sends a full path.

- Project: the folder name of the git repo in the current directory. Without a repo, the folder name.
- Branch: the current git branch. Left out for a detached HEAD or outside a repo.
- Agent: `REDLINE_AGENT`, else detected from `CLAUDECODE=1`, `GEMINI_CLI=1`, `CURSOR_AGENT` or `CODEX_THREAD_ID`. For MCP, the client name from the handshake.
- Link: only from `REDLINE_LINK`, or the `--link` flag.

Override any of them with `--project`, `--agent`, `--branch` and `--link` on `redline request`. `redline list` shows the project and agent. `GET /api/items` takes `?project=` and `?agent=`. `GET /api/facets` returns the projects and agents with their pending and total counts.

## Marks convention

- Red means change this.
- A cross means remove this.
- An arrow means move this.
- Write on the page when words help. The agent reads your handwriting.
- Tap a mark to see its words. The agent receives the feedback in the order you draw and talk.
- Talk while drawing to attach your words to a mark.
- Speech away from ink becomes a separate voice note.
- Legacy: older app versions had a right margin for notes with circled numbers. The server still reads those as "margin" marks.

Tap Record or double-tap a supported Apple Pencil. The iPad transcribes speech on the device. Stop keeps the take. Cancel discards the take and keeps the ink. Tap a phrase to edit it. Use Preview to compare the original page with your marks before sending.

The app sends ordered `steps` with the final text. The server preserves this grouping. A voice note has `kind: "voice"`, no strokes and `bbox: null`. For older clients that send only raw speech with times, the server associates each segment with strokes within three seconds.


## T3 Code from the iPad

The iPad app connects to T3 Code first. The Mac server pairing stays as a second option.

- In T3 Code, open Settings › Sharing & access and copy the MCP URL. Paste it in Redline Settings and sign in. Sign-in uses OAuth with PKCE in the browser. The token stays in the iPad keychain until you sign out.
- Open an image, mark it, then tap Preview. Pick the project and thread. Redline shows the exact destination. Nothing goes out until you tap Send.
- Redline uploads the marked image (PNG, or JPEG when the PNG is over 9.5 MB) and sends your words to that thread. It waits for the run and shows the reply.
- A local image has no element map, so the message says "Image only" and names no selectors.
- If Redline cannot confirm a send, it says so and checks the thread for the review before it sends again. It sends again on its own only after a lost MCP session, when the thread does not show the review.
- A thread that waits on a question cannot get a send until you answer it in T3 Code.
- Share stays available. It needs no account.

## Push notifications (optional)

Without push, the app still works. You open it and pull to refresh. With push, a new review rings your device.

1. In the Apple developer portal, open Certificates, Identifiers & Profiles, then Keys.
2. Create a key and turn on Apple Push Notifications service (APNs). Download the `.p8` file. Apple lets you download it once.
3. Note the key id and your team id.
4. Put the key outside the repo. Create `~/.redline/env`:

```sh
REDLINE_APNS_KEY_PATH=~/.redline/apns/AuthKey_XXXXXXXXXX.p8
REDLINE_APNS_KEY_ID=XXXXXXXXXX
REDLINE_APNS_TEAM_ID=XXXXXXXXXX
```

5. Restart the service: `redline service uninstall && redline service install`.
6. Open the app and allow notifications. Then run `redline push-test`.

The server reads `~/.redline/env` on start. Real environment variables win over the file. `.p8` files and `.env*` files are git-ignored.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `REDLINE_HOME` | `~/.redline` | Where items, devices, the env file and the log live. |
| `REDLINE_PORT` | `4848` | Server port. |
| `REDLINE_HOST` | `127.0.0.1` | Address the server binds to. |
| `REDLINE_BASE_PATH` | empty | Path prefix the server strips from requests, for example `/redline`. The server works with or without the prefix, so you rarely need this. |
| `REDLINE_URL` | `http://127.0.0.1:<port>` | Where the CLI and MCP server find the server. |
| `REDLINE_PUBLIC_URL` | found from `tailscale serve` | The address `redline pair` gives to the app. Its host is also allowed. |
| `REDLINE_ALLOWED_HOSTS` | empty | Extra `Host` names the server answers to, comma-separated. |
| `REDLINE_SERVICE_LABEL` | `dev.tevci.redline` | The launchd label for `redline service`. |
| `REDLINE_AGENT` | detected | The agent name shown on reviews from the CLI. |
| `REDLINE_LINK` | unset | A URL back to the agent's conversation, attached to reviews from the CLI. |
| `REDLINE_APNS_KEY_PATH` | unset | Path to the APNs `.p8` key. Push needs all three of key path, key id and team id. |
| `REDLINE_APNS_KEY_ID` | unset | APNs key id. |
| `REDLINE_APNS_TEAM_ID` | unset | Apple team id. |
| `REDLINE_APNS_TOPIC` | `dev.tevci.redline` | The app bundle id. |
| `REDLINE_APNS_HOST` | Apple's APNs host | Test use only. Points the client at a fake APNs server. |

## HTTP API

All paths work behind any prefix.

| Method and path | Purpose |
|---|---|
| `GET /api/health` | Health check. Returns name, version and push state. |
| `GET /api/items?status=pending\|done` | List items, newest first. |
| `POST /api/items` | Create an item: title, note, base64 image, optional URL and elements. |
| `GET /api/facets` | Projects and agents with their pending and total counts. |
| `GET /api/items/:id` | One item. |
| `DELETE /api/items/:id` | Delete an item. |
| `GET /api/items/:id/image` | The original image. |
| `GET /api/items/:id/thumb?w=480` | Resized thumbnail of the original image (width bucketed from `w`). |
| `GET /api/items/:id/elements` | The element map from the capture. |
| `POST /api/items/:id/review` | Send strokes, the annotated PNG, and optionally ordered `steps` (`strokeIds`, `speech`, optional `text`: recognised handwriting, cut to 500 characters, returned as `handwriting` on the mark). A step with no `strokeIds` must have `speech`; it becomes a `voice` mark with `bbox: null`. Older apps may send loose `notes`, which land in `unplacedSpeech`. Returns the marks, each with a `step` number. One review per item. |
| `GET /api/items/:id/annotated` | The annotated PNG. |
| `POST /api/devices` | Register a device for push. |
| `DELETE /api/devices/:token` | Remove a device. |

## Security

The server has no auth. It binds to `127.0.0.1`. Do not expose it to the public internet. Reach it only through Tailscale or another private network. Anyone who can reach the server can read your reviews and create new ones.

Two guards protect it from web pages open in a browser on the same Mac:

- **Host allowlist.** The server answers only to `localhost`, `127.0.0.1`, `::1`, your Tailscale hostname (found at start), and hosts in `REDLINE_ALLOWED_HOSTS`. This blocks DNS rebinding.
- **No cross-site writes.** A `POST` must send `Content-Type: application/json`, and requests marked `Sec-Fetch-Site: cross-site` are refused. A web page cannot create items or forge a review.

## Development

```sh
bun install
bun run check
```

`bun run check` runs typecheck, lint and tests. URL capture tests need Chromium (`bunx playwright-core install chromium-headless-shell`).

iOS build:

```sh
cd ios
xcodegen generate
xcodebuild -project Redline.xcodeproj -scheme Redline -destination 'generic/platform=iOS' build
```

See [architecture.md](architecture.md) and [decisions.md](decisions.md). The look is in [DESIGN.md](../DESIGN.md). To rebuild the hero image, run `bun design/hero/render.ts`.

## Manual setup

`redline setup` does these steps for you. Run them by hand if you prefer:

```sh
bun install && bun link
redline service install
tailscale serve --bg --https=443 --set-path /redline http://127.0.0.1:4848
redline pair
```

URL capture needs a Chromium. If capture says "Chromium not found", run `bunx playwright-core install chromium-headless-shell`.

To build the app, copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig` and set `DEVELOPMENT_TEAM`. Then run `cd ios && xcodegen generate && open Redline.xcodeproj`. The iPad needs Developer Mode on.

`redline setup` flags: `--yes` skips prompts, `--json` prints `{ ok, steps, url, link }`, `--dry-run` prints the plan and changes nothing.

## Font licences

The app bundles three fonts under `ios/Redline/Fonts/`, with their licence files next to them.

- Fraunces: SIL Open Font License.
- Hanken Grotesk: SIL Open Font License.
- Permanent Marker: Apache License 2.0.

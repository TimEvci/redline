<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Redline app icon">
</p>

<h1 align="center">Redline</h1>

<p align="center"><b>Review your agent's work the way you'd review a person's: point, draw, and talk.</b></p>

Your agent asks for a review. It lands on your iPad. You mark it up with Apple Pencil and talk while you draw. The agent gets back ordered steps: what you drew, what you said, and the exact DOM elements you pointed at.

![Redline: an iPad review next to the agent's CLI call and the steps it gets back](docs/images/hero.png)

## What it does

- **Any agent can ask.** Claude Code, Codex, Cursor or a shell script. Use the MCP tool `request_review`, the `redline` CLI, or the agent skill.
- **Pencil and voice, nothing else.** No keyboard, ever. Draw with the Pencil. Double-tap the Pencil to start or stop talking. Speech is transcribed on the iPad, and no audio leaves the device.
- **Steps, in order.** Each mark and what you said while drawing it becomes one step. Words with no mark become a voice step. The agent works through them in the order you made them.
- **Marks map to elements.** Give it a URL, and Redline captures the page on your Mac with an element map. Every step lists the elements under it: selector, role, text and match score.
- **A timeline like a video editor.** Ink and voice tracks with a playhead. Tap a block to highlight its step. Scrub or press play to replay the whole review. The timeline gets out of the way while you draw.
- **Push to your iPad.** A notification says who is asking and from which project. Tap it to open the review.
- **Pair by scanning.** Run `redline pair` and scan the code inside the app. No typing an address.
- **Filter by project and agent.** Every request carries its project, agent and branch automatically.

## How it works

```mermaid
sequenceDiagram
    participant A as Agent
    participant S as Redline server (Mac)
    participant P as APNs
    participant I as iPad app
    A->>S: request review (image or URL)
    S->>S: capture page and element map
    S->>P: push (optional)
    P->>I: notification
    I->>S: fetch the image
    I->>S: send strokes and annotated PNG
    S->>S: match strokes to elements
    S-->>A: annotated image, marks, elements
```

## 60-second setup

You need:

- A Mac with [Bun](https://bun.sh).
- [Tailscale](https://tailscale.com) on the Mac and on the iPad or iPhone.
- An iPad or iPhone.
- Xcode, for now. There is no App Store build yet.
- A paid Apple developer account. You need it for push notifications only.

Install the server:

```sh
git clone https://github.com/TimEvci/redline.git
cd redline
bun install
bun link
redline service install
tailscale serve --bg --https=443 --set-path /redline http://127.0.0.1:4848
```

`redline service install` runs the server as a launchd agent. URL capture needs a Chromium. If capture says "Chromium not found", run `bunx playwright-core install chromium-headless-shell`.

Build the app:

```sh
cp ios/Local.xcconfig.example ios/Local.xcconfig
```

Set `DEVELOPMENT_TEAM` in `ios/Local.xcconfig` to your team id. Then:

```sh
cd ios && xcodegen generate
open Redline.xcodeproj
```

Pick your device in Xcode and run the app. The device needs Developer Mode on.

Pair the app with your Mac:

```sh
redline pair
```

Tap **Scan pairing code** in the app and point it at the QR code. The app connects and moves on by itself. You can also ask your agent to run `redline pair --json` and send you the `redline://connect` link to tap.

![The Redline inbox on iPad](docs/images/ipad-inbox.png)

## Use it from your agent

### CLI

```sh
redline request --url http://localhost:3000/pricing --title "Pricing page" --note "Make the Team plan stand out"
```

For an image, pass a path: `redline request shot.png --title "Shot"`. The command waits until you tap Send. It then prints one JSON line with `id`, `title`, `annotated`, `review`, `strokes`, `marks` and `speech`.

### Project, agent, branch and link

Each review carries a project, an agent, a branch and a link, so the app can filter. Redline fills them in. It never sends a full path.

- Project: the folder name of the git repo in the current directory. Without a repo, the folder name.
- Branch: the current git branch. Left out for a detached HEAD or outside a repo.
- Agent: `REDLINE_AGENT`, else detected from `CLAUDECODE=1`, `GEMINI_CLI=1`, `CURSOR_AGENT` or `CODEX_THREAD_ID`. For MCP, the client name from the handshake.
- Link: only from `REDLINE_LINK`, or the `--link` flag.

Override any of them with `--project`, `--agent`, `--branch` and `--link` on `redline request`. `redline list` shows the project and agent. `GET /api/items` takes `?project=` and `?agent=`. `GET /api/facets` returns the projects and agents with their pending and total counts.

### MCP

`redline mcp` runs a stdio MCP server. It has three tools: `request_review`, `get_review` and `list_reviews`.

Claude Code:

```sh
claude mcp add redline -- redline mcp
```

Codex (`~/.codex/config.toml`):

```toml
[mcp_servers.redline]
command = "redline"
args = ["mcp"]
```

Cursor (`.cursor/mcp.json` in a project, or `~/.cursor/mcp.json` for all projects):

```json
{
  "mcpServers": {
    "redline": {
      "command": "redline",
      "args": ["mcp"]
    }
  }
}
```

### Agent skill

`.agents/skills/redline` teaches an agent when to ask for a review, how to read the marks, and how to pair a new device. Link it into your agent's skills folder, for example:

```sh
ln -s "$PWD/.agents/skills/redline" ~/.agents/skills/redline
```

## Marks convention

- Red means change this.
- A cross means remove this.
- An arrow means move this.
- Write on the page when words help. The agent reads your handwriting.
- Steps are numbered by themselves, in the order you draw and talk. The agent works through them in that order.
- Talk while you draw: what you say belongs to the step you drew at that moment.
- Talk between marks: what you say becomes a "voice" step of its own, at that point in the order.
- Legacy: older app versions had a right margin for notes with circled numbers. The server still reads those as "margin" marks.

Voice notes: the app records your voice and turns it into text on the device. Double-tap the Apple Pencil (2nd generation or Pro) to start or stop, or tap the voice pill. The timeline shows each step's ink and voice blocks. You can say a step again or delete it. You never type: the agent cleans up misheard words from context. Speech with no mark nearby becomes a voice step. The app sends the steps in order, with the final text. The server uses that grouping as it is. A voice step comes back as a mark with `kind: "voice"`, no strokes and `bbox: null`. Old clients send raw speech with times instead. The server then groups strokes by distance and attaches each piece of text to the mark you were drawing around that time, within 3 seconds. The transcript is raw, so the agent fixes misheard code words from context and restates each step before it acts.

![Talking while you review: the voice pill and live transcript](docs/images/ipad-voice-dark.png)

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
| `GET /api/items/:id` | One item. |
| `DELETE /api/items/:id` | Delete an item. |
| `GET /api/items/:id/image` | The original image. |
| `GET /api/items/:id/elements` | The element map from the capture. |
| `POST /api/items/:id/review` | Send strokes, the annotated PNG, and optionally ordered `steps` (`strokeIds`, `speech`). A step with no `strokeIds` must have `speech`; it becomes a `voice` mark with `bbox: null`. Older apps may send loose `notes`, which land in `unplacedSpeech`. Returns the marks, each with a `step` number. One review per item. |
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

See [docs/architecture.md](docs/architecture.md) and [docs/decisions.md](docs/decisions.md). The look is in [DESIGN.md](DESIGN.md). To rebuild the hero image, run `bun design/hero/render.ts`.

## License

MIT. See [LICENSE](LICENSE).

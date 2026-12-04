<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Redline app icon">
</p>

<h1 align="center">Redline</h1>

<p align="center"><b>Review your agent's work the way you'd review a person's: point, draw, and talk.</b></p>

Your agent asks for a review. It lands on your iPad. You mark it up with Apple Pencil and talk while you draw. The agent gets back ordered steps: what you drew, what you said, and the exact DOM elements you pointed at.

![Redline: an iPad review next to the agent's CLI call and the steps it gets back](docs/images/hero.png)

## What it does

<p align="center">
  <img src="docs/images/ipad-inbox.png" width="32%" alt="The inbox: reviews waiting from your agents">
  <img src="docs/images/ipad-review.png" width="32%" alt="A review: numbered steps in the red margin">
  <img src="docs/images/ipad-document.png" width="32%" alt="A Markdown plan, read like a PDF">
</p>

- **Any agent can ask.** Claude Code, Codex, Cursor or a shell script, through MCP, the CLI or the agent skill.
- **Pencil and voice, nothing else.** Draw with Apple Pencil. Double-tap it to talk. Speech is transcribed on the iPad.
- **Steps, in order.** Each mark and what you said becomes one step. The agent works through them in order.
- **Marks map to the source.** Send a URL and each step lists the DOM elements under your mark. Send a Markdown plan and it reads like a PDF; each step points to the exact lines.
- **Pair by scanning.** Scan one code. No typing an address.

## Setup

Paste this into your agent:

```text
Set up Redline from github.com/TimEvci/redline and connect my iPad.
```

The agent installs the server and the skill, builds the app onto your iPad, and shows a pairing code. In the app, tap **Scan pairing code** and point it at the code.

You need a Mac with Xcode, [Bun](https://bun.sh) and [Tailscale](https://tailscale.com/download), and an iPad on USB with Developer Mode on. To set it up by hand, see [manual setup](docs/reference.md#manual-setup).

## Use it from your agent

```sh
redline request --url http://localhost:3000/pricing --title "Pricing page" --note "Make the Team plan stand out"
```

The command waits until you tap Send. Then it prints one JSON line with the annotated image, marks and speech. For an image, pass a path instead of `--url`.

MCP (`redline mcp` has `request_review`, `get_review` and `list_reviews`):

```sh
claude mcp add redline -- redline mcp
```

```toml
# Codex: ~/.codex/config.toml
[mcp_servers.redline]
command = "redline"
args = ["mcp"]
```

```json
{ "mcpServers": { "redline": { "command": "redline", "args": ["mcp"] } } }
```

Put the JSON in `.cursor/mcp.json` for Cursor. The skill in `.agents/skills/redline` teaches an agent when to ask and how to read the marks.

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

## More

Marks, configuration, HTTP API, push, security, development and font licences are in [docs/reference.md](docs/reference.md). See also [architecture](docs/architecture.md) and [decisions](docs/decisions.md).

## License

MIT. See [LICENSE](LICENSE).

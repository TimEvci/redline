# Redline: v1 plan

Redline your agent's work. An agent asks for a review. You draw on your iPad with Apple Pencil. The agent gets your marks back, mapped to the exact elements you pointed at.

## Goal

A polished, open-source v1 that Tim can show in a blog and social post:

- A premium native iPad and iPhone app (SwiftUI + PencilKit) with a strong icon.
- A server and an MCP server that any agent can use, not only T3.
- Marks on UI previews map to DOM elements.
- Push notifications when a review waits.
- A public GitHub repo with a great README, screenshots and a demo video.

## Starting point

The prototype works end to end. It lives in a separate local repo, branch `feat/ink-prototype`. Read it, then port what holds up. Never push it. It contains private network details.

What the prototype taught us:
- The tailnet access rules allow only port 443 into the Mac mini. The server is reached through `tailscale serve --https=443 --set-path /ink`. Redline must work behind a path prefix on 443. Never assume a free port is reachable.
- Big screenshots need a content scale k = max(1, px width / 1100), or the pen looks hair-thin.
- `PKToolPicker` overrides the canvas tool unless you set `selectedTool` first.
- Install on the iPad needs Developer Mode on and the iPad unlocked.
- The current skill is at `~/.agents/skills/ink/`, and the server runs as launchd agent `dev.tevci.ink`. Redline replaces both at the end (slice 7).

## Decisions

- **Name:** Redline. Bundle id `dev.tevci.redline`. Repo `redline`.
- **Clean history:** this is a new repo. No personal data is committed: no IPs, hostnames, team ids, emails or tailnet names. All of these come from config or env.
- **Server:** Bun + TypeScript, no `any`. It stores items as files under `~/.redline` (configurable). The HTTP API works under any path prefix.
- **Review items:** an image, a title, a note and an optional **element map**: a list of `{ selector, role, text, rect }` captured with the screenshot. When the review comes back, the server matches each stroke's bbox to the elements it overlaps. That gives `marks[] = { strokeIds, bbox, elements[], kind }`.
- **Live preview marks:** capture happens on the Mac, not the iPad. A headless Chromium (Playwright, already cached) loads the URL and takes a full-page screenshot plus the element map. That works through the 443-only tailnet, because the iPad never loads the dev server. "Live" in the iPad (WKWebView) is out of v1.
- **MCP server:** stdio, run with `redline mcp`. It has one main tool, `request_review({ image_path? | url?, title, note?, timeout_s? })`. It blocks until Tim sends, then returns the annotated image as image content, the marks with matched elements, and the file paths. It also has `list_reviews`. The CLI `redline request …` keeps working for shell agents.
- **Push:** APNs with a token-based `.p8` key. Tim creates the key in the developer portal, and the agent asks for it with `request_secret`. It is stored outside the repo. The app registers its device token with the server. Notifications deep-link into the review. Notifications must be optional, and the app works without them.
- **Design:** run the `design-ui` skill for the app UI. The look is premium and calm: graphite surfaces, one red accent (the redline), and real typography. It has a polished empty state, haptics, and smooth zoom. Dark and light mode are both first class. Use iPad-first layouts, iPhone too. Start a `DESIGN.md` with tokens.
- **Icon:** a deep graphite squircle with one confident hand-drawn red stroke sweeping across it, ending in a small loop. Make it from an SVG in the repo, render all sizes by script, and add the iOS dark and tinted variants. Show the icon to Tim as a design artifact before finalizing.
- **Marks convention:** red means change, a cross means remove, an arrow means move, and a circled number points to a margin note. Document it in the README and the MCP tool description.
- **Agent skill:** `redline` in the repo `.agents/skills/` and installed to `~/.agents/skills/redline`, linked from `~/.claude/skills/`.

## Slices (tracer bullets, run in order)

1. **Repo and server core.** Bun server, item storage, an API under a prefix, the CLI `redline request|list|serve`, tests. Port it from the prototype. Check: `bun test` passes and the full loop runs with curl behind a path prefix.
2. **iOS app core.** Port and rebuild: Inbox, Review canvas, Send. Server URL setup on first launch with a "test connection" step. Check: builds for simulator and device, and debug autosend completes the loop in the simulator.
3. **Element map and marks.** Playwright capture from a URL. Match strokes to elements on the server. Check: a test page with known elements gets the right elements for synthetic strokes.
4. **MCP server.** `redline mcp` with `request_review` and `list_reviews`. Check: an MCP client script calls the tool, a fake review is posted, and the tool returns the image and marks.
5. **Design pass and icon.** Run `design-ui` and `polish` on the app. Add the icon set. Check: screenshots of every state at iPad and iPhone sizes in light and dark mode. Tim approves the icon as a design artifact.
6. **Push notifications.** APNs key from Tim, device registration, a notification on a new item, a deep link. Check: a real push lands on Tim's iPad.
7. **Install and replace the prototype.** Install with launchd, `tailscale serve` at `/redline` on 443, the skill, and the app on the iPad. Remove the `ink` launchd agent, the `/ink` serve path and the `ink` skill, after Tim confirms Redline works.
8. **Launch kit.** README with a hero image, a GIF or video, a 60-second setup, and the MCP config for Claude Code, Codex and Cursor. MIT license. A screen recording of a real review on the iPad. Draft the blog and social post as Markdown in `docs/launch/`. **Ask Tim before** creating the public GitHub repo or pushing.

## Open questions for Tim during the build

- Approve the icon (slice 5).
- Provide the APNs key (slice 6).
- Approve going public (slice 8).

---
name: redline
description: Ask the user for visual feedback with Apple Pencil in the Redline app on their iPad. Use when a UI preview, screenshot, plan, or design needs a human review, when the user says "redline", "ink", "let me draw on it", or "send it to my iPad", or when the user wants to connect the Redline app to this Mac.
---

# Redline

Send an image or a URL to the user's iPad. They draw on it with Apple Pencil in the Redline app. You get the annotated image and the marks back.

## Ask for a review

1. Get the input.
   - For a running web UI: pass its URL with `--url`. Redline takes the screenshot and maps marks to DOM elements.
   - For anything else: make a PNG. For a Markdown plan, render it to PNG first. Check what tools exist on the machine. Do not assume.
2. Run this in the background (for example Bash with `run_in_background: true`):
   `redline request <png> --title "<short title>" --note "<what to look at>"`
   For a URL: `redline request --url <url> [--width <px>] --title ... --note ...`
   Redline fills in the project, agent and branch. Add `--link <url>` when you have a URL back to this conversation.
   Then wait for the task (for example with `t3_background_wait`). Tell the user in one line that the review is waiting in Redline on their iPad.
3. When the command ends, it prints one JSON line: `id`, `title`, `annotated`, `review`, `strokes`, `marks`, `speech`. Read the annotated PNG and the `review` JSON. Read handwriting from the image. For URL reviews, each mark lists the elements it touches.
4. Read the marks with this convention:
   - red mark: change this
   - cross: remove this
   - arrow: move this
   - handwriting on the page: read it from the image
   - legacy: an older app may send a circled number that points to a note in the right margin
5. The user may also talk while they draw. Marks come back as numbered steps ("Step 1", "Step 2") in the order the user drew and spoke. A `voice` step (`bbox: null`, no strokes) is what the user said between marks. Treat it as an instruction at that point in the order. Spoken text appears as `said:` lines under its step, and in `review.json` as `speech` and `step` on each mark. Text that fits no step is in `unplacedSpeech`. The words explain the marks. They are a raw on-device transcript, so they often mishear code words and names. Clean them up from context: the elements under the step, names in the code, and the text in the image. Before you act, restate your reading of each step in one line.
6. List each step and what you will do about it. Then act. If a step is unclear, ask the user.

MCP clients can call `request_review` from `redline mcp` instead of running the command. Pass `link` when you have a URL back to the conversation.

## Connect an iPad or iPhone

Use this when the user sets up Redline, when the app shows "Can't reach your Mac", or when the user asks to connect.

1. Run `redline pair --json`. It prints `{ "url", "link", "healthy" }`.
2. Post the `link` (`redline://connect?url=...`) in the chat as a tappable link. Tell the user to open it on the iPad or iPhone. Redline opens with the address filled in and tested. They tap Continue or Save.
3. If `healthy` is false, run `redline service status` and fix the server first.
4. If `pair` exits 1, it prints the `tailscale serve` command to run. Ask the user, run it, then try `pair` again.

People outside an agent chat can run `redline pair` to get a QR code.

## If the server is down

The command says "Cannot reach Redline". Run `redline service status`. If it is not loaded, run `redline service install`. Do not start a second server.

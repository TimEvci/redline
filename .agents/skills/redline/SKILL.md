---
name: redline
description: Ask the user for visual feedback with Apple Pencil in the Redline app on their iPad. Use when a UI preview, screenshot, plan, or design needs a human review, when the user says "redline", "ink", "let me draw on it", or "send it to my iPad", or when the user wants to connect the Redline app to this Mac.
---

# Redline

Send an image, a Markdown file or a URL to the user's iPad. They draw on it with Apple Pencil in the Redline app. You get the annotated image and the marks back.

## Ask for a review

1. Get the input.
   - For a running web UI: pass its URL with `--url`. Redline takes the screenshot and maps marks to DOM elements.
   - For a Markdown plan or spec: pass the `.md` file directly. Redline renders it, and each mark maps to source lines like `plan.md:14–18`. Do not render it to PNG.
   - For anything else: make a PNG. On macOS use `screencapture -x <png>`. Otherwise use the screenshot tool of the app.
2. Run this in the background (for example Bash with `run_in_background: true`):
   `redline request <png> --title "<short title>" --note "<what to look at>"`
   For Markdown: `redline request plan.md --note "<what to look at>"`. The title defaults to the first `#` heading.
   For a URL: `redline request --url <url> [--width <px>] --title ... --note ...`
   Redline fills in the project, agent and branch. Add `--link <url>` when you have a URL back to this conversation.
   Then wait for the task. In T3 Code, use the `t3_background_wait` tool. Tell the user in one line that the review is waiting in Redline on their iPad.
3. When the command ends, it prints one JSON line: `id`, `title`, `annotated`, `review`, `strokes`, `marks`, `speech`. Read the annotated PNG and the `review` JSON. Read handwriting from the image. For URL and Markdown reviews, each mark lists the elements it touches. For Markdown, each element has `source` with `file`, `lineStart` and `lineEnd`: edit those lines.
4. Read the marks with this convention:
   - red mark: change this
   - cross: remove this
   - arrow: move this
   - handwriting on the page: read it from the image
   - legacy: an older app may send a circled number that points to a note in the right margin
5. The user may also talk while they draw. Marks come back as numbered steps ("Step 1", "Step 2") in the order the user drew and spoke.
   - A `voice` step (`bbox: null`, no strokes) is what the user said between marks. Treat it as an instruction at that point in the order.
   - A mark may carry `handwriting` (`wrote:` lines in MCP output). It is the app's on-device guess at the words the user wrote. It can be wrong. Check it against the image.
   - Spoken text appears as `said:` lines under its step. In the review JSON it is `speech` and `step` on each mark.
   - Text that fits no step is in `unplacedSpeech`.
   - Speech is a raw on-device transcript. It often mishears code words and names. Fix the words from context: the elements under the step, names in the code, and the text in the image.
6. List each step and your planned action in one line each. Then act. Ask one question only if a step is unclear.

The CLI works without MCP. If the tool list has `request_review`, you can call it instead of running the command. If it is missing, use the CLI. To add the server for Claude Code, run `claude mcp add redline -- redline mcp`. Give one of `image_path`, `url` or `markdown_path`. Pass `link` when you have a URL back to the conversation.

## Connect an iPad

Use this when the user sets up Redline, when the app shows "Can't reach your Mac", or when the user asks to connect.

1. If there is no `redline` command, install it. Find the checkout: `~/Development/redline`, or the repo that holds this skill (`git -C "$(dirname "$(realpath <this SKILL.md>)")" rev-parse --show-toplevel`). A checkout has `scripts/install.sh`. If no checkout exists, run `git clone https://github.com/TimEvci/redline.git ~/Development/redline`. Then run `<checkout>/scripts/install.sh --yes --json`. Never edit `~/.agents` or `~/.claude/skills` from this skill. If `redline` exists but `redline service status` says not loaded, run `redline setup --yes --json`. It prints `{ "ok", "steps", "url", "link" }`. If `ok` is false, read the failed step. If Tailscale is missing, say so in one line and wait: the user installs it from https://tailscale.com/download.
2. If the user has no Redline app on the iPad, build and install it. It needs Xcode and an iPad on USB with Developer Mode on.
   - Find the iPad: `xcrun devicectl list devices`. Use the UDID of the connected physical iPad.
   - If `<checkout>/ios/Local.xcconfig` is missing, find the team id: `security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject`. The team id is the `OU` value. Copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig` and replace `YOURTEAMID` with it. If there is no certificate, or the build says "No Accounts", the user must add their Apple ID in Xcode → Settings → Accounts. State that one step in one line and wait. Then build again.
   - If there is no `xcodegen`, run `brew install xcodegen`.
   - Build: `cd <checkout>/ios && xcodegen generate && xcodebuild -project Redline.xcodeproj -scheme Redline -destination id=<udid> -derivedDataPath build -allowProvisioningUpdates build`
   - Install: `xcrun devicectl device install app --device <udid> build/Build/Products/Debug-iphoneos/Redline.app`
   - On first launch, iOS may block the app. Say in one line that the user must trust the developer in Settings → General → VPN & Device Management, and wait.
3. If it is already set up, run `redline pair --json`. When the user asks for "a pairing code", also show the QR: run `redline pair` and show its output, or render the link as a QR image if your client can show images. It prints `{ "url", "link", "healthy" }`.
4. Post the `link` (`redline://connect?url=...`) in the chat as a tappable link. Tell the user to open it on the iPad. Redline opens with the address filled in and tested. They tap Continue or Save.
5. If `healthy` is false, run `redline service status` and fix the server first.

## If the server is down

The command says "Cannot reach Redline". Run `redline service status`. If it is not loaded, run `redline service install`. Do not start a second server.

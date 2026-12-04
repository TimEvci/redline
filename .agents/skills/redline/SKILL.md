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
   - For anything else: make a PNG. Check what tools exist on the machine. Do not assume.
2. Run this in the background (for example Bash with `run_in_background: true`):
   `redline request <png> --title "<short title>" --note "<what to look at>"`
   For Markdown: `redline request plan.md --note "<what to look at>"`. The title defaults to the first `#` heading.
   For a URL: `redline request --url <url> [--width <px>] --title ... --note ...`
   Redline fills in the project, agent and branch. Add `--link <url>` when you have a URL back to this conversation.
   Then wait for the task (for example with `t3_background_wait`). Tell the user in one line that the review is waiting in Redline on their iPad.
3. When the command ends, it prints one JSON line: `id`, `title`, `annotated`, `review`, `strokes`, `marks`, `speech`. Read the annotated PNG and the `review` JSON. Read handwriting from the image. For URL and Markdown reviews, each mark lists the elements it touches. For Markdown, each element has `source` with `file`, `lineStart` and `lineEnd`: edit those lines.
4. Read the marks with this convention:
   - red mark: change this
   - cross: remove this
   - arrow: move this
   - handwriting on the page: read it from the image
   - legacy: an older app may send a circled number that points to a note in the right margin
5. The user may also talk while they draw. Marks come back as numbered steps ("Step 1", "Step 2") in the order the user drew and spoke. A `voice` step (`bbox: null`, no strokes) is what the user said between marks. Treat it as an instruction at that point in the order. A mark may carry `handwriting` (`wrote:` lines in MCP output): the app's on-device guess at the words the user wrote in that step. It can be wrong, so check it against the image. Spoken text appears as `said:` lines under its step, and in `review.json` as `speech` and `step` on each mark. Text that fits no step is in `unplacedSpeech`. The words explain the marks. They are a raw on-device transcript, so they often mishear code words and names. Clean them up from context: the elements under the step, names in the code, and the text in the image. Before you act, restate your reading of each step in one line.
6. List each step and what you will do about it. Then act. If a step is unclear, ask the user.

MCP clients can call `request_review` from `redline mcp` instead of running the command. Give one of `image_path`, `url` or `markdown_path`. Pass `link` when you have a URL back to the conversation.

## Connect an iPad

Use this when the user sets up Redline, when the app shows "Can't reach your Mac", or when the user asks to connect.

1. If there is no `redline` command, install it: `git clone https://github.com/TimEvci/redline.git ~/redline && ~/redline/scripts/install.sh --yes --json` (if `~/redline` exists, run its `scripts/install.sh --yes --json`). Also link this skill so it persists: `ln -sfn ~/redline/.agents/skills/redline ~/.claude/skills/redline` (and `~/.agents/skills/redline` if that folder exists). If `redline` exists but `redline service status` says not loaded, run `redline setup --yes --json`. It prints `{ "ok", "steps", "url", "link" }`. If `ok` is false, read the failed step. A missing Tailscale needs the user: send them to https://tailscale.com/download.
2. If the user has no Redline app on the iPad, build and install it. It needs Xcode and an iPad on USB with Developer Mode on.
   - Find the iPad: `xcrun devicectl list devices`. Use the UDID of the connected physical iPad.
   - If `~/redline/ios/Local.xcconfig` is missing, find the team id: `security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject`. The team id is the `OU` value. Copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig` and replace `YOURTEAMID` with it. If there is no certificate, or the build says "No Accounts", the user must add their Apple ID in Xcode → Settings → Accounts. Then build again.
   - If there is no `xcodegen`, run `brew install xcodegen`.
   - Build: `cd ~/redline/ios && xcodegen generate && xcodebuild -project Redline.xcodeproj -scheme Redline -destination id=<udid> -derivedDataPath build -allowProvisioningUpdates build`
   - Install: `xcrun devicectl device install app --device <udid> build/Build/Products/Debug-iphoneos/Redline.app`
   - On first launch, iOS may block the app. Tell the user to trust the developer in Settings → General → VPN & Device Management.
3. If it is already set up, run `redline pair --json`. When the user asks for "a pairing code", also show the QR: run `redline pair` and show its output, or render the link as a QR image if your client can show images. It prints `{ "url", "link", "healthy" }`.
4. Post the `link` (`redline://connect?url=...`) in the chat as a tappable link. Tell the user to open it on the iPad. Redline opens with the address filled in and tested. They tap Continue or Save.
5. If `healthy` is false, run `redline service status` and fix the server first.

People outside an agent chat can run `redline pair` to get a QR code.

## If the server is down

The command says "Cannot reach Redline". Run `redline service status`. If it is not loaded, run `redline service install`. Do not start a second server.

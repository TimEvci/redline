# Redline reference

Details that the [README](../README.md) leaves out.

## Marks convention

- Red means change this.
- A cross means remove this.
- An arrow means move this.
- Write on the page when words help. The agent reads your handwriting from the image.
- Tap a mark to see its words. The agent receives the feedback in the order you draw and talk.
- Talk while drawing to attach your words to a mark.
- Speech away from ink becomes a separate voice note.

Tap Record or double-tap a supported Apple Pencil. The iPad transcribes speech on the device. Stop keeps the take. Cancel discards the take and keeps the ink. Tap a phrase to edit it. Use Preview to compare the original page with your marks before sending.

## Connect T3 Code

The welcome page runs locally. Draw anywhere to pause the example. Before hides your ink. My marks brings it back. Restart clears practice ink and words. On supported hardware, double-tap the Pencil to start or stop voice input and squeeze Pencil Pro to switch between drawing and panning.

**Connect T3 Code** opens the Environments screen in T3 Mobile. Redline cannot inherit another app’s sign-in. Return with a direct HTTPS pairing link from your host. If T3 Mobile is unavailable, the same field opens in Redline. A Tailscale HTTPS address works when the iPad can reach it. No project, agent skill or camera is required.

A direct link requests `orchestration:read` and `orchestration:operate`. This lets Redline read threads and images, send messages and start or stop tasks. This device grant has no Supervised ceiling. Redline rejects extra permissions, including file access. An old read-only image grant stays read-only.

**Enter MCP manually** accepts the same link or a T3 Code URL ending in `/mcp`. An MCP URL starts browser sign-in with PKCE. Choose Supervised to enable sending. Redline stores the token in the iPad keychain. A physical iPad needs HTTPS. Localhost on an iPad refers to the iPad itself.

## Device pairing

When using MCP, add image access separately in Settings → Image access. Paste a pairing link from the same host.

- By default it asks only for `orchestration:read`, to read thread attachments such as images and attached Markdown.
- Reading linked `.md` files is a separate opt-in. It asks for `filesystem:read` too, which lets the iPad read any file in your projects, not only the files a thread links. It is off by default.

## Send safety

- Open an image, mark it, then tap Preview. Pick the project and thread. Redline shows the exact destination. Nothing goes out until you tap Send.
- Redline uploads the marked image (PNG, or JPEG when the PNG is over 9.5 MB) and sends your words to that thread. It waits for the run and shows the reply.
- A local image has no element map, so the message says "Image only" and names no selectors.
- A review that carries an element map is checked against the newest capture in the thread. If the page changed, Redline sends nothing and names the marks to redo. It never drops to "Image only" on its own; you choose that.
- If Redline cannot confirm a send, it says so and checks the thread for the review before it sends again. It sends again on its own only after a lost MCP session, when the thread does not show the review.
- Once the image is uploaded, the review stays bound to its thread, also for a retry.
- A thread that waits on a question cannot get a send until you answer it in T3 Code.

## Development

```sh
bin/check
```

`bin/check` needs macOS with Xcode 16 or later (Swift 6 and the iOS 18 SDK), XcodeGen, and `ios/Local.xcconfig`. CI copies `ios/Local.xcconfig.example` for it. It runs:

- `swift test` on `ios/Package.swift`. The `RedlineTests` target tests the app's T3 sources (`T3Mcp`, `T3OAuth`, `T3Review`, `T3Delivery`) on macOS. Network tests use a scripted `URLProtocol` with fixed replies for each test.
- The `RepoRulesTests` target, which enforces the repo rules.
- `xcodegen generate` and a generic iOS build without signing, in a scratch folder. Set `REDLINE_CHECK_DIR` to choose the folder.

The tests do not talk to a real T3 Code server, and they do not run the app on a device. Sign-in in a real browser, real uploads and real agent runs need a live check on an iPad.

To build onto an iPad, use the steps in the [README](../README.md#setup).

## Artwork

The artwork sources live in `design/`:

- App icon: `design/icon/icon-default.svg`, `design/icon/icon-dark.svg` and `design/icon/icon-tinted.svg`. Export each at 1024 × 1024 px into `ios/Redline/Assets.xcassets/AppIcon.appiconset`. The dark and tinted icons have a transparent background. The stroke geometry is in `design/icon/stroke.md`.
- Sample review: `design/sample/sample.html`. Capture it at 1600 × 1000 px and 1× scale into `ios/Redline/Assets.xcassets/SampleReview.imageset/SampleReview.png`.
- Social image: `design/hero/hero.html`, with `design/hero/ipad-review.png`. Capture it at 1200 × 630 px and 2× scale into `docs/images/hero.png`.

## Font licences

The app bundles three fonts under `ios/Redline/Fonts/`, with their licence files next to them.

- Fraunces: SIL Open Font License.
- Hanken Grotesk: SIL Open Font License.
- Permanent Marker: Apache License 2.0.

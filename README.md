<p align="center">
  <img src="docs/images/icon.png" width="96" height="96" alt="">
</p>

<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/wordmark-dark.svg">
    <img src="docs/images/wordmark-light.svg" height="52" alt="Redline">
  </picture>
</h1>

<p align="center"><b>Review your agent's work the way you'd review a person's: point, draw, and talk.</b></p>

<p align="center">
  <a href="#setup">Setup</a> ·
  <a href="#send-a-review">Usage</a> ·
  <a href="docs/reference.md">Reference</a> ·
  <a href="https://tevci.dev/blog/id-rather-draw-than-type/">Why I built it</a>
</p>

Redline is an iPad app that works with [T3 Code](https://github.com/pingdotgg/t3code). It lists your threads and the images and notes in them. Open one, mark it up with Apple Pencil and talk while you draw. Redline sends the marked image and your words back to the same thread, waits for the run, and shows the agent's reply and revision.

<p align="center"><img src="docs/images/welcome.png" width="720" alt="Redline welcome screen with a live demo page"></p>

## What it does

- **Your threads, on the iPad.** Each thread shows its images and notes: your attachments, images from T3's render tools, images the agent links by file path, and linked Markdown notes.
- **Pencil and voice.** Draw with Apple Pencil. Double-tap it to talk. Squeeze Pencil Pro to switch between drawing and panning. Speech is transcribed on the iPad.
- **Before and after.** When the agent replies with a revision, compare it with the original.
- **Same thread.** Preview shows where the review will go. Nothing goes out until you tap Send.
- **Honest about what it knows.** A plain image goes out as "Image only", with no claimed selectors. A stale element map is never sent.
- **Safe sends.** If Redline cannot confirm a send, it says so and checks the thread before it sends again.
- **Try it first.** Draw anywhere on the welcome page before you connect.

## Setup

You need:

- A Mac with Xcode 27 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
- An iPad with iPadOS 18 or later and Developer Mode on.
- T3 Code on that Mac, reachable from the iPad over HTTPS, for example with Tailscale.

Build the app:

1. Copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig`. Replace `YOURTEAMID` with your Apple developer team id.
2. Run `cd ios && xcodegen generate && open Redline.xcodeproj`.
3. Pick your iPad and run the `Redline` scheme.

Connect it:

1. On the Mac, run `t3 pair --tailscale`. It prints a pairing link.
2. In Redline, tap **Enter MCP manually**, paste the link and tap **Pair this iPad**.

The pairing lets Redline read your threads, send messages, and read files on that Mac, so agent images saved as files show up. You can revoke "Redline for iPad" in T3 Code at any time. **Connect T3 Code** opens T3 Code's Environments screen if T3 Code is on the iPad. **Enter MCP manually** also accepts a T3 MCP address. See [connection and permissions](docs/reference.md#connect-t3-code).

## Send a review

1. Open a thread and tap an image or note.
2. Draw on it. Talk while you draw to attach your words to a mark.
3. Tap Preview and check the destination and your words.
4. Tap Send. Redline uploads the marked image, sends your words to the thread, and shows the reply.

## How it works

```mermaid
sequenceDiagram
    participant I as iPad app
    participant T as T3 Code
    participant A as Agent run
    I->>T: pair or sign in
    I->>T: list projects and threads
    I->>T: read the thread's images and notes
    I->>T: upload the marked image
    I->>T: send the message and attachment to the thread
    T->>A: start a run
    I->>T: wait for the run
    I->>T: read the reply
```

## More

Connection, send safety, development and font licences are in [docs/reference.md](docs/reference.md). See also [architecture](docs/architecture.md), [decisions](docs/decisions.md) and [design](DESIGN.md).

## License

MIT. See [LICENSE](LICENSE).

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

Redline is an iPad app for [T3 Code](https://github.com/pingdotgg/t3code). Open an image from a thread, mark it up with Apple Pencil and talk while you draw. Redline sends the marked image and your words to a T3 Code thread, waits for the run, and shows the agent's reply.

## What it does

- **Pencil and voice.** Draw with Apple Pencil. Double-tap it to talk. Speech is transcribed on the iPad.
- **Same thread.** Preview shows where the review will go. Nothing goes out until you tap Send.
- **Honest about what it knows.** A plain image goes out as "Image only", with no claimed selectors. A stale element map is never sent.
- **Safe sends.** If Redline cannot confirm a send, it says so and checks the thread before it sends again.
- **Practice offline.** Draw anywhere on the welcome page. Compare your marks with the original or replay the example.

## Setup

You need:

- A Mac with Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
- An iPad with iPadOS 18 or later and Developer Mode on.
- T3 Code, reachable from the iPad.

Build the app:

1. Copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig`. Replace `YOURTEAMID` with your Apple developer team id.
2. Run `cd ios && xcodegen generate && open Redline.xcodeproj`.
3. Pick your iPad and run the `Redline` scheme.

Tap **Connect T3 Code** to open Environments in T3 Code on the iPad. Return to Redline with a direct HTTPS pairing link. **Enter MCP manually** also accepts a pairing link or a T3 MCP address. See [connection and permissions](docs/reference.md#connect-t3-code).

## Send a review

1. Open a thread and tap an image.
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

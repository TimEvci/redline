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

Redline is an iPad app for [T3 Code](https://github.com/pingdotgg/t3code). Open an image, mark it up with Apple Pencil and talk while you draw. Redline sends the marked image and your words to a T3 Code thread, waits for the run, and shows the agent's reply.

## What it does

- **Pencil and voice.** Draw with Apple Pencil. Double-tap it to talk. Speech is transcribed on the iPad.
- **You pick the thread.** Choose the project and thread in Preview. Nothing goes out until you tap Send.
- **Honest about what it knows.** A plain image goes out as "Image only", with no claimed selectors. A stale element map is never sent.
- **Safe sends.** If Redline cannot confirm a send, it says so and checks the thread before it sends again.
- **Share without an account.** Open an image, mark it and share a copy. Only Send needs T3 Code.

## Setup

You need:

- A Mac with Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
- An iPad with iPadOS 18 or later and Developer Mode on.
- T3 Code, reachable from the iPad.

Build the app:

1. Copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig`. Replace `YOURTEAMID` with your Apple developer team id.
2. Run `cd ios && xcodegen generate && open Redline.xcodeproj`.
3. Pick your iPad and run the `Redline` scheme.

Connect T3 Code: in T3 Code, open Settings › Sharing & access and copy the MCP URL. In Redline, open Settings, paste it and sign in. See [reference](docs/reference.md#connect-t3-code). This sign-in lists projects and threads, sends your review and reads the reply. Reading images and files attached to a thread needs a separate device pairing, which is [in development](docs/reference.md#device-pairing-in-development).

## Send a review

1. Open an image, or try the sample review.
2. Draw on it. Talk while you draw to attach your words to a mark.
3. Tap Preview. Pick the project and thread.
4. Tap Send. Redline uploads the marked image, sends your words to the thread, and shows the reply.

## How it works

```mermaid
sequenceDiagram
    participant I as iPad app
    participant T as T3 Code (MCP)
    participant A as Agent run
    I->>T: sign in (OAuth with PKCE)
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

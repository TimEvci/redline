<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/icon-dark.png">
    <img src="docs/images/icon.png" width="96" height="96" alt="">
  </picture>
</p>

<h1 align="center">Redline</h1>

<p align="center"><b>Review your agent's work the way you'd review a person's: point, draw, and talk.</b></p>

<p align="center">
  <a href="#get-it">Get it</a> ·
  <a href="#send-a-review">Usage</a> ·
  <a href="docs/reference.md">Reference</a> ·
  <a href="https://tevci.dev/blog/id-rather-draw-than-type/">Why I built it</a>
</p>

Redline is an iPad app that works with [T3 Code](https://github.com/pingdotgg/t3code). It lists your threads and the images and notes in them. Open one, mark it up with Apple Pencil and talk while you draw. Redline sends the marked image and your words back to the same thread, waits for the run, and shows the agent's reply and revision.

<p align="center"><img src="docs/images/welcome.png" width="720" alt="Redline welcome screen with a live demo page"></p>

## What it does

- **Your threads, on the iPad.** Each thread shows its images and notes: your attachments, images from T3's render tools, images the agent links by file path, and linked Markdown notes.
- **Pencil and voice.** Draw with Apple Pencil. Double-tap it to talk. Squeeze Pencil Pro to switch between drawing and scrolling. Speech is transcribed on the iPad.
- **Before and after.** When the agent replies with a revision, compare it with the original.
- **Same thread.** Preview shows where the review will go. Nothing goes out until you tap Send.
- **Honest about what it knows.** A plain image goes out as "Image only", with no claimed selectors. A stale element map is never sent.
- **Safe sends.** If Redline cannot confirm a send, it says so and checks the thread before it sends again.
- **Learn it first.** A short tour teaches drawing, double-tap to talk and Pencil Pro squeeze before you connect.

## Get it

Redline is coming to TestFlight. The link will be here.

You need:

- An iPad with iPadOS 18 or later and an Apple Pencil.
- [T3 Code](https://github.com/pingdotgg/t3code) on any computer, reachable from the iPad over HTTPS, for example with Tailscale.

Connect it:

1. In Redline, tap **Get started** and try the sample.
2. On the Connect screen, copy the prompt and send it to your agent in T3 Code. It uses the [Redline skill](.agents/skills/redline) to show a pairing QR code on your computer.
3. Tap **Scan QR code** and point the iPad at it. To pair with a link instead, create one in T3 Code under **Settings › Access** or with `t3 pair --tailscale`, then tap **Paste a link instead**.

The pairing lets Redline read your threads, send messages, and read files on that computer, so agent images saved as files show up. You can revoke "Redline for iPad" in T3 Code at any time. See [connection and permissions](docs/reference.md#connect-t3-code).

## Send a review

1. Open a thread and tap an image or note.
2. Draw on it. Talk while you draw to attach your words to a mark.
3. Tap Preview and check the destination and your words.
4. Tap Send. Redline uploads the marked image, sends your words to the thread, and shows the reply.

## Contribute

You need a Mac with Xcode 27 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

1. Copy `ios/Local.xcconfig.example` to `ios/Local.xcconfig`. Replace `YOURTEAMID` with your Apple developer team id.
2. Run `cd ios && xcodegen generate && open Redline.xcodeproj`.
3. Pick your iPad and run the `Redline` scheme.

Run `bin/check` before you open a pull request.

## More

Connection, send safety, development and font licences are in [docs/reference.md](docs/reference.md). See also [architecture](docs/architecture.md), [decisions](docs/decisions.md) and [design](DESIGN.md).

## License

MIT. See [LICENSE](LICENSE).

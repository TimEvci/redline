# Social drafts

For X. The blog post goes on tevci.dev.

## Single post (at most 280 characters)

I built Redline. My coding agent asks for a review, and I mark it up on my iPad with Apple Pencil while I talk. The agent gets ordered steps back: what I drew, what I said, and the exact DOM elements I pointed at. Open source. <!-- TODO(Tim): video + link -->

## Thread

1. Reviewing agent-built UI in text is slow. "The second card, the padding is off." The agent guesses wrong. So I built Redline: point, draw and talk, like reviewing a person's work. <!-- TODO(Tim): video -->

2. The agent calls one MCP tool, `request_review`. A push lands on my iPad. I draw with the Pencil. A double-tap on the Pencil starts my voice, and it's transcribed on the iPad.

3. What comes back is a list of steps in the order I made them. Each step has the marks, my words, and the elements under the marks: selector, role, text. The agent fixes my misheard words from the code it knows.

4. The app has one rule: taps, Pencil and voice. No keyboard, anywhere. Pairing is a QR scan. Replay works like a video editor timeline.

5. Built with agents, slice by slice, in an afternoon. Bun server, SwiftUI and PencilKit app, MCP for Claude Code, Codex and Cursor. Open source. <!-- TODO(Tim): repo link + blog link (tevci.dev) -->

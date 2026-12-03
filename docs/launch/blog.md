# I redline my agent's UI work with Apple Pencil

<!-- TODO(Tim): add a personal opening line. Why you started, and what pushed you over the edge. -->

My coding agents build UI fast. Reviewing it is slow.

I look at a page. I see that the card is too wide, the button is the wrong red, and that heading should go. Then I type it out. "The second card, the one under pricing, the padding is off." The agent guesses which element I mean. It guesses wrong about one time in three. I type again.

Pointing is faster than describing. So I built a way to point.

## What Redline does

An agent asks for a review. The request lands in an app on my iPad. I draw on it with Apple Pencil. I tap Send. The agent gets my marks back.

I use a small convention for the marks:

- Red ink means change this.
- A cross means remove this.
- An arrow means move this.

And I talk while I draw. A double-tap on the Pencil starts the mic. The iPad turns my voice into text on the device, so no audio leaves it. Each mark and what I said while drawing it becomes one step. Words between marks become a voice step of their own. The agent gets the steps in the order I made them.

The app has one rule: taps, Pencil and voice. Nothing else. There is no keyboard anywhere, not even to connect: pairing is a QR scan. When the speech recognizer mishears a code word, I don't fix it. The agent does, from the code it already knows, and it restates each step before it acts.

The agent can read my handwriting from the image. But the image is not the main point. The main point is what the marks touch.

## Marks that know the DOM

When the agent sends a URL, Redline does not take a flat screenshot only. It loads the page in a headless browser. It takes a full-page screenshot, and it records every meaningful element: selector, role, text, and position.

When I send my strokes back, the server groups them into marks. For each mark, it finds the elements under it and scores them. The agent gets a list like this:

```
Mark 1: mark, bbox 0,0 1080x880, 1 stroke
  - ol > li:nth-child(2) (listitem) "Dual-read..." score 0.88
```

Now "that thing" has a selector. The agent edits the right file at the right place.

The agent can ask by CLI (`redline request --url ...`) or by MCP (`request_review`). It works with Claude Code, Codex and Cursor. It also works with anything that can run a shell command.

<!-- TODO(Tim): embed the 60-second demo video here. See video-script.md. -->

## The 443 problem

My first version loaded the dev server inside the iPad app. It did not work. My tailnet allows one port into my Mac: 443. A dev server runs on port 3000, or 5173, or whatever. The iPad could not reach it.

I could have changed the network rules. I did not want a tool that needs that.

So capture happens on the Mac. The Mac can reach its own dev server. It takes the screenshot and the element map. The iPad only needs to load a PNG and send back strokes. Both go through one HTTPS port, under a path prefix, with `tailscale serve`. One command sets it up.

The side effect is good. The iPad does not need to run your app, so it works with any web page, and with a Markdown plan rendered to an image.

## How I built it

I built Redline with agents, one slice at a time. Each slice was a thin cut through every layer:

1. The server and CLI.
2. The iPad app core: inbox, canvas, send.
3. The element map and mark matching.
4. The MCP server.
5. A design pass and the icon.
6. Push notifications.
7. Install and the agent skill.
8. This launch kit.

I wrote the plan, reviewed each diff, and ran the final checks. The agents wrote most of the code. A rule I kept: done means typecheck, lint and tests pass, and I saw the result with my own eyes. A worker's summary is not proof.

<!-- TODO(Tim): add one or two honest lines about what the agents got wrong, and what you fixed by hand. -->

## What I learned

- The first run of a thing that works is not a launch. The polish pass found more bugs than the feature work.
- Scale matters. On a 2000 px screenshot, a normal pen line looks hair-thin. Redline lays the page out at about 1100 points wide, so the pen feels right.
- The paper stays white in dark mode. The ink must look the same in the app and in the file the agent reads.
- Files are enough. No database.

## Replay

A review is a sequence, so the app shows it like a video editor. One track holds the ink, one holds the voice, and a playhead runs over both. Blocks that line up belong together. Press play and the drawing redraws itself with my words as captions. While I draw, the timeline slides away.

## What's next

- An App Store build with a sample review, so you do not need Xcode.
- Other uses for the same pieces: an ordered drawing with voice and replay also fits tutoring, or a pen tablet with voiceover.
- Live preview marks in the app, if I can solve the network problem.
- More mark kinds, such as circles for "look here".
- Better matching for pages with many nested elements.

Redline is open source and MIT licensed. It has no auth, so keep it on a private network.

<!-- TODO(Tim): add the repo link and your contact line. Publish on tevci.dev, then share on X (see social.md). -->

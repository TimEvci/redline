# Social drafts

## X / Bluesky (max 280 characters)

I built Redline. My coding agent asks for a review. I draw on it with Apple Pencil on my iPad. The agent gets my marks back, mapped to the exact DOM elements I pointed at. Open source, MIT. <!-- TODO(Tim): repo link and video --> 

## LinkedIn (about 120 words)

Reviewing AI-built UI in text is slow. I type "the second card, the padding is off", and the agent guesses which element I mean.

So I built Redline. An agent asks for a review. The page shows up in an app on my iPad. I draw on it with Apple Pencil: red for change, a cross for remove, an arrow for move, a circled number for a margin note.

The agent gets the marks back. For a web page, each mark lists the DOM elements under it, with selectors and match scores. No guessing.

It runs on my Mac, works with Claude Code, Codex and Cursor over MCP, and reaches the iPad through Tailscale. I built it with agents, one slice at a time.

It is open source (MIT). <!-- TODO(Tim): repo link, video, one personal line -->

## Thread (4 posts)

1. Reviewing agent-built UI in text is slow. "The second card, the padding is off." The agent guesses wrong. So I built Redline: I draw on the work with Apple Pencil, and the agent gets exact elements back. <!-- TODO(Tim): video -->

2. How it works: the agent runs `redline request --url ...`. The Mac captures the page and its element map. The request lands on my iPad. I draw, tap Send. The server matches each mark to the DOM elements under it.

3. The hard part: my tailnet allows only port 443. The iPad cannot load a dev server. So capture happens on the Mac, and the iPad only sees a PNG. One `tailscale serve` path does the rest.

4. Built with agents, slice by slice. Works with Claude Code, Codex and Cursor over MCP. Open source, MIT. No auth, so keep it on a private network. <!-- TODO(Tim): repo link -->

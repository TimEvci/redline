# I'd rather draw than type

Yesterday I was polishing a UI with my coding agent, and I caught myself making up a vocabulary. "The card under pricing." "The second button in the header." Make this bigger. Make that smaller. Make it feel more polished. I took a screenshot of one corner, sent it, typed "this doesn't look good," and waited. Then I did it again.

It took a lot of time, and the result still wasn't it. Some things are hard to describe without pointing at them.

## Pen and paper

I was born in the nineties, so I still pick up pen and paper to think. When I want a wireframe, a flow chart or a graph, I draw it, take a photo and send it to my agent. A picture really is worth a thousand words.

That works for new ideas. It doesn't work for polishing a screen that already exists. For that, I need to draw on the screen itself.

I had the tool for it already. In 2022 I bought an iPad mini and an Apple Pencil. The plan was to read books on software and personal growth and annotate them, the way some people mark up their paperbacks, but without the paper trail. It was never seamless. I didn't enjoy it, and I gave up. Since then the iPad has mostly been for shows and films.

Yesterday I thought: why not use it for this?

## Draw and talk

I have large hands, and I never liked typing on a phone or an iPad mini. I want a real keyboard or none at all. So the app has one rule: taps, Pencil and voice. Nothing else.

The Apple Pencil already has a double-tap. Normally it switches between the pen and the eraser. In Redline, a double-tap turns on the mic. I draw on the page and talk while I draw. Every mark, and what I said while I made it, becomes a step. The steps sit on a timeline, a bit like a video editor, so I can replay a review and redo a step I got wrong.

It doesn't have to be a UI. Agents run on Markdown files: plans, specs, docs. On the iPad I can read them properly, underline a line and say what's wrong with it.

<!-- TODO: the 60-second demo video. See video-script.md. -->

## How it reaches the agent

I already run my agents in T3 Code, and I reach my Mac from anywhere with Tailscale. So the setup was obvious: a small server on the Mac at home, a CLI and an MCP server for the agent, and the iPad app at the other end.

The agent asks for a review. A notification lands on my iPad. I draw, talk and tap Send. The agent gets back the steps: what I drew, what I said, and what is under each mark.

That last part matters most. When the agent sends a URL, my Mac loads the page and records every element on it. If I scratch out a title and say "call this something else," the agent knows I mean the `h1`. It doesn't have to guess.

```
TODO: paste the output of one real review from the current build.
```

For a Markdown file, each step points to the exact source lines.

Setup follows the same idea. There are no shell scripts to copy. The repo has an agent skill, and you paste one line into your agent:

```text
Set up Redline from github.com/TimEvci/redline and connect my iPad.
```

I think that's how tools get installed now, and I wanted to respect that.

## Fifteen minutes, then a day

I started with a throwaway prototype called Ink, because I didn't expect it to work. It worked in fifteen minutes. Within the hour, the basics were there.

Then I rebuilt it properly as Redline. From that point I used the tool to improve the tool. I opened the app on my iPad, wrote "this is good" and "this is not" with the Pencil, talked through what bothered me, and sent it to the agent building the app. It's a bit funny, and it's also the best test I could ask for.

It feels quick. Reviewing a UI is snappy now, and not being forced to type is a relief. Voice depends on the iPad understanding you. Mine mostly does, and the agent fixes misheard code words from context.

About 24 hours later, it's a product. I ran security audits, because it runs on my own network and I didn't want to get that wrong. Then came the parts I care about most: gestures, animations, haptics, a legal pad look, and a Pencil squeeze on the newer Pencils.

## Make it work, make it right

I think of it with the 80/20 rule. Making it work is 20% of the effort for 80% of the result. A bit more effort takes you to 90%, and that last stretch is what you feel: how snappy it is, the gestures, the animations, the small interactions. Most of it is psychology. You notice when it's there, even if you can't name it.

In the age of AI, I think that stretch matters more, not less. A lot of slop is going out. Ten percent more effort makes a product feel made by someone. Artisanal, if you like.

## Make do with what you have

I don't expect many people to use this. You need a Mac, an iPad and a Pencil, and not everyone has those. That's fine.

The point is to make the most of what you already have. I had an iPad I barely used, a Pencil in a drawer and a habit of thinking on paper. One day later, they're how I review my agents' work. You don't need to buy anything new. Improving your own setup can make you a lot more productive.

Redline is open source and MIT licensed. Take it and change it to fit you. A TestFlight build is coming, so you won't need Xcode to try it.

<!-- TODO: repo link and contact line. The repo is private: make it public before you publish. -->

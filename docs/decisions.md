# Decisions

## Why the content scale is k = max(1, width / 1100)

A full-page screenshot can be 2000 px wide or more. If the canvas used one point per pixel, the pen line would look hair-thin on a wide page. The app lays the image out at `pixels / k` points, so a wide page shrinks to about 1100 pt and the pen keeps its normal weight. Pages narrower than 1100 px keep k = 1.

## Why Redline sends again on its own only after a lost MCP session

A second send can post the review twice. The MCP spec says a server answers 404 to a request with an ended session id, and did not process it. Only then is a retry safe, and only after the thread shows no message with the review nonce. Any other failure makes the send uncertain, and you decide after Redline checks the thread.

## Why a mapped review never falls back to image only on its own

A message with selectors tells the agent which elements you meant. If the element map is stale or does not match the image, those selectors would be wrong. Redline stops and names the marks to redo. You can choose to send the image only.

## Why the tests use scripted replies and not a live T3 Code

The checks run on any Mac and in CI with no account or network. Each network test scripts only the replies it needs through `URLProtocol`, and it tests the app's own sources. A live T3 Code run on an iPad is still the proof for sign-in and real agent runs.

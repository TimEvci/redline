# Decisions

## Why capture happens on the Mac and not in a WKWebView on the iPad

The tailnet allows only port 443 into the Mac. A dev server runs on some other port, so the iPad cannot load it. The Mac loads the URL in headless Chromium, takes a full-page screenshot, and records the element map. The iPad only ever sees a PNG.

## Why the server works behind any path prefix

Port 443 is shared. `tailscale serve --set-path /redline` mounts Redline under a prefix next to other services. The server accepts requests with or without the prefix, and the app builds every URL from one base address.

## Why the content scale is k = max(1, width / 1100)

A full-page screenshot can be 2000 px wide or more. If the canvas used one point per pixel, the pen line would look hair-thin on a wide page. The app lays the image out at `pixels / k` points, so a wide page shrinks to about 1100 pt and the pen keeps its normal weight. Pages narrower than 1100 px keep k = 1.

## Why the paper is always white

The annotated PNG has a white page. If the app showed a dark page in dark mode, the ink would look different on screen than in the file the agent reads. The app around the paper changes with the theme. The paper does not.

## Why push is optional

Push needs a paid Apple developer account and an APNs key. Many people will not have one. Without it, the app works: you open it and refresh. Push turns on only when all three `REDLINE_APNS_*` values are set.

## Why files instead of a database

An item is an image, a few JSON files and a PNG. Files are easy to read, copy and delete by hand, and agents can open them directly. One user and one Mac do not need a database. Revisit this if you need many users or search.

## Why no auth

The server binds to `127.0.0.1` and you reach it only through a private network (Tailscale). The network is the access control. Adding tokens would add setup for every agent and device, and it would not help if you exposed the port publicly anyway. Do not expose it publicly.

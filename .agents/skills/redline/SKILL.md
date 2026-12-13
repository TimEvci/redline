---
name: redline
description: Set up Redline for iPad with an existing T3 Code host on this Mac. Use when asked to connect Redline, show its setup QR or renew read-only image access. Do not use to send a review or grant file access.
---

Run `scripts/setup --check` from this skill folder on the Mac that runs T3 Code. It checks the local host and the QR renderer without issuing a credential.

For an explicit setup request run `scripts/setup` locally in a visible Mac desktop session. If the correct public HTTPS MCP address is already known, pass it as the only argument. Otherwise the Mac dialog asks for the address from T3 Code → Settings → Sharing & access → MCP URL. The shared relay URL and localhost cannot identify the remote endpoint.

Tell the reviewer to tap Scan QR code on the Connect screen in Redline and scan the Mac window, check the host, and approve sign-in in T3. Supervised allows sending to threads. The QR grants only read access for images. T3 may need a separate browser sign-in or one-time code. Keep credentials and the QR off chat, logs and recordings.

Stop on an unreachable host or identity mismatch. Never enable remote access, replace an existing pairing, or issue a wider grant. A five-minute QR is single use. Generate another only on request.

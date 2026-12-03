# Architecture

## System boundaries

```mermaid
flowchart LR
    subgraph Agents
        CLI["redline request (CLI)"]
        MCP["redline mcp (stdio)"]
    end
    subgraph Mac
        TS["tailscale serve :443 /redline"]
        SRV["Bun server 127.0.0.1:4848"]
        PW["Headless Chromium (URL capture)"]
        FS[("~/.redline: items/, devices.json, env")]
    end
    APNS["APNs"]
    APP["iPad / iPhone app"]

    CLI -->|HTTP, loopback| SRV
    MCP -->|HTTP, loopback| SRV
    SRV --> PW
    SRV --> FS
    SRV -->|push on new item| APNS
    APNS --> APP
    APP -->|HTTPS 443, path prefix| TS
    TS -->|prefix stripped| SRV
```

Agents talk to the server on loopback. The app talks to it through `tailscale serve`, on port 443 only. The server never leaves loopback.

## Item lifecycle

```mermaid
stateDiagram-v2
    [*] --> pending: POST /api/items
    pending --> done: POST /api/items/:id/review
    pending --> [*]: DELETE
    done --> [*]: DELETE
```

1. An agent creates an item with an image, or with a URL. For a URL, the server captures a full-page screenshot and an element map (`selector`, `role`, `text`, `rect`).
2. The item is `pending`. The server pushes an alert to each registered device.
3. The app shows the image. You draw. Send posts the strokes and the annotated PNG.
4. The server turns each step the app sent into a mark and matches it to the elements it overlaps. A step with speech and no strokes becomes a `voice` mark with `bbox: null`. Without steps (old clients) it groups strokes by distance and attaches speech by time. The item becomes `done`. A second review of the same item returns 409.
5. The waiting agent polls, downloads the annotated image and `review.json`, and reads the marks.

## Storage

Each item is a folder under `~/.redline/items/<id>/`: the image, the optional element map, and after review the annotated PNG and `review.json`. Registered devices live in `~/.redline/devices.json`.

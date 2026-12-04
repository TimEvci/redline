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
    CLI --> PW
    MCP --> PW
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

- For a URL, the CLI or MCP client captures the page and an element map (`selector`, `role`, `text`, `rect`) before it posts the item.
- One review per item; a second returns 409.
- A step with speech and no strokes becomes a `voice` mark with `bbox: null`.

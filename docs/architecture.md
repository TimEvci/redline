# Architecture

## System boundaries

```mermaid
flowchart LR
    subgraph iPad
        APP["Redline app"]
        CB["Loopback receiver 127.0.0.1 (OAuth redirect)"]
        KC[("Keychain: T3 Code token")]
    end
    subgraph Host["T3 Code host"]
        DEVICE["Device session and thread API"]
        MCP["MCP endpoint"]
        UP["Upload URL"]
        TH[("Projects and threads")]
    end
    BR["Browser sign-in"]

    APP -->|Direct pairing over HTTPS| DEVICE
    DEVICE --> TH
    APP -->|OAuth discovery, register, token| MCP
    APP --> BR
    BR -->|redirect with code| CB
    APP --> KC
    APP -->|JSON-RPC over HTTPS, JSON or SSE replies| MCP
    APP -->|marked image bytes| UP
    MCP --> TH
```

The app is the only client code. It has no server of its own.

## Source map

- `ios/Redline/T3OAuth.swift`: OAuth discovery, client registration, PKCE and the loopback redirect receiver.
- `ios/Redline/T3Mcp.swift`: the MCP client (`T3McpClient`) and the T3 Code tools (`T3Api`).
- `ios/Redline/T3Review.swift`: element map checks (`T3Mapping`), the message text (`T3ReviewMessage`) and one round trip (`T3Reviewer`).
- `ios/Redline/T3Delivery.swift`: the send state for one review (`T3Delivery`).

## Direct pairing

The native client reads the T3 environment and thread windows. It asks for an upload URL, posts the image and dispatches one message in the source thread. It follows the run in the thread window and looks for a matching revision. A direct device session and an MCP token have separate permissions. Only the device session can fetch thread images.

## One MCP send

```mermaid
sequenceDiagram
    participant D as T3Delivery
    participant R as T3Reviewer
    participant T as T3 Code
    D->>R: prepare
    R->>T: t3_thread_read (newest capture, only with an element map)
    R->>T: t3_attachment_prepare_upload, then upload the bytes
    D->>R: deliver
    R->>T: t3_thread_send_attachments
    alt no confirmation
        R->>T: t3_thread_read (look for the review nonce)
        R->>T: send again only after a lost MCP session
    end
    D->>R: outcome
    R->>T: t3_thread_wait, then t3_thread_read (the reply)
```

## Send states

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> uploading: Send
    uploading --> delivering: image uploaded
    uploading --> failed: error or cancel, nothing sent
    delivering --> waiting: send confirmed or found in the thread
    delivering --> uncertain: send not confirmed
    waiting --> replied
    waiting --> needsInput: the agent asks a question
    waiting --> stopped: reply wait failed or cancelled
    uncertain --> waiting: Check again finds the review
    uncertain --> failed: Check again does not find it
    stopped --> waiting: Check again
    needsInput --> waiting: Check again
    failed --> uploading: Send again, same thread
```

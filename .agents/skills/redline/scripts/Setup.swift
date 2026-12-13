import AppKit
import CoreImage

func stop(_ reason: String) -> Never {
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit(1)
}

func origin(_ text: String) -> URL? {
    guard var url = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          url.scheme == "https", let host = url.host?.lowercased(), !host.isEmpty,
          !["localhost", "127.0.0.1", "::1", "[::1]", "relay.t3.codes", "app.t3.codes"].contains(host),
          url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
          ["", "/", "/mcp", "/mcp/"].contains(url.path) else { return nil }
    url.path = ""
    return url.url
}

func run(_ args: [String]) -> Data {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    proc.arguments = args
    let pipe = Pipe()
    proc.standardOutput = pipe
    proc.standardError = FileHandle.nullDevice
    do { try proc.run() } catch { stop("Could not start the setup tools.") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else { stop("Check T3 Code and the host address. Setup stopped.") }
    return data
}

func environment(_ url: URL) -> String {
    let data = run(["/usr/bin/curl", "-q", "--fail", "--silent", "--max-time", "8", url.appending(path: ".well-known/t3/environment").absoluteString])
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let id = obj["environmentId"] as? String, !id.isEmpty else { stop("No T3 environment at this address.") }
    return id
}

func qr(_ value: String) -> NSImage {
    let filter = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(value.utf8), "inputCorrectionLevel": "M"])!
    let code = filter.outputImage!
    let padded = code.composited(over: CIImage(color: .white)).cropped(to: code.extent.insetBy(dx: -4, dy: -4))
    let scale = max(1, floor(340 / padded.extent.width))
    let image = padded.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let cg = CIContext().createCGImage(image, from: image.extent)!
    return NSImage(cgImage: cg, size: image.extent.size)
}

func pairingURL(_ data: Data, host: URL) -> String? {
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          obj["scopes"] as? [String] == ["orchestration:read"],
          let token = obj["credential"] as? String, !token.isEmpty,
          let url = obj["pairUrl"] as? String, var expected = URLComponents(url: host.appending(path: "pair"), resolvingAgainstBaseURL: false)
    else { return nil }
    expected.fragment = "token=" + token
    return expected.string == url ? url : nil
}

let args = CommandLine.arguments.dropFirst()
let base = ProcessInfo.processInfo.environment["T3CODE_HOME"] ?? NSHomeDirectory() + "/.t3"
guard let runtime = FileManager.default.contents(atPath: base + "/userdata/server-runtime.json"),
      let config = try? JSONSerialization.jsonObject(with: runtime) as? [String: Any],
      let port = config["port"] as? Int, (1...65535).contains(port) else { stop("Open T3 Code on this Mac first.") }
let local = environment(URL(string: "http://127.0.0.1:\(port)")!)
_ = run(["t3", "auth", "pairing", "create", "--help"])
if args.first == "--check" {
    let demo = "https://host.example.com/pair#token=QRDEMO123456"
    let example = origin("https://host.example.com/mcp")!
    let data = try JSONSerialization.data(withJSONObject: ["credential":"QRDEMO123456","pairUrl":demo,"scopes":["orchestration:read"]] as [String: Any])
    guard pairingURL(data, host: example) == demo, pairingURL(data, host: origin("https://wrong.example.com")!) == nil,
          origin("https://relay.t3.codes") == nil, origin("http://host.example.com") == nil,
          qr(demo).size.width > 120 else { stop("Setup self-check failed.") }
    print("T3 is running. QR self-check passed. No code issued.")
    exit(0)
}
guard args.count <= 1 else { stop("Use setup [HTTPS-MCP-address].") }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.activate(ignoringOtherApps: true)
let remote: URL
if let supplied = args.first {
    guard let url = origin(supplied) else { stop("Use the machine’s HTTPS MCP URL.") }
    remote = url
} else {
    let ask = NSAlert()
    ask.messageText = "Connect Redline"
    ask.informativeText = "In T3 Code → Settings → Sharing & access, copy MCP URL. Use it here to verify this Mac and show a read-only image pairing QR for five minutes."
    ask.addButton(withTitle: "Use copied MCP URL")
    ask.addButton(withTitle: "Cancel")
    guard ask.runModal() == .alertFirstButtonReturn else { exit(0) }
    guard let value = NSPasteboard.general.string(forType: .string), let url = origin(value) else { stop("Copy this machine’s HTTPS MCP URL.") }
    remote = url
}
guard environment(remote) == local else { stop("The address points to a different T3 host.") }
let reply = run(["t3","auth","pairing","create","--scope","orchestration:read","--ttl","5m","--label","Redline iPad images","--base-url",remote.absoluteString,"--json"])
guard let pair = pairingURL(reply, host: remote) else { stop("Unexpected pairing response. No code displayed.") }
let alert = NSAlert()
alert.messageText = "Scan in Redline"
alert.informativeText = "On your iPad, choose Scan QR. Read-only image access for " + remote.absoluteString + ". This code expires in five minutes."
alert.addButton(withTitle: "Done")
let view = NSImageView(image: qr(pair))
view.frame = NSRect(origin: .zero, size: view.image!.size)
alert.accessoryView = view
alert.window.sharingType = .none
DispatchQueue.main.asyncAfter(deadline: .now() + 295) { NSApp.abortModal() }
alert.runModal()

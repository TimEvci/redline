import Foundation
import Testing

enum Repo {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static let files: [String] = {
        let git = Process()
        git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        git.arguments = ["ls-files", "--cached", "--others", "--exclude-standard"]
        git.currentDirectoryURL = root
        let pipe = Pipe()
        git.standardOutput = pipe
        try? git.run()
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        git.waitUntilExit()
        return String(decoding: out, as: UTF8.self).split(separator: "\n").map(String.init).filter { isFile($0) }
    }()

    static func isFile(_ rel: String) -> Bool {
        var dir: ObjCBool = false
        let path = root.appendingPathComponent(rel).path
        guard FileManager.default.fileExists(atPath: path, isDirectory: &dir), !dir.boolValue else { return false }
        return (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) == nil
    }

    static func exists(_ rel: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(rel).path) }

    static func read(_ rel: String) -> String {
        (try? String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)) ?? ""
    }

    static func lines(_ rel: String) -> [String] { read(rel).components(separatedBy: "\n") }

    static func matches(_ pattern: String, in text: String, group: Int = 0) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return ["bad pattern \(pattern)"] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
            Range(m.range(at: group), in: text).map { String(text[$0]) }
        }
    }

    static func test(_ pattern: String, _ text: String) -> Bool { !matches(pattern, in: text).isEmpty }
}

@Test func theRepoListsItsFiles() {
    #expect(Repo.files.contains("ios/project.yml"))
}

@Test func noPersonalDataInRepoFiles() {
    let binary = #"\.(png|jpg|jpeg|gif|pdf|ttf|otf|svg|mov|mp4)$"#
    var hits: [String] = []
    for rel in Repo.files where !Repo.test("(?i)" + binary, rel) {
        for (i, line) in Repo.lines(rel).enumerated() {
            let loc = "\(rel):\(i + 1)"
            for email in Repo.matches(#"[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}"#, in: line) {
                let lower = email.lowercased()
                if lower.hasSuffix("@example.com") || lower.hasPrefix("git@") || Repo.test(#"@\d+(?:\.\d+)?x\."#, lower) { continue }
                hits.append("\(loc): email \(email)")
            }
            for ip in Repo.matches(#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, in: line) where ip != "127.0.0.1" && ip != "0.0.0.0" {
                hits.append("\(loc): IPv4 \(ip)")
            }
            for home in Repo.matches(#"(?:^|[^a-zA-Z0-9_./-])(/(?:Users|home)/[a-zA-Z0-9._-]+)"#, in: line, group: 1) {
                hits.append("\(loc): home path \(home)")
            }
            for host in Repo.matches(#"(?i)[a-zA-Z0-9.-]+\.ts\.net\b"#, in: line) {
                let lower = host.lowercased()
                if lower != "example.ts.net" && !lower.hasSuffix(".example.ts.net") { hits.append("\(loc): tailnet \(host)") }
            }
            for team in Repo.matches(#"DEVELOPMENT_TEAM\s*[:=]\s*([^\s;#]+)"#, in: line, group: 1) where team != "YOURTEAMID" {
                hits.append("\(loc): DEVELOPMENT_TEAM \(team)")
            }
        }
    }
    #expect(hits == [])
}

@Test func swiftCommentsStartWithWhy() {
    var hits: [String] = []
    for rel in Repo.files where rel.hasPrefix("ios/") && rel.hasSuffix(".swift") {
        var continuesWhy = false
        for (i, line) in Repo.lines(rel).enumerated() {
            let ownLine = Repo.test(#"^\s*//"#, line)
            let body = (Repo.matches(#"^\s*//(.*)$"#, in: line, group: 1).first ?? Repo.matches(#"\s//(.*)$"#, in: line, group: 1).first)?
                .trimmingCharacters(in: .whitespaces)
            if let body {
                let directive = i == 0 && body.hasPrefix("swift-tools-version:")
                let ok = body.hasPrefix("Why:") || directive || (ownLine && continuesWhy)
                if !ok { hits.append("\(rel):\(i + 1): \(line.trimmingCharacters(in: .whitespaces))") }
                continuesWhy = ownLine && ok && !directive
            } else {
                continuesWhy = false
            }
            if let block = Repo.matches(#"(?:^|\s)/\*([\s\S]*?)(?:\*/|$)"#, in: line, group: 1).first,
               !block.trimmingCharacters(in: .whitespaces).hasPrefix("Why:") {
                hits.append("\(rel):\(i + 1): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
    #expect(hits == [])
}

@Test func appViewsUseThemeFontsAndColors() {
    let badFont = #"\.font\(\.(?:body|title\d*|headline|subheadline|footnote|caption\d*|callout|largeTitle)\b"#
    let named = "red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown|white|gray|black|primary|secondary"
    let badColor = #"\b(?:Color|UIColor)\((?:red|white|hue):|\bColor\(hex\b|\bUIColor\.system[A-Z]|\b(?:Color|UIColor)\.(?:"# + named
        + #")\b|\.(?:foregroundStyle|foregroundColor|tint|background|fill|stroke)\(\.(?:"# + named + #")\b"#
    var hits: [String] = []
    for rel in Repo.files where rel.hasPrefix("ios/Redline/") && rel.hasSuffix(".swift") && rel != "ios/Redline/Theme.swift" {
        for (i, line) in Repo.lines(rel).enumerated() where Repo.test(badFont, line) || Repo.test(badColor, line) {
            hits.append("\(rel):\(i + 1): \(line.trimmingCharacters(in: .whitespaces))")
        }
    }
    #expect(hits == [])
}

@Test func readmeImagesLinksAndAnchorsResolve() {
    let text = Repo.read("README.md")
    let slugs = Set(Repo.matches(#"(?m)^#{1,6} (.+)$"#, in: text, group: 1).map { heading in
        String(heading.lowercased().unicodeScalars.filter { CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789 -").contains($0) })
            .replacingOccurrences(of: " ", with: "-")
    })
    let targets = Repo.matches(#"(?:src|srcset|href)="([^"]+)""#, in: text, group: 1) + Repo.matches(#"\]\(([^)\s]+)\)"#, in: text, group: 1)
    let missing = targets.filter { target in
        if target.hasPrefix("http://") || target.hasPrefix("https://") { return false }
        if target.hasPrefix("#") { return !slugs.contains(String(target.dropFirst())) }
        return !Repo.exists(String(target.split(separator: "#").first ?? ""))
    }
    #expect(!targets.isEmpty)
    #expect(missing == [])
}

@Test func backtickedRepoPathsInDocsExist() {
    let docs = ["AGENTS.md", "README.md", "DESIGN.md", "docs/architecture.md", "docs/decisions.md", "docs/reference.md"]
    let allowedMissing: Set<String> = ["ios/Local.xcconfig", "ios/Redline.xcodeproj"]
    var missing: [String] = []
    for doc in docs where Repo.exists(doc) {
        for span in Repo.matches("`([^`\n]+)`", in: Repo.read(doc), group: 1) {
            for raw in span.split(whereSeparator: \.isWhitespace) {
                var path = String(raw)
                while let first = path.first, "\"'(".contains(first) { path.removeFirst() }
                while let last = path.last, "\"'),.:;".contains(last) { path.removeLast() }
                guard Repo.test(#"^(ios|docs|design|bin|\.agents|\.github)/"#, path), !Repo.test("[*<>]", path) else { continue }
                while path.hasSuffix("/") { path.removeLast() }
                if !allowedMissing.contains(path) && !Repo.exists(path) { missing.append("\(doc): \(path)") }
            }
        }
    }
    #expect(missing == [])
}

@Test func noTypeScriptOrBunToolingComesBack() {
    let banned: Set<String> = ["package.json", "bun.lock", "bun.lockb", "tsconfig.json", "biome.json", "bunfig.toml"]
    let hits = Repo.files.filter { rel in
        banned.contains((rel as NSString).lastPathComponent) || Repo.test(#"\.(ts|tsx|mts|cts)$"#, rel) || rel.hasPrefix("node_modules/")
    }
    #expect(hits == [])
}

@Test func privacyManifestDeclaresRequiredReasonAPIs() {
    let manifest = Repo.read("ios/Redline/PrivacyInfo.xcprivacy")
    let app = Repo.files.filter { $0.hasPrefix("ios/Redline/") && $0.hasSuffix(".swift") }.map(Repo.read).joined(separator: "\n")
    let rules: [(uses: String, category: String, reason: String)] = [
        (#"\bUserDefaults\b|@AppStorage"#, "NSPrivacyAccessedAPICategoryUserDefaults", "CA92.1"),
        (#"\bmach_absolute_time\b|\bsystemUptime\b"#, "NSPrivacyAccessedAPICategorySystemBootTime", "35F9.1"),
        (#"\bcontentModificationDate\b|\bfileModificationDate\b|\bcreationDateKey\b|\.modificationDate\b"#, "NSPrivacyAccessedAPICategoryFileTimestamp", "C617.1"),
        (#"\bvolumeAvailableCapacity"#, "NSPrivacyAccessedAPICategoryDiskSpace", "E174.1"),
        (#"\bactiveInputModes\b"#, "NSPrivacyAccessedAPICategoryActiveKeyboards", "54BD.1"),
    ]
    let missing = rules.filter { Repo.test($0.uses, app) && !(manifest.contains($0.category) && manifest.contains($0.reason)) }.map(\.category)
    #expect(missing == [])
}

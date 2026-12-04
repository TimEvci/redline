import Foundation
import UserNotifications

final class NotificationService: UNNotificationServiceExtension, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: ((UNNotificationContent) -> Void)?
    private var best: UNNotificationContent?
    private var task: Task<Void, Never>?

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        let original = request.content
        lock.withLock {
            handler = contentHandler
            best = original
        }
        guard let itemId = original.userInfo["itemId"] as? String,
              let base = SharedConfig.sharedServerURL,
              let url = SharedConfig.endpoint(base: base, path: "/api/items/\(itemId)/thumb?w=480")
        else {
            finish(original)
            return
        }
        task = Task { [weak self] in
            let download = await Self.download(from: url)
            self?.complete(with: download)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        task?.cancel()
        let content = lock.withLock { best }
        if let content { finish(content) }
    }

    private func finish(_ content: UNNotificationContent) {
        let pending = lock.withLock {
            let pending = handler
            handler = nil
            return pending
        }
        pending?(content)
    }

    private func complete(with download: Download?) {
        guard let original = lock.withLock({ best }) else { return }
        guard let download, let content = Self.attaching(download, to: original) else {
            finish(original)
            return
        }
        lock.withLock { best = content }
        finish(content)
    }

    private struct Download: Sendable {
        let data: Data
        let ext: String
    }

    private static func download(from url: URL) async -> Download? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              !data.isEmpty,
              let ext = fileExtension(for: http.mimeType)
        else { return nil }
        return Download(data: data, ext: ext)
    }

    private static func attaching(_ download: Download, to original: UNNotificationContent) -> UNNotificationContent? {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(download.ext)
        guard (try? download.data.write(to: file)) != nil,
              let attachment = try? UNNotificationAttachment(identifier: "thumbnail", url: file),
              let mutable = original.mutableCopy() as? UNMutableNotificationContent
        else { return nil }
        mutable.attachments = [attachment]
        return mutable
    }

    private static func fileExtension(for mime: String?) -> String? {
        switch mime?.lowercased() {
        case "image/png": "png"
        case "image/jpeg", "image/jpg": "jpg"
        case "image/webp": "webp"
        default: nil
        }
    }
}

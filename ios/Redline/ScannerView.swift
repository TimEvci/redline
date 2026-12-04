import AVFoundation
import SwiftUI
import VisionKit

@MainActor
enum ScannerSupport {
    static var cameraDenied: Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        return status == .denied || status == .restricted
    }

    static var showButton: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "RedlineDebugForceScanButton") { return true }
        #endif
        guard DataScannerViewController.isSupported else { return false }
        // Why: isAvailable is false when access is denied, but the sheet must still explain how to fix it.
        return DataScannerViewController.isAvailable || cameraDenied
    }
}

struct ScannerSheet: View {
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    private var denied: Bool { ScannerSupport.cameraDenied }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Theme.surfaceSunken
                    if denied {
                        deniedState
                    } else if DataScannerViewController.isSupported {
                        QRScanner(onPayload: handle)
                    }
                }
                footer
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Scan pairing code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            if let message {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(Theme.danger).frame(width: 6, height: 6)
                    Text(message)
                        .padFont(.note)
                        .foregroundStyle(Theme.textSecondary)
                }
                .transition(.opacity)
                .accessibilityElement(children: .combine)
            }
            Text("On your Mac, run `redline pair`.")
                .padFont(.meta)
                .foregroundStyle(Theme.textTertiary)
        }
        .animation(.easeOut(duration: 0.2), value: message)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.screen)
    }

    private var deniedState: some View {
        VStack(spacing: Space.s16) {
            Text("Camera access is off. Turn it on in Settings to scan the code.")
                .padFont(.body)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(Space.screen)
    }

    private func handle(_ payload: String) -> Bool {
        guard let target = AppModel.pairingTarget(scanned: payload) else {
            Haptics.error()
            message = "That code isn\u{2019}t a Redline pairing code."
            return false
        }
        Haptics.light()
        onCode(target)
        dismiss()
        return true
    }
}

private struct QRScanner: UIViewControllerRepresentable {
    let onPayload: (String) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(onPayload: onPayload) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        context.coordinator.onPayload = onPayload
        if !controller.isScanning, !context.coordinator.finished {
            try? controller.startScanning()
        }
    }

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onPayload: (String) -> Bool
        var finished = false
        private var lastRejected: String?

        init(onPayload: @escaping (String) -> Bool) { self.onPayload = onPayload }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !finished else { return }
            for case .barcode(let code) in addedItems {
                guard let payload = code.payloadStringValue, payload != lastRejected else { continue }
                if onPayload(payload) {
                    finished = true
                    scanner.stopScanning()
                    return
                }
                lastRejected = payload
            }
        }
    }
}

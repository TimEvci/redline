import SwiftUI
import VisionKit

struct PairingScannerSheet: View {
    let found: (String) -> Void
    let cancel: () -> Void
    @State private var rejected = false

    private var supported: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    var body: some View {
        ZStack(alignment: .top) {
            WaveInk.background.ignoresSafeArea()
            if supported {
                PairingScanner { value in
                    if T3SetupLink.target(value) != nil { found(value) } else { rejected = true }
                }
                .ignoresSafeArea()
            } else {
                Text("This iPad cannot scan here. Paste the pairing link instead.")
                    .font(WaveInk.font(18, .medium))
                    .foregroundStyle(WaveInk.secondary)
                    .multilineTextAlignment(.center)
                    .padding(32)
                    .frame(maxHeight: .infinity)
            }
            HStack {
                Text(!supported ? "Scan QR code" : rejected ? "That code is not a T3 Code pairing link." : "Point the camera at the QR code on your computer.")
                    .font(WaveInk.font(17, .semibold))
                    .foregroundStyle(rejected ? WaveInk.coral : WaveInk.text)
                Spacer()
                Button("Cancel", action: cancel)
                    .font(WaveInk.font(17, .semibold))
                    .foregroundStyle(WaveInk.text)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
            .padding(16)
        }
    }
}

private struct PairingScanner: UIViewControllerRepresentable {
    let scanned: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(scanned: scanned) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let scanned: (String) -> Void
        private var done = false

        init(scanned: @escaping (String) -> Void) { self.scanned = scanned }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for case .barcode(let code) in addedItems {
                guard let value = code.payloadStringValue else { continue }
                if T3SetupLink.target(value) != nil { done = true }
                scanned(value)
                return
            }
        }
    }
}

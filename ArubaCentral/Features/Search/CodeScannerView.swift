import SwiftUI
import VisionKit

/// The parts of a scanned label worth looking up.
enum DeviceCode {
    /// The whole code, then any long word in it: some labels wrap the serial number in a web address.
    static func candidates(in code: String) -> [String] {
        let whole = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = whole.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 8 }
        return ([whole] + words).reduce(into: [String]()) { list, next in
            if next.count >= 6, !list.contains(next) { list.append(next) }
        }
    }
}

/// Points the camera at a label and closes when a code matches something on the network.
struct CodeScannerView: View {
    /// Returns true if the code was found, which ends the scan.
    let onCode: (String) -> Bool
    /// Searches for a code that matched nothing.
    let onSearchAnyway: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var unknownCode: String?

    /// False on the simulator and on devices without the hardware.
    static var isSupported: Bool { DataScannerViewController.isSupported }

    var body: some View {
        NavigationStack {
            Group {
                if DataScannerViewController.isAvailable {
                    CodeScanner { code in
                        if onCode(code) { dismiss() } else { unknownCode = code }
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .safeAreaInset(edge: .bottom) { hint }
                } else {
                    ContentUnavailableView("The camera isn\u{2019}t available", systemImage: "camera",
                                           description: Text("Allow camera access for this app in the Settings app, then try again."))
                }
            }
            .navigationTitle("Scan a Label")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }

    private var hint: some View {
        VStack(spacing: 10) {
            if let unknownCode {
                Text("\(unknownCode) isn\u{2019}t in your network\u{2019}s lists.")
                    .font(.subheadline.weight(.semibold))
                Button("Search for It Anyway") {
                    onSearchAnyway(unknownCode)
                    dismiss()
                }
                .buttonStyle(.bordered)
            } else {
                Text("Point the camera at the serial number or MAC barcode.").font(.subheadline)
            }
        }
        .multilineTextAlignment(.center)
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }
}

private struct CodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode()], qualityLevel: .accurate,
                                                recognizesMultipleItems: true, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onCode = onCode
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void

        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let code = barcode.payloadStringValue { onCode(code) }
            }
        }
    }
}

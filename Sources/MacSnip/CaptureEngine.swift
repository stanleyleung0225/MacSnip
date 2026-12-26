import Foundation
import AppKit
import SwiftUI

final class CaptureEngine {
    static let shared = CaptureEngine()

    private var countdownTimer: Timer?
    private var countdownPanel: NSPanel?
    private var isCapturing = false

    private init() {}

    static func hasScreenRecordingPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecordingPermission() {
        _ = CGRequestScreenCaptureAccess()
    }

    func startCapture(
        mode: CaptureMode,
        delay: CaptureDelay,
        completion: @escaping (NSImage?) -> Void
    ) {
        guard !isCapturing else { return }
        cancelCountdown()

        if delay.rawValue > 0 {
            showCountdown(seconds: delay.rawValue, mode: mode) { [weak self] cancelled in
                guard let self = self, !cancelled else {
                    completion(nil)
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    self.executeScreenCapture(mode: mode, completion: completion)
                }
            }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                self.executeScreenCapture(mode: mode, completion: completion)
            }
        }
    }

    func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownPanel?.close()
        countdownPanel = nil
    }

    private func showCountdown(
        seconds: Int,
        mode: CaptureMode,
        finished: @escaping (Bool) -> Void
    ) {
        let model = CountdownModel(remaining: seconds, modeLabel: mode.description)
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 250, height: 64),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let hosting = NSHostingView(rootView: CountdownPillView(model: model) { [weak self] in
            self?.cancelCountdown()
            finished(true)
        })
        panel.contentView = hosting

        if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            let x = visible.midX - 125
            let y = visible.maxY - 96
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
        panel.orderFrontRegardless()
        countdownPanel = panel

        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            if model.remaining <= 1 {
                timer.invalidate()
                self.countdownTimer = nil
                self.countdownPanel?.close()
                self.countdownPanel = nil
                finished(false)
            } else {
                model.remaining -= 1
            }
        }
    }

    private func executeScreenCapture(
        mode: CaptureMode,
        completion: @escaping (NSImage?) -> Void
    ) {
        isCapturing = true
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("macsnip-\(UUID().uuidString).png")

        var args: [String] = []
        switch mode {
        case .area:
            args = ["-i", "-x", tempURL.path]
        case .window:
            args = ["-i", "-W", "-x", tempURL.path]
        case .fullscreen:
            args = ["-x", tempURL.path]
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = args

            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                DispatchQueue.main.async {
                    self?.isCapturing = false
                    completion(nil)
                }
                return
            }

            var capturedImage: NSImage?
            if FileManager.default.fileExists(atPath: tempURL.path),
               let data = try? Data(contentsOf: tempURL),
               let img = NSImage(data: data) {
                capturedImage = img
            }
            try? FileManager.default.removeItem(at: tempURL)

            DispatchQueue.main.async {
                self?.isCapturing = false
                completion(capturedImage)
            }
        }
    }
}

private final class CountdownModel: ObservableObject {
    @Published var remaining: Int
    let modeLabel: String

    init(remaining: Int, modeLabel: String) {
        self.remaining = remaining
        self.modeLabel = modeLabel
    }
}

private struct CountdownPillView: View {
    @ObservedObject var model: CountdownModel
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.2))
                    .frame(width: 36, height: 36)
                Text("\(model.remaining)")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(.accentColor)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Capturing \(model.modeLabel)")
                    .font(.system(size: 12, weight: .semibold))
                Text("Get ready…")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button(action: onCancel) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("Cancel")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: 250, height: 64)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}

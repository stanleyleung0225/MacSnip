import Foundation
import AppKit
import SwiftUI

final class QuickBarWindowController: NSWindowController {
    init(onSnip: @escaping (CaptureMode, CaptureDelay) -> Void, onOpenSettings: @escaping () -> Void) {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 470, height: 58),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "MacSnip"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        super.init(window: panel)

        let view = QuickBarView(
            onSnip: { [weak self] mode, delay in
                self?.window?.orderOut(nil)
                onSnip(mode, delay)
            },
            onOpenSettings: onOpenSettings
        )
        panel.contentView = NSHostingView(rootView: view)
        centerNearTop()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showBar() {
        centerNearTop()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func centerNearTop() {
        guard let window = window, let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let x = visible.midX - window.frame.width / 2
        let y = visible.maxY - window.frame.height - 40
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private struct QuickBarView: View {
    @ObservedObject private var settings = SettingsStore.shared
    let onSnip: (CaptureMode, CaptureDelay) -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button {
                onSnip(settings.defaultMode, settings.defaultDelay)
            } label: {
                Label("New", systemImage: "plus.viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)

            Divider()
                .frame(height: 24)

            Picker("Mode", selection: $settings.defaultMode) {
                ForEach(CaptureMode.allCases) { mode in
                    Label(mode.rawValue, systemImage: mode.systemImage).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 210)

            Picker("Delay", selection: $settings.defaultDelay) {
                ForEach(CaptureDelay.allCases) { delay in
                    Text(delay.label).tag(delay)
                }
            }
            .labelsHidden()
            .frame(width: 96)

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 14))
            }
            .buttonStyle(.borderless)
            .help("Preferences")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
    }
}

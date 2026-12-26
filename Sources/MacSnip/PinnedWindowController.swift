import Foundation
import AppKit
import SwiftUI

final class PinnedWindowController: NSWindowController, NSWindowDelegate {
    private let onCloseCallback: (PinnedWindowController) -> Void
    private let image: NSImage

    init(image: NSImage, onClose: @escaping (PinnedWindowController) -> Void) {
        self.image = image
        self.onCloseCallback = onClose

        let maxDim: CGFloat = 680
        let scale = min(1.0, maxDim / max(image.size.width, image.size.height, 1))
        let initialSize = NSSize(
            width: max(140, image.size.width * scale),
            height: max(100, image.size.height * scale)
        )

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.aspectRatio = initialSize
        panel.center()

        super.init(window: panel)
        panel.delegate = self

        let view = PinnedImageView(
            image: image,
            onOpacityChange: { [weak panel] alpha in
                panel?.alphaValue = alpha
            },
            onCopy: {
                ImageExportHelper.copyToClipboard(image)
            },
            onSave: {
                ImageExportHelper.saveWithPanel(image)
            },
            onClose: { [weak self] in
                self?.close()
            }
        )
        panel.contentView = NSHostingView(rootView: view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showPinned() {
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        onCloseCallback(self)
    }
}

private struct PinnedImageView: View {
    let image: NSImage
    let onOpacityChange: (CGFloat) -> Void
    let onCopy: () -> Void
    let onSave: () -> Void
    let onClose: () -> Void

    @State private var isHovering = false
    @State private var opacityValue: Double = 1.0
    @State private var copiedFeedback = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.accentColor.opacity(isHovering ? 0.85 : 0.35), lineWidth: 2)
                )

            if isHovering {
                HStack(spacing: 6) {
                    Slider(value: $opacityValue, in: 0.25...1.0)
                        .frame(width: 64)
                        .controlSize(.mini)
                        .onChange(of: opacityValue) { val in
                            onOpacityChange(CGFloat(val))
                        }
                        .help("Opacity")

                    Button {
                        onCopy()
                        copiedFeedback = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                            copiedFeedback = false
                        }
                    } label: {
                        Image(systemName: copiedFeedback ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help("Copy")

                    Button(action: onSave) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderless)
                    .help("Save")

                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.red)
                    }
                    .buttonStyle(.borderless)
                    .help("Close Pin")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.ultraThickMaterial, in: Capsule())
                .padding(8)
                .transition(.opacity)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
        .contextMenu {
            Button("Copy Image", action: onCopy)
            Button("Save Image…", action: onSave)
            Divider()
            Button("Close Pinned Window", action: onClose)
        }
    }
}

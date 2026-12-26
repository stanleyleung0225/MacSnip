import Foundation
import AppKit
import SwiftUI

final class EditorWindowController: NSWindowController, NSWindowDelegate {
    private let onCloseCallback: (EditorWindowController) -> Void

    init(
        image: NSImage,
        onNewSnip: @escaping (CaptureMode, CaptureDelay) -> Void,
        onPinImage: @escaping (NSImage) -> Void,
        onClose: @escaping (EditorWindowController) -> Void
    ) {
        self.onCloseCallback = onClose

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let targetWidth = min(max(image.size.width + 80, 780), screenFrame.width * 0.88)
        let targetHeight = min(max(image.size.height + 140, 520), screenFrame.height * 0.86)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: targetWidth, height: targetHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MacSnip Editor"
        window.minSize = NSSize(width: 720, height: 420)
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self

        let doc = EditorDocument(image: image)
        let view = EditorView(
            document: doc,
            onNewSnip: { [weak self] mode, delay in
                self?.window?.miniaturize(nil)
                onNewSnip(mode, delay)
            },
            onPinImage: onPinImage
        )
        window.contentView = NSHostingView(rootView: view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showEditor() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        onCloseCallback(self)
    }
}

struct EditorView: View {
    @ObservedObject var document: EditorDocument
    let onNewSnip: (CaptureMode, CaptureDelay) -> Void
    let onPinImage: (NSImage) -> Void

    @State private var toastMessage: String?
    @State private var showStylePopover = false
    @State private var showNewSnipPopover = false
    @State private var customColor: Color = .red

    // Text tool state
    @State private var pendingTextOrigin: CGPoint? = nil
    @State private var pendingTextString: String = ""

    // OCR state
    @State private var showOCRPanel = false
    @State private var isRunningOCR = false
    @State private var ocrText: String = ""
    @State private var ocrError: String?

    // Drag start point for shapes/arrows/blur/crop
    @State private var dragStartNorm: CGPoint? = nil

    var body: some View {
        VStack(spacing: 0) {
            toolbarView
            Divider()
            HStack(spacing: 0) {
                canvasContainer
                if showOCRPanel {
                    Divider()
                    ocrSidePanel
                }
            }
            Divider()
            bottomStatusBar
        }
        .overlay(alignment: .top) {
            if let message = toastMessage {
                Text(message)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.78), in: Capsule())
                    .padding(.top, 56)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onAppear {
            customColor = document.selectedColor.swiftUIColor
        }
    }

    private var toolbarView: some View {
        HStack(spacing: 8) {
            // New Snip button
            Button {
                showNewSnipPopover.toggle()
            } label: {
                Label("New", systemImage: "plus.viewfinder")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .popover(isPresented: $showNewSnipPopover, arrowEdge: .bottom) {
                NewSnipPopoverView { mode, delay in
                    showNewSnipPopover = false
                    onNewSnip(mode, delay)
                }
            }

            Divider().frame(height: 22)

            // Annotation tools
            HStack(spacing: 3) {
                ForEach(AnnotationTool.allCases) { tool in
                    Button {
                        commitPendingTextIfNeeded()
                        document.selectedTool = tool
                        if tool != .crop {
                            document.cropRect = nil
                        }
                    } label: {
                        Image(systemName: tool.systemImage)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 28, height: 26)
                            .background(
                                document.selectedTool == tool
                                    ? Color.accentColor.opacity(0.22)
                                    : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .foregroundColor(document.selectedTool == tool ? .accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                    .help(tool.label)
                }
            }

            Divider().frame(height: 22)

            // Color & stroke width picker
            Button {
                showStylePopover.toggle()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(document.selectedColor.swiftUIColor)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1))
                    Text("\(Int(document.strokeWidth))px")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help("Color & Stroke Size")
            .popover(isPresented: $showStylePopover, arrowEdge: .bottom) {
                stylePopoverView
            }

            // Undo / Redo / Clear
            HStack(spacing: 2) {
                Button {
                    document.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .disabled(!document.canUndo)
                .keyboardShortcut("z", modifiers: .command)
                .help("Undo (⌘Z)")

                Button {
                    document.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .disabled(!document.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .help("Redo (⇧⌘Z)")

                Button {
                    document.clearAnnotations()
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .disabled(document.annotations.isEmpty)
                .help("Clear All Annotations")
            }

            Spacer()

            // OCR, Pin, Copy, Save
            HStack(spacing: 6) {
                Button {
                    runOCR()
                } label: {
                    Label("OCR", systemImage: "text.viewfinder")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Extract Text (OCR)")

                Button {
                    commitPendingTextIfNeeded()
                    let finalImage = document.renderFinalImage()
                    onPinImage(finalImage)
                    showToast("Pinned floating window")
                } label: {
                    Label("Pin", systemImage: "pin")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Pin Screenshot on Top")

                Button {
                    commitPendingTextIfNeeded()
                    let finalImage = document.renderFinalImage()
                    ImageExportHelper.copyToClipboard(finalImage)
                    showToast("Copied to clipboard")
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut("c", modifiers: .command)
                .help("Copy Image (⌘C)")

                Button {
                    commitPendingTextIfNeeded()
                    let finalImage = document.renderFinalImage()
                    ImageExportHelper.saveWithPanel(finalImage)
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut("s", modifiers: .command)
                .help("Save Image (⌘S)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var stylePopoverView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Color")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)

            HStack(spacing: 8) {
                ForEach(Array(RGBA.presets.enumerated()), id: \.offset) { _, preset in
                    Button {
                        document.selectedColor = preset
                        customColor = preset.swiftUIColor
                    } label: {
                        Circle()
                            .fill(preset.swiftUIColor)
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle().stroke(
                                    document.selectedColor == preset ? Color.accentColor : Color.primary.opacity(0.2),
                                    lineWidth: document.selectedColor == preset ? 2.5 : 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            ColorPicker("Custom Color", selection: $customColor, supportsOpacity: false)
                .onChange(of: customColor) { newVal in
                    document.selectedColor = RGBA.from(newVal)
                }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Stroke Width")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(Int(document.strokeWidth)) px")
                        .font(.system(size: 11, design: .monospaced))
                }
                Slider(value: $document.strokeWidth, in: 2...20, step: 1)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Text Size")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(Int(document.textFontSize)) pt")
                        .font(.system(size: 11, design: .monospaced))
                }
                Slider(value: $document.textFontSize, in: 12...64, step: 2)
            }
        }
        .padding(14)
        .frame(width: 250)
    }

    private var canvasContainer: some View {
        GeometryReader { geo in
            let imageSize = document.baseImage.size
            let fitScale = min(
                (geo.size.width - 36) / max(1, imageSize.width),
                (geo.size.height - 36) / max(1, imageSize.height),
                1.0
            )
            let displayW = max(40, imageSize.width * fitScale * document.zoomScale)
            let displayH = max(40, imageSize.height * fitScale * document.zoomScale)

            ScrollView([.horizontal, .vertical]) {
                ZStack {
                    Color.clear
                        .frame(
                            width: max(geo.size.width, displayW + 40),
                            height: max(geo.size.height, displayH + 40)
                        )

                    ZStack(alignment: .topLeading) {
                        Image(nsImage: document.baseImage)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: displayW, height: displayH)

                        // Live annotations layer
                        Canvas { context, size in
                            let allItems = document.annotations + (document.activeDraft.map { [$0] } ?? [])
                            let visualScale = displayW / max(1, imageSize.width)
                            for item in allItems {
                                drawCanvasItem(item, in: &context, size: size, visualScale: visualScale)
                            }
                            if let crop = document.cropRect {
                                drawCropOverlay(crop, in: &context, size: size)
                            }
                        }
                        .frame(width: displayW, height: displayH)
                        .allowsHitTesting(false)

                        // Inline text input overlay
                        if let textOrigin = pendingTextOrigin {
                            TextField("Type text…", text: $pendingTextString, onCommit: {
                                commitPendingTextIfNeeded()
                            })
                            .textFieldStyle(.plain)
                            .font(.system(
                                size: max(12, document.textFontSize * (displayW / max(1, imageSize.width))),
                                weight: .semibold
                            ))
                            .foregroundColor(document.selectedColor.swiftUIColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 4))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(Color.accentColor, lineWidth: 1.5)
                            )
                            .frame(width: 240)
                            .offset(x: textOrigin.x * displayW, y: textOrigin.y * displayH)
                        }

                        // Crop confirm bar
                        if document.selectedTool == .crop, let crop = document.cropRect, crop.width > 0.02, crop.height > 0.02 {
                            HStack(spacing: 8) {
                                Button("Apply Crop") {
                                    document.applyCrop()
                                    showToast("Image cropped")
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                Button("Cancel") {
                                    document.cropRect = nil
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(6)
                            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 8))
                            .offset(
                                x: min(max(8, crop.minX * displayW), max(8, displayW - 170)),
                                y: min(crop.maxY * displayH + 8, max(8, displayH - 38))
                            )
                        }
                    }
                    .frame(width: displayW, height: displayH)
                    .shadow(color: Color.black.opacity(0.22), radius: 10, x: 0, y: 4)
                    .contentShape(Rectangle())
                    .gesture(makeCanvasGesture(displayW: displayW, displayH: displayH))
                }
            }
            .background(Color(nsColor: .underPageBackgroundColor))
        }
    }

    private func makeCanvasGesture(displayW: CGFloat, displayH: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let norm = CGPoint(
                    x: min(max(value.location.x / max(1, displayW), 0), 1),
                    y: min(max(value.location.y / max(1, displayH), 0), 1)
                )

                if document.selectedTool == .text {
                    return
                }

                if dragStartNorm == nil {
                    commitPendingTextIfNeeded()
                    dragStartNorm = norm
                }
                guard let start = dragStartNorm else { return }

                switch document.selectedTool {
                case .pen, .highlighter:
                    let isHL = document.selectedTool == .highlighter
                    if var draft = document.activeDraft, case .stroke(var pts, _) = draft.kind {
                        pts.append(norm)
                        draft.kind = .stroke(points: pts, isHighlighter: isHL)
                        document.activeDraft = draft
                    } else {
                        document.activeDraft = AnnotationItem(
                            kind: .stroke(points: [start, norm], isHighlighter: isHL),
                            color: document.selectedColor,
                            lineWidth: document.strokeWidth
                        )
                    }
                case .arrow:
                    document.activeDraft = AnnotationItem(
                        kind: .arrow(start: start, end: norm),
                        color: document.selectedColor,
                        lineWidth: document.strokeWidth
                    )
                case .rectangle:
                    let rect = normalizedRect(from: start, to: norm)
                    document.activeDraft = AnnotationItem(
                        kind: .rectangle(rect: rect),
                        color: document.selectedColor,
                        lineWidth: document.strokeWidth
                    )
                case .ellipse:
                    let rect = normalizedRect(from: start, to: norm)
                    document.activeDraft = AnnotationItem(
                        kind: .ellipse(rect: rect),
                        color: document.selectedColor,
                        lineWidth: document.strokeWidth
                    )
                case .blur:
                    let rect = normalizedRect(from: start, to: norm)
                    document.activeDraft = AnnotationItem(
                        kind: .blur(rect: rect),
                        color: document.selectedColor,
                        lineWidth: document.strokeWidth
                    )
                case .crop:
                    document.cropRect = normalizedRect(from: start, to: norm)
                case .text:
                    break
                }
            }
            .onEnded { value in
                let norm = CGPoint(
                    x: min(max(value.location.x / max(1, displayW), 0), 1),
                    y: min(max(value.location.y / max(1, displayH), 0), 1)
                )
                if document.selectedTool == .text {
                    commitPendingTextIfNeeded()
                    pendingTextOrigin = norm
                    pendingTextString = ""
                } else if let draft = document.activeDraft {
                    document.commitAnnotation(draft)
                }
                dragStartNorm = nil
            }
    }

    private func normalizedRect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(b.x - a.x),
            height: abs(b.y - a.y)
        )
    }

    private func commitPendingTextIfNeeded() {
        if let origin = pendingTextOrigin {
            let trimmed = pendingTextString.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let item = AnnotationItem(
                    kind: .text(origin: origin, text: trimmed, fontSize: document.textFontSize),
                    color: document.selectedColor,
                    lineWidth: document.strokeWidth
                )
                document.commitAnnotation(item)
            }
            pendingTextOrigin = nil
            pendingTextString = ""
        }
    }

    private func drawCanvasItem(
        _ item: AnnotationItem,
        in context: inout GraphicsContext,
        size: CGSize,
        visualScale: CGFloat
    ) {
        let lw = max(1.0, item.lineWidth * visualScale)
        switch item.kind {
        case .stroke(let points, let isHighlighter):
            guard points.count > 1 else { return }
            var path = Path()
            path.move(to: CGPoint(x: points[0].x * size.width, y: points[0].y * size.height))
            for pt in points.dropFirst() {
                path.addLine(to: CGPoint(x: pt.x * size.width, y: pt.y * size.height))
            }
            let color = isHighlighter ? item.color.swiftUIColor.opacity(0.38) : item.color.swiftUIColor
            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(
                    lineWidth: isHighlighter ? lw * 3.2 : lw,
                    lineCap: isHighlighter ? .square : .round,
                    lineJoin: .round
                )
            )

        case .arrow(let start, let end):
            let p1 = CGPoint(x: start.x * size.width, y: start.y * size.height)
            let p2 = CGPoint(x: end.x * size.width, y: end.y * size.height)
            let dx = p2.x - p1.x
            let dy = p2.y - p1.y
            guard hypot(dx, dy) > 2 else { return }

            let angle = atan2(dy, dx)
            let headLength = max(lw * 4.2, 12.0)
            let headAngle: CGFloat = .pi / 6.5

            let tipLeft = CGPoint(
                x: p2.x - headLength * cos(angle - headAngle),
                y: p2.y - headLength * sin(angle - headAngle)
            )
            let tipRight = CGPoint(
                x: p2.x - headLength * cos(angle + headAngle),
                y: p2.y - headLength * sin(angle + headAngle)
            )
            let shaftEnd = CGPoint(
                x: p2.x - headLength * 0.65 * cos(angle),
                y: p2.y - headLength * 0.65 * sin(angle)
            )

            var shaft = Path()
            shaft.move(to: p1)
            shaft.addLine(to: shaftEnd)
            context.stroke(shaft, with: .color(item.color.swiftUIColor), style: StrokeStyle(lineWidth: lw, lineCap: .round))

            var head = Path()
            head.move(to: p2)
            head.addLine(to: tipLeft)
            head.addLine(to: tipRight)
            head.closeSubpath()
            context.fill(head, with: .color(item.color.swiftUIColor))

        case .rectangle(let rect):
            let r = CGRect(x: rect.minX * size.width, y: rect.minY * size.height, width: rect.width * size.width, height: rect.height * size.height)
            context.stroke(Path(r), with: .color(item.color.swiftUIColor), lineWidth: lw)

        case .ellipse(let rect):
            let r = CGRect(x: rect.minX * size.width, y: rect.minY * size.height, width: rect.width * size.width, height: rect.height * size.height)
            context.stroke(Path(ellipseIn: r), with: .color(item.color.swiftUIColor), lineWidth: lw)

        case .text(let origin, let text, let fontSize):
            let pt = CGPoint(x: origin.x * size.width, y: origin.y * size.height)
            let resolved = context.resolve(
                Text(text)
                    .font(.system(size: max(8, fontSize * visualScale), weight: .semibold))
                    .foregroundColor(item.color.swiftUIColor)
            )
            context.draw(resolved, at: pt, anchor: .topLeading)

        case .blur(let rect):
            let r = CGRect(x: rect.minX * size.width, y: rect.minY * size.height, width: rect.width * size.width, height: rect.height * size.height)
            // Draw checkerboard pixelation preview in canvas (real CoreImage CIPixellate is applied on export/crop)
            let cell = max(6.0, min(r.width, r.height) / 8.0)
            let cols = max(1, Int(ceil(r.width / cell)))
            let rows = max(1, Int(ceil(r.height / cell)))
            context.drawLayer { layer in
                layer.clip(to: Path(r))
                for row in 0..<rows {
                    for col in 0..<cols {
                        let cellRect = CGRect(
                            x: r.minX + CGFloat(col) * cell,
                            y: r.minY + CGFloat(row) * cell,
                            width: cell,
                            height: cell
                        )
                        let shade = (row + col) % 2 == 0 ? 0.35 : 0.55
                        layer.fill(Path(cellRect), with: .color(Color(white: shade, opacity: 0.85)))
                    }
                }
            }
            context.stroke(
                Path(r),
                with: .color(Color.white.opacity(0.6)),
                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
            )
        }
    }

    private func drawCropOverlay(_ crop: CGRect, in context: inout GraphicsContext, size: CGSize) {
        let r = CGRect(x: crop.minX * size.width, y: crop.minY * size.height, width: crop.width * size.width, height: crop.height * size.height)
        var dim = Path(CGRect(origin: .zero, size: size))
        dim.addRect(r)
        context.fill(dim, with: .color(Color.black.opacity(0.45)), style: FillStyle(eoFill: true))
        context.stroke(Path(r), with: .color(.white), lineWidth: 2)
    }

    private var ocrSidePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Extracted Text (OCR)", systemImage: "text.viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    showOCRPanel = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderless)
            }

            if isRunningOCR {
                VStack(spacing: 8) {
                    Spacer()
                    ProgressView()
                    Text("Recognizing text…")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if let error = ocrError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundColor(.red)
                Spacer()
            } else if ocrText.isEmpty {
                Text("No text detected in this screenshot.")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                TextEditor(text: $ocrText)
                    .font(.system(size: 12))
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor))
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                    )

                HStack {
                    Button {
                        ImageExportHelper.copyTextToClipboard(ocrText)
                        showToast("Text copied to clipboard")
                    } label: {
                        Label("Copy All Text", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .frame(width: 260)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var bottomStatusBar: some View {
        HStack(spacing: 12) {
            let w = Int(document.baseImage.size.width)
            let h = Int(document.baseImage.size.height)
            Text("\(w) × \(h) pt")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)

            Text("Tool: \(document.selectedTool.label)")
                .font(.system(size: 11))
                .foregroundColor(.secondary)

            Spacer()

            HStack(spacing: 6) {
                Button {
                    document.zoomScale = max(0.25, document.zoomScale - 0.25)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .buttonStyle(.borderless)

                Text("\(Int(document.zoomScale * 100))%")
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 42)

                Button {
                    document.zoomScale = min(4.0, document.zoomScale + 0.25)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .buttonStyle(.borderless)

                Button("Reset") {
                    document.zoomScale = 1.0
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func runOCR() {
        commitPendingTextIfNeeded()
        showOCRPanel = true
        isRunningOCR = true
        ocrError = nil
        let rendered = document.renderFinalImage()
        OCRService.recognizeText(in: rendered) { result in
            isRunningOCR = false
            switch result {
            case .success(let text):
                ocrText = text
            case .failure(let err):
                ocrError = err.localizedDescription
            }
        }
    }

    private func showToast(_ message: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            toastMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation(.easeInOut(duration: 0.2)) {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }
}

private struct NewSnipPopoverView: View {
    @ObservedObject private var settings = SettingsStore.shared
    let onStart: (CaptureMode, CaptureDelay) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New Snip")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)

            Picker("Mode", selection: $settings.defaultMode) {
                ForEach(CaptureMode.allCases) { mode in
                    Label(mode.description, systemImage: mode.systemImage).tag(mode)
                }
            }
            .pickerStyle(.radioGroup)

            Divider()

            Picker("Delay", selection: $settings.defaultDelay) {
                ForEach(CaptureDelay.allCases) { delay in
                    Text(delay.label).tag(delay)
                }
            }

            Button {
                onStart(settings.defaultMode, settings.defaultDelay)
            } label: {
                Label("Capture Now", systemImage: "camera.viewfinder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .padding(14)
        .frame(width: 220)
    }
}

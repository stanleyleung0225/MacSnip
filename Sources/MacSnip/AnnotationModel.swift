import Foundation
import AppKit
import SwiftUI
import CoreImage

enum AnnotationTool: String, CaseIterable, Identifiable {
    case pen
    case highlighter
    case arrow
    case rectangle
    case ellipse
    case text
    case blur
    case crop

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pen: return "Pen"
        case .highlighter: return "Highlighter"
        case .arrow: return "Arrow"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .text: return "Text"
        case .blur: return "Blur / Pixelate"
        case .crop: return "Crop"
        }
    }

    var systemImage: String {
        switch self {
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .blur: return "square.grid.3x3.fill"
        case .crop: return "crop"
        }
    }
}

struct RGBA: Equatable {
    var r: CGFloat
    var g: CGFloat
    var b: CGFloat
    var a: CGFloat

    var nsColor: NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    var cgColor: CGColor {
        nsColor.cgColor
    }

    var swiftUIColor: Color {
        Color(nsColor: nsColor)
    }

    static func from(_ color: Color) -> RGBA {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .systemRed
        return RGBA(r: ns.redComponent, g: ns.greenComponent, b: ns.blueComponent, a: ns.alphaComponent)
    }

    static let presets: [RGBA] = [
        RGBA(r: 0.94, g: 0.22, b: 0.22, a: 1.0), // Red
        RGBA(r: 0.98, g: 0.55, b: 0.14, a: 1.0), // Orange
        RGBA(r: 0.98, g: 0.82, b: 0.16, a: 1.0), // Yellow
        RGBA(r: 0.18, g: 0.78, b: 0.35, a: 1.0), // Green
        RGBA(r: 0.16, g: 0.52, b: 0.98, a: 1.0), // Blue
        RGBA(r: 0.65, g: 0.32, b: 0.96, a: 1.0), // Purple
        RGBA(r: 0.12, g: 0.12, b: 0.14, a: 1.0), // Black
        RGBA(r: 0.98, g: 0.98, b: 0.99, a: 1.0)  // White
    ]
}

struct AnnotationItem: Identifiable {
    enum Kind {
        case stroke(points: [CGPoint], isHighlighter: Bool)
        case arrow(start: CGPoint, end: CGPoint)
        case rectangle(rect: CGRect)
        case ellipse(rect: CGRect)
        case text(origin: CGPoint, text: String, fontSize: CGFloat)
        case blur(rect: CGRect)
    }

    let id = UUID()
    var kind: Kind
    var color: RGBA
    /// Normalized line width relative to a 1000px reference dimension
    var lineWidth: CGFloat
}

struct DocumentSnapshot {
    let baseImage: NSImage
    let annotations: [AnnotationItem]
}

final class EditorDocument: ObservableObject {
    @Published var baseImage: NSImage
    @Published var annotations: [AnnotationItem] = []
    @Published var activeDraft: AnnotationItem?

    @Published var selectedTool: AnnotationTool = .pen
    @Published var selectedColor: RGBA = RGBA.presets[0]
    @Published var strokeWidth: CGFloat = 4.0
    @Published var textFontSize: CGFloat = 22.0

    @Published var cropRect: CGRect? = nil
    @Published var zoomScale: CGFloat = 1.0

    private var undoStack: [DocumentSnapshot] = []
    private var redoStack: [DocumentSnapshot] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    init(image: NSImage) {
        self.baseImage = image
    }

    private func pushUndo() {
        undoStack.append(DocumentSnapshot(baseImage: baseImage, annotations: annotations))
        redoStack.removeAll()
        if undoStack.count > 40 {
            undoStack.removeFirst()
        }
    }

    func commitAnnotation(_ item: AnnotationItem) {
        pushUndo()
        annotations.append(item)
        activeDraft = nil
    }

    func clearAnnotations() {
        guard !annotations.isEmpty else { return }
        pushUndo()
        annotations.removeAll()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(DocumentSnapshot(baseImage: baseImage, annotations: annotations))
        baseImage = previous.baseImage
        annotations = previous.annotations
        cropRect = nil
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(DocumentSnapshot(baseImage: baseImage, annotations: annotations))
        baseImage = next.baseImage
        annotations = next.annotations
        cropRect = nil
    }

    func applyCrop() {
        guard let normRect = cropRect, normRect.width > 0.01, normRect.height > 0.01 else {
            cropRect = nil
            return
        }
        let rendered = renderFinalImage()
        guard let cgImage = rendered.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            cropRect = nil
            return
        }
        let pixelW = CGFloat(cgImage.width)
        let pixelH = CGFloat(cgImage.height)
        let cropPixelRect = CGRect(
            x: max(0, normRect.minX * pixelW),
            y: max(0, normRect.minY * pixelH),
            width: min(pixelW, normRect.width * pixelW),
            height: min(pixelH, normRect.height * pixelH)
        ).integral

        guard cropPixelRect.width >= 2, cropPixelRect.height >= 2,
              let croppedCG = cgImage.cropping(to: cropPixelRect) else {
            cropRect = nil
            return
        }

        pushUndo()
        let scale = max(1.0, pixelW / max(1.0, baseImage.size.width))
        let newSize = NSSize(width: CGFloat(croppedCG.width) / scale, height: CGFloat(croppedCG.height) / scale)
        baseImage = NSImage(cgImage: croppedCG, size: newSize)
        annotations = []
        cropRect = nil
        selectedTool = .pen
    }

    /// Renders baseImage + all annotations (including real CIPixellate blur) at full native pixel resolution.
    func renderFinalImage() -> NSImage {
        guard let originalCG = baseImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return baseImage
        }

        let pixelWidth = originalCG.width
        let pixelHeight = originalCG.height
        let w = CGFloat(pixelWidth)
        let h = CGFloat(pixelHeight)
        let scaleFactor = max(1.0, w / max(1.0, baseImage.size.width))

        // Step 1: Apply blur / pixelate regions via CoreImage
        var workingCG = originalCG
        let blurItems = annotations.compactMap { item -> CGRect? in
            if case .blur(let rect) = item.kind { return rect }
            return nil
        }
        if !blurItems.isEmpty {
            let ciContext = CIContext(options: nil)
            var currentCI = CIImage(cgImage: workingCG)
            for normRect in blurItems {
                let ciRect = CGRect(
                    x: normRect.minX * w,
                    y: h - (normRect.maxY * h),
                    width: normRect.width * w,
                    height: normRect.height * h
                ).intersection(currentCI.extent)
                guard !ciRect.isEmpty else { continue }

                let blockScale = max(8.0, min(w, h) * 0.022)
                if let filter = CIFilter(name: "CIPixellate") {
                    filter.setValue(currentCI.clampedToExtent(), forKey: kCIInputImageKey)
                    filter.setValue(blockScale, forKey: kCIInputScaleKey)
                    if let pixelated = filter.outputImage?.cropped(to: ciRect) {
                        currentCI = pixelated.composited(over: currentCI)
                    }
                }
            }
            if let outCG = ciContext.createCGImage(currentCI, from: CGRect(x: 0, y: 0, width: w, height: h)) {
                workingCG = outCG
            }
        }

        // Step 2: Draw vector annotations in full-resolution CGContext
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return NSImage(cgImage: workingCG, size: baseImage.size)
        }

        // Draw base image upright
        ctx.draw(workingCG, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Flip context to top-left origin to match SwiftUI normalized coordinates
        ctx.saveGState()
        ctx.translateBy(x: 0, y: h)
        ctx.scaleBy(x: 1, y: -1)

        for item in annotations {
            let lw = item.lineWidth * scaleFactor
            switch item.kind {
            case .stroke(let points, let isHighlighter):
                guard points.count > 1 else { continue }
                ctx.saveGState()
                let strokeColor = isHighlighter
                    ? NSColor(srgbRed: item.color.r, green: item.color.g, blue: item.color.b, alpha: 0.38).cgColor
                    : item.color.cgColor
                ctx.setStrokeColor(strokeColor)
                ctx.setLineWidth(isHighlighter ? lw * 3.2 : lw)
                ctx.setLineCap(isHighlighter ? .square : .round)
                ctx.setLineJoin(.round)
                ctx.beginPath()
                let first = CGPoint(x: points[0].x * w, y: points[0].y * h)
                ctx.move(to: first)
                for pt in points.dropFirst() {
                    ctx.addLine(to: CGPoint(x: pt.x * w, y: pt.y * h))
                }
                ctx.strokePath()
                ctx.restoreGState()

            case .arrow(let start, let end):
                let p1 = CGPoint(x: start.x * w, y: start.y * h)
                let p2 = CGPoint(x: end.x * w, y: end.y * h)
                drawArrow(in: ctx, from: p1, to: p2, color: item.color.cgColor, lineWidth: lw)

            case .rectangle(let rect):
                let r = CGRect(x: rect.minX * w, y: rect.minY * h, width: rect.width * w, height: rect.height * h)
                ctx.saveGState()
                ctx.setStrokeColor(item.color.cgColor)
                ctx.setLineWidth(lw)
                ctx.stroke(r)
                ctx.restoreGState()

            case .ellipse(let rect):
                let r = CGRect(x: rect.minX * w, y: rect.minY * h, width: rect.width * w, height: rect.height * h)
                ctx.saveGState()
                ctx.setStrokeColor(item.color.cgColor)
                ctx.setLineWidth(lw)
                ctx.strokeEllipse(in: r)
                ctx.restoreGState()

            case .text(let origin, let text, let fontSize):
                guard !text.isEmpty else { continue }
                let px = origin.x * w
                let py = origin.y * h
                let scaledFont = NSFont.systemFont(ofSize: fontSize * scaleFactor, weight: .semibold)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: scaledFont,
                    .foregroundColor: item.color.nsColor
                ]
                ctx.saveGState()
                // Flip text back upright using NSGraphicsContext
                let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = nsCtx
                (text as NSString).draw(at: NSPoint(x: px, y: py), withAttributes: attrs)
                NSGraphicsContext.restoreGraphicsState()
                ctx.restoreGState()

            case .blur:
                break // Already applied in Step 1
            }
        }
        ctx.restoreGState()

        guard let finalCG = ctx.makeImage() else {
            return NSImage(cgImage: workingCG, size: baseImage.size)
        }
        return NSImage(cgImage: finalCG, size: baseImage.size)
    }

    private func drawArrow(in ctx: CGContext, from p1: CGPoint, to p2: CGPoint, color: CGColor, lineWidth: CGFloat) {
        let dx = p2.x - p1.x
        let dy = p2.y - p1.y
        let length = hypot(dx, dy)
        guard length > 2 else { return }

        let angle = atan2(dy, dx)
        let headLength = max(lineWidth * 4.2, 16.0)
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

        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: p1)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        ctx.beginPath()
        ctx.move(to: p2)
        ctx.addLine(to: tipLeft)
        ctx.addLine(to: tipRight)
        ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()
    }
}

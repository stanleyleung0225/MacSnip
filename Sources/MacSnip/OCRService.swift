import Foundation
import AppKit
import Vision
import UniformTypeIdentifiers

enum OCRService {
    static func recognizeText(in image: NSImage, completion: @escaping (Result<String, Error>) -> Void) {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            completion(.failure(NSError(domain: "MacSnip.OCR", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Unable to read image data for OCR."
            ])))
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let request = VNRecognizeTextRequest { req, error in
                if let error = error {
                    DispatchQueue.main.async {
                        completion(.failure(error))
                    }
                    return
                }
                let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                let text = lines.joined(separator: "\n")
                DispatchQueue.main.async {
                    completion(.success(text))
                }
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["en-US", "zh-Hant", "zh-Hans"]

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }
}

enum ImageExportHelper {
    static func copyToClipboard(_ image: NSImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let pngData = pngData(from: image) {
            pasteboard.setData(pngData, forType: .png)
        } else {
            pasteboard.writeObjects([image])
        }
    }

    static func copyTextToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    static func pngData(from image: NSImage) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .png, properties: [:])
    }

    static func jpegData(from image: NSImage, quality: CGFloat = 0.92) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    static func saveWithPanel(_ image: NSImage, preferredFormat: ImageSaveFormat = SettingsStore.shared.defaultSaveFormat) {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = formatter.string(from: Date())
        panel.nameFieldStringValue = "Snip_\(timestamp).\(preferredFormat.fileExtension)"
        panel.allowedContentTypes = preferredFormat == .png ? [.png, .jpeg] : [.jpeg, .png]

        let response = panel.runModal()
        guard response == .OK, let url = panel.url else { return }

        let ext = url.pathExtension.lowercased()
        let data: Data?
        if ext == "jpg" || ext == "jpeg" {
            data = jpegData(from: image)
        } else {
            data = pngData(from: image)
        }
        if let data = data {
            try? data.write(to: url, options: .atomic)
        }
    }
}

import Foundation
import AppKit
import Carbon

enum CaptureMode: String, CaseIterable, Identifiable, Codable {
    case area = "Area"
    case window = "Window"
    case fullscreen = "Fullscreen"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .area: return "crop"
        case .window: return "macwindow"
        case .fullscreen: return "rectangle.dashed.badge.record"
        }
    }

    var description: String {
        switch self {
        case .area: return "Rectangle / Area"
        case .window: return "Window"
        case .fullscreen: return "Fullscreen"
        }
    }
}

enum CaptureDelay: Int, CaseIterable, Identifiable, Codable {
    case none = 0
    case three = 3
    case five = 5
    case ten = 10

    var id: Int { rawValue }

    var label: String {
        rawValue == 0 ? "No Delay" : "\(rawValue)s Delay"
    }
}

enum ImageSaveFormat: String, CaseIterable, Identifiable, Codable {
    case png = "PNG"
    case jpeg = "JPEG"

    var id: String { rawValue }

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }
}

struct HotkeyShortcut: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let defaultArea = HotkeyShortcut(
        keyCode: UInt32(kVK_ANSI_S),
        carbonModifiers: UInt32(optionKey | shiftKey)
    )
    static let defaultWindow = HotkeyShortcut(
        keyCode: UInt32(kVK_ANSI_W),
        carbonModifiers: UInt32(optionKey | shiftKey)
    )
    static let defaultFullscreen = HotkeyShortcut(
        keyCode: UInt32(kVK_ANSI_F),
        carbonModifiers: UInt32(optionKey | shiftKey)
    )

    var displayString: String {
        var result = ""
        if carbonModifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        result += HotkeyShortcut.keyCodeToString(keyCode)
        return result
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        return mods
    }

    static func keyCodeToString(_ keyCode: UInt32) -> String {
        let map: [UInt32: String] = [
            UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
            UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
            UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
            UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
            UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
            UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
            UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
            UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
            UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
            UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
            UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
            UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
            UInt32(kVK_ANSI_9): "9",
            UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3",
            UInt32(kVK_F4): "F4", UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6",
            UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8", UInt32(kVK_F9): "F9",
            UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
            UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Escape): "⎋"
        ]
        return map[keyCode] ?? "Key(\(keyCode))"
    }
}

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard

    @Published var defaultMode: CaptureMode {
        didSet { defaults.set(defaultMode.rawValue, forKey: "defaultMode") }
    }
    @Published var defaultDelay: CaptureDelay {
        didSet { defaults.set(defaultDelay.rawValue, forKey: "defaultDelay") }
    }
    @Published var autoCopyOnCapture: Bool {
        didSet { defaults.set(autoCopyOnCapture, forKey: "autoCopyOnCapture") }
    }
    @Published var defaultSaveFormat: ImageSaveFormat {
        didSet { defaults.set(defaultSaveFormat.rawValue, forKey: "defaultSaveFormat") }
    }
    @Published var areaShortcut: HotkeyShortcut {
        didSet {
            saveShortcut(areaShortcut, key: "areaShortcut")
            onShortcutsChanged?()
        }
    }
    @Published var windowShortcut: HotkeyShortcut {
        didSet {
            saveShortcut(windowShortcut, key: "windowShortcut")
            onShortcutsChanged?()
        }
    }
    @Published var fullscreenShortcut: HotkeyShortcut {
        didSet {
            saveShortcut(fullscreenShortcut, key: "fullscreenShortcut")
            onShortcutsChanged?()
        }
    }

    var onShortcutsChanged: (() -> Void)?

    private init() {
        self.defaultMode = CaptureMode(rawValue: defaults.string(forKey: "defaultMode") ?? "") ?? .area
        self.defaultDelay = CaptureDelay(rawValue: defaults.integer(forKey: "defaultDelay")) ?? .none
        if defaults.object(forKey: "autoCopyOnCapture") == nil {
            self.autoCopyOnCapture = true
        } else {
            self.autoCopyOnCapture = defaults.bool(forKey: "autoCopyOnCapture")
        }
        self.defaultSaveFormat = ImageSaveFormat(rawValue: defaults.string(forKey: "defaultSaveFormat") ?? "") ?? .png
        self.areaShortcut = Self.loadShortcut(defaults: defaults, key: "areaShortcut") ?? .defaultArea
        self.windowShortcut = Self.loadShortcut(defaults: defaults, key: "windowShortcut") ?? .defaultWindow
        self.fullscreenShortcut = Self.loadShortcut(defaults: defaults, key: "fullscreenShortcut") ?? .defaultFullscreen
    }

    private func saveShortcut(_ shortcut: HotkeyShortcut, key: String) {
        if let data = try? JSONEncoder().encode(shortcut) {
            defaults.set(data, forKey: key)
        }
    }

    private static func loadShortcut(defaults: UserDefaults, key: String) -> HotkeyShortcut? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotkeyShortcut.self, from: data)
    }

    func resetShortcutsToDefaults() {
        areaShortcut = .defaultArea
        windowShortcut = .defaultWindow
        fullscreenShortcut = .defaultFullscreen
    }
}

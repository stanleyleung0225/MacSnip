import SwiftUI
import AppKit
import Carbon

final class SettingsWindowController: NSWindowController {
    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "MacSnip Preferences"
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.contentView = NSHostingView(rootView: SettingsView())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showSettings() {
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct SettingsView: View {
    @ObservedObject private var settings = SettingsStore.shared
    @State private var hasPermission = CaptureEngine.hasScreenRecordingPermission()

    var body: some View {
        Form {
            Section("Capture") {
                Picker("Default Mode", selection: $settings.defaultMode) {
                    ForEach(CaptureMode.allCases) { mode in
                        Text(mode.description).tag(mode)
                    }
                }
                Picker("Default Delay", selection: $settings.defaultDelay) {
                    ForEach(CaptureDelay.allCases) { delay in
                        Text(delay.label).tag(delay)
                    }
                }
                Picker("Default Save Format", selection: $settings.defaultSaveFormat) {
                    ForEach(ImageSaveFormat.allCases) { fmt in
                        Text(fmt.rawValue).tag(fmt)
                    }
                }
                Toggle("Automatically copy screenshot to clipboard", isOn: $settings.autoCopyOnCapture)
            }

            Section("Global Shortcuts") {
                ShortcutRow(title: "Area / Rectangle Snip", shortcut: $settings.areaShortcut)
                ShortcutRow(title: "Window Snip", shortcut: $settings.windowShortcut)
                ShortcutRow(title: "Fullscreen Snip", shortcut: $settings.fullscreenShortcut)
                HStack {
                    Spacer()
                    Button("Reset to Defaults") {
                        settings.resetShortcutsToDefaults()
                    }
                    .controlSize(.small)
                }
            }

            Section("Permissions") {
                HStack {
                    Image(systemName: hasPermission ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(hasPermission ? .green : .orange)
                    Text(hasPermission ? "Screen Recording permission granted" : "Screen Recording permission required")
                        .font(.system(size: 12))
                    Spacer()
                    if !hasPermission {
                        Button("Open Settings") {
                            CaptureEngine.requestScreenRecordingPermission()
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    }
                    Button("Refresh") {
                        hasPermission = CaptureEngine.hasScreenRecordingPermission()
                    }
                    .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .frame(width: 460, height: 420)
    }
}

private struct ShortcutRow: View {
    let title: String
    @Binding var shortcut: HotkeyShortcut
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                Text(isRecording ? "Press keys…" : shortcut.displayString)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .frame(minWidth: 92)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(isRecording ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.15))
                    .cornerRadius(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isRecording ? Color.accentColor : Color.clear, lineWidth: 1.5)
                    )
            }
            .buttonStyle(.plain)
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !flags.isEmpty else {
                NSSound.beep()
                return nil
            }
            let carbonMods = HotkeyShortcut.carbonModifiers(from: flags)
            shortcut = HotkeyShortcut(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

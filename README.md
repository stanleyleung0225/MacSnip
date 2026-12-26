# MacSnip

A native macOS Snipping Tool inspired by Windows Snipping Tool — built with Swift, AppKit, SwiftUI, CoreImage, and Apple Vision.

## Features

- **Capture Modes**: Area / Rectangle, Window, Fullscreen, and Delay Timer (`3s` / `5s` / `10s`) with a floating countdown pill.
- **Annotation Editor**:
  - Pen & Highlighter
  - Arrows, Rectangles, and Ellipses
  - Text annotations
  - Real CoreImage Blur / Pixelate for sensitive info
  - Crop with Undo / Redo support
- **OCR (Extract Text)**: Built-in Apple Vision OCR supporting English, Traditional Chinese, and Simplified Chinese.
- **Pin on Top**: Float any screenshot in a borderless always-on-top window with adjustable opacity, copy, and save.
- **Menu Bar & Global Shortcuts**:
  - Default shortcuts: `⌥⇧S` (Area), `⌥⇧W` (Window), `⌥⇧F` (Fullscreen) — fully customizable in **Preferences**.
  - Quick Copy (`⌘C`) and Save as PNG/JPEG (`⌘S`).

## Installation

1. Download **`MacSnip.dmg`** from the [Releases](https://github.com/stanleyleung0225/MacSnip/releases) page.
2. Double-click `MacSnip.dmg` and drag **MacSnip** to **Applications**.
3. Since this build is ad-hoc signed (without a paid Apple Developer ID), on first launch:
   - Right-click **MacSnip** in **Applications** → click **Open** → **Open** again, *or*
   - Run `xattr -cr /Applications/MacSnip.app` in Terminal.
4. Allow **Screen Recording** in **System Settings → Privacy & Security → Screen Recording** when prompted.

## Build Locally on macOS

Requires macOS 13+ and Xcode Command Line Tools (`xcode-select --install`):

```bash
chmod +x scripts/build_dmg.sh scripts/generate_icon.swift
./scripts/build_dmg.sh
```

The resulting Universal `.dmg` (Apple Silicon + Intel) is output to `dist/MacSnip.dmg`.

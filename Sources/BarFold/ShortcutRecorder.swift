import AppKit
import SwiftUI
import BarFoldCore

struct ShortcutRecorder: NSViewRepresentable {
    var label: String
    var changed: (UInt32, UInt32, String) -> Void
    var recordingChanged: (Bool) -> Void
    func makeNSView(context: Context) -> ShortcutCaptureButton {
        let button = ShortcutCaptureButton()
        button.bezelStyle = .rounded; button.target = button; button.action = #selector(ShortcutCaptureButton.begin)
        button.setAccessibilityLabel("自定义快捷键")
        return button
    }
    func updateNSView(_ button: ShortcutCaptureButton, context: Context) {
        button.isEnabled = context.environment.isEnabled
        button.savedLabel = label; button.changed = changed; button.recordingChanged = recordingChanged
        if !button.recording { button.title = label }
        button.toolTip = "点击后按下组合键；Esc 取消"
    }
    static func dismantleNSView(_ button: ShortcutCaptureButton, coordinator: ()) { button.finish() }
}
final class ShortcutCaptureButton: NSButton {
    var savedLabel = ""
    var changed: ((UInt32, UInt32, String) -> Void)?
    var recordingChanged: ((Bool) -> Void)?
    private(set) var recording = false
    override var acceptsFirstResponder: Bool { true }
    @objc func begin() {
        guard !recording else { return }
        recording = true; title = "按下组合键…"; recordingChanged?(true); window?.makeFirstResponder(self)
    }
    func finish() {
        guard recording else { return }
        recording = false; title = savedLabel; recordingChanged?(false)
    }
    override func resignFirstResponder() -> Bool { finish(); return super.resignFirstResponder() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return super.performKeyEquivalent(with: event) }
        capture(event); return true
    }
    override func keyDown(with event: NSEvent) {
        if recording { capture(event) } else { super.keyDown(with: event) }
    }
    private func capture(_ event: NSEvent) {
        if event.keyCode == 53 { finish(); return }
        let flags = event.modifierFlags
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= 0x100 }
        if flags.contains(.shift) { modifiers |= 0x200 }
        if flags.contains(.option) { modifiers |= 0x800 }
        if flags.contains(.control) { modifiers |= 0x1000 }
        let key = UInt32(event.keyCode)
        guard ShortcutPolicy.isValid(key: key, modifiers: modifiers) else { title = "请包含 ⌘、⌥ 或 ⌃"; NSSound.beep(); return }
        let named: [UInt16: String] = [49: "空格", 36: "↩", 48: "⇥", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        let display = named[event.keyCode] ?? String((event.charactersIgnoringModifiers ?? "").uppercased().prefix(8))
        finish(); changed?(key, modifiers, display.isEmpty ? "快捷键" : display)
    }
}

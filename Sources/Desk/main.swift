import Carbon
import Cocoa
import ServiceManagement

// Desk: smooth + reversed mouse wheel (was Mos), ⌘⇧W microphone mute (was MuteKey) and
// ⌘⇧V clipboard history with pins (was Maccy), as one menu bar app.

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private var accessTimer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        Mic.shared.onChange = { [weak self] _ in self?.drawIcon() }
        drawIcon()

        // The login item points at the app's path when it was turned on: re-point it at this copy.
        if SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.unregister()
            try? SMAppService.mainApp.register()
        }

        Clipboard.shared.start()
        MaccyImport.run()
        HotKeys.shared.register(key: kVK_ANSI_V, mods: cmdKey | shiftKey) { ClipPanel.shared.toggle() }
        HotKeys.shared.register(key: kVK_ANSI_W, mods: cmdKey | shiftKey) { Mic.shared.toggle() }

        if !Scroll.shared.start() {
            // Ask once; then keep trying until it's granted.
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
            accessTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
                if Scroll.shared.start() { t.invalidate(); self?.accessTimer = nil }
            }
        }
    }

    private func drawIcon() {
        let muted = Mic.shared.muted
        let img = NSImage(systemSymbolName: muted ? "mic.slash.fill" : "square.on.square", accessibilityDescription: "Desk")
        img?.isTemplate = !muted
        item.button?.image = img
        item.button?.contentTintColor = muted ? .systemRed : nil
        item.button?.toolTip = muted ? "Desk · microphone muted" : "Desk"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, key: String = "", mods: NSEvent.ModifierFlags = [], on: Bool? = nil) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = self
            if let on { i.state = on ? .on : .off }
            menu.addItem(i)
        }
        add("Clipboard History", #selector(history), key: "v", mods: [.command, .shift])
        add(Mic.shared.muted ? "Unmute Microphone" : "Mute Microphone", #selector(mute), key: "w", mods: [.command, .shift])
        menu.addItem(.separator())
        if Scroll.optionsPlusRunning {
            let i = NSMenuItem(title: "Logitech mouse scrolling: set in Logi Options+", action: nil, keyEquivalent: "")
            i.isEnabled = false
            menu.addItem(i)
        }
        add("Smooth Scrolling", #selector(smooth), on: Scroll.shared.smooth)
        add("Reverse Scrolling", #selector(reverse), on: Scroll.shared.reverse)
        if !Scroll.shared.running {
            add("Allow Accessibility for Scrolling…", #selector(access))
        }
        menu.addItem(.separator())
        add("Clear History (keeps pins)", #selector(clear))
        add("Open at Login", #selector(login), on: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add("Quit Desk", #selector(quit), key: "q", mods: [.command])
    }

    @objc private func history() { ClipPanel.shared.toggle() }
    @objc private func mute() { Mic.shared.toggle() }
    @objc private func smooth() { Scroll.shared.smooth.toggle() }
    @objc private func reverse() { Scroll.shared.reverse.toggle() }
    @objc private func clear() { Clipboard.shared.clearUnpinned() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func access() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    @objc private func login() {
        let s = SMAppService.mainApp
        do { s.status == .enabled ? try s.unregister() : try s.register() }
        catch { NSLog("Desk: login item: \(error)") }
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

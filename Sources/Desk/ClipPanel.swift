import Cocoa
import SwiftUI

/// ⌘⇧V: the history in a floating panel. Type to search; ↑↓ to move; ↩ copies (it doesn't paste);
/// ⌘1–9 copy a recent one, ⌘<letter> a pinned one; ⌥P pins/unpins; ⌥⌫ deletes; esc closes.
/// Moving the mouse over a row selects it; resting there shows the whole clip beside the panel (ClipPreview).
final class ClipPanel: NSObject, NSWindowDelegate {
    static let shared = ClipPanel()
    private var panel: KeyPanel?
    private let model = ClipModel()
    private let preview = ClipPreview()
    private var still = NSPoint.zero   // where the mouse was at the last key (or opening)
    private var monitor: Any?
    private var previous: NSRunningApplication?

    func toggle() {
        if let panel, panel.isVisible { close(); return }
        show()
    }

    private func show() {
        previous = NSWorkspace.shared.frontmostApplication
        model.reset()
        still = NSEvent.mouseLocation
        let panel = self.panel ?? make()
        self.panel = panel
        // Centered near the top of the screen the mouse is on.
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main!
        let f = screen.visibleFrame
        panel.setFrame(NSRect(x: f.midX - 260, y: f.maxY - 560 - f.height * 0.08, width: 520, height: 560), display: true)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            return self.key(e)   // nil = handled; `?? e` here would let it through to the search field
        }
    }

    func close(back: Bool = true) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        preview.hide()
        panel?.orderOut(nil)
        if back { previous?.activate() }
    }

    private func make() -> KeyPanel {
        let p = KeyPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.standardWindowButton(.closeButton)?.isHidden = true
        p.standardWindowButton(.miniaturizeButton)?.isHidden = true
        p.standardWindowButton(.zoomButton)?.isHidden = true
        p.delegate = self
        p.contentView = NSHostingView(rootView: ClipList(model: model, pick: { [weak self] c in self?.pick(c) },
                                                           hover: { [weak self] c, on in self?.hover(c, on) }))
        return p
    }

    func windowDidResignKey(_ notification: Notification) { close(back: false) }

    private func pick(_ c: Clip) {
        Clipboard.shared.copy(c)
        close()
    }

    private func hover(_ c: Clip, _ on: Bool) {
        guard on else { preview.leave(c); return }
        // Rows moving under a still mouse (opening, typing, pinning) are not a hover.
        guard let panel, panel.isVisible, NSEvent.mouseLocation != still else { return }
        still = NSPoint(x: -1e6, y: -1e6)
        model.point(at: c)
        preview.enter(c, beside: panel)
    }

    private func key(_ e: NSEvent) -> NSEvent? {
        still = NSEvent.mouseLocation
        preview.hide()   // the list is about to change or move; the next mouse move brings it back
        // Only the real modifiers: Caps Lock, fn or a software keyboard's extra flags must not matter.
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = e.charactersIgnoringModifiers?.lowercased() ?? ""
        switch e.keyCode {
        case 53: close(); return nil                                   // esc
        case 125: model.move(1); return nil                            // ↓
        case 126: model.move(-1); return nil                           // ↑
        case 36, 76: if let c = model.current { pick(c) }; return nil  // ↩
        default: break
        }
        if mods == .option {
            if e.keyCode == 35 || chars == "p" {                       // ⌥P
                if let c = model.current { Clipboard.shared.togglePin(c); model.follow(c) }
                return nil
            }
            if e.keyCode == 51 {                                       // ⌥⌫
                if let c = model.current { Clipboard.shared.delete(c) }
                return nil
            }
        }
        if mods == .command {
            if let n = Int(chars), (1...9).contains(n) {
                let recent = model.shown.filter { $0.pin == nil }
                if n <= recent.count { pick(recent[n - 1]) }
                return nil
            }
            if let c = model.shown.first(where: { $0.pin == chars }) { pick(c); return nil }
        }
        return e
    }
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class ClipModel: ObservableObject {
    @Published var query = ""
    @Published var selected: UUID?
    @Published var focus = 0

    var shown: [Clip] {
        let all = Clipboard.shared.clips
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.title.lowercased().contains(q) }
    }

    var current: Clip? { shown.first { $0.id == selected } ?? shown.first }

    func reset() {
        query = ""
        byMouse = false
        selected = Clipboard.shared.clips.first { $0.pin == nil }?.id ?? Clipboard.shared.clips.first?.id
        focus += 1
    }

    /// The mouse is on a row: the keys act on it, without scrolling the list under the mouse.
    private(set) var byMouse = false
    func point(at c: Clip) {
        guard selected != c.id else { return }
        byMouse = true
        selected = c.id
    }

    func move(_ by: Int) {
        byMouse = false
        let list = shown
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == current?.id } ?? 0
        selected = list[max(0, min(list.count - 1, i + by))].id
    }

    func follow(_ c: Clip) { byMouse = false; selected = c.id }
}

struct ClipList: View {
    @ObservedObject var model: ClipModel
    @ObservedObject var store = Clipboard.shared
    var pick: (Clip) -> Void
    var hover: (Clip, Bool) -> Void
    @FocusState private var searching: Bool

    var body: some View {
        let shown = model.shown
        let recent = shown.filter { $0.pin == nil }
        VStack(spacing: 0) {
            TextField("Search", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
                .focused($searching)
                .onChange(of: model.query) { _, _ in model.selected = model.shown.first?.id }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(shown) { c in
                            row(c, number: recent.firstIndex(of: c).map { $0 + 1 })
                                .id(c.id)
                                .onTapGesture { pick(c) }
                                .onContinuousHover { phase in
                                    if case .active = phase { hover(c, true) } else { hover(c, false) }
                                }
                        }
                        if shown.isEmpty {
                            Text(model.query.isEmpty ? "Nothing copied yet" : "No match")
                                .foregroundStyle(.secondary).padding(20)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: model.selected) { _, id in if let id, !model.byMouse { proxy.scrollTo(id) } }
            }
            Divider()
            HStack(spacing: 14) {
                Text("↩ copy"); Text("⌥P pin"); Text("⌥⌫ delete"); Text("esc close")
                Spacer()
                Text("\(store.clips.count) items")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .background(.regularMaterial)
        // The panel's hidden title bar would otherwise leave an empty strip above the search field.
        .ignoresSafeArea(.container, edges: .top)
        .onAppear { searching = true }
        .onChange(of: model.focus) { _, _ in searching = true }
    }

    @ViewBuilder
    private func row(_ c: Clip, number: Int?) -> some View {
        let on = c.id == model.current?.id
        HStack(spacing: 8) {
            Image(systemName: c.pin != nil ? "pin.fill" : c.kind == .image ? "photo" : c.kind == .file ? "doc" : "text.alignleft")
                .font(.system(size: 11))
                .foregroundStyle(c.pin != nil ? Color.orange : Color.secondary)
                .frame(width: 16)
            if c.kind == .image, let img = store.image(c) {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(height: 36)
                Spacer()
            } else {
                Text(c.title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
            }
            if let pin = c.pin {
                Text("⌘\(pin.uppercased())").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
            } else if let n = number, n <= 9 {
                Text("⌘\(n)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor.opacity(0.25) : Color.clear))
        .contentShape(Rectangle())
    }
}

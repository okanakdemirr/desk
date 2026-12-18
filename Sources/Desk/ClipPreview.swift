import Cocoa

/// The whole clip beside the history panel while the mouse rests on its row: long text (scrolls) or a
/// larger picture. It never takes the keyboard, so the history panel stays open and keeps the search.
final class ClipPreview {
    enum Content { case text(String), image(NSImage) }

    private var panel: NSPanel?
    private var hovered: UUID?
    private var pending: DispatchWorkItem?
    private static let font = NSFont.systemFont(ofSize: 13)
    private static let pad: CGFloat = 12

    /// The mouse is on a row. The first preview waits a moment; after that they follow the mouse at once.
    func enter(_ clip: Clip, beside owner: NSWindow) {
        guard hovered != clip.id else { return }
        hovered = clip.id
        pending?.cancel()
        let work = DispatchWorkItem { [weak self, weak owner] in
            guard let self, let owner, owner.isVisible, self.hovered == clip.id else { return }
            if let content = ClipPreview.content(clip) { self.show(content, beside: owner) } else { self.panel?.orderOut(nil) }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (panel?.isVisible == true ? 0.08 : 0.3), execute: work)
    }

    /// The mouse left a row. The preview stays while the mouse is on it, so long text can be scrolled.
    func leave(_ clip: Clip) {
        guard hovered == clip.id else { return }
        hovered = nil
        hideSoon()
    }

    func hide() {
        pending?.cancel()
        hovered = nil
        if let panel { panel.parent?.removeChildWindow(panel); panel.orderOut(nil) }
    }

    private func hideSoon() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.hovered == nil, let panel = self.panel, panel.isVisible else { return }
            if panel.frame.insetBy(dx: -12, dy: -4).contains(NSEvent.mouseLocation) { self.hideSoon() } else { self.hide() }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    /// nil when the row already shows everything.
    static func content(_ clip: Clip) -> Content? {
        if clip.kind == .image { return Clipboard.shared.image(clip).map(Content.image) }
        let text = (Clipboard.shared.preview(clip) ?? clip.title).trimmingCharacters(in: .newlines)
        let oneLine = !text.contains(where: \.isNewline)
        if oneLine, text.count < 300, (text as NSString).size(withAttributes: [.font: font]).width < 400 { return nil }
        return .text(text)
    }

    private func show(_ content: Content, beside owner: NSWindow) {
        guard let screen = owner.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let gap: CGFloat = 8
        let right = area.maxX - owner.frame.maxX - gap, left = owner.frame.minX - gap - area.minX
        let onRight = right >= min(left, 420)
        let room = NSSize(width: max(240, onRight ? right : left), height: area.height * 0.85)

        let (view, size) = ClipPreview.view(content, room: room)
        let x = onRight ? owner.frame.maxX + gap : owner.frame.minX - gap - size.width
        // Level with the mouse, so moving sideways from the row lands on the preview.
        let y = max(area.minY, min(area.maxY - size.height, NSEvent.mouseLocation.y - size.height / 2))

        let panel = self.panel ?? make()
        self.panel = panel
        let back = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        back.material = .popover
        back.state = .active
        back.wantsLayer = true
        back.layer?.cornerRadius = 10
        back.layer?.masksToBounds = true
        back.layer?.borderWidth = 1
        back.layer?.borderColor = NSColor.gray.withAlphaComponent(0.35).cgColor
        view.frame = back.bounds.insetBy(dx: view is NSImageView ? ClipPreview.pad : 1, dy: view is NSImageView ? ClipPreview.pad : 1)
        view.autoresizingMask = [.width, .height]
        back.addSubview(view)
        panel.contentView = back
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
        if panel.parent == nil { owner.addChildWindow(panel, ordered: .above) }
        panel.orderFront(nil)
    }

    private static func view(_ content: Content, room: NSSize) -> (NSView, NSSize) {
        switch content {
        case .image(let img):
            // Pixels, not the file's DPI size; never enlarged past them, so it stays sharp.
            let px = img.representations.map { NSSize(width: $0.pixelsWide, height: $0.pixelsHigh) }
                .max { $0.width < $1.width } ?? img.size
            let full = px.width > 0 && px.height > 0 ? px : img.size
            let scale = min(1, (min(room.width, 1100) - 2 * pad) / full.width, (room.height - 2 * pad) / full.height)
            let v = NSImageView()
            v.image = img
            v.imageScaling = .scaleProportionallyUpOrDown
            v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            v.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
            return (v, NSSize(width: max(60, full.width * scale + 2 * pad), height: max(60, full.height * scale + 2 * pad)))
        case .text(let s):
            let maxWidth = min(room.width, 640)
            // The start is enough to size the panel; the view itself holds all of it.
            let sample = NSAttributedString(string: String(s.prefix(20_000)), attributes: [.font: font])
            let box = sample.boundingRect(with: NSSize(width: maxWidth - 2 * pad - 12, height: .greatestFiniteMagnitude),
                                          options: [.usesLineFragmentOrigin, .usesFontLeading])
            let size = NSSize(width: min(maxWidth, max(200, ceil(box.width) + 2 * pad + 12)),
                              height: min(room.height, ceil(box.height) + 2 * pad + 4))
            let scroll = NSScrollView(frame: NSRect(origin: .zero, size: size))
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.scrollerStyle = .overlay
            let t = NSTextView(frame: scroll.bounds)
            t.isEditable = false
            t.isSelectable = false
            t.drawsBackground = false
            t.font = font
            t.textColor = .labelColor
            t.textContainerInset = NSSize(width: pad - 5, height: pad)
            t.isVerticallyResizable = true
            t.autoresizingMask = [.width]
            t.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            t.textContainer?.widthTracksTextView = true
            t.layoutManager?.allowsNonContiguousLayout = true
            t.string = s
            scroll.documentView = t
            return (scroll, size)
        }
    }

    private func make() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return p
    }
}

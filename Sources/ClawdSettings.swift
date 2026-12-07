import Cocoa

// Draws a sprite with hard pixel edges, at the bottom center of the view.
final class PixelView: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }
    var pointSize = NSSize.zero   // size of the sprite at scale 1, in points

    override func draw(_ dirtyRect: NSRect) {
        guard let image = image, pointSize.width > 0, pointSize.height > 0 else { return }
        let scale = min(bounds.width / pointSize.width, bounds.height / pointSize.height)
        let w = pointSize.width * scale, h = pointSize.height * scale
        NSGraphicsContext.current?.imageInterpolation = .none
        image.draw(in: NSRect(x: (bounds.width - w) / 2, y: 0, width: w, height: h),
                   from: .zero, operation: .sourceOver, fraction: 1)
    }
}

// The "Clawd Animations" panel: one row per animation, with the activity it plays for.
final class ClawdSettings: NSObject, NSWindowDelegate {
    private let director: ClawdDirector
    private var window: NSWindow?
    private let preview = PixelView()
    private let previewLabel = NSTextField(labelWithString: "")
    private var popups: [String: NSPopUpButton] = [:]
    private var thumbs: [(view: PixelView, anim: ClawdAnim)] = []
    private var tick = 0
    private var timer: Timer?
    private var playing: ClawdAnim?
    private var sequence: [Int] = []
    private var index = 0

    init(director: ClawdDirector) {
        self.director = director
    }

    func show() {
        if window == nil { build() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if timer == nil {
            // One timer for the panel. It runs only while the panel is open.
            let t = Timer(timeInterval: 1 / director.fps, repeats: true) { [weak self] _ in self?.advance() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate(); timer = nil
    }

    private func build() {
        let width: CGFloat = 480, rowH: CGFloat = 30, pad: CGFloat = 16
        let previewH: CGFloat = 132, footerH: CGFloat = 52
        let listH = min(CGFloat(director.order.count) * rowH, 420)
        let height = previewH + listH + footerH + pad * 2
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                           styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.title = "Clawd Animations"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()
        let content = win.contentView!

        // Preview: plays in, running and out of the row whose play button was pressed.
        let box = NSView(frame: NSRect(x: pad, y: height - pad - previewH, width: width - pad * 2, height: previewH))
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
        box.layer?.cornerRadius = 8
        preview.frame = NSRect(x: 0, y: 30, width: box.bounds.width, height: previewH - 42)
        previewLabel.frame = NSRect(x: 0, y: 8, width: box.bounds.width, height: 16)
        previewLabel.alignment = .center
        previewLabel.textColor = NSColor(white: 0.7, alpha: 1)
        previewLabel.font = .systemFont(ofSize: 12)
        box.addSubview(preview)
        box.addSubview(previewLabel)
        content.addSubview(box)

        let rows = NSView(frame: NSRect(x: 0, y: 0, width: width - pad * 2, height: CGFloat(director.order.count) * rowH))
        for (i, id) in director.order.enumerated() {
            guard let a = director.anim(id) else { continue }
            let y = rows.bounds.height - CGFloat(i + 1) * rowH
            let thumb = PixelView(frame: NSRect(x: 4, y: y + 4, width: 40, height: rowH - 8))
            thumb.pointSize = NSSize(width: Double(a.w) * a.ptPerPx, height: Double(a.h) * a.ptPerPx)
            thumb.image = director.source(a, a.run[0], template: false)
            thumbs.append((thumb, a))
            rows.addSubview(thumb)

            let name = NSTextField(labelWithString: director.name(id))
            name.frame = NSRect(x: 52, y: y + 6, width: 130, height: 18)
            rows.addSubview(name)

            let popup = NSPopUpButton(frame: NSRect(x: 186, y: y + 2, width: 220, height: 26), pullsDown: false)
            for act in ClawdDirector.activities {
                popup.addItem(withTitle: act.name)
                popup.lastItem?.representedObject = act.key
            }
            popup.menu?.addItem(.separator())
            popup.addItem(withTitle: "Not used")
            popup.lastItem?.representedObject = ClawdDirector.unused
            popup.target = self
            popup.action = #selector(changed(_:))
            popup.identifier = NSUserInterfaceItemIdentifier(id)
            popups[id] = popup
            rows.addSubview(popup)

            let play = NSButton(frame: NSRect(x: 412, y: y + 3, width: 28, height: 24))
            play.bezelStyle = .texturedRounded
            play.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Preview \(director.name(id))")
            play.target = self
            play.action = #selector(play(_:))
            play.identifier = NSUserInterfaceItemIdentifier(id)
            rows.addSubview(play)
        }
        let scroll = NSScrollView(frame: NSRect(x: pad, y: footerH, width: width - pad * 2, height: listH + pad / 2))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = rows
        content.addSubview(scroll)
        rows.scroll(NSPoint(x: 0, y: rows.bounds.height))

        let reset = NSButton(title: "Reset to Defaults", target: self, action: #selector(resetAll))
        reset.frame = NSRect(x: pad, y: 12, width: 150, height: 28)
        content.addSubview(reset)
        let hint = NSTextField(labelWithString: "An activity with no animation uses those of Other tools.")
        hint.frame = NSRect(x: 176, y: 17, width: width - 176 - pad, height: 16)
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 11)
        content.addSubview(hint)

        window = win
        syncPopups()
        if let first = director.order.first { start(first) }
    }

    private func syncPopups() {
        for (id, popup) in popups {
            let act = director.assignment[id] ?? ClawdDirector.unused
            let i = popup.itemArray.firstIndex { ($0.representedObject as? String) == act }
            popup.selectItem(at: i ?? popup.numberOfItems - 1)
        }
    }

    @objc private func changed(_ sender: NSPopUpButton) {
        guard let id = sender.identifier?.rawValue, let act = sender.selectedItem?.representedObject as? String else { return }
        director.assign(id, to: act)
    }

    @objc private func resetAll() {
        director.resetAssignments()
        syncPopups()
    }

    @objc private func play(_ sender: NSButton) {
        if let id = sender.identifier?.rawValue { start(id) }
    }

    // Plays in, then running for about three seconds, then out, and stops on the standing pose.
    private func start(_ id: String) {
        guard let a = director.anim(id) else { return }
        playing = a
        var run: [Int] = []
        while run.count < 36 { run += a.run }
        sequence = a.in + run + a.out
        index = 0
        preview.pointSize = NSSize(width: Double(a.w) * a.ptPerPx, height: Double(a.h) * a.ptPerPx)
        previewLabel.stringValue = "\(director.name(id))  ·  in \(a.in.count)  ·  running \(a.run.count)  ·  out \(a.out.count)"
    }

    private func advance() {
        // Each row shows the `running` loop of its animation.
        tick += 1
        for t in thumbs {
            let img = director.source(t.anim, t.anim.run[tick % t.anim.run.count], template: false)
            if t.view.image !== img { t.view.image = img }
        }
        // The large preview stops on the standing pose at the end of `out`.
        guard let a = playing, index < sequence.count else { return }
        preview.image = director.source(a, sequence[index], template: false)
        index += 1
    }
}

import Cocoa

// Draws a sprite with hard pixel edges, at the bottom center of the view.
final class PixelView: NSView {
    var image: NSImage? { didSet { needsDisplay = true } }
    var pointSize = NSSize.zero   // size of the sprite at scale 1, in points
    var unit: CGFloat = 0         // points of one art pixel at scale 1; 0 = do not snap the scale

    override func draw(_ dirtyRect: NSRect) {
        guard let image = image, pointSize.width > 0, pointSize.height > 0 else { return }
        var scale = min(bounds.width / pointSize.width, bounds.height / pointSize.height)
        if unit > 0 {
            // Snap so that one art pixel covers a whole number of screen pixels: no uneven columns.
            let backing = window?.backingScaleFactor ?? 2
            scale = max(1, floor(scale * unit * backing)) / (unit * backing)
        }
        let w = pointSize.width * scale, h = pointSize.height * scale
        NSGraphicsContext.current?.imageInterpolation = .none
        image.draw(in: NSRect(x: ((bounds.width - w) / 2).rounded(), y: 0, width: w, height: h),
                   from: .zero, operation: .sourceOver, fraction: 1)
    }
}

// A rounded surface that follows the light or dark appearance.
private final class CardView: NSView {
    var fill: NSColor = .clear { didSet { needsDisplay = true } }
    var stroke: NSColor = .clear
    var radius: CGFloat = 10

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = fill.cgColor
        layer?.borderColor = stroke.cgColor
        layer?.borderWidth = 1
    }
}

// A view that can be pointed at and clicked. Its container sets `hovered`.
private class HoverItem: NSView {
    var onClick: (() -> Void)?
    var onHover: (() -> Void)?
    var hovered = false {
        didSet {
            guard hovered != oldValue else { return }
            needsDisplay = true
            if hovered { onHover?() }
        }
    }
    override func mouseDown(with event: NSEvent) { onClick?() }
}

// A group of HoverItems, with a top-left origin. It owns the hover state: one tracking area for
// the group gives the pointer position, so only one item is lit and none stays lit.
private final class HoverContainer: NSView {
    var items: [HoverItem] = []
    private weak var hovered: HoverItem?

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }
    override func mouseEntered(with event: NSEvent) { refreshHover() }
    override func mouseMoved(with event: NSEvent) { refreshHover() }
    override func mouseExited(with event: NSEvent) { setHovered(nil) }

    func refreshHover() {
        guard let window = window, window.isKeyWindow else { setHovered(nil); return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        setHovered(bounds.contains(point) ? items.first { $0.frame.contains(point) } : nil)
    }

    func setHovered(_ item: HoverItem?) {
        guard hovered !== item else { return }
        hovered?.hovered = false
        item?.hovered = true
        hovered = item
    }
}

// One activity in the list on the left: its name, when it applies, and how many animations it has.
private final class ActivityRow: HoverItem {
    let count = NSTextField(labelWithString: "")
    var selected = false { didSet { if selected != oldValue { needsDisplay = true } } }

    init(frame: NSRect, title: String, caption: String) {
        super.init(frame: frame)
        let name = NSTextField(labelWithString: title)
        name.font = .systemFont(ofSize: 13)
        name.frame = NSRect(x: 14, y: frame.height - 21, width: frame.width - 50, height: 17)
        let detail = NSTextField(labelWithString: caption)
        detail.font = .systemFont(ofSize: 10.5)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        detail.frame = NSRect(x: 14, y: 5, width: frame.width - 50, height: 14)
        count.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        count.textColor = .secondaryLabelColor
        count.alignment = .right
        count.frame = NSRect(x: frame.width - 38, y: (frame.height - 16) / 2, width: 24, height: 16)
        [name, detail, count].forEach(addSubview)
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard selected || hovered else { return }
        // The highlight is inset 4 pt in a card of radius 10, so its radius is 6 (concentric corners).
        let color = selected ? NSColor.controlAccentColor.withAlphaComponent(0.24) : NSColor.labelColor.withAlphaComponent(0.06)
        color.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 6, yRadius: 6).fill()
    }
}

// One animation in the grid on the right. It is on when the selected activity can play it.
private final class Tile: HoverItem {
    let thumb = PixelView()
    private let check = NSImageView()
    private let name = NSTextField(labelWithString: "")
    var on = false {
        didSet {
            guard on != oldValue else { return }
            check.isHidden = !on
            name.textColor = on ? .labelColor : .secondaryLabelColor
            needsDisplay = true
        }
    }

    init(frame: NSRect, title: String) {
        super.init(frame: frame)
        thumb.frame = NSRect(x: 12, y: 22, width: frame.width - 24, height: frame.height - 30)
        name.stringValue = title
        name.font = .systemFont(ofSize: title.count > 11 ? 9 : 10)   // the longest names fit in the tile
        name.textColor = .secondaryLabelColor
        name.alignment = .center
        name.lineBreakMode = .byTruncatingTail
        name.allowsDefaultTighteningForTruncation = true
        name.frame = NSRect(x: 1, y: 5, width: frame.width - 2, height: 13)
        check.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "On")
        check.contentTintColor = .controlAccentColor
        check.frame = NSRect(x: frame.width - 18, y: frame.height - 18, width: 13, height: 13)
        check.isHidden = true
        [thumb, name, check].forEach(addSubview)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        let fill = on ? NSColor.controlAccentColor.withAlphaComponent(hovered ? 0.28 : 0.20)
                      : NSColor.labelColor.withAlphaComponent(hovered ? 0.10 : 0.05)
        fill.setFill()
        shape.fill()
        if on {
            NSColor.controlAccentColor.withAlphaComponent(0.85).setStroke()
            shape.lineWidth = 1.5
            shape.stroke()
        }
    }
}

// The "Clawd Animations" panel. The activities are on the left. For the selected activity, the
// grid on the right shows all the animations; the ones that are on can play for that activity.
final class ClawdSettings: NSObject, NSWindowDelegate {
    // The activities as the panel names them, with a line that tells when each one applies.
    private static let titles: [String: (title: String, caption: String)] = [
        "edit": ("Editing files", "Edit, Write"),
        "command": ("Running commands", "Bash"),
        "read": ("Reading files", "Read"),
        "search": ("Searching", "Grep, Glob"),
        "web": ("Web", "WebFetch, WebSearch"),
        "agent": ("Subagents", "Task"),
        "plan": ("Planning", "TodoWrite, plan mode"),
        "other": ("Other tools", "MCP and all other tools"),
        "thinking": ("Thinking", "Between tools"),
        "stuck": ("Long thinking", "Thinking for more than 30 s"),
        "waiting": ("Long tool", "One tool for more than 45 s"),
        "done": ("Turn complete", "One time at the end of a turn"),
        "permission": ("Awaiting permission", "With the yellow dot"),
        "idle": ("Asleep", "No activity for 3 minutes"),
    ]
    private static let clawdOrange = NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1)

    private let director: ClawdDirector
    private var window: NSWindow?
    private let preview = PixelView()
    private let previewName = NSTextField(labelWithString: "")
    private let previewPhases = NSTextField(labelWithString: "")
    private let gridTitle = NSTextField(labelWithString: "")
    private let gridNote = NSTextField(labelWithString: "")
    private var activityRows: [String: ActivityRow] = [:]
    private var tiles: [String: Tile] = [:]
    private var containers: [HoverContainer] = []
    private var thumbs: [(view: PixelView, anim: ClawdAnim)] = []
    private var selected = ClawdDirector.activities[0].key
    private var tick = 0
    private var timer: Timer?
    private var playing: ClawdAnim?
    private var sequence: [Int] = []
    private var index = 0
    private var shownPhase = -1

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
        containers.forEach { $0.setHovered(nil) }
    }

    func windowDidResignKey(_ notification: Notification) { containers.forEach { $0.setHovered(nil) } }
    func windowDidBecomeKey(_ notification: Notification) { containers.forEach { $0.refreshHover() } }

    private func build() {
        let pad: CGFloat = 20, gap: CGFloat = 16, footerH: CGFloat = 56
        let rowH: CGFloat = 40, leftW: CGFloat = 232
        let columns = 5, tileW: CGFloat = 80, tileH: CGFloat = 62, tileGap: CGFloat = 8
        let rightW = CGFloat(columns) * tileW + CGFloat(columns - 1) * tileGap
        let tileRows = (director.order.count + columns - 1) / columns
        let gridH = CGFloat(tileRows) * tileH + CGFloat(tileRows - 1) * tileGap
        let listH = CGFloat(ClawdDirector.activities.count) * rowH
        let width = pad + leftW + gap + rightW + pad
        let height = pad + listH + footerH
        let rightX = pad + leftW + gap
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                           styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.title = "Clawd Animations"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()
        let content = win.contentView!

        // Left: the activities, in one card.
        let card = CardView(frame: NSRect(x: pad, y: footerH, width: leftW, height: listH))
        card.wantsLayer = true
        card.fill = NSColor.labelColor.withAlphaComponent(0.05)
        card.stroke = NSColor.labelColor.withAlphaComponent(0.08)
        let list = HoverContainer(frame: card.bounds)
        for (i, act) in ClawdDirector.activities.enumerated() {
            let text = ClawdSettings.titles[act.key] ?? (act.name, "")
            let row = ActivityRow(frame: NSRect(x: 0, y: CGFloat(i) * rowH, width: leftW, height: rowH),
                                  title: text.title, caption: text.caption)
            row.onClick = { [weak self] in self?.select(act.key) }
            activityRows[act.key] = row
            list.items.append(row)
            list.addSubview(row)
        }
        card.addSubview(list)
        content.addSubview(card)

        // Right, bottom: all the animations. A click turns one on or off for the selected activity.
        let grid = HoverContainer(frame: NSRect(x: rightX, y: footerH, width: rightW, height: gridH))
        for (i, id) in director.order.enumerated() {
            guard let a = director.anim(id) else { continue }
            let frame = NSRect(x: CGFloat(i % columns) * (tileW + tileGap), y: CGFloat(i / columns) * (tileH + tileGap),
                               width: tileW, height: tileH)
            let tile = Tile(frame: frame, title: director.name(id))
            tile.thumb.pointSize = NSSize(width: Double(a.w) * a.ptPerPx, height: Double(a.h) * a.ptPerPx)
            tile.thumb.image = director.source(a, a.run[0], template: false)
            tile.onClick = { [weak self] in self?.toggle(id) }
            tile.onHover = { [weak self] in self?.start(id) }
            thumbs.append((tile.thumb, a))
            tiles[id] = tile
            grid.items.append(tile)
            grid.addSubview(tile)
        }
        content.addSubview(grid)
        containers = [list, grid]

        // Right, middle: which activity the grid edits.
        let titleY = footerH + gridH + 10
        gridTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        gridTitle.frame = NSRect(x: rightX + 2, y: titleY, width: 170, height: 18)
        gridNote.font = .systemFont(ofSize: 11)
        gridNote.textColor = .secondaryLabelColor
        gridNote.alignment = .right
        gridNote.lineBreakMode = .byTruncatingTail
        gridNote.frame = NSRect(x: rightX + 172, y: titleY + 1, width: rightW - 174, height: 15)
        content.addSubview(gridTitle)
        content.addSubview(gridNote)

        // Right, top: the stage. A dark surface in the two appearances, because the sprites are
        // drawn for a dark menu bar.
        let stageY = titleY + 18 + 12
        let stageH = footerH + listH - stageY
        let stage = CardView(frame: NSRect(x: rightX, y: stageY, width: rightW, height: stageH))
        stage.wantsLayer = true
        stage.radius = 12
        stage.fill = NSColor(white: 0.105, alpha: 1)
        stage.stroke = NSColor(white: 1, alpha: 0.08)
        preview.frame = NSRect(x: 0, y: 60, width: rightW, height: stageH - 76)
        previewName.frame = NSRect(x: 0, y: 30, width: rightW, height: 18)
        previewName.alignment = .center
        previewName.font = .systemFont(ofSize: 13, weight: .semibold)
        previewName.textColor = NSColor(white: 1, alpha: 0.92)
        previewPhases.frame = NSRect(x: 0, y: 11, width: rightW, height: 16)
        previewPhases.alignment = .center
        [preview, previewName, previewPhases].forEach(stage.addSubview)
        content.addSubview(stage)

        let hint = NSTextField(labelWithString: "Point at an animation to preview it. Click it to turn it on or off for the activity.")
        hint.frame = NSRect(x: pad + 2, y: (footerH - 14) / 2, width: width - pad * 2 - 160, height: 14)
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 11)
        hint.lineBreakMode = .byTruncatingTail
        content.addSubview(hint)
        let reset = NSButton(title: "Reset to Defaults", target: self, action: #selector(resetAll))
        reset.sizeToFit()
        reset.frame.origin = NSPoint(x: width - pad - reset.frame.width, y: (footerH - reset.frame.height) / 2)
        content.addSubview(reset)

        window = win
        select(selected)
    }

    // Shows which animations are on for the selected activity, and the count of each activity.
    private func sync() {
        for (key, row) in activityRows {
            row.selected = key == selected
            row.count.stringValue = String(director.ownOptions(for: key).count)
        }
        let own = director.ownOptions(for: selected)
        for (id, tile) in tiles { tile.on = own.contains(id) }
        gridTitle.stringValue = ClawdSettings.titles[selected]?.title ?? selected
        if !own.isEmpty {
            gridNote.stringValue = own.count == 1 ? "1 animation" : "\(own.count) animations, one at random"
        } else if selected == "idle" {
            gridNote.stringValue = "No animation: Clawd does not sleep"
        } else {
            gridNote.stringValue = "No animation: uses those of Other tools"
        }
    }

    private func select(_ key: String) {
        selected = key
        sync()
        if let first = director.ownOptions(for: key).first ?? director.order.first { start(first) }
    }

    private func toggle(_ id: String) {
        director.toggle(id, selected)
        sync()
    }

    @objc private func resetAll() {
        director.resetAssignments()
        sync()
    }

    // Plays in, then running for about three seconds, then out, and stops on the standing pose.
    private func start(_ id: String) {
        guard let a = director.anim(id) else { return }
        playing = a
        var run: [Int] = []
        while run.count < 36 { run += a.run }
        sequence = a.in + run + a.out
        index = 0
        shownPhase = -1
        preview.pointSize = NSSize(width: Double(a.w) * a.ptPerPx, height: Double(a.h) * a.ptPerPx)
        // The official sprites have hard pixels (4 source pixels for each art pixel).
        preview.unit = a.ptPerPx < 0.5 ? CGFloat(a.ptPerPx * 4) : 0
        previewName.stringValue = director.name(id)
        showPhase()
    }

    // "in 14   running 3   out 10", with the phase that plays now in the Clawd orange.
    private func showPhase() {
        guard let a = playing else { return }
        let runEnd = sequence.count - a.out.count
        let phase = index >= sequence.count ? 3 : index < a.in.count ? 0 : index < runEnd ? 1 : 2
        guard phase != shownPhase else { return }
        shownPhase = phase
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        let text = NSMutableAttributedString()
        for (i, part) in [("in", a.in.count), ("running", a.run.count), ("out", a.out.count)].enumerated() {
            let color = i == phase ? ClawdSettings.clawdOrange : NSColor(white: 1, alpha: part.1 == 0 ? 0.25 : 0.5)
            let label = "\(part.0) \(part.1 == 0 ? "–" : String(part.1))" + (i < 2 ? "     " : "")
            text.append(NSAttributedString(string: label, attributes: [.foregroundColor: color, .font: font]))
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        previewPhases.attributedStringValue = text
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
        showPhase()
        index += 1
        if index >= sequence.count { showPhase() }
    }
}

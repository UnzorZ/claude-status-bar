import Cocoa

// One Clawd animation, split in three phases (see assets/clawd/animations.json):
//   in   plays once when an activity starts
//   run  loops while the same activity continues
//   out  plays once when the activity is about to change
// Every `in` starts on the standing pose and every `out` ends on it, so any animation can follow
// any other. `exits` lists the positions in `run` after which `out` may start.
struct ClawdAnim: Decodable {
    let id: String
    let w: Int
    let h: Int
    let ptPerPx: Double
    let `in`: [Int]
    let run: [Int]
    let out: [Int]
    let exits: [Int]
    let hold: Int?    // position in `run` of the frame to hold when Clawd sleeps on this animation
    let need: [Int]   // per frame: height of the drawing above the feet, in source pixels
}

// Chooses and plays the Clawd animation that matches what the lead session is doing.
final class ClawdDirector {
    enum Phase { case enter, run, exit }

    // The activities, in the order of the settings panel, with their names there.
    static let activities: [(key: String, name: String)] = [
        ("edit", "Editing files"),
        ("command", "Running commands"),
        ("read", "Reading files"),
        ("search", "Searching"),
        ("web", "Web"),
        ("agent", "Subagents"),
        ("plan", "Planning"),
        ("other", "Other tools"),
        ("thinking", "Thinking"),
        ("stuck", "Thinking for a long time"),
        ("waiting", "Tool running for a long time"),
        ("done", "Turn complete"),
        ("permission", "Awaiting permission"),
        ("idle", "Idle for a long time (asleep)"),
    ]
    // Animation -> the activities it plays for. The settings panel changes this; the changes are
    // saved in UserDefaults. An animation can play for several activities, or for none. When an
    // activity has several animations, one is picked at random.
    static let defaultAssignment: [String: [String]] = [
        "Laptop": ["edit"],
        "Desktop": ["command"],
        "peek": ["read"], "LookingAround": ["read"],
        "CrabWalking": ["search"], "Walking": ["search"],
        "Running": ["web"], "lap": ["web"],
        "spin": ["agent"], "Hula": ["agent"],
        "Stretching": ["plan"],
        "Swaying": ["other", "thinking"], "Excited": ["other"],
        "Turning": ["thinking"], "Meditating": ["thinking", "stuck"],
        "Dizzy": ["stuck"],
        "Snooze": ["waiting", "idle"], "melt": ["waiting"],
        "sleep": ["idle", "waiting"],
        "Confetti": ["done"], "DancingHappy": ["done"], "JumpingHappy": ["done"], "dance": ["done"], "BreakDancing": ["done"],
        "Waving": ["permission"],
    ]
    static let assignmentKey = "clawdAssignments"

    // Names for the animations that are not official sprites (their ids are short words).
    static let names: [String: String] = [
        "sleep": "Sleeping", "dance": "Dancing", "peek": "Peeking", "spin": "Spinning", "melt": "Melting", "lap": "Lap",
    ]

    // Tool name -> activity. Covers the tool names of Claude Code, of Codex and of Devin (which
    // also runs these hooks); anything else, MCP tools included, is "other".
    static func activity(forTool tool: String) -> String {
        switch tool.lowercased() {
        case "edit", "write", "multiedit", "notebookedit", "notebook_edit", "apply_patch": return "edit"
        case "bash", "bashoutput", "killshell", "exec", "get_output", "write_to_process", "kill_shell",
             "exec_command", "write_stdin", "shell", "local_shell": return "command"
        case "read", "notebookread", "notebook_read", "read_page_content", "view_image": return "read"
        case "grep", "glob", "ls", "toolsearch", "find_file_by_name": return "search"
        case "webfetch", "websearch", "web_search": return "web"
        case "task", "agent", "run_subagent", "read_subagent", "spawn_agent": return "agent"
        case "todowrite", "todo_write", "enterplanmode", "exitplanmode", "update_plan": return "plan"
        default: return "other"
        }
    }
    static let toolActivities: Set<String> = ["edit", "command", "read", "search", "web", "agent", "plan", "other"]

    let fps: Double = 12
    let thinkingGrace: Double = 2.5  // a tool animation continues this long into the thinking that follows it
    let celebrateTicks = 24          // minimum frames of `run` for the celebration at the end of a turn
    let sleepAfter: Double = 180     // seconds of rest before Clawd falls asleep

    private let root: URL
    private var anims: [String: ClawdAnim] = [:]
    private(set) var order: [String] = []                // animation ids, in the order of the bundle
    private(set) var assignment = ClawdDirector.defaultAssignment
    private var current: ClawdAnim?
    private var activity = "rest"   // the activity of the animation that is playing
    private var desired = "rest"    // the activity that the session is in now
    private var phase = Phase.enter
    private var pos = 0
    private var ticksInRun = 0
    private var worked = false      // true after real work, until the celebration for it starts
    private var thinkingSince: Double?
    private var restSince: Double?  // when Clawd started to stand still
    private var asleep = false      // the "idle" animation played its `in` and holds one sleeping frame
    private var lastPick: [String: String] = [:]
    private var sources: [String: NSImage] = [:]
    private var cache: [String: NSImage] = [:]

    init(root: URL = (Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")).appendingPathComponent("clawd")) {
        self.root = root
        if let data = try? Data(contentsOf: root.appendingPathComponent("animations.json")),
           let list = try? JSONDecoder().decode([ClawdAnim].self, from: data) {
            for a in list { anims[a.id] = a }
            order = list.map { $0.id }
        }
        // Saved values are lists of activities. Version 0.4.5.2 and older saved one activity as a
        // string ("none" = not used); read that format too.
        for (id, value) in UserDefaults.standard.dictionary(forKey: ClawdDirector.assignmentKey) ?? [:] {
            if let list = value as? [String] {
                assignment[id] = list
            } else if let one = value as? String {
                assignment[id] = one == "none" ? [] : [one]
            }
        }
    }

    func anim(_ id: String) -> ClawdAnim? { anims[id] }
    func name(_ id: String) -> String { ClawdDirector.names[id] ?? id }

    func activities(of id: String) -> [String] { assignment[id] ?? [] }

    // Sets the activities of an animation, in the order of `activities`, and saves the changes.
    func setActivities(_ id: String, _ list: [String]) {
        assignment[id] = ClawdDirector.activities.map { $0.key }.filter { list.contains($0) }
        let changed = assignment.filter { Set(ClawdDirector.defaultAssignment[$0.key] ?? []) != Set($0.value) }
        UserDefaults.standard.set(changed, forKey: ClawdDirector.assignmentKey)
    }

    func toggle(_ id: String, _ activity: String) {
        var list = activities(of: id)
        if let i = list.firstIndex(of: activity) { list.remove(at: i) } else { list.append(activity) }
        setActivities(id, list)
    }

    func resetAssignments() {
        assignment = ClawdDirector.defaultAssignment
        UserDefaults.standard.removeObject(forKey: ClawdDirector.assignmentKey)
    }

    // The animations of an activity. An activity with none uses those of "Other tools", and if
    // that is empty too, the walk cycle, so Clawd always has something to play.
    func ownOptions(for act: String) -> [String] { order.filter { activities(of: $0).contains(act) } }

    func options(for act: String) -> [String] {
        let own = ownOptions(for: act)
        if !own.isEmpty { return own }
        let other = ownOptions(for: "other")
        return other.isEmpty ? order.filter { $0 == "CrabWalking" } : other
    }

    // For the tests and for debugging: what is playing now, as "activity/animation/phase".
    var playing: String {
        guard let a = current else { return "rest" }
        return "\(activity)/\(a.id)/\(asleep ? "asleep" : "\(phase)")"
    }

    var isAvailable: Bool { anims["CrabWalking"] != nil }
    // True when Clawd does not move (it stands, or it sleeps) and nothing is waiting to play:
    // the animation timer can stop.
    var isIdle: Bool { (current == nil || asleep) && desired == "rest" }

    func reset() {
        current = nil; activity = "rest"; desired = "rest"; worked = false; thinkingSince = nil
        restSince = nil; asleep = false
    }

    // target: the key of an activity, or "rest". "done" celebrates once, and only after work.
    func setTarget(_ target: String, now: Double) {
        var t = target
        if t == "done" { t = worked ? "done" : "rest" }
        if t != "rest", t != "done", t != "permission" { worked = true }
        // Tools are often shorter than their animation, and a short "thinking" follows each one.
        // Keep the tool animation through that gap so a series of the same tool is one loop.
        // The same applies to a tool that is still waiting for its turn to play (`desired`).
        let tools = ClawdDirector.toolActivities
        if t == "thinking", current != nil, tools.contains(activity) || tools.contains(desired) {
            if thinkingSince == nil { thinkingSince = now }
            if now - (thinkingSince ?? now) < thinkingGrace { return }
        } else {
            thinkingSince = nil
        }
        desired = t
        // A permission request must show immediately: cut to it, do not wait for an `out`.
        if t == "permission", activity != "permission" { start("permission") }
        // After a long rest, Clawd falls asleep: the "idle" animation plays its `in` one time and
        // then holds a sleeping frame. A sleep loop would redraw the menu bar all the time.
        if current == nil, desired == "rest" {
            if restSince == nil { restSince = now }
            if now - (restSince ?? now) >= sleepAfter, !ownOptions(for: "idle").isEmpty { start("idle") }
        } else {
            restSince = nil
        }
    }

    func step() {
        guard let a = current else {
            if desired != "rest" { start(desired) }
            return
        }
        if asleep {
            if desired == "rest" { return }
            asleep = false   // wake up: the sleeping frame is an exit point, so `out` plays next
        }
        let changed = desired != activity
        let wantsOut = activity == "done" ? (changed && desired != "rest") || ticksInRun >= celebrateTicks : changed
        if phase == .run, wantsOut, a.exits.contains(pos) {
            phase = .exit
            pos = 0
        } else {
            pos += 1
            if phase == .run {
                ticksInRun += 1
                if pos >= a.run.count { pos = 0 }
            }
        }
        settle()
    }

    private func frames(_ a: ClawdAnim, _ p: Phase) -> [Int] {
        switch p {
        case .enter: return a.in
        case .run: return a.run
        case .exit: return a.out
        }
    }

    // Moves past finished or empty phases until `pos` points at a real frame.
    private func settle() {
        while let a = current, pos >= frames(a, phase).count {
            pos = 0
            switch phase {
            case .enter:
                phase = .run
                if activity == "idle" {
                    pos = sleepingPosition(a)
                    asleep = true
                    return
                }
            case .run: return
            case .exit:
                if desired == "rest" || desired == "done" && !worked {
                    current = nil
                    activity = "rest"
                    desired = "rest"
                } else {
                    start(desired)
                }
                return
            }
        }
    }

    // The frame to hold while asleep. It is an exit point of `run`, so that `out` can follow it.
    private func sleepingPosition(_ a: ClawdAnim) -> Int {
        if let hold = a.hold, a.exits.contains(hold) { return hold }
        return a.exits.last ?? 0
    }

    private func start(_ act: String) {
        let options = options(for: act)
        guard !options.isEmpty else { current = nil; activity = "rest"; return }
        let fresh = options.filter { $0 != lastPick[act] }
        let id = (fresh.isEmpty ? options : fresh).randomElement()!
        lastPick[act] = id
        current = anims[id]
        activity = act
        phase = .enter
        pos = 0
        ticksInRun = 0
        asleep = false
        restSince = nil
        if act == "done" { worked = false }
        settle()
    }

    // MARK: drawing

    func source(_ a: ClawdAnim, _ frame: Int, template: Bool) -> NSImage? {
        let key = "\(a.id)/\(frame)/\(template)"
        if let img = sources[key] { return img }
        let url = root.appendingPathComponent(String(format: "frames/%@/c%03d.png", a.id, frame))
        guard let color = NSImage(contentsOf: url) else { return nil }
        let img = template ? adaptiveCrabFrame(color) : color
        sources[key] = img
        return img
    }

    // The current frame as a menu bar image. `color` nil => adaptive template (System color).
    // The image is as tall as the menu bar, with Clawd's feet where the 18 pt icons have their
    // bottom edge. An animation that is taller than the room above the feet is drawn smaller.
    // `dot` adds a dot of that color to the left of Clawd (permission requests).
    func image(color: NSColor?, barHeight: CGFloat, dot: NSColor?, finish: (NSImage) -> NSImage) -> NSImage? {
        guard let a = current ?? anims["CrabWalking"] else { return nil }
        let frame = current == nil ? (a.in.first ?? a.run[0]) : frames(a, phase)[pos]
        let template = color == nil
        let key = "\(a.id)|\(frame)|\(template)|\(Int(barHeight))|\(dot != nil)"
        if let img = cache[key] { return img }
        guard let src = source(a, frame, template: template) else { return nil }

        let baseline = max(0, (Double(barHeight) - 18) / 2)
        let room = Double(barHeight) - baseline - 1
        let tall = Double((a.in + a.run + a.out).map { a.need[$0] }.max() ?? 1) * a.ptPerPx
        let scale = min(1, room / tall)
        let w = Double(a.w) * a.ptPerPx * scale, h = Double(a.h) * a.ptPerPx * scale
        let dotSize = 7.0, dotGap = 4.0
        let lead = dot == nil ? 0 : dotSize + dotGap
        let size = NSSize(width: ceil(w + lead), height: Double(barHeight))
        let img = NSImage(size: size, flipped: false) { _ in
            if let dot = dot {
                dot.setFill()
                NSBezierPath(ovalIn: NSRect(x: 0, y: baseline + 9 - dotSize / 2, width: dotSize, height: dotSize)).fill()
            }
            NSGraphicsContext.current?.imageInterpolation = .high
            src.draw(in: NSRect(x: lead, y: baseline, width: w, height: h), from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        img.isTemplate = template
        let out = finish(img)
        if cache.count > 600 { cache.removeAll() }
        cache[key] = out
        return out
    }
}

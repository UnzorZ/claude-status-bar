// Simulates a session against ClawdDirector and checks the order of activities and phases.
// Run: ./tests/director.sh
import Cocoa

let root = URL(fileURLWithPath: CommandLine.arguments[1])
var failures = 0

// script: (seconds, target). The target is sent every 0.4 s, like StatusController.tick().
func play(_ script: [(Double, String)], tail: Double = 12) -> [String] {
    let d = ClawdDirector(root: root)
    var log: [String] = [], now = 0.0, last = ""
    let frame = 1 / d.fps
    for (seconds, target) in script + [(tail, script.last!.1)] {
        var sinceTarget = 0.4
        var t = 0.0
        while t < seconds {
            if sinceTarget >= 0.4 { d.setTarget(target, now: now); sinceTarget = 0 }
            d.step()
            if d.playing != last { last = d.playing; log.append(String(format: "%5.1f ", now) + last) }
            t += frame; now += frame; sinceTarget += frame
        }
    }
    return log
}

func activities(_ log: [String]) -> [String] {
    var out: [String] = []
    for line in log {
        let a = line.split(separator: " ").last!.split(separator: "/").first.map(String.init) ?? ""
        if out.last != a { out.append(a) }
    }
    return out
}

func check(_ name: String, _ script: [(Double, String)], expect: [String], phases: Bool = true) {
    let log = play(script)
    let got = activities(log)
    var ok = got == expect
    if phases {
        // Each animation must go enter/run -> exit before the next one starts (permission cuts in).
        var prev = ""
        for line in log {
            let p = line.split(separator: " ").last!.split(separator: "/").map(String.init)
            if p.count == 3, prev.count > 0, !prev.hasPrefix(p[0] + "/" + p[1]), !prev.hasSuffix("exit"),
               prev != "rest", p[0] != "permission" {
                let prevParts = prev.split(separator: "/")
                // An animation with no `out` goes from run to the next animation directly.
                if prevParts.count == 3, prevParts[2] != "run" { ok = false }
            }
            prev = line.split(separator: " ").last.map(String.init) ?? ""
        }
    }
    print(ok ? "ok  " : "FAIL", name, ok ? "" : "\n     expected \(expect)\n     got      \(got)\n     " + log.joined(separator: "\n     "))
    if !ok { failures += 1 }
}

check("same tool across short thinking gaps is one animation",
      [(3, "thinking"), (1, "edit"), (0.8, "thinking"), (1, "edit"), (0.8, "thinking"), (1, "edit"), (6, "thinking"), (0.5, "done")],
      expect: ["thinking", "edit", "thinking", "done", "rest"])
check("tool change plays out then the new in",
      [(2, "command"), (4, "read"), (4, "web"), (0.5, "rest")],
      expect: ["command", "read", "web", "rest"])
check("permission cuts in at once and work resumes after it",
      [(3, "edit"), (3, "permission"), (3, "edit"), (0.5, "done")],
      expect: ["edit", "permission", "edit", "done", "rest"])
check("done without work does not celebrate", [(1, "done")], expect: ["rest"], phases: false)
check("celebration plays once", [(3, "thinking"), (20, "done")], expect: ["thinking", "done", "rest"])
check("long tool goes to waiting", [(3, "command"), (6, "waiting"), (3, "thinking"), (0.5, "rest")],
      expect: ["command", "waiting", "thinking", "rest"])
check("after a long rest Clawd sleeps on one frame, and wakes up for new work",
      [(3, "thinking"), (200, "done"), (4, "thinking"), (0.5, "rest")],
      expect: ["thinking", "done", "rest", "idle", "thinking", "rest"])

// While asleep the director is idle (the timer stops) and holds one frame.
do {
    let d = ClawdDirector(root: root)
    var now = 0.0
    func run(_ seconds: Double, _ target: String) {
        var t = 0.0
        while t < seconds { d.setTarget(target, now: now); d.step(); t += 0.4; now += 0.4 }
    }
    run(d.sleepAfter + 10, "rest")
    let held = d.playing
    run(5, "rest")
    let ok = held.hasSuffix("/asleep") && d.playing == held && d.isIdle
    for id in d.order { d.setActivities(id, d.activities(of: id).filter { $0 != "idle" }) }
    d.reset()
    run(d.sleepAfter + 10, "rest")
    let stays = d.playing == "rest"
    print(ok && stays ? "ok  " : "FAIL", "asleep is one held frame and the director is idle; no idle animation means no sleep", held, d.playing)
    if !(ok && stays) { failures += 1 }
    d.resetAssignments()
}

// Every animation of every activity must exist in the bundle.
let probe = ClawdDirector(root: root)
let data = try! Data(contentsOf: root.appendingPathComponent("animations.json"))
let ids = Set(try! JSONDecoder().decode([ClawdAnim].self, from: data).map { $0.id })
let used = Set(ClawdDirector.defaultAssignment.keys)
let missing = used.subtracting(ids), unused = ids.subtracting(used)
print(missing.isEmpty && unused.isEmpty && probe.isAvailable ? "ok  " : "FAIL", "all \(ids.count) animations are mapped", missing, unused)
if !missing.isEmpty || !unused.isEmpty { failures += 1 }

// Every activity has an animation, also after the user empties one.
let keys = Set(ClawdDirector.activities.map { $0.key })
let unknown = Set(ClawdDirector.defaultAssignment.values.flatMap { $0 }).subtracting(keys)
var covered = unknown.isEmpty && ClawdDirector.activities.allSatisfy { !probe.options(for: $0.key).isEmpty }
probe.setActivities("Laptop", [])
covered = covered && probe.options(for: "edit") == probe.options(for: "other")
probe.resetAssignments()
covered = covered && probe.options(for: "edit") == ["Laptop"]
// One animation can play for several activities.
probe.toggle("Laptop", "idle")
covered = covered && probe.activities(of: "Laptop") == ["edit", "idle"]
    && probe.options(for: "edit") == ["Laptop"] && probe.ownOptions(for: "idle").contains("Laptop")
probe.toggle("Laptop", "idle")
covered = covered && probe.activities(of: "Laptop") == ["edit"]
probe.resetAssignments()
print(covered ? "ok  " : "FAIL", "every activity has an animation, with a fallback; an animation can have several activities")
if !covered { failures += 1 }
exit(failures == 0 ? 0 : 1)

// Small CGEvent/AX driver used by scripts/ui-smoke.sh for fast GUI checks.
// Build: swiftc -O scripts/ui_probe.swift -o .blood/dev/ui_probe
// Commands:
//   activate <pid> | focus <pid> | click <x> <y> | drag <x1> <y1> <x2> <y2>
//   keyto <pid> <key> [mods] | hotkey <key> [mods] | type <text> [pid]
// keys: a-z, 0-9, return, space, escape, tab, delete, left/right/up/down
// mods: comma-free plus list, e.g. cmd, cmd+shift, opt, ctrl
import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

func die(_ s: String) -> Never {
    FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
    exit(1)
}

let args = CommandLine.arguments
guard args.count >= 2 else { die("usage: ui_probe <command> ...") }
let command = args[1]
let source = CGEventSource(stateID: .hidSystemState)
let keyCodes: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
    "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32,
    "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "return": 36,
    "space": 49, "escape": 53, "tab": 48, "delete": 51, "left": 123, "right": 124,
    "down": 125, "up": 126, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22,
    "=": 24, "-": 27, "0": 29,
]

func flags(_ mods: String?) -> CGEventFlags {
    var out: CGEventFlags = []
    guard let mods else { return out }
    for m in mods.split(separator: "+") {
        switch m {
        case "cmd": out.insert(.maskCommand)
        case "shift": out.insert(.maskShift)
        case "opt": out.insert(.maskAlternate)
        case "ctrl": out.insert(.maskControl)
        default: break
        }
    }
    return out
}

func keyEvent(_ code: CGKeyCode, _ flags: CGEventFlags, _ pid: pid_t?) {
    let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)!
    down.flags = flags
    if let pid { down.postToPid(pid) } else { down.post(tap: .cghidEventTap) }
    usleep(30_000)
    let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)!
    up.flags = flags
    if let pid { up.postToPid(pid) } else { up.post(tap: .cghidEventTap) }
}

func mouse(_ type: CGEventType, _ x: Double, _ y: Double) {
    let ev = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)
    ev?.flags = []
    ev?.post(tap: .cghidEventTap)
}

func click(_ x: Double, _ y: Double) {
    mouse(.mouseMoved, x, y); usleep(40_000)
    mouse(.leftMouseDown, x, y); usleep(40_000)
    mouse(.leftMouseUp, x, y); usleep(60_000)
}

func activate(_ pid: pid_t) {
    if let app = NSRunningApplication(processIdentifier: pid) {
        _ = app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
    }
    let ax = AXUIElementCreateApplication(pid)
    _ = AXUIElementSetAttributeValue(ax, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
}

/// Finds the largest layer-0 on-screen window of `pid` and clicks its center.
/// This is more robust than hard-coded screen coordinates across window positions.
func focus(_ pid: pid_t) {
    activate(pid)
    usleep(150_000)
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
        die("focus: cannot list windows")
    }
    var best: [String: Any]?
    var bestArea = 0.0
    for info in list {
        guard let owner = info[kCGWindowOwnerPID as String] as? Int, Int(pid) == owner else { continue }
        guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
        guard let b = info[kCGWindowBounds as String] as? [String: Any] else { continue }
        let w = (b["Width"] as? Double) ?? 0
        let h = (b["Height"] as? Double) ?? 0
        if w * h > bestArea {
            bestArea = w * h
            best = b
        }
    }
    guard let b = best,
          let x = b["X"] as? Double, let y = b["Y"] as? Double,
          let w = b["Width"] as? Double, let h = b["Height"] as? Double else {
        die("focus: no layer-0 window for pid \(pid)")
    }
    click(x + w * 0.5, y + h * 0.5)
}

func requireDouble(_ i: Int, _ label: String) -> Double {
    guard args.count > i, let v = Double(args[i]) else { die("\(label): expected number") }
    return v
}

switch command {
case "activate":
    guard args.count >= 3, let pid = Int32(args[2]) else { die("activate <pid>") }
    activate(pid)
case "focus":
    guard args.count >= 3, let pid = Int32(args[2]) else { die("focus <pid>") }
    focus(pid)
case "click":
    click(requireDouble(2, "x"), requireDouble(3, "y"))
case "move":
    mouse(.mouseMoved, requireDouble(2, "x"), requireDouble(3, "y")); usleep(120_000)
case "drag":
    let x1 = requireDouble(2, "x1"), y1 = requireDouble(3, "y1"), x2 = requireDouble(4, "x2"), y2 = requireDouble(5, "y2")
    mouse(.mouseMoved, x1, y1); usleep(50_000)
    mouse(.leftMouseDown, x1, y1); usleep(60_000)
    for i in 1...14 {
        let t = Double(i) / 14.0
        mouse(.leftMouseDragged, x1 + (x2 - x1) * t, y1 + (y2 - y1) * t); usleep(15_000)
    }
    mouse(.leftMouseUp, x2, y2); usleep(80_000)
case "keyto":
    guard args.count >= 4, let pid = Int32(args[2]) else { die("keyto <pid> <key> [mods]") }
    guard let code = keyCodes[args[3].lowercased()] else { die("unknown key \(args[3])") }
    keyEvent(code, flags(args.count > 4 ? args[4] : nil), pid)
case "hotkey":
    guard args.count >= 3 else { die("hotkey <key> [mods]") }
    guard let code = keyCodes[args[2].lowercased()] else { die("unknown key \(args[2])") }
    keyEvent(code, flags(args.count > 3 ? args[3] : nil), nil)
case "scroll":
    let amount = Int32(requireDouble(2, "pixels"))
    if let ev = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: -amount, wheel2: 0, wheel3: 0) {
        ev.flags = []
        ev.post(tap: .cghidEventTap)
    }
    usleep(120_000)
case "type":
    guard args.count >= 3 else { die("type <text> [pid]") }
    guard let pid = args.count > 3 ? Int32(args[3]) : nil else {
        for ch in args[2] {
            let s = String(ch)
            let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)!
            let chars = Array(s.utf16)
            down.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
            down.post(tap: .cghidEventTap)
            usleep(20_000)
            let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)!
            up.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
            up.post(tap: .cghidEventTap)
            usleep(25_000)
        }
        break
    }
    for ch in args[2] {
        let s = String(ch)
        let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true)!
        let chars = Array(s.utf16)
        down.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
        down.postToPid(pid)
        usleep(20_000)
        let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)!
        up.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
        up.postToPid(pid)
        usleep(25_000)
    }
default:
    die("unknown command \(command)")
}

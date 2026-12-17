// How the keys that call it are pressed. A short press switches the microphone on, the next one off. As long as they are held it listens, and what was said goes off when
// they are let go. Keys that macOS has registered for us are nobody else's, so it listens from the moment they go down. One key alone, ⌘ say, is pressed all day long together with others: it
// counts only when nothing else was pressed in the meantime, neither a key nor the mouse.
import AppKit
import Carbon.HIToolbox

@MainActor final class Press {
    enum Way: Int, CaseIterable {
        case both, hold, tap
        var name: String { ["自动", "按住", "单击"][rawValue] }
        var means: String { ["单击开始或结束，或按住说话", "按住说话，松开执行", "单击开始，再次单击结束"][rawValue] }
        static var now: Way { get { Way(rawValue: UserDefaults.standard.integer(forKey: "press")) ?? .both } set { if newValue == .both { UserDefaults.standard.removeObject(forKey: "press") } else { UserDefaults.standard.set(newValue.rawValue, forKey: "press") } } }
    }
    /// The call begins to listen. Off: it brings the line to type in, and listens when it is pressed once more.
    static var speaks: Bool { get { able && UserDefaults.standard.object(forKey: "speaks") as? Bool ?? true } set { if newValue { UserDefaults.standard.removeObject(forKey: "speaks") } else { UserDefaults.standard.set(false, forKey: "speaks") } } }
    static var able: Bool { if #available(macOS 26.0, *) { return true }; return false }

    /// `down`: it may still become a short press or a long one. `held`: it listens until the key is let go. `spent`: whatever comes until then means nothing any more.
    enum State { case rest, down, held, spent }
    private(set) var state = State.rest; var hot = Hot.usual
    /// Listen (as long as it is held?), go on without the key, send what was said, forget it, and the call as it was before there was a voice.
    var start: (Bool) -> Void = { _ in }, keep = {}, finish = {}, forget = {}, call = {}
    /// Is the microphone on? Were there words already? Are the settings open, where a press is only a try? Is the box at work?
    var on = { false }; var words = { false }; var trial = { false }; var busy = { false }; var trusted = { AXIsProcessTrusted() }  // one var each, see check.py
    /// How many keys and buttons were pressed so far, by whomever: macOS counts them before anybody gets to see them, ⌘Tab and the shortcuts of other programs too, which never arrive here.
    var count: () -> Int = { [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel].reduce(0) { $0 &+ Int(CGEventSource.counterForEventType(.hidSystemState, eventType: $1)) } }
    /// The box presses keys as well. While it works only those count that are known to come from the person.
    var theirs = 0
    static var long = 0.25
    private var all = 0, own = 0, at = 0.0, ears: [Any] = []; private(set) var turn = 0
    private var clean: Bool { busy() ? theirs == own : count() == all }

    func down(_ alone: Bool) {
        if state == .held { state = .spent; finish(); return }  // it was let go of and nobody told us
        guard state == .rest else { return }; turn += 1; let k = turn; at = uptime(); all = count(); own = theirs; state = .down
        if !hot.bare { if trial() { state = .spent; call(); return }; if on() { state = .spent; finish(); return }; if Press.speaks || Press.able && Way.now == .hold { start(true) } else { call() } } else if !alone { state = .spent; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Press.long) { if self.turn == k { self.longer() } }
    }
    /// It is still down.
    private func longer() {
        guard state == .down else { return }; if hot.bare, !clean { state = .spent; return }; if hot.bare ? on() || trial() || Way.now == .tap || !Press.able : Way.now == .tap || !Press.able { return }
        if !on() { start(true) }; state = .held; watch(turn)
    }
    /// ⌘ was held, then came the C: no talk was meant.
    private func watch(_ k: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { guard self.turn == k, self.state == .held else { return }; if self.hot.bare, !self.clean { self.spoil() } else if uptime() - self.at < 1 { self.watch(k) } else if uptime() - self.at < 180 { DispatchQueue.main.asyncAfter(deadline: .now() + 180) { if self.turn == k, self.state == .held { self.up() } } } }
    }
    func spoil() { switch state { case .down: if hot.bare { state = .spent }; case .held: if hot.bare, uptime() - at < 1.2, !words() { state = .spent; forget() }; default: break } }
    func up() {
        let s = state; state = .rest; turn += 1; let short = uptime() - at < 0.6
        switch s {
        case .held: finish()
        case .down where hot.bare: if !clean || !short && !on() { return }; if trial() { call() } else if on() { finish() } else if Way.now == .hold { return } else if Press.speaks { start(false) } else { call() }
        case .down: if Press.able, on() { if Way.now == .hold { forget() } else { keep() } }
        default: break
        }
    }

    // ---- one key alone ----
    /// False when macOS does not let us see the keys.
    func listen() -> Bool {
        deaf(); guard trusted() else { return false }
        let f = { (e: NSEvent) in self.flag(e) }, o = { (e: NSEvent) in if Source.box(e) != true { self.theirs &+= 1 } }, others: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        ears = [NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: f), NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { f($0); return $0 }, NSEvent.addGlobalMonitorForEvents(matching: others, handler: o), NSEvent.addLocalMonitorForEvents(matching: others) { o($0); return $0 }].compactMap { $0 }; return true
    }
    func deaf() { for e in ears { NSEvent.removeMonitor(e) }; ears = []; if state != .rest { state = .rest; turn += 1 } }
    func flag(_ e: NSEvent) {
        if Source.box(e) ?? busy() { return }; let c = Int(e.keyCode), d = Hot.down(e)
        if c == hot.code { if d { down(Hot.many(e) < 2) } else { up() } } else if d { spoil() }
    }
}

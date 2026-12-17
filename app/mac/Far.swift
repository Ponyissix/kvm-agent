// Windows that show another computer: UU远程, ToDesk, a virtual machine. What is pressed in them happens over there. Once the assistant had not noticed that one was in front and sent words off
// in somebody's conversation on the other computer, so nothing is pressed in them, with one exception: the person is in that window themselves and says themselves what is
// to be done. The box holds the rule (steps.py, ready). With each list it is told in which of these windows it may press, and only for lists that come from the person's own words: not for another
// agent's, and not when the assistant got there by itself.
import AppKit

@MainActor final class Far {
    /// The same names as in steps.py.
    nonisolated static let names = ["uu远程", "uuremote", "parsec", "screen sharing", "螢幕共享", "屏幕共享", "todesk", "awesun", "向日葵", "sunloginclient", "rustdesk", "anydesk", "teamviewer", "windows app", "microsoft remote desktop", "moonlight", "vnc viewer", "jump desktop", "splashtop", "parallels desktop", "vmware fusion", "utm"]
    nonisolated static func shows(_ n: String) -> Bool { let l = n.lowercased(); return names.contains { l.contains($0) } }
    /// Did they ask for that window by its name? 「别用远程」 is no such wish.
    nonisolated static func called(_ name: String, in words: String) -> Bool {
        let plain = { (s: String) in s.lowercased().filter { !$0.isWhitespace }.replacingOccurrences(of: "遠", with: "远") }, w = plain(words), n = NSRegularExpression.escapedPattern(for: plain(name)), any = "(\(n)|远程|远端|uu|remote)"
        return w.range(of: any, options: .regularExpression) != nil && w.range(of: "(别|不要|不用|不是|关|退出|离开|don't|not|close|quit).{0,6}" + any + "|" + any + "[^，。,.、]{0,2}(关|退)", options: .regularExpression) == nil
    }
    /// `own`: the person brought the window in front to the front, asked for it by name, or has put a hand in it since.
    private(set) var own = true
    /// Is the box at work? And what did the person say that it is working on, if they did.
    var busy: () -> Bool = { false }; var words: () -> String = { "" }; var name: () -> String = { front()?.localizedName ?? "" }
    func came() { own = !busy() || Self.called(name(), in: words()) }
    func touched() { own = true }
    /// The window of another computer they are in while they say something.
    func here() -> String? { let n = name(); return own && Self.shows(n) ? n : nil }
    func watch() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.came() } }
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { e in if Source.box(e) == false { DispatchQueue.main.async { self.touched() } } }
    }
}

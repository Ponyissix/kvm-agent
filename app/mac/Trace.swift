// What the box's mouse and keyboard have brought up: windows, pages in a browser, programs that did not run before, sound. A model that has clicked the wrong thing goes on to the right one and
// forgets the first, and so more and more windows stay open. So the program keeps the list, not the model: the box asks after every list of steps what is new, and before
// a job ends the assistant is asked about what is still there (Brain.swift). What was meant and what was a slip, only the model can tell; what may be closed at all is decided here:
//   only what has come while the box was at work, in a program that was in front then, and with no click or key of the person in between. Everything else is theirs.
//   Where the person has clicked or typed since, that is theirs as well.
import AppKit
import ApplicationServices
import CoreAudio

final class Trace {
    enum Kind: String { case program, window, tab, sound }
    /// `names`: all it was called so far, the latest last; a page changes its title while it loads. `chosen`: the page that is shown in its window.
    struct Thing { let kind: Kind, id: Int, pid: pid_t, program: String; var names: [String] = [], window = 0, chosen = false, job = 0, at = 0.0
        var name: String { kind == .program || kind == .sound ? program : names.last { !$0.isEmpty } ?? program }
        var told: String { switch kind { case .program: return "程序「\(program)」（原来没开着）"; case .window: return "\(program) 的窗口「\(name)」"; case .tab: return "\(program) 的标签页「\(name)」"; case .sound: return "\(program) 在出声" } }
        var json: J { ["kind": kind.rawValue, "program": program, "name": name, "told": told] }
    }
    /// One moment. `windows`: those to be seen. `all`: the numbers of all there are, hidden ones too. `tabs`: by window. `front`: the program, its window and the page in it.
    struct Sight { var windows: [Thing] = [], all = Set<Int>(), tabs: [Int: [Thing]] = [:], programs: [pid_t: String] = [:], sounds = Set<pid_t>(), front: (pid: pid_t, window: Int, tab: Int) = (0, 0, 0) }

    // the real ones are in Looker, below; one var each, see check.py
    private let eyes = Looker()
    lazy var look: () -> Sight = { [eyes] in eyes.sight() }
    /// "pressed": its own button was pressed. "keys": it is chosen and in front, the box has to press cmd+w. "keys?": that would be needed, and was not allowed yet. "none": it cannot be closed like that.
    lazy var press: (Thing, Bool) -> String = { [eyes] t, raise in eyes.press(t, raise) }
    lazy var leave: (String) -> J = { shut($0) }
    /// A window that is not to be seen: is it only on another desktop?
    lazy var alive: (Int) -> Bool = { [eyes] in eyes.alive($0) }
    var trusted: () -> Bool = { AXIsProcessTrusted() }
    var clock: () -> Double = { uptime() }

    private let q = DispatchQueue(label: "trace"), lock = NSLock()
    private var seen = Set<Int>(), pages: [Int: [Thing]] = [:], ran = Set<pid_t>(), loud = Set<pid_t>(), last = -1e9, job = 0, gone: [String] = []
    private var fronts = Set<pid_t>(), hand = -2e9  // these two under the lock, they come from the main thread
    private(set) var mine: [Thing] = []

    // ---- what happens meanwhile ----
    func came(_ p: pid_t) { lock.lock(); fronts.insert(p); lock.unlock() }
    /// A click or a key of the person. Whatever they have in front now is theirs from here on.
    func touched() { lock.lock(); let t = clock(), again = t - hand < 0.5; hand = t; lock.unlock(); if again { return }; q.async { [self] in if mine.isEmpty { return }; adopt(see().front) } }
    private func adopt(_ f: (pid: pid_t, window: Int, tab: Int)) { mine.removeAll { m in switch m.kind { case .program, .sound: return m.pid == f.pid; case .window: return m.id == f.window; case .tab: return m.id == f.tab } } }
    func watch() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { self?.came(a.processIdentifier) } }
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in if Source.box(e) != true, e.type != .keyDown || e.keyCode != 53 { self?.touched() } }  // Esc only says stop
    }

    // ---- the list ----
    /// A browser calls its window after the page shown in it and puts its own name behind: 「甲 - Google Chrome - 我」. Only the page counts, or `close Google Chrome` would find it.
    private func see() -> Sight { var s = look(); for i in s.windows.indices where s.tabs[s.windows[i].id] != nil { let n = s.windows[i].name; if let r = n.range(of: " - " + s.windows[i].program, options: .backwards), r.lowerBound > n.startIndex { s.windows[i].names = [String(n[..<r.lowerBound])] } }; return s }
    /// A new job. What is there now is not its doing.
    func fresh() { q.async { [self] in job += 1; if trusted() { _ = sample(theirs: true) } } }
    /// What has come since the last look, as far as it is ours.
    func took() -> [Thing] { q.sync { trusted() ? sample(theirs: clock() - last > 60).new : [] } }

    @discardableResult private func sample(theirs: Bool) -> (new: [Thing], now: Sight) {
        let s = see(), t = clock(); lock.lock(); let F = fronts.union([s.front.pid]), hers = theirs || hand > last || last < 0; fronts = [s.front.pid]; lock.unlock(); var new: [Thing] = []; last = t
        if !hers {
            for (p, n) in s.programs where !ran.contains(p) && F.contains(p) { new.append(Thing(kind: .program, id: Int(p), pid: p, program: n)) }
            let young = Set((new + mine.filter { t - $0.at < 20 }).filter { $0.kind == .program }.map(\.pid))  // the windows with which a program starts belong to it
            new += s.windows.filter { !seen.contains($0.id) && F.contains($0.pid) && !young.contains($0.pid) }
            for (w, L) in s.tabs where seen.contains(w) {  // a new window is told as a whole
                guard let old = pages[w], let p = L.first?.pid, F.contains(p) else { continue }; let more = L.count - old.count, n = L.filter { x in !old.contains { $0.id == x.id } }; if more <= 0 { continue }
                if n.count <= more { new += n } else if let c = L.first(where: \.chosen), !old.contains(where: { $0.name == c.name }) { new.append(c) }  // the browser has given all its pages new numbers: only what is sure
            }
            new += s.sounds.subtracting(loud).filter { F.contains($0) }.map { Thing(kind: .sound, id: Int($0), pid: $0, program: s.programs[$0] ?? "") }
        }
        // a hidden window that is shown later is new only then
        seen.formUnion(hers ? s.all : []); seen.formUnion(s.windows.map(\.id)); pages.merge(s.tabs) { $1 }; ran = Set(s.programs.keys); loud = s.sounds
        for i in new.indices { new[i].job = job; new[i].at = t }; mine = Array((mine + new).suffix(60)); tidy(s); return (new, s)
    }
    /// What has gone falls out, what is called otherwise now gets its new name.
    private func tidy(_ s: Sight) {
        mine = mine.compactMap { m in var m = m; switch m.kind {
            case .program: return s.programs[m.pid] == nil ? lost(m) : m
            case .sound: return s.sounds.contains(m.pid) ? m : nil
            case .window: guard let w = s.windows.first(where: { $0.id == m.id }) else { return alive(m.id) ? m : lost(m) }; m.call(w.name); return m
            case .tab: guard let L = s.tabs[m.window] else { return alive(m.window) ? m : lost(m) }; guard let x = L.first(where: { $0.id == m.id }) else { return lost(m) }; m.call(x.name); return m } }
    }
    private func lost(_ m: Thing) -> Thing? { gone = Array((gone + m.names + (m.kind == .program ? [m.program] : [])).suffix(60)); return nil }

    /// What this job has brought up and is still there. What is in front is what it was about, unless it has failed (`all`). `before`: of the job before, for when the person says that it was wrong.
    func left(all: Bool, goal: String, before: Bool = false) -> [Thing] {
        q.sync {
            guard trusted() else { return [] }; let s = before ? { let s = see(); tidy(s); return s }() : sample(theirs: false).now; guard let j = before ? mine.last(where: { clock() - $0.at < 600 })?.job : job else { return [] }
            let f = s.front, own = mine.filter { $0.job == j }, P = Set(own.filter { $0.kind == .program }.map(\.pid))
            return own.filter { m in
                if before { return true }; if Self.named(m, in: goal) { return false }; if all { return true }
                switch m.kind { case .program, .sound: return m.pid != f.pid; case .window: return m.id != f.window && !(P.contains(m.pid) && m.pid != f.pid); case .tab: return m.id != f.tab }
            }
        }
    }
    /// They have asked for it by its name.
    static func named(_ m: Thing, in goal: String) -> Bool {
        let g = key(goal), n = key(m.name); if n.count > 1, g.contains(n) { return true }; if m.kind == .window || m.kind == .tab { return false }
        return alias.contains { $0.value == n && g.contains(key($0.key)) }
    }
    /// Do these words say that something has gone wrong?
    static func wrong(_ t: String) -> Bool { t.range(of: "(?<!对)不对|错了|[开点搞弄放打]错|不是这[个样]|不是我要|刚才.{0,8}(关|停)|wrong", options: [.regularExpression, .caseInsensitive]) != nil }

    /// Closes what is ours and carries this name; the latest, when there are several.
    func close(_ name: String, raise: Bool = false) -> J {
        q.sync {
            guard trusted() else { return ["error": "小程序没有「辅助功能」的权限，关不了"] }; let k = key(name), s = see(); tidy(s); if k.isEmpty { return ["error": "写上要关的名字：close 名字"] }
            let like = { (n: String) -> Bool in let n = key(n); return n == k || k.count > 3 && n.contains(k) || n.count > 3 && k.contains(n) }, names = { (m: Thing) in m.kind == .program ? m.names + [m.program] : m.kind == .window && s.tabs[m.id] != nil ? [m.name] : m.names }  // a browser's window was called like every page that was shown in it
            let C = mine.filter { $0.kind != .sound }, exact = C.last { names($0).contains { key($0) == k } }; if exact == nil, gone.contains(where: { key($0) == k }) { return ["state": "gone"] }
            guard var m = exact ?? C.last(where: { names($0).contains(where: like) }) else {
                if mine.contains(where: { $0.kind == .sound && like($0.program) }) { return ["error": "「\(name)」是在出声，不是这次开出来的，不能整个关掉。open 过去，按它的暂停"] }
                if (s.windows + s.tabs.values.flatMap { $0 }).contains(where: { like($0.name) }) || s.programs.values.contains(where: like) { return ["error": "「\(name)」不是这次开出来的，是他自己的，没有关。他亲口要关它，才 open 过去按 cmd+w，或者 quit 程序名"] }
                if gone.contains(where: like) { return ["state": "gone"] }
                return ["error": "没有叫「\(name)」的。" + (C.isEmpty ? "这次开出来的都已经不在了" : "这次开出来、还留着的：" + C.map(\.told).joined(separator: "；"))]
            }
            if m.kind == .window, let L = s.tabs[m.id], L.count > 1, let p = L.first(where: { $0.chosen && like($0.name) }) ?? L.last(where: { like($0.name) }) { m = p }  // the others in it may be wanted
            if m.kind == .program { let r = leave(m.program); if r["state"] as? String != "open" { mine.removeAll { $0.pid == m.pid } }; return r }
            let seen = s.windows.contains { $0.id == m.id }, how = press(m, raise); if how != "pressed" { return how == "none" ? ["error": "「\(name)」没有关闭按钮，看屏幕上它自己的取消或关闭"] : ["state": how] }
            let t = clock(); while clock() - t < 1.5 { let s = see(), off = m.kind == .window ? (seen ? !s.windows.contains { $0.id == m.id } : !alive(m.id)) : s.tabs[m.window].map { L in !L.contains { $0.id == m.id } } ?? !alive(m.window); if off { gone += m.names; mine.removeAll { $0.id == m.id && $0.kind == m.kind }; return ["state": "closed"] }; usleep(40_000) }
            return ["state": "open"]
        }
    }

    /// What the box and the assistant in it ask.
    func answer(_ m: J) -> Any {
        if m["ask"] as? String == "close" { return close(m["name"] as? String ?? "", raise: m["raise"] as? Bool ?? false) }
        switch m["how"] as? String ?? "" {
        case "fresh": fresh(); return [:] as J
        case "left": return ["things": left(all: m["all"] as? Bool ?? false, goal: m["goal"] as? String ?? "", before: m["before"] as? Bool ?? false).map(\.json)]
        default: return ["things": took().map(\.json)]
        }
    }
}
extension Trace.Thing { mutating func call(_ n: String) { if !n.isEmpty, n != names.last { names = Array((names + [n]).suffix(4)) } } }

/// Looks for real. Used by one thread only, that of Trace.
final class Looker {
    private var elements: [(e: AXUIElement, id: Int, window: Int)] = [], strips: [Int: AXUIElement] = [:], count = 0, foreign: [pid_t: Bool] = [:], kept: [Int: AXUIElement] = [:], browsers: (at: Double, paths: Set<String>) = (-1e9, [])
    /// The number the window server gives a window, from its element. Not in Apple's headers, but there since many versions; without it nothing is ours.
    private static let number: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self) }
    static func number(of e: AXUIElement) -> Int { var n: CGWindowID = 0; return number?(e, &n) == .success ? Int(n) : 0 }
    private func program(_ p: pid_t) -> AXUIElement { let a = AXUIElementCreateApplication(p); AXUIElementSetMessagingTimeout(a, 0.4); return a }
    private func windows(of p: pid_t) -> [(e: AXUIElement, id: Int)] { (ax(program(p), "AXWindows") as? [AXUIElement] ?? []).map { ($0, Self.number(of: $0)) } }
    private func title(_ e: AXUIElement) -> String { let t = ax(e, "AXTitle") as? String ?? ""; return (t.isEmpty ? ax(e, "AXDescription") as? String ?? "" : t).trimmingCharacters(in: .whitespacesAndNewlines) }

    func sight() -> Trace.Sight {
        var s = Trace.Sight(); let W = NSWorkspace.shared; var paths: [pid_t: String] = [:]
        for a in W.runningApplications where a.activationPolicy == .regular && a.processIdentifier != getpid() {
            let p = a.processIdentifier; if foreign[p] == nil { foreign[p] = others(p) }; if foreign[p] == true { continue }  // an agent's own copy of the browser is nobody's slip
            s.programs[p] = a.localizedName ?? ""; paths[p] = a.bundleURL?.resolvingSymlinksInPath().path
        }
        if uptime() - browsers.at > 600, let u = URL(string: "https://example.com") { browsers = (uptime(), Set(W.urlsForApplications(toOpen: u).map { $0.resolvingSymlinksInPath().path })) }
        var shown: [pid_t: [Int]] = [:]
        for w in CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [J] ?? [] {
            guard (w["kCGWindowLayer"] as? Int ?? 1) == 0, let n = w["kCGWindowNumber"] as? Int, let p = w["kCGWindowOwnerPID"] as? Int32, s.programs[p] != nil else { continue }; s.all.insert(n); let b = w["kCGWindowBounds"] as? [String: Double] ?? [:]
            if w["kCGWindowIsOnscreen"] as? Bool == true, (b["Width"] ?? 0) >= 100, (b["Height"] ?? 0) >= 100, (w["kCGWindowAlpha"] as? Double ?? 1) > 0.05 { shown[p, default: []].append(n) }
        }
        let f = front()?.processIdentifier ?? 0; s.front.pid = f; if f != 0, let w = ax(program(f), "AXFocusedWindow") { s.front.window = Self.number(of: w as! AXUIElement) }
        for (p, N) in shown {
            let web = paths[p].map { browsers.paths.contains($0) } ?? false
            for (e, n) in windows(of: p) where n > 0 && N.contains(n) {  // lists of suggestions and the like are windows to the window server, but not to the program
                kept[n] = e; s.windows.append(Trace.Thing(kind: .window, id: n, pid: p, program: s.programs[p] ?? "", names: [title(e)]))
                if web, let L = tabs(e, n) { s.tabs[n] = L.map { Trace.Thing(kind: .tab, id: $0.id, pid: p, program: s.programs[p] ?? "", names: [$0.title], window: n, chosen: $0.chosen) }; if n == s.front.window { s.front.tab = L.first(where: \.chosen)?.id ?? 0 } }
            }
        }
        let live = Set(s.tabs.values.flatMap { $0 }.map(\.id)); elements.removeAll { x in !live.contains(x.id) && (s.tabs[x.window] != nil || !s.all.contains(x.window)) }; strips = strips.filter { s.all.contains($0.key) }; kept = kept.filter { s.all.contains($0.key) }
        s.sounds = Set(sounds().compactMap { p -> pid_t? in var p = p, n = 0; while p > 1, n < 12 { if s.programs[p] != nil { return p }; p = parent(p); n += 1 }; return nil }); return s  // a browser's sound comes out of a helper of its own
    }
    /// The pages in a browser's window, without going into the page itself.
    private func tabs(_ w: AXUIElement, _ n: Int) -> [(id: Int, title: String, chosen: Bool)]? {
        let here = { (e: AXUIElement) in (ax(e, "AXChildren") as? [AXUIElement] ?? []).filter { ax($0, "AXSubrole") as? String == "AXTabButton" } }; var T = strips[n].map(here) ?? []
        if T.isEmpty {
            var left = 500; func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? { left -= 1; if left < 0 || depth > 12 || ax(e, "AXRole") as? String == "AXWebArea" { return nil }; let K = ax(e, "AXChildren") as? [AXUIElement] ?? []; if K.contains(where: { ax($0, "AXSubrole") as? String == "AXTabButton" }) { return e }; for k in K { if let r = find(k, depth + 1) { return r } }; return nil }
            guard let e = find(w, 0) else { strips[n] = nil; return nil }; strips[n] = e; T = here(e)
        }
        return T.map { e in
            let id: Int; if let x = elements.first(where: { CFEqual($0.e, e) }) { id = x.id } else { count += 1; id = -count; elements.append((e, id, n)) }
            return (id, title(e), (ax(e, "AXValue") as? NSNumber)?.intValue == 1 || ax(e, "AXSelected") as? Bool == true)
        }
    }

    /// The element of a window that was closed answers no more; one on another desktop does.
    func alive(_ n: Int) -> Bool { kept[n].map { ax($0, "AXRole") != nil && ax($0, "AXCloseButton") != nil } ?? false }

    func press(_ t: Trace.Thing, _ raise: Bool) -> String {
        let n = t.kind == .tab ? t.window : t.id; guard let w = windows(of: t.pid).first(where: { $0.id == n })?.e ?? kept[n] else { return "none" }; let act = { (e: AXUIElement, a: String) in AXUIElementPerformAction(e, a as CFString) == .success }
        if t.kind == .window { guard let b = ax(w, "AXCloseButton") else { return "none" }; return act(b as! AXUIElement, "AXPress") ? "pressed" : "none" }
        guard let e = elements.first(where: { $0.id == t.id })?.e else { return "none" }
        // beside the cross there may be one that turns off its sound: only the one that says so
        if let b = (ax(e, "AXChildren") as? [AXUIElement])?.first(where: { ax($0, "AXRole") as? String == "AXButton" && title($0).range(of: "^(关闭|關閉|close)", options: [.regularExpression, .caseInsensitive]) != nil }), act(b, "AXPress") { return "pressed" }
        if !raise { return "keys?" }; _ = act(e, "AXPress"); _ = act(w, "AXRaise"); NSRunningApplication(processIdentifier: t.pid)?.activate(); let from = uptime()
        while uptime() - from < 1.5 { let s = sight(); if s.front.pid == t.pid, s.front.window == t.window, s.front.tab == t.id { return "keys" }; usleep(40_000) }; return "none"  // cmd+w goes to what is in front: only when that is the one
    }

    private func parent(_ p: pid_t) -> pid_t { var i = proc_bsdinfo(); return proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 ? pid_t(i.pbi_ppid) : 0 }
    /// Who is giving sound right now. Asks for no permission: not what is heard, only that there is something.
    private func sounds() -> [pid_t] {
        guard #available(macOS 14.2, *) else { return [] }
        func get<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ v: T) -> T { var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), r = v, n = UInt32(MemoryLayout<T>.size); AudioObjectGetPropertyData(o, &a, 0, nil, &n, &r); return r }
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), n: UInt32 = 0; let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == 0, n > 0 else { return [] }; var d = [AudioObjectID](repeating: 0, count: Int(n) / 4); guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &d) == 0 else { return [] }
        return d.filter { get($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0 }.map { get($0, kAudioProcessPropertyPID, pid_t(0)) }
    }
}

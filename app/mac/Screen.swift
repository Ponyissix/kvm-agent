// What the box cannot see from outside. Places are given in pixels of the box's picture, 1920x1080.
import AppKit
import ApplicationServices
import CoreAudio

typealias J = [String: Any]
let acts: Set<String> = ["button", "link", "checkbox", "combobox", "menubutton", "menuitem", "option", "radiobutton", "slider", "switch", "tab", "textfield", "treeitem", "cell", "incrementor", "listitem", "dockitem"]

/// The main screen lies in the picture like this: as large as it fits, in the middle.
struct Fit {
    let s: Double, ox: Double, oy: Double, w: Double, h: Double
    init() { let b = CGDisplayBounds(CGMainDisplayID()); w = max(1, b.width); h = max(1, b.height); s = min(1920 / w, 1080 / h); ox = (1920 - w * s) / 2; oy = (1080 - h * s) / 2 }
    func x(_ v: Double) -> Double { ox + v * s }
    func y(_ v: Double) -> Double { oy + v * s }
    func box(_ r: CGRect) -> [Int] { [max(0, Int(x(r.minX).rounded())), max(0, Int(y(r.minY).rounded())), min(1920, Int(x(r.maxX).rounded())), min(1080, Int(y(r.maxY).rounded()))] }
    var area: [Double] { [ox, oy, w * s, h * s] }
}

func windows() -> [(String, CGRect, Int)] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [J] ?? []).compactMap { w in
        guard let b = w["kCGWindowBounds"] as? [String: Double] else { return nil }
        return (w["kCGWindowOwnerName"] as? String ?? "", CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0), w["kCGWindowLayer"] as? Int ?? 0)
    }
}
func idle() -> Double { min(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!), CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)) }
func uptime() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

func audio<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ v: T) -> T { var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), r = v, n = UInt32(MemoryLayout<T>.size); AudioObjectGetPropertyData(o, &a, 0, nil, &n, &r); return r }
func audios(_ s: AudioObjectPropertySelector) -> [AudioObjectID] {
    var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), n: UInt32 = 0; let sys = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr, n > 0 else { return [] }; var d = [AudioObjectID](repeating: 0, count: Int(n) / 4); guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &d) == noErr else { return [] }; return Array(d.prefix(Int(n) / 4))
}
/// Some program has a microphone on.
func micInUse() -> Bool {
    audios(kAudioHardwarePropertyDevices).contains { i in
        var s = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: 0), z: UInt32 = 0
        AudioObjectGetPropertyDataSize(i, &s, 0, nil, &z); return z > 0 && audio(i, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) != 0
    }
}
/// Which programs those are, by their path; one that does not show its path is "". Empty: macOS does not say (it can since 14.2).
func listeners() -> [String] {
    guard #available(macOS 14.2, *) else { return [] }
    return audios(kAudioHardwarePropertyProcessObjectList).filter { audio($0, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0 }.map { o in
        var b = [CChar](repeating: 0, count: 4096); return proc_pidpath(audio(o, kAudioProcessPropertyPID, pid_t(0)), &b, 4096) > 0 ? String(cString: b) : ""
    }
}
/// macOS records the screen with these, and whoever makes a recording through macOS does too. What they hear is written into a film and lands in no window.
let recorders: Set<String> = ["/usr/libexec/replayd", "/usr/sbin/screencapture", "/System/Library/CoreServices/screencaptureui.app/Contents/MacOS/screencaptureui"]
/// `speaks`: somebody is dictating or in a call, their words would land in whatever we open. `films`: the screen is being recorded with sound. When in doubt it is somebody speaking.
func hears(_ on: Bool, _ who: [String]) -> (speaks: Bool, films: Bool) { on ? (who.isEmpty || !recorders.isSuperset(of: who), !recorders.isDisjoint(with: who)) : (false, false) }

/// Asked without the window server's help (NSWorkspace is only right while the main loop turns, which it does).
func front() -> NSRunningApplication? { NSWorkspace.shared.frontmostApplication }
var micAt = 0.0, mic = false, filming = false
func now() -> J {
    let t = uptime(); if t - micAt > 1 { let on = micInUse(); (mic, filming) = hears(on, on ? listeners() : []); micAt = t }
    let f = Fit(), sampled = uptime(), quiet = idle()
    var r: J = ["front": front()?.localizedName ?? "", "speaking": mic && !ours, "idle": quiet, "locked": locked(), "t": sampled]
    if let w = windows().first(where: { $0.2 == 0 && $0.1.width >= 100 && $0.1.height >= 100 }) { r["win"] = f.box(w.1) }
    return r
}

/// Windows of these programs that lie in front of every other program's.
func windowsOf(_ names: [String]) -> [[Int]] {
    let f = Fit(); var r: [[Int]] = []
    for w in windows() where w.2 == 0 {
        if names.contains(w.0) { let b = f.box(w.1); r.append([b[0], b[1], b[2] - b[0], b[3] - b[1]]) } else if w.1.width >= 100 && w.1.height >= 100 { break }
    }
    return r
}

/// A program's own window, the one that bears its name: brought forward over its others (an article, a second chat) and drawn back onto the screen when a part of it lies outside, where the box does not see it.
/// What the person has made of its size stays, unless it is larger than the screen.
func lift(_ name: String) -> J {
    guard AXIsProcessTrusted() else { return ["error": "KVMBox 还没有「辅助功能」权限，动不了窗口"] }
    guard let a = running(name).first else { return ["error": "「\(name)」没有打开"] }
    let app = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(app, 1); let names = Set([name, alias[key(name)] ?? name, a.localizedName ?? name, "微信", "Weixin"].map(key))
    let place = { (w: AXUIElement) -> CGRect in
        var p = CGPoint.zero, s = CGSize.zero; if let v = ax(w, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; if let v = ax(w, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }
        return CGRect(origin: p, size: s)
    }
    let W = (ax(app, "AXWindows") as? [AXUIElement] ?? []).filter { names.contains(key(ax($0, "AXTitle") as? String ?? "")) }.map { ($0, place($0)) }.filter { $0.1.width >= 480 && $0.1.height >= 380 }  // the one for logging in has the same name and is small
    guard let (w, was) = W.max(by: { $0.1.width * $0.1.height < $1.1.width * $1.1.height }) else { return ["error": "没找到微信的主窗口：可能没登录，或者窗口关了"] }
    if ax(w, "AXMinimized") as? Bool == true { AXUIElementSetAttributeValue(w, "AXMinimized" as CFString, kCFBooleanFalse) }
    let whole = CGDisplayBounds(CGMainDisplayID()), room = CGRect(x: whole.minX, y: whole.minY + 30, width: whole.width, height: whole.height - 30)
    if ax(w, "AXFullScreen") as? Bool != true && !whole.contains(was) {
        var s = CGSize(width: min(was.width, room.width), height: min(was.height, room.height)), p = CGPoint(x: min(max(was.minX, room.minX), room.maxX - s.width), y: min(max(was.minY, room.minY), room.maxY - s.height))
        if s != was.size, let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(w, "AXSize" as CFString, v) }
        if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, "AXPosition" as CFString, v) }
    }
    AXUIElementSetAttributeValue(w, "AXMain" as CFString, kCFBooleanTrue); AXUIElementPerformAction(w, "AXRaise" as CFString); if front()?.processIdentifier != a.processIdentifier { a.activate() }
    let b = Fit().box(place(w)); return ["win": [b[0], b[1], b[2] - b[0], b[3] - b[1]]]
}

/// What floats over the window in front and belongs to another program: the bar for screenshots, live captions, a notification, a question of the system. It covers
/// what lies below, and its own buttons are not among those of the program in front. Front to back; the menu bar and its little icons are left out.
func floating(over front: pid_t) -> [(pid: pid_t, name: String, boxes: [CGRect])] {
    var R: [(pid: pid_t, name: String, boxes: [CGRect])] = []
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [J] ?? [] {
        guard let b = w["kCGWindowBounds"] as? [String: Double], let p = w["kCGWindowOwnerPID"] as? Int32 else { continue }; let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0), n = w["kCGWindowOwnerName"] as? String ?? ""
        if (w["kCGWindowLayer"] as? Int ?? 0) <= 0 { if r.width >= 100 && r.height >= 100 { break }; continue }
        if p == front || p == getpid() || ["Window Server", "Dock", ""].contains(n) || (w["kCGWindowAlpha"] as? Double ?? 1) < 0.05 || r.width < 24 || r.height < 16 || r.minY < 2 && r.height <= 45 { continue }
        if let i = R.firstIndex(where: { $0.pid == p }) { R[i].boxes.append(r) } else if R.count < 4 { R.append((p, n, [r])) }
    }
    return R
}

// ---- names of the controls ----
let wanted = ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXValue", "AXPosition", "AXSize", "AXChildren", "AXEnabled", "AXFocused", "AXSelected", "AXExpanded", "AXPlaceholderValue"] as CFArray
let roles = ["AXCheckBox": "checkbox", "AXPopUpButton": "combobox", "AXComboBox": "combobox", "AXMenuButton": "menubutton", "AXMenuItem": "menuitem", "AXRadioButton": "radiobutton", "AXTextField": "textfield", "AXTextArea": "textfield", "AXSearchField": "textfield", "AXStaticText": "statictext", "AXDisclosureTriangle": "button", "AXColorWell": "button", "AXMenuBarItem": "menuitem"]
func ax(_ e: AXUIElement, _ a: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil }
var woken = Set<pid_t>()

func tree() -> J {
    guard AXIsProcessTrusted(), let a = front() else { return [:] }
    let app = AXUIElementCreateApplication(a.processIdentifier); AXUIElementSetMessagingTimeout(app, 1.5); let fit = Fit(), end = uptime() + 3
    var first = false
    if woken.insert(a.processIdentifier).inserted { first = true; AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) }  // programs made of web pages keep quiet until asked
    func read(_ part: AXUIElement? = nil) -> ([J], CGRect?, Bool) {
        var R: [J] = [], n = 0, web = false
        func str(_ v: Any?) -> String { if let s = v as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }; if let s = v as? NSAttributedString { return s.string }; if let x = v as? NSNumber { return x.stringValue }; return "" }
        @discardableResult func walk(_ e: AXUIElement, _ inWeb: Bool, _ up: String, _ clip: CGRect, _ depth: Int) -> String {
            n += 1; if n > 5000 || depth > 80 || uptime() > end { return "" }
            var out: CFArray?; guard AXUIElementCopyMultipleAttributeValues(e, wanted, [], &out) == .success, let v = out as? [Any], v.count == 13 else { return "" }
            let raw = v[0] as? String ?? "", sub = v[1] as? String ?? ""; var role = roles[raw] ?? String(raw.dropFirst(2)).lowercased()
            if sub == "AXSwitch" || sub == "AXToggle" { role = "switch" } else if sub == "AXTabButton" || raw == "AXTab" { role = "tab" } else if sub == "AXOutlineRow" { role = "treeitem" } else if sub == "AXCloseButton" || sub == "AXMinimizeButton" || sub == "AXZoomButton" { role = "button" }
            if sub == "AXSecureTextField" { return "" }  // never read a password
            let title = str(v[2]), desc = str(v[3]), hint = str(v[12]); var value = str(v[4]), name = title.isEmpty ? (desc.isEmpty ? (role == "textfield" ? hint : "") : desc) : title
            var p = CGPoint.zero, s = CGSize.zero; let pv = v[5] as CFTypeRef, sv = v[6] as CFTypeRef
            if CFGetTypeID(pv) == AXValueGetTypeID() { AXValueGetValue(pv as! AXValue, .cgPoint, &p) }; if CFGetTypeID(sv) == AXValueGetTypeID() { AXValueGetValue(sv as! AXValue, .cgSize, &s) }
            let r = CGRect(origin: p, size: s), act = acts.contains(role); let w = inWeb || role == "webarea"; if role == "webarea" { web = true }
            if role == "statictext" && name.isEmpty { name = value; value = "" }
            let k = R.count; if s.width > 0 { R.append([:]) }
            var inner = clip; if ["scrollarea", "webarea", "window", "sheet"].contains(role), s.width > 1 { inner = clip.intersection(r) }
            var kids = v[7] as? [AXUIElement] ?? []
            if role == "table" || role == "outline" || role == "list", kids.count > 150, let seen = ax(e, "AXVisibleRows") as? [AXUIElement] ?? ax(e, "AXVisibleChildren") as? [AXUIElement], !seen.isEmpty { kids = seen }
            var said = ""; for c in kids { let t = walk(c, w, act ? (name.isEmpty ? up : name) : up, inner, depth + 1); if said.count < 120, !t.isEmpty { said += (said.isEmpty ? "" : " ") + t } }
            if act && name.isEmpty && role != "textfield" { name = said }
            guard s.width > 0 else { return name.isEmpty ? said : name }
            if name.isEmpty && value.isEmpty && !act { return said }
            var st: [String] = []
            if ["checkbox", "switch", "radiobutton"].contains(role), value == "1" { st.append("checked") }
            if (v[10] as? Bool) == true { st.append("selected") }; if (v[11] as? Bool) == true { st.append("expanded") }; if (v[8] as? Bool) == false && act { st.append("disabled") }; if (v[9] as? Bool) == true { st.append("focused") }
            let off = s.width < 3 || s.height < 3 || !clip.insetBy(dx: -1, dy: -1).contains(CGPoint(x: r.midX, y: r.midY))
            R[k] = ["role": role, "name": String(name.prefix(400)), "value": String(value.prefix(400)), "x": fit.x(r.minX), "y": fit.y(r.minY), "w": r.width * fit.s, "h": r.height * fit.s, "off": off, "states": st, "web": w, "up": String(up.prefix(400))]
            return name.isEmpty ? said : name
        }
        let all = CGRect(x: 0, y: 0, width: fit.w, height: fit.h); var box: CGRect?
        if let part { walk(part, false, "", all, 0); return (R.filter { !$0.isEmpty }, nil, false) }
        if let bar = ax(app, "AXMenuBar"), let open = (ax(bar as! AXUIElement, "AXChildren") as? [AXUIElement])?.first(where: { (ax($0, "AXSelected") as? Bool) == true }), let m = (ax(open, "AXChildren") as? [AXUIElement])?.first {  // a menu hangs open: that is what counts
            walk(m, false, "", all, 0); R = R.filter { !$0.isEmpty }
            if let x = R.map({ ($0["x"] as! Double) }).min(), let y = R.map({ ($0["y"] as! Double) }).min() { box = CGRect(x: x, y: y, width: R.map { ($0["x"] as! Double) + ($0["w"] as! Double) }.max()! - x, height: R.map { ($0["y"] as! Double) + ($0["h"] as! Double) }.max()! - y); return (R, box, false) }
        }
        guard let win = ax(app, "AXFocusedWindow") ?? ax(app, "AXMainWindow") else { return ([], nil, false) }
        walk(win as! AXUIElement, false, "", all, 0); R = R.filter { !$0.isEmpty }
        var p = CGPoint.zero, s = CGSize.zero; if let v = ax(win as! AXUIElement, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; if let v = ax(win as! AXUIElement, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }
        if s.width > 60 { let b = fit.box(CGRect(origin: p, size: s)); box = CGRect(x: b[0], y: b[1], width: b[2] - b[0], height: b[3] - b[1]) }
        return (R, box, web)
    }
    var r = read()
    if first && r.2 && r.0.filter({ $0["web"] as? Bool == true }).count < 12 {  // a browser that has not told anybody yet
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        for _ in 0..<6 { Thread.sleep(forTimeInterval: 0.12); r = read(); if r.0.filter({ $0["web"] as? Bool == true }).count >= 12 { break } }
    }
    var top: [J] = []
    for f in floating(over: a.processIdentifier) {
        let app = AXUIElementCreateApplication(f.pid); AXUIElementSetMessagingTimeout(app, 0.4); var items: [J] = []
        for c in ax(app, "AXChildren") as? [AXUIElement] ?? [] where items.count < 80 && uptime() < end { if ax(c, "AXRole") as? String != "AXMenuBar" { AXUIElementSetMessagingTimeout(c, 0.4); items += read(c).0 } }
        top.append(["name": f.name, "boxes": f.boxes.map { fit.box($0) }, "items": items])
    }
    var d: J = ["items": r.0]; if !top.isEmpty { d["over"] = top }; if let b = r.1 { d["box"] = [Int(b.minX), Int(b.minY), Int(b.maxX), Int(b.maxY)] }
    return d
}

// ---- programs ----
let alias = ["微信": "wechat", "飞书": "lark", "feishu": "lark", "谷歌浏览器": "googlechrome", "chrome": "googlechrome", "访达": "finder", "訪達": "finder", "计算器": "calculator", "備忘錄": "notes", "备忘录": "notes", "系统设置": "systemsettings", "设置": "systemsettings", "xiaohongshu": "小红书", "rednote": "小红书", "剪映": "剪映专业版"]
func key(_ t: String) -> String { t.lowercased().replacingOccurrences(of: ".app", with: "").filter { !" -_".contains($0) } }
func programs() -> [(String, String, String)] {
    let fm = FileManager.default; var seen = Set<String>(), R: [(String, String, String)] = []
    func add(_ p: String) { if seen.insert(p).inserted { var d = fm.displayName(atPath: p); if d.hasSuffix(".app") { d = String(d.dropLast(4)) }; R.append((p, d, ((p as NSString).lastPathComponent as NSString).deletingPathExtension)) } }
    func scan(_ dir: String, _ depth: Int) { for n in ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted() { let p = dir + "/" + n; if n.hasSuffix(".app") { add(p) } else if depth > 0 && !n.hasPrefix(".") { var d: ObjCBool = false; if fm.fileExists(atPath: p, isDirectory: &d), d.boolValue { scan(p, depth - 1) } } } }
    scan(NSHomeDirectory() + "/Applications", 1); scan("/Applications", 1); scan("/System/Applications", 1); add("/System/Library/CoreServices/Finder.app"); return R
}
/// Names that sound or look nearly the same: what was said is often written down wrong (Cloud for Claude, 剪影 for 剪映).
func alike(_ name: String, _ L: [(String, String, String)]) -> [String] {
    let plain = { (t: String) -> [Character] in Array((key(t).applyingTransform(.toLatin, reverse: false) ?? key(t)).applyingTransform(.stripDiacritics, reverse: false)?.filter { $0.isLetter || $0.isNumber } ?? "") }, a = plain(name); if a.isEmpty { return [] }
    func far(_ b: [Character]) -> Int { var row = Array(0...b.count); for (i, c) in a.enumerated() { var d = row[0]; row[0] = i + 1; for j in 0..<b.count { let up = row[j + 1]; row[j + 1] = min(up + 1, row[j] + 1, d + (c == b[j] ? 0 : 1)); d = up } }; return row[b.count] }
    let also = alias.filter { v in L.contains { key($0.1) == v.value || key($0.2) == v.value } }.map { ("", $0.key, $0.key) }, whole = L + also  // what people call them, too
    var R: [(Int, String)] = []; for l in whole { let d = [l.1, l.2].map { n -> Int in let b = plain(n); return a.count > 2 && b.count > 2 && (b.starts(with: a) || a.starts(with: b)) ? 1 : far(b) }.min()!; if d <= (a.count > 4 ? 2 : 1), !R.contains(where: { $0.1 == l.1 }) { R.append((d, l.1)) } }
    return R.sorted { $0.0 < $1.0 }.prefix(3).map(\.1)
}
/// A browser can run twice, an agent's copy with a folder of its own next to the person's. The person's is meant, also where macOS would take the other one.
func others(_ p: pid_t) -> Bool {
    var m = [CTL_KERN, KERN_PROCARGS2, p], n = 0; guard sysctl(&m, 3, nil, &n, nil, 0) == 0, n > 4 else { return false }; var b = [UInt8](repeating: 0, count: n); guard sysctl(&m, 3, &b, &n, nil, 0) == 0 else { return false }
    let argc = Int(b[0]) | Int(b[1]) << 8; return b[4..<n].split(separator: 0).prefix(argc + 1).contains { String(decoding: $0, as: UTF8.self).hasPrefix("--user-data-dir") }
}
/// A page, in the browser that is in front, else in the one the person uses. Nothing is typed: no address bar, no new tab that does not come.
func page(_ u: String) -> J {
    guard let l = URL(string: u) else { return ["error": "这个网址不对"] }; let W = NSWorkspace.shared, real = { (x: URL?) in x?.resolvingSymlinksInPath().path }
    guard let app = W.urlsForApplications(toOpen: l).first(where: { real($0) == real(front()?.bundleURL) }) ?? W.urlForApplication(toOpen: l) else { return ["error": "这台电脑没有浏览器"] }
    let mine = { W.runningApplications.filter { real($0.bundleURL) == real(app) && !others($0.processIdentifier) } }, c = NSWorkspace.OpenConfiguration(), t = uptime(); c.activates = true
    if W.runningApplications.contains(where: { real($0.bundleURL) == real(app) && others($0.processIdentifier) }) { c.createsNewApplicationInstance = true; c.arguments = [l.absoluteString]; W.openApplication(at: app, configuration: c) { _, _ in } }  // a new copy finds the person's own, hands the page over and goes
    else { W.open([l], withApplicationAt: app, configuration: c) { _, _ in } }
    while uptime() - t < 15 { let P = mine().map(\.processIdentifier); if let f = front(), P.contains(f.processIdentifier), windowed(f.processIdentifier) { return ["front": f.localizedName ?? ""] }; if uptime() - t > 1, let a = mine().first { a.activate() }; Thread.sleep(forTimeInterval: 0.04) }
    let f = front()?.localizedName ?? ""; return ["error": "浏览器没有到前面来" + (f.isEmpty ? "" : "，现在前面是「\(f)」")]
}
func windowed(_ p: pid_t) -> Bool { (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [J] ?? []).contains { w in let b = w["kCGWindowBounds"] as? [String: Double] ?? [:]; return (w["kCGWindowOwnerPID"] as? Int32 ?? 0) == p && (w["kCGWindowLayer"] as? Int ?? 1) == 0 && (b["Width"] ?? 0) >= 100 && (b["Height"] ?? 0) >= 100 } }
/// Its running copies, the person's own only, by the name the system shows, the name of its file or what people call it.
func running(_ name: String) -> [NSRunningApplication] {
    let k: Set<String> = [key(name), alias[key(name)] ?? key(name)]
    return NSWorkspace.shared.runningApplications.filter { a in a.activationPolicy == .regular && !a.isTerminated && kill(a.processIdentifier, 0) == 0 && ([a.localizedName, a.bundleURL.map { FileManager.default.displayName(atPath: $0.path) }, a.bundleURL?.lastPathComponent].contains { n in n.map { k.contains(key($0)) } ?? false }) && !others(a.processIdentifier) }
}
/// "gone": it does not run. "bare": it runs, but has no window any more. "there": everything else, also when that cannot be told.
func state(_ name: String) -> String {
    let A = running(name); if A.isEmpty { return "gone" }; guard AXIsProcessTrusted() else { return "there" }; let P = Set(A.map(\.processIdentifier))
    // those on other desktops and the minimised ones count as well
    if (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [J] ?? []).contains(where: { w in let b = w["kCGWindowBounds"] as? [String: Double] ?? [:]; return P.contains(w["kCGWindowOwnerPID"] as? Int32 ?? 0) && (w["kCGWindowLayer"] as? Int ?? 1) == 0 && (w["kCGWindowAlpha"] as? Double ?? 1) > 0 && (b["Width"] ?? 0) >= 100 && (b["Height"] ?? 0) >= 100 }) { return "there" }
    for p in P { let a = AXUIElementCreateApplication(p); AXUIElementSetMessagingTimeout(a, 0.5); guard let w = ax(a, "AXWindows") as? [AXUIElement] else { return "there" }; if !w.isEmpty { return "there" } }
    return "bare"
}
/// Asks it to close, as its own menu would: it may still ask whether to keep something. Nothing comes to the front for it, and what does not run is not started.
func shut(_ name: String) -> J {
    let A = running(name); if A.contains(where: { $0.bundleIdentifier == "com.apple.finder" }) { return ["error": "「\(name)」是系统自带的，关不掉。要关它的窗口，用 key cmd+w"] }
    if A.isEmpty { let n = alias[key(name)] ?? key(name), L = programs(); if L.contains(where: { [key($0.1), key($0.2)].contains(n) }) { return ["state": "gone"] }; let m = alike(name, L); return ["error": "没有叫「\(name)」的程序在运行，这台电脑也没有装" + (m.isEmpty ? "" : "。名字相近的有：" + m.joined(separator: "、"))] }
    for a in A { a.terminate() }; let t = uptime(), up = { A.filter { kill($0.processIdentifier, 0) == 0 } }
    while uptime() - t < 5 { if up().isEmpty { return ["state": "quit"] }; Thread.sleep(forTimeInterval: 0.04) }
    if idle() > 1.5 { up().first?.activate() }; return ["state": "open"]  // what it asks has to be seen
}
/// Waits until a program is in front and has a window. "": both. "bare": in front, but no window came. "no": not even that.
/// One that is in front already, its window put away, gets nothing from being brought to the front: only the system's own request, the one a click in the Dock makes, has it show the window again (WeChat, 2026-12-17: told as done while the window stayed away).
func bring(cold: Bool, there: () -> Bool, shown: () -> Bool, up: () -> Bool, nudge: () -> Void, ask: () -> Void, now: () -> Double = uptime, rest: () -> Void = { Thread.sleep(forTimeInterval: 0.04) }) -> String {
    let t = now(); var asked = 0
    var last = 0.0
    var since = 0.0  // a big program needs its time to start (video editors, over 10 s); one that is up already comes at once
    while now() - t < 40 {
        if there() {
            if shown() { return "" }; if since == 0 { since = now() }
            if !cold, asked == 0, now() - since > 0.2 { asked = 1; last = now(); since = last; ask() }
            if now() - since > (cold ? 15 : 2) { return "bare" }
            rest(); continue
        }
        since = 0; let u = up(); if u, asked > 0, now() - last > 1 { nudge() }  // macOS brought the agent's copy
        if asked == 0 || now() - last > (u ? 4 : 18) { if asked == 3 { break }; asked += 1; last = now(); ask() }
        rest()
    }
    return "no"
}
/// Opens it directly: no search box, nothing typed. By its real name only, never a guess.
func open(_ name: String) -> J {
    if name.hasPrefix("http://") || name.hasPrefix("https://") { return page(name) }
    // a running program may go by another name than its file: the box only knows the one that the system shows
    let n = alias[key(name)] ?? key(name), L = programs(), runs = { () -> (String, String, String)? in NSWorkspace.shared.runningApplications.first { $0.activationPolicy == .regular && $0.bundleURL != nil && key($0.localizedName ?? "") == key(name) }.map { ($0.bundleURL!.path, $0.localizedName!, "") } }
    guard let a = L.first(where: { key($0.1) == n }) ?? L.first(where: { key($0.2) == n }) ?? runs() else { let m = alike(name, L); return ["error": "这台电脑没有装「\(name)」" + (m.isEmpty ? "" : "。名字相近的有：" + m.joined(separator: "、"))] }
    let real = URL(fileURLWithPath: a.0).resolvingSymlinksInPath().path, ours = { (x: NSRunningApplication?) -> Bool in x != nil && x!.bundleURL?.resolvingSymlinksInPath().path == real && !others(x!.processIdentifier) }
    let there = { ours(front()) }
    // in front, and its window is there: before that the box would look for names on the whole screen and press something that is not ours
    let me = { NSWorkspace.shared.runningApplications.first { ours($0) } }, cold = me() == nil
    let shown = { () -> Bool in me().map { windowed($0.processIdentifier) } ?? false }
    let ask = { let c = NSWorkspace.OpenConfiguration(); c.activates = true
        if me() == nil, let id = Bundle(path: a.0)?.bundleIdentifier, NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == id }) { c.createsNewApplicationInstance = true }  // only a little helper of it runs under the same name (剪映 in the menu bar): macOS would take that for the program itself and do nothing
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: a.0), configuration: c) { _, _ in } }
    let came = bring(cold: cold, there: there, shown: shown, up: { me()?.isFinishedLaunching == true }, nudge: { me()?.activate() }, ask: ask)
    if came != "no" { var r: J = ["front": front()?.localizedName ?? a.1]; if came == "bare" { r["bare"] = true }; return r }
    return ["error": "「\(name)」没有打开"]
}

/// Keeps what was on the clipboard (in memory only) and puts it back afterwards. If somebody copied something meanwhile, that stays.
final class Clip {
    var pb = NSPasteboard.general, saved: [[(NSPasteboard.PasteboardType, Data)]]?; var mine = -1
    // Never return clipboard contents. Compare only the fresh copy made by
    // this command, on this Mac. A later copy by the user must not be replaced.
    private var draftSince: Double?
    func beginDraft() -> Bool {
        draftSince = nil
        guard put("") else { return false }
        draftSince = uptime()
        return true
    }
    func matchDraft(_ expected: String) -> Bool {
        guard let t = draftSince else { return false }
        draftSince = nil
        let count = pb.changeCount
        guard uptime() - t <= 4, mine >= 0, count != mine, !expected.isEmpty,
              let items = pb.pasteboardItems, items.count == 1,
              !items[0].types.contains(.fileURL), !items[0].types.contains(.png), !items[0].types.contains(.tiff),
              let actual = items[0].string(forType:.string), pb.changeCount == count else { return false }
        let exact = actual.utf8.elementsEqual(expected.utf8)
        if exact || count == mine + 1 { mine = count; back() }
        return exact
    }
    func put(_ text: String) -> Bool {
        if pb.changeCount != mine { saved = (pb.pasteboardItems ?? []).map { i in i.types.compactMap { t in i.data(forType: t).map { (t, $0) } } } }
        pb.clearContents(); let ok = pb.setString(text, forType: .string); mine = pb.changeCount; return ok
    }
    /// A file, as if it had been copied in the Finder.
    func put(file: String) -> Bool { guard Due.File(file) != nil, put("") else { return false }; pb.clearContents(); let ok = pb.writeObjects([NSURL(fileURLWithPath: file)]); mine = pb.changeCount; return ok }
    func back() {
        draftSince = nil
        guard let s = saved, mine >= 0 else { return }; defer { saved = nil; mine = -1 }
        guard pb.changeCount == mine else { return }; pb.clearContents()
        let L = s.map { ts -> NSPasteboardItem in let n = NSPasteboardItem(); for (t, d) in ts { n.setData(d, forType: t) }; return n }; if !L.isEmpty { pb.writeObjects(L) }
    }
}

/// The box shows up as a second screen: it has to show the same as the first one.
func mirror() {
    var n: UInt32 = 0, ids = [CGDirectDisplayID](repeating: 0, count: 16); CGGetOnlineDisplayList(16, &ids, &n); let main = CGMainDisplayID()
    guard let box = ids.prefix(Int(n)).first(where: { CGDisplayVendorNumber($0) == 0x6b3 && CGDisplayModelNumber($0) == 0x24b2 }), box != main, CGDisplayMirrorsDisplay(box) == kCGNullDirectDisplay, CGDisplayMirrorsDisplay(main) != box else { return }
    var c: CGDisplayConfigRef?; guard CGBeginDisplayConfiguration(&c) == .success else { return }
    CGConfigureDisplayMirrorOfDisplay(c, box, main); print("mirror", CGCompleteDisplayConfiguration(c, .permanently).rawValue)
}

// What the assistant shows on the screen: a pointer of its own beside the person's, and circles, arrows and words when it explains something.
// Nothing here can be clicked; the mouse goes through to what lies below. The box sees these drawings too, so they are gone before it works, and the pointer
// keeps a steady colour while it works: to the box a hundred changed dots mean that a click was answered.
import AppKit
import IOKit

/// The real pointer. A program in the background may hide it only after telling the window server so, and there is no public call for that; should it
/// fail one day, both pointers are seen. When this program ends, however it ends, the real one is back.
enum Real {
    private static let may: Bool = {
        guard let h = dlopen(nil, RTLD_NOW), let c = dlsym(h, "CGSMainConnectionID"), let s = dlsym(h, "CGSSetConnectionProperty") else { return false }
        let me = unsafeBitCast(c, to: (@convention(c) () -> Int32).self)(); return unsafeBitCast(s, to: (@convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32).self)(me, me, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
    }()
    private(set) static var hidden = false
    static func hide(_ on: Bool) { if on == hidden || on && !may { return }; if (on ? CGDisplayHideCursor(CGMainDisplayID()) : CGDisplayShowCursor(CGMainDisplayID())) == .success { hidden = on } }
}

/// Read only the last step, never OCR text or a message being typed.
enum ControlPause {
    static func reason(_ status: String) -> String? {
        let line = status.components(separatedBy: "\n用时")[0].components(separatedBy: "\n").last ?? ""
        let why = line.components(separatedBy: "」：").last ?? line
        guard let i = why.range(of: "控制已暂停："),
              ["", "没有动：", "没做成：", "后面的没做："].contains(String(why[..<i.lowerBound])) else { return nil }
        return String(why[i.lowerBound...])
    }
}

/// Whose mouse or keyboard an event came from: the box's (true), a person's (false), neither (nil). Field 87 is written down nowhere; other programs for mice have relied on it for years.
enum Source {
    static let inputs: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp,
        .scrollWheel, .keyDown, .keyUp, .flagsChanged]
    private static var known: [Int64: Bool] = [:]
    static func box(_ e: NSEvent) -> Bool? {
        guard let i = e.cgEvent?.getIntegerValueField(CGEventField(rawValue: 87)!), i != 0 else { return nil }; if let b = known[i] { return b }
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(UInt64(bitPattern: i))); if s == 0 { return nil }; defer { IOObjectRelease(s) }
        let n = IORegistryEntrySearchCFProperty(s, kIOServicePlane, "Product" as CFString, kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? String; guard let n else { return nil }
        known[i] = n == "KVM Box"; return known[i]
    }

    // Both monitors run on the main thread. Compare absolute points in Quartz
    // coordinates: remote software can re-post the current point with stale dx/dy
    // when the cursor hides. Do not whitelist any application or time interval.
    private static var anchor: CGPoint?
    static func anchor(at cocoa: CGPoint) {
        anchor = NSScreen.screens.first.map { CGPoint(x: cocoa.x, y: $0.frame.maxY - cocoa.y) }
    }

    // The status writer is on a different thread. This value certifies ONE
    // sample of the mixed idle clock, never a grace period for later input.
    private static let lock = NSLock()
    private static var verified = -Double.infinity
    static func confirmed(_ timestamp: Double) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return abs(timestamp - verified) < 0.001
    }
    enum Origin { case box, stationary, device, unknown }
    static func origin(_ e: NSEvent) -> Origin {
        let owner = box(e), cg = e.cgEvent
        let result: Origin
        if owner == true {
            if let cg, e.type == .mouseMoved || e.type == .leftMouseDragged || e.type == .rightMouseDragged || e.type == .otherMouseDragged {
                anchor = cg.location
            }
            result = .box
        } else if e.type == .mouseMoved, let cg, let anchor,
                  abs(cg.location.x - anchor.x) < 0.5, abs(cg.location.y - anchor.y) < 0.5,
                  (e.deltaX == 0 && e.deltaY == 0) ||
                  (owner == nil && cg.getIntegerValueField(CGEventField(rawValue: 87)!) == 0 &&
                   cg.getIntegerValueField(.eventSourceUnixProcessID) > 0) {
            result = .stationary
        } else {
            result = owner == false ? .device : .unknown
        }
        lock.lock()
        verified = result == .box || result == .stationary ? e.timestamp : -Double.infinity
        lock.unlock()
        return result
    }
}

/// A fresh command waits for a real pause. After a handoff even a new command
/// must wait for a full minute of quiet. A short pause in typing is not consent.
struct PointerPriority {
    static let pause = 8.0
    private var handed: Double?
    private var waitingSince: Double?
    mutating func finishRequest() { waitingSince = nil }
    private var lastBox = -Double.infinity

    mutating func box(at t: Double) { lastBox = t }
    mutating func yieldToUser(at t: Double) { waitingSince = nil; handed = t }
    mutating func request(at t: Double, idle: Double, held: Bool) -> String {
        if let handed, min(t - handed, idle) < 60 { return "cooldown" }
        // A request already waiting must not take the pointer in the next
        // reading pause if the person continued working during that wait.
        if let start = waitingSince, t - idle > start {
            yieldToUser(at: t)
            return "interrupted"
        }
        // Keep consecutive steps fast only when we actually saw the last event
        // come from the box. An intervening click or key invalidates that fact.
        if held || (idle < Self.pause && abs(t - idle - lastBox) >= 0.001) {
            if waitingSince == nil { waitingSince = t }
            return "wait"
        }
        waitingSince = nil
        handed = nil
        return "ready"
    }
}

final class Marks: NSObject {
    /// `stage` has its zero at the top left. It has to be a layer of its own: the view sets the direction of the outermost one itself, and everything stood upside down.
    let panel: NSPanel, top = CALayer(), stage = CALayer(), drawn = CALayer(), yours = CALayer(), pointer = CALayer(); let colour = Sign.hue, ink = CAShapeLayer()
    var wipe: DispatchWorkItem?, ears: [Any] = [], born = -9.0; private(set) var rects: [CGRect] = []; var changed: () -> Void = {}
    override init() {
        panel = NSPanel(contentRect: NSScreen.screens.first?.frame ?? .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); super.init()
        panel.level = .screenSaver; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false; panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false; panel.animationBehavior = .none; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let v = NSView(); v.layer = top; v.wantsLayer = true; panel.contentView = v; stage.isGeometryFlipped = true; top.addSublayer(stage); stage.addSublayer(drawn); stage.addSublayer(yours); stage.addSublayer(pointer)
        // the sign itself, small (Sign.swift): the box looks at what lies under it (it leaves out 35 dots to the left of the tip, 25 above, 45 to the right and below)
        let p = Sign.path(Sign.small); for rim in [true, false] { let a = rim ? CAShapeLayer() : ink; a.path = p; a.fillColor = rim ? nil : Sign.idle.cgColor; a.strokeColor = rim ? NSColor.white.cgColor : nil; a.lineWidth = Sign.small * 0.1; a.lineJoin = .round; pointer.addSublayer(a) }; pointer.isHidden = true
        let c = NSCursor.arrow, i = c.image.size; yours.contents = c.image.layerContents(forContentsScale: 2); yours.bounds = CGRect(origin: .zero, size: i); yours.anchorPoint = CGPoint(x: c.hotSpot.x / i.width, y: c.hotSpot.y / i.height); yours.contentsGravity = .resize; yours.isHidden = true
    }
    var size: CGSize { panel.frame.size }
    func up() {
        if let f = NSScreen.screens.first?.frame, panel.frame != f { panel.setFrame(f, display: true) }; let s = NSScreen.screens.first?.backingScaleFactor ?? 2
        quiet { stage.frame = CGRect(origin: .zero, size: size); drawn.frame = stage.bounds; for l in (pointer.sublayers ?? []) + [yours] { l.contentsScale = s } }; panel.orderFrontRegardless()
    }
    func down() { if pointer.isHidden && yours.isHidden && (drawn.sublayers ?? []).isEmpty { panel.orderOut(nil) } }
    func quiet(_ f: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); f(); CATransaction.commit() }

    // ---- two pointers ----
    /// The computer has one pointer only, and the box moves that one. So that there are two to see, the real one is hidden while the box works: ours shows where it is,
    /// and the person's stays as a picture where they left it. When the box rests, or a hand moves the mouse, the real one is back in the place of that picture.
    private(set) var acting = false, kept = false
    private(set) var lent = false { didSet { if lent != oldValue { quiet { ink.fillColor = Sign.ink(active: lent).cgColor }; given(!lent) } } }
    var given: (Bool) -> Void = { _ in }  // the person has the real one
    /// Where the sign on the desktop has its tip (Dot.swift). Nil: there is no sign.
    var nest: () -> CGPoint? = { nil }
    /// The sign is out at work: it is the pointer now, and its place on the desktop is empty until it is back.
    private(set) var out = false { didSet { if out != oldValue { flown() } } }
    var flown: () -> Void = {}
    /// Counts the ways there and back: one that was overtaken by the next ends nothing.
    private var way = 0
    private(set) var home = CGPoint.zero; private var last = CGPoint.zero, seat: CGPoint?, waits = false, since: Double?, priority = PointerPriority(), inputMonitors: [Any] = [], leave: DispatchWorkItem?, link: Any?, timer: Timer?
    var interrupted: (_ unknown: Bool) -> Void = { _ in }
    var monitorInput = true
    func finishRequest() { priority.finishRequest() }
    func request() -> String {
        if acting { return lent ? "ready" : "interrupted" }
        let held = NSEvent.pressedMouseButtons != 0 ||
            !NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
        return priority.request(at: uptime(), idle: idle(), held: held)
    }

    func follow(_ on: Bool) {
        if on == acting { return }
        acting = on
        if on {
            if monitorInput {
                if let e = NSEvent.addGlobalMonitorForEvents(matching: Source.inputs, handler: { [weak self] in self?.input($0) }) { inputMonitors.append(e) }
                if let e = NSEvent.addLocalMonitorForEvents(matching: Source.inputs, handler: { [weak self] in self?.input($0); return $0 }) { inputMonitors.append(e) }
            }
            lend(NSEvent.mouseLocation)
        } else {
            inputMonitors.forEach(NSEvent.removeMonitor)
            inputMonitors.removeAll()
            back(home)
            if !kept { gone(4) }
        }
    }
    /// The assistant is not finished: its pointer stays, thinking or not.
    func keep(_ on: Bool) { if on == kept { return }; kept = on; if !on, !acting { gone(1) } }
    private func lend(_ p: CGPoint) {
        Source.anchor(at: p)
        leave?.cancel(); home = p; last = NSEvent.mouseLocation; waits = true; since = nil; up(); quiet { yours.position = spot(p); yours.isHidden = false; pointer.opacity = 1 }
        CATransaction.flush(); Real.hide(true); run(); lent = true
    }
    /// Where the sign lies, or where the pointer stands that is still out. The box is told (Line.swift) and begins its first move there: so the sign goes straight to what is to be clicked. Before,
    /// it went to the person's mouse first, and from there to its work. On another screen: the edge that is nearest.
    var lies: CGPoint? {
        if out, way % 2 == 0, !pointer.isHidden, let s = seat { return s }; guard let n = nest(), let f = NSScreen.screens.first?.frame else { return nil }
        return CGPoint(x: max(f.minX, min(f.maxX - 1, n.x)), y: max(f.minY + 1, min(f.maxY, n.y)))
    }
    /// The box moves the mouse for the first time since it has it. The sign gets up from where it lies and is the pointer from here on; on the way it only grows smaller. A box that began somewhere else: it
    /// comes over quickly. Short: the first click may come a quarter of a second after this, and then nothing of ours changes any more.
    private func set(out m: CGPoint) {
        waits = false; let flying = way % 2 == 1, from = flying ? pointer.presentation()?.position : out || Self.calm ? nil : nest().map(spot), big = flying ? pointer.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat : nil
        quiet { if flying { way += 1; pointer.removeAllAnimations() }; pointer.position = spot(m); pointer.isHidden = false }; if let from { fly(from: from, to: spot(m), big ?? Sign.big / Sign.small, 1, 0.16) }; out = true; CATransaction.flush()
    }
    private func back(_ p: CGPoint, restore: Bool = true) {
        guard lent else { return }; rest(); let f = panel.frame, q = NSScreen.screens.contains { $0.frame.contains(p) } ? p : CGPoint(x: max(f.minX, min(f.maxX - 1, p.x)), y: max(f.minY + 1, min(f.maxY, p.y)))
        if restore && Real.hidden && !waits { CGWarpMouseCursorPosition(CGPoint(x: q.x, y: f.maxY - q.y)); CGAssociateMouseAndMouseCursorPosition(1) }  // the second one: or the mouse is dead for a quarter of a second
        Source.anchor(at: NSEvent.mouseLocation)
        Real.hide(false); quiet { yours.isHidden = true }; lent = false
    }
    func input(_ e: NSEvent) {
        let moved = e.type == .mouseMoved
        let origin = Source.origin(e)
        if origin == .box || origin == .stationary {
            priority.box(at: e.timestamp)
            if moved && origin == .box { waits = false }
            return
        }
        // Absolute remote input already put the pointer where it belongs.
        takeBack(dx: moved ? e.deltaX : 0, dy: moved ? e.deltaY : 0,
                 dragging: NSEvent.pressedMouseButtons != 0, unknown: origin == .unknown)
    }

    /// Once the person takes over, late reports cannot borrow the mouse again.
    /// While dragging, leave the cursor exactly where the hand put it.
    func takeBack(dx: CGFloat, dy: CGFloat, dragging: Bool, unknown: Bool = false) {
        guard acting && lent else { return }
        priority.yieldToUser(at: uptime())
        interrupted(unknown)
        home = CGPoint(x: home.x + dx, y: home.y - dy)
        back(home, restore: !dragging && !unknown)
    }
    /// What is added to the place it has: it may be moved on meanwhile.
    private func fly(from a: CGPoint, to b: CGPoint, _ k: CGFloat, _ l: CGFloat, _ time: Double, stays: Bool = false) {
        let p = CABasicAnimation(keyPath: "position"), s = CABasicAnimation(keyPath: "transform.scale"); p.isAdditive = true; p.fromValue = CGPoint(x: a.x - b.x, y: a.y - b.y); p.toValue = CGPoint.zero; s.fromValue = k; s.toValue = l
        for (n, x) in [("way", p), ("size", s)] { x.duration = time; x.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1); x.fillMode = .both; x.isRemovedOnCompletion = !stays; pointer.add(x, forKey: n) }
    }
    private static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Back to its place on the desktop, as big as it is there.
    private func land(_ n: CGPoint) {
        way += 1; let w = way, a = pointer.position, b = spot(n), time = 0.42; quiet { pointer.position = b }; fly(from: a, to: b, 1, Sign.big / Sign.small, time, stays: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + time - 0.02) { [weak self] in guard let self, self.way == w else { return }; self.way += 1; self.out = false; self.quiet { self.pointer.isHidden = true; self.pointer.removeAllAnimations() }; self.down() }
    }
    private func gone(_ after: Double) {
        leave?.cancel(); let w = DispatchWorkItem { [weak self] in
            guard let self, !self.acting, !self.kept else { return }; if self.pointer.isHidden { self.out = false; self.down(); return }; if !Self.calm, let n = self.nest() { self.land(n); return }
            self.pointer.opacity = 0; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if !self.acting && !self.kept { self.out = false; self.quiet { self.pointer.isHidden = true }; self.down() } }
        }
        leave = w; DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: w)
    }
    /// With every picture the screen shows, or it lags behind.
    private func run() {
        rest(); if #available(macOS 14.0, *), let l = panel.contentView?.displayLink(target: self, selector: #selector(tick)) { l.add(to: .main, forMode: .common); link = l }
        else { let t = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in self?.tick() }; RunLoop.main.add(t, forMode: .common); timer = t }
    }
    private func rest() { timer?.invalidate(); timer = nil; if #available(macOS 14.0, *) { (link as? CADisplayLink)?.invalidate() }; link = nil }
    private func spot(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - panel.frame.minX, y: panel.frame.maxY - p.y) }
    private func near(_ a: CGPoint, _ b: CGPoint, _ r: Double) -> Bool { hypot(a.x - b.x, a.y - b.y) < r }
    @objc private func tick() {
        let m = NSEvent.mouseLocation; if m == last || !lent { return }
        if waits { if since == nil { since = uptime() }; if let l = lies, !near(m, l, 40), uptime() - since! < 0.1 { return } }  // perhaps it was the person's hand: then `moved` hears of it in a moment, and nothing of ours goes there
        last = m; seat = m; if waits || !out || way % 2 == 1 { set(out: m) } else { quiet { pointer.position = spot(m) } }
    }

    // ---- circles, arrows, words ----
    /// Just drawn: nobody has had the time to look.
    var young: Bool { !rects.isEmpty && uptime() - born < 2.5 }
    func clear(slowly: Bool = false) {
        wipe?.cancel(); wipe = nil; for e in ears { NSEvent.removeMonitor(e) }; ears = []; if rects.isEmpty && (drawn.sublayers ?? []).isEmpty { return }; rects = []; let old = drawn.sublayers ?? []
        if slowly { for l in old { l.opacity = 0 }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { old.forEach { $0.removeFromSuperlayer() }; self.down() } } else { quiet { old.forEach { $0.removeFromSuperlayer() } }; down() }; changed()
    }

    static func num(_ j: J, _ k: String) -> Double? { (j[k] as? NSNumber)?.doubleValue }
    /// For comparing names: 等於 is 等于.
    static func same(_ s: String) -> String { let t = s.lowercased().filter { !$0.isWhitespace }; return t.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? t }
    /// "[button] 等於@708,876  等待中@300,200": the box's list of what it reads on the screen. It tells the middle only, the size is guessed from the length.
    static func places(in text: String) -> [J] {
        text.components(separatedBy: .newlines).flatMap { $0.components(separatedBy: "  ") }.compactMap { l in
            guard let r = l.range(of: "@\\d+,\\d+$", options: .regularExpression) else { return nil }; let p = l[r].dropFirst().split(separator: ",").compactMap { Double($0) }, n = l[..<r.lowerBound].replacingOccurrences(of: "^\\s*\\[\\w+\\] ", with: "", options: .regularExpression)
            let w = min(520, max(26, n.reduce(0.0) { $0 + ($1.unicodeScalars.first!.value > 0x2e80 ? 15 : 8) })); return ["name": n, "x": p[0] - w / 2, "y": p[1] - 13, "w": w, "h": 26.0]
        }
    }
    /// Where this mark belongs, in dots of the box's picture.
    static func place(_ m: J, among E: [J]) -> CGRect? {
        let x = num(m, "x"), y = num(m, "y"), box = { (e: J) in CGRect(x: num(e, "x") ?? 0, y: num(e, "y") ?? 0, width: num(e, "w") ?? 0, height: num(e, "h") ?? 0) }
        if let n = (m["name"] as? String).map(same), !n.isEmpty {
            let seen = E.filter { !($0["off"] as? Bool ?? false) && !["window", "webarea"].contains($0["role"] as? String ?? "") }.map { ($0, same($0["name"] as? String ?? "")) }, hit = seen.filter { $0.1 == n }, L = (hit.isEmpty ? seen.filter { $0.1.contains(n) } : hit).map { box($0.0) }
            if let x, let y, let b = L.min(by: { hypot($0.midX - x, $0.midY - y) < hypot($1.midX - x, $1.midY - y) }) { return b }
            if let b = L.min(by: { $0.width * $0.height < $1.width * $1.height }) { return b }
        }
        guard let x, let y, (0...1920).contains(x), (0...1080).contains(y) else { return nil }; let w = num(m, "w") ?? 60, h = num(m, "h") ?? 40; return CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
    }
    static func lost(_ l: [J], among E: [J]) -> [String] { l.filter { place($0, among: E) == nil }.map { $0["name"] as? String ?? $0["shape"] as? String ?? "?" } }

    struct Plan { var shape = "", text = "", zone = CGRect.zero, path: CGPath?, label: CGRect? }
    static let font = NSFont.systemFont(ofSize: 14, weight: .semibold)
    /// Everything in points from the top left. The words keep clear of what is being pointed at, of each other and of the edges.
    static func plan(_ list: [J], among E: [J], on size: CGSize, _ fit: Fit) -> [Plan] {
        var P = list.compactMap { m -> Plan? in
            guard let r = place(m, among: E) else { return nil }; var p = Plan(); p.shape = m["shape"] as? String ?? "circle"; p.text = m["text"] as? String ?? ""
            let b = CGRect(x: (r.minX - fit.ox) / fit.s, y: (r.minY - fit.oy) / fit.s, width: r.width / fit.s, height: r.height / fit.s)
            switch p.shape {
            case "box": p.zone = b.insetBy(dx: -6, dy: -5); p.path = CGPath(roundedRect: p.zone, cornerWidth: 8, cornerHeight: 8, transform: nil)
            case "arrow", "text": p.zone = b
            default: p.zone = b.insetBy(dx: -b.width * 0.14 - 8, dy: -b.height * 0.2 - 8); p.path = CGPath(ellipseIn: p.zone, transform: nil)
            }
            return p
        }
        let screen = CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8); var full = P.map(\.zone)
        let cost = { (r: CGRect, me: Int) -> Double in
            let out = r.width * r.height - { $0.isNull ? 0 : $0.width * $0.height }(r.intersection(screen)); return out * 4 + full.enumerated().reduce(0) { s, q in let i = r.insetBy(dx: -4, dy: -4).intersection(q.element); return s + (q.offset == me || i.isNull ? 0 : 400 + i.width * i.height) }
        }
        for i in P.indices {
            let z = P[i].zone, t = P[i].text, s = t.isEmpty ? .zero : (t as NSString).boundingRect(with: CGSize(width: 260, height: 400), options: .usesLineFragmentOrigin, attributes: [.font: font]).size, w = ceil(s.width) + 20, h = ceil(s.height) + 11
            let at = { (x: Double, y: Double) in CGRect(x: max(8, min(size.width - w - 8, x - w / 2)), y: max(8, min(size.height - h - 8, y - h / 2)), width: w, height: h) }
            if P[i].shape == "arrow" {  // from the side where there is room, best from the middle of the screen
                let c = CGPoint(x: z.midX, y: z.midY), home = atan2(size.height / 2 - c.y, size.width / 2 - c.x); var best = (cost: Double.infinity, tip: c, tail: c, label: CGRect.zero)
                for k in 0..<12 {
                    let a = home + Double((k + 1) / 2) * (k % 2 == 0 ? -1 : 1) * .pi / 6, u = CGPoint(x: cos(a), y: sin(a)), d = min(abs(u.x) < 0.01 ? .infinity : (z.width / 2 + 7) / abs(u.x), abs(u.y) < 0.01 ? .infinity : (z.height / 2 + 7) / abs(u.y))
                    let tip = CGPoint(x: c.x + u.x * d, y: c.y + u.y * d), tail = CGPoint(x: tip.x + u.x * 78, y: tip.y + u.y * 78), l = CGRect(x: tail.x + u.x * (w / 2 + 5) - w / 2, y: tail.y + u.y * (h / 2 + 5) - h / 2, width: w, height: h)
                    let line = CGRect(x: min(tip.x, tail.x), y: min(tip.y, tail.y), width: abs(tip.x - tail.x), height: abs(tip.y - tail.y)).insetBy(dx: -4, dy: -4), n = (t.isEmpty ? 0 : cost(l, -1)) + cost(line, i) + Double(k) * 60; if n < best.cost { best = (n, tip, tail, l) }
                }
                let (tip, tail) = (best.tip, best.tail), dx = tip.x - tail.x, dy = tip.y - tail.y, mid = CGPoint(x: (tip.x + tail.x) / 2 - dy * 0.22, y: (tip.y + tail.y) / 2 + dx * 0.22), q = CGMutablePath(); q.move(to: tail); q.addQuadCurve(to: tip, control: mid)
                let a = atan2(tip.y - mid.y, tip.x - mid.x); q.move(to: CGPoint(x: tip.x - 15 * cos(a + 0.5), y: tip.y - 15 * sin(a + 0.5))); q.addLine(to: tip); q.addLine(to: CGPoint(x: tip.x - 15 * cos(a - 0.5), y: tip.y - 15 * sin(a - 0.5)))
                P[i].path = q; P[i].zone = z.union(q.boundingBox); full.append(q.boundingBox); if !t.isEmpty { P[i].label = at(best.label.midX, best.label.midY) }
            } else if P[i].shape == "text" { if !t.isEmpty { P[i].label = at(z.midX, z.midY) } }
            else if !t.isEmpty {
                let g = 7.0, L = [at(z.midX, z.maxY + g + h / 2), at(z.midX, z.minY - g - h / 2), at(z.maxX + g + w / 2, z.midY), at(z.minX - g - w / 2, z.midY), at(z.maxX + g + w / 2, z.maxY + g + h / 2), at(z.minX - g - w / 2, z.minY - g - h / 2)]
                P[i].label = L.enumerated().min { cost($0.element, -1) + Double($0.offset) * 60 < cost($1.element, -1) + Double($1.offset) * 60 }!.element
            }
            if let l = P[i].label { full.append(l) }
        }
        return P
    }
    /// Says which ones are not on the screen.
    func draw(_ list: [J], among E: [J], for seconds: Double) -> [String] {
        clear(); let list = Array(list.prefix(12)), lost = Self.lost(list, among: E); up(); let P = Self.plan(list, among: E, on: size, Fit()), s = NSScreen.screens.first?.backingScaleFactor ?? 2, now = CACurrentMediaTime(); if P.isEmpty { down(); return lost }
        for (i, p) in P.enumerated() {
            let late = now + Double(i) * 0.15, come = { (l: CALayer, key: String, time: Double, after: Double) in let a = CABasicAnimation(keyPath: key); a.fromValue = 0; a.toValue = 1; a.duration = time; a.beginTime = late + after; a.fillMode = .backwards; a.timingFunction = CAMediaTimingFunction(name: .easeOut); l.add(a, forKey: nil) }
            if let path = p.path { for (w, c) in [(7.0, NSColor.white.withAlphaComponent(0.9)), (4.0, colour)] { let l = CAShapeLayer(); l.path = path; l.fillColor = nil; l.strokeColor = c.cgColor; l.lineWidth = w; l.lineCap = .round; l.lineJoin = .round; l.contentsScale = s; come(l, "strokeEnd", 0.35, 0); drawn.addSublayer(l) } }
            if let r = p.label {
                let g = CALayer(), t = CATextLayer(); g.frame = r; g.backgroundColor = NSColor.black.withAlphaComponent(0.84).cgColor; g.cornerRadius = min(12, r.height / 2)
                t.string = NSAttributedString(string: p.text, attributes: [.font: Self.font, .foregroundColor: NSColor.white]); t.frame = CGRect(x: 10, y: 5, width: r.width - 18, height: r.height - 8); t.isWrapped = true; t.contentsScale = s; g.addSublayer(t); come(g, "opacity", 0.2, 0.2); drawn.addSublayer(g)
            }
        }
        rects = P.flatMap { [$0.zone] + ($0.label.map { [$0] } ?? []) }; born = uptime()
        // gone after a while, and at once when the person clicks or rolls: what was pointed at is not there any more
        let w = DispatchWorkItem { [weak self] in self?.clear(slowly: true) }; wipe = w; DispatchQueue.main.asyncAfter(deadline: .now() + max(3, min(60, seconds)), execute: w)
        if let e = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel], handler: { [weak self] _ in self?.clear(slowly: true) }) { ears.append(e) }
        changed(); return lost
    }
}

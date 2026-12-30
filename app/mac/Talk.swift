// The assistant's two windows. The bar is one slim line to type or speak into; above it the last answer, or a question. From the moment something is to be done the bar is gone and only
// the chip is there, a few words in the middle of the menu bar: what is being done, and a button to stop; at the end, for a while, what came of it. No answer comes up over the
// screen while it works or after it. Two reasons for that place: nothing lies over what is being
// worked on, and the box does not look there. It reads the window in front, so "waiting for X" written on top of that window would itself be taken for X.
// Neither ever becomes the front program, so what the person was working in stays in front. While the box has the mouse both let clicks through; as soon as a hand moves it they can be pressed.
import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

final class Bar: NSPanel {
    var wants = false
    /// A key that goes into the line.
    var struck: (NSEvent) -> Void = { _ in }
    override var canBecomeKey: Bool { wants }
    override func sendEvent(_ e: NSEvent) { if e.type == .leftMouseDown, !wants { wants = true; makeKey() }; if e.type == .keyDown { struck(e) }; super.sendEvent(e) }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {  // there is no menu that would do it
        if e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, let a = ["v": #selector(NSText.paste(_:)), "c": #selector(NSText.copy(_:)), "x": #selector(NSText.cut(_:)), "a": #selector(NSText.selectAll(_:)), "z": Selector(("undo:"))][e.charactersIgnoringModifiers ?? ""] { return NSApp.sendAction(a, to: nil, from: self) }
        return super.performKeyEquivalent(with: e)
    }
}
/// The content tells how large it wants to be each time that changes; the window's size and place are ours to set. (As the window's own content view SwiftUI
/// would set them, and the window grew downwards, off the screen.)
struct Grows: ViewModifier { let f: (CGSize) -> Void; func body(content: Content) -> some View { content.fixedSize().onGeometryChange(for: CGSize.self, of: { $0.size }, action: f) } }
func fill<V: View>(_ p: NSPanel, _ v: V, _ f: @escaping (CGSize) -> Void) -> NSView { let h = NSHostingView(rootView: v.modifier(Grows(f: f))), c = NSView(); h.sizingOptions = []; c.addSubview(h); p.contentView = c; return h }
/// Our own microphone is on: the box must not take that for somebody dictating.
var ours = false

@MainActor final class Talk: NSObject, ObservableObject, NSWindowDelegate, NSMenuDelegate {
    let line: Line, marks = Marks(), brain: Brain, bar: Bar, chip: NSPanel; var ear: Any?, item: NSStatusItem?, hot: EventHotKeyRef?, esc = 0.0, touched = 0.0, spot: CGPoint?, placing = false, seen: AnyCancellable?, hush: DispatchWorkItem?
    @Published var typed = "" { didSet { touched = uptime() } }
    @Published var listening = false; @Published var hearing = "" { didSet { arrange() } }; @Published var level: Float = 0; @Published var settings = false { didSet { if settings { led = true } else { if taking { taking = false }; keys = "" } } }; @Published var focus = 0; @Published var pack = false; @Published var wait = ""; @Published var working = false
    /// `past`: the whole conversation is shown. `tell`: the last answer is. `aim`: the thing that is being done, over the step, as long as it is being done. `now`: what the chip says; `still`: that is what came of it, nothing is being done any more.
    @Published var past = false; @Published var tell = false; @Published var now = ""; @Published var aim = ""; @Published var still = false; @Published var over = false; @Published var ripe = false
    /// `more`: the chip says only how it stands, a click shows the whole of it. `waits`: it is a question nobody has answered. `fine`, `poor`: how the last thing went.
    @Published var more = false; @Published var waits = false; @Published var leads = false; var fine = false, poor = false
    /// The line to type in. It is there only when the person called for it, never by itself: not under an answer, not while the microphone is on, not after the settings.
    @Published var box = false
    /// The settings wait for other keys to call with (Hot.swift). `held`: which of ⌃⌥⇧⌘ are down meanwhile. `keys`: what there is to say about it, `amiss` when they cannot be had. `kept`: the keys are ours.
    @Published var taking = false { didSet { if taking != oldValue { held = ""; if taking { drop() } else { hold() } } } }
    @Published var held = ""; @Published var keys = ""; var amiss = false, kept = true, call: NSMenuItem?, mic: NSMenuItem?, learn: NSMenuItem?, solo: Int?
    /// How the keys are pressed. `until`: it listens until they are let go of, and all that is said meanwhile is one thing, `said` so far. `ending`: the microphone is off, the last words are still being made out.
    let press = Press(); @Published var until = false; @Published var opening = false; var said = "", ending = false, turn = 0, begun: Task<Void, Never>?, unsaid: DispatchWorkItem?, told = 0.0
    /// The question that was asked last, as long as nobody answered it: the chip keeps it, also after something else was done in between.
    var due = ""
    /// `wanted`: the person opened the bar. `away`: the box has begun to work, the bar stays gone until that is finished or the person calls it.
    var wanted = false, away = false, asked = false
    /// `was`: it was at work when we last looked. `done`: what came of the last thing, as long as the chip says it.
    var was = false, done = "", fade: DispatchWorkItem?, last = 8.0
    /// `led`: the settings were open once, they do not come again by themselves. `keep`: takes over what stands in their fields.
    var led = false, keep: () -> Void = {}, up: () -> Bool = { false }
    /// What waits until the person is away, when that is, and the sign on the desktop. `tells`: the chip says what was done meanwhile, a click on it opens the list.
    let later: Away, dot: Dot; var tells = false
    /// What is left to do before it can work (Setup.swift): it stays in the chip until it is done or put away with its ✕, a click on it leads there. Without `f` it is only said, and goes by itself.
    var step: (says: String, go: () -> Void)?
    /// Our own words are short already and stand there as they are.
    var own = ""
    func tell(_ s: String, _ f: (() -> Void)? = nil) { own = s; step = f.map { (s, $0) }; tells = false; done = s; due = f == nil ? "" : s; last = 15; arrange(); linger() }
    private var face: NSView!, mini: NSView!, big = CGSize.zero, little = CGSize.zero
    init(_ l: Line) {
        line = l; brain = Brain(l, marks); later = Away(Queue(), brain, l); dot = Dot(later); bar = Bar(contentRect: NSRect(x: 0, y: 0, width: 340, height: 42), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); chip = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 120, height: 26), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); super.init()
        for p in [bar, chip] { p.level = .statusBar; p.isOpaque = false; p.backgroundColor = .clear; p.hidesOnDeactivate = false; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary] }; bar.hasShadow = true; chip.hasShadow = false; bar.isMovableByWindowBackground = true; bar.delegate = self
        face = fill(bar, Face(t: self, b: brain).modifier(Hans())) { [weak self] z in self?.big = z; self?.place() }; mini = fill(chip, Chip(t: self).modifier(Hans())) { [weak self] z in self?.little = z; self?.pin() }
        // "open" may move the target between two steps. Re-evaluate the
        // position on the main thread without requesting focus or input.
        let showStep = line.step
        line.step = { [weak self] label in
            showStep(label)
            DispatchQueue.main.async {
                guard let self, self.working && self.chip.isVisible else { return }
                self.pin()
            }
        }
        line.watched = { on in
            if !on { DispatchQueue.main.async { self.marks.finishRequest(); self.mouseControl(false) } }
        }
        line.control = { [weak self] in
            guard let self else { return "off" }
            let state = self.marks.request()
            if state == "ready" { self.mouseControl(true) }
            return state
        }
        marks.interrupted = { [weak self] unknown in
            self?.line.send(["takeover": true, "reason": unknown ? "unknown" : "device"])
        }
        seen = brain.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.arrange() } }; marks.changed = { [weak self] in self?.place() }; marks.nest = { [weak self] in self?.dot.tip }; dot.put = { [weak self] in self?.lies() }; marks.flown = { [weak self] in self?.arrange() }; marks.given = { [weak self] on in self?.dot.active = !on; self?.bar.ignoresMouseEvents = !on; self?.chip.ignoresMouseEvents = !on; self?.dot.pin.ignoresMouseEvents = !on; if env["KVM_TRY"] != nil { print(String(format: "%.2f pointer %@ %.0f,%.0f", uptime(), on ? "back with the person" : "with the box", NSEvent.mouseLocation.x, NSEvent.mouseLocation.y)) } }
        brain.free = { while self.bar.isKeyWindow { if !self.writing { self.release(); break }; try? await Task.sleep(nanoseconds: 100_000_000) } }
        line.point = { await self.brain.point($0, $1) }; line.task = { g, w, p, n in self.fit(); return await self.brain.hand(g, w, p, title: n) }; line.dropped = { if self.later.mode == .working { return }; if self.brain.onJob { self.brain.halt() } else if !self.brain.busy { self.brain.answer(false) } }; line.allow = { s, w in await self.brain.allow(s, w) }
        line.waits = { a, c in await self.later.ask(a, c) }; let news = later.queue.news; line.fresh = { news.take($0) }; later.heard = { !self.hearing.isEmpty }; later.changed = { [weak self] in DispatchQueue.main.async { self?.arrange() } }
        later.greet = { t in self.done = t; self.fine = true; self.poor = false; self.due = ""; self.tells = true; self.last = 30; self.arrange(); self.linger() }; dot.setup = { self.deep = !self.settings; self.setup() }; dot.menu = { [weak self] in self?.item?.menu }
        brain.queued = { i in
            let s = Due.Send(i["send"]), g = (i["goal"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let s, let no = Queue.unfit(s) { return "没有排上：\(no)" }; if g.isEmpty, s == nil { return "没有排上：写清要做什么" }; if let s, let no = self.later.queue.repeated(s) { return "没有排上：" + no.components(separatedBy: "。")[0] + "。告诉用户" }; let d = self.later.queue.add("用户", g.isEmpty ? "微信发给 \(s!.who)：\(s!.what)" : g, send: s).due
            return "排上了「\(d.title)」，他走开时做。" + (d.asks ? "要他先点开桌面图标，在任务列表里点「确认发送」，才会发出去，告诉他这一句。" : "")
        }
        brain.learnt = { [weak self] in self?.learnt($0, $1) }
        brain.seat = Seat(line, brain); bar.struck = { [weak self] e in self?.typist.struck(e) }; Cloud.pass = { [weak self] in guard let self else { return nil }; return await Cloud.ticket(self.brain, self.line) }; Cloud.people = { [weak self] in self?.friends() ?? [] }; DispatchQueue.main.asyncAfter(deadline: .now() + 6) { Cloud.check(self.brain, self.line, again: 6) }; if Door.there, Away.on { Task { _ = await Vault.read(Door.id) } }; later.start()  // now, while they are here: after an update the system asks them whether the new copy may have it
        line.said = { t in self.fit(); self.begin(t, own: false) }; brain.far.busy = { self.working || self.brain.phase == .acting }; brain.far.words = { self.brain.busy && !self.brain.theirs ? self.brain.mine : "" }; brain.far.watch(); line.trace.watch()
        let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength); i.button?.image = Sign.menu(); let m = NSMenu()
        for (t, a, k) in [("语音输入", #selector(speak), ""), ("文字输入", #selector(open), ""), ("停止（双击 Esc）", #selector(stop), ""), ("新对话", #selector(anew), ""), ("对话记录", #selector(before), ""), ("", nil, ""), ("识别图标", #selector(survey), ""), ("任务列表", #selector(list), ""), ("立即执行任务", #selector(gone), ""), ("", nil, ""), ("设置…", #selector(setup), "")] as [(String, Selector?, String)] { if let a { let x = NSMenuItem(title: t, action: a, keyEquivalent: k); x.target = self; m.addItem(x); if a == #selector(open) { call = x } else if a == #selector(speak) { mic = x; x.isHidden = !Press.able } else if a == #selector(survey) { learn = x } } else { m.addItem(.separator()) } }
        m.autoenablesItems = false; m.delegate = self; i.menu = m; item = i
        // the keys that call it from anywhere
        press.on = { self.listening }; press.words = { !self.hearing.isEmpty || !self.said.isEmpty }; press.trial = { self.settings && self.bar.isVisible }; press.busy = { self.working }
        press.start = { if Cloud.kind == .type { if self.press.turn == self.pressed { return }; self.pressed = self.press.turn }; self.listen($0, called: true) }; press.keep = { self.keepOn() }; press.finish = { self.enough() }; press.forget = { self.mute() }; press.call = { self.hotkey() }
        let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetApplicationEventTarget(), { _, e, me in let t = Unmanaged<Talk>.fromOpaque(me!).takeUnretainedValue(), up = GetEventKind(e) == UInt32(kEventHotKeyReleased); DispatchQueue.main.async { if up { t.press.up() } else { t.press.down(true) } }; return noErr }, 2, kinds, Unmanaged.passUnretained(self).toOpaque(), nil)
        hold(); NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { e in if self.taking { self.lone(e) }; return e }
        NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in if e.keyCode == 53 { let box = Source.box(e); DispatchQueue.main.async { if box ?? (self.brain.phase == .acting && self.brain.doing.contains("esc")) { return }; if self.escape(), self.settings { self.close() } } } }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in if self.taking, self.bar.isKeyWindow { return self.take(e) }; guard e.keyCode == 53, self.bar.isKeyWindow else { return e }; if !self.escape() { if self.settings { if !self.up() { self.leave() } } else if self.past { self.past = false } else if self.brain.busy { self.release() } else { self.close() } }; return nil }
    }
    func drop() { press.deaf(); if let h = hot { UnregisterEventHotKey(h); hot = nil } }
    func hold() {
        drop(); let h = Hot.now; press.hot = h; name(); if h.bare { kept = press.listen(); if !kept { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if Hot.now == h, !self.taking, !self.kept { self.hold() } } }; return }  // the switch for it may be turned on later
        RegisterEventHotKey(UInt32(h.code), UInt32(h.mods), EventHotKeyID(signature: 0x4B564D42, id: 1), GetApplicationEventTarget(), 0, &hot)
        kept = hot != nil
    }
    /// Each time the menu comes up, from the menu bar or from the icon on the desktop: whose icons would be learned now.
    func menuNeedsUpdate(_ m: NSMenu) { guard let x = learn else { return }; let o = brain.surveyItem(front()?.localizedName ?? ""); x.isHidden = o == nil; x.title = o?.title ?? "识别图标"; x.isEnabled = o?.on == true && !working; x.toolTip = "仅识别当前画面，不点击。截图会发送至\(brain.of.name)" }
    /// The menu says what the keys do.
    func name() { let k = "（\(Hot.now.text)）", s = Press.speaks; mic?.title = "语音输入" + (s ? k : ""); call?.title = "文字输入" + (s ? "" : k) }
    func windowDidResignKey(_ n: Notification) { if taking { taking = false; keys = "" } }
    /// True for the second one within a second.
    func escape() -> Bool { let n = uptime(), twice = n - esc < 1; esc = twice ? 0 : n; if twice { stop() }; return twice }

    @objc func open() { box = true; fit(); if !brain.ready, !led { settings = true }; due = ""; if !done.isEmpty { done = ""; show() }; wanted = true; away = false; arrange(); bar.wants = true; bar.orderFrontRegardless(); bar.makeKey(); focus += 1; brain.glance() }
    @objc func setup() { let b = box && bar.isVisible; settings = true; open(); box = b }
    /// The whole answer and nothing to type in. Without one the bar.
    func read() { if let s = step, done == s.says { s.go(); return }; if tells { tells = false; done = ""; arrange(); dot.show(); return }; guard brain.items.last(where: { $0.who != .step }).map({ $0.who != .me }) == true, !done.isEmpty || !brain.busy && !working else { open(); return }; done = ""; due = ""; box = false; wanted = true; show(); arrange() }
    /// What was said so far, under the bar.
    @objc func list() { dot.show() }
    @objc func gone() { let t = later.leave(); if later.mode != .counting, !t.isEmpty { done = t; due = ""; last = 8; arrange(); linger() } }
    /// The settings are to open on the page about being away.
    var deep = false
    @objc func before() { open(); past = !brain.items.isEmpty }
    /// Out of sight, the microphone stays as it is.
    func shut() { wanted = false; box = false; past = false; settings = false; tell = false; done = ""; due = ""; bar.wants = false; arrange() }
    /// Not while somebody is choosing: then it may well be without a key for a moment.
    func fit() { if !settings, brain.back() { show() } }
    /// From the settings back to where they were opened: the bar, or nothing.
    func leave() { keep(); settings = false; if box { open() } else { shut() } }
    @objc func stop() { if brain.survey != nil, !brain.busy, !working { brain.seat?.unsurvey(); return }; if later.mode != .here { later.stop(); return }; if brain.busy || brain.question != nil { brain.halt() } else if working { line.send(["stop": 1]) } else { if listening { mute() }; marks.clear(); if !done.isEmpty { done = ""; due = ""; arrange() } } }
    /// 「开始」 on the page of the icons, and 「识别「…」的图标」 in the menu: our window goes first, so that it is not in the picture. The chip stays away until that is taken.
    @objc func survey() {
        guard brain.survey == nil, !brain.busy, !working else { return }; brain.survey = ""; close()
        Task { try? await Task.sleep(nanoseconds: 500_000_000); if let no = await brain.beginSurvey() { brain.survey = nil; learnt(no, true) } else if brain.survey == "" { brain.survey = "正在识别图标" } }
    }
    func learnt(_ t: String, _ bad: Bool) { if brain.busy || working { return }; tells = false; done = t; own = t; fine = !bad; poor = bad; due = ""; last = 10; arrange(); linger() }
    @objc func anew() { brain.fresh(); brain.items = []; past = false }
    private func mouseControl(_ on: Bool) {
        guard working != on else { return }
        working = on
        if chip.isVisible { pin() }
        self.marks.follow(on); if on { away = true; done = "" }
        else if !brain.busy { brain.doing = ""; if done.isEmpty { done = due } }
        arrange()
    }
    /// In the settings it is a try of the new keys, or the way from there to the line.
    func hotkey() { if settings, bar.isVisible { if !keys.isEmpty { keys = "可用"; amiss = false } else { keep(); settings = false; open() } } else if bar.isVisible && bar.isKeyWindow { hear() } else { open() } }
    func close() { typist.end(); if settings { keep() } else if listening { mute() }; marks.clear(); shut() }
    /// Keys go back to the program in front.
    func release() { bar.wants = false; if bar.isKeyWindow { bar.orderOut(nil); if !brain.busy { bar.orderFrontRegardless() } }; if brain.busy { away = true }; arrange() }
    func send() { if typist.on, composing || typist.listens() { typist.ask(); return }; typist.end(); let t = typed; typed = ""; if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }; past = false; begin(t) }
    /// Straight to work, the bar is gone before anything is said. When nothing was begun there is something to read, a key that is missing: in the bar if it is open, else in the chip.
    func begin(_ t: String, own: Bool = true) { if own, !brain.busy, Away.leaves(t), !later.queue.open.isEmpty { release(); if wanted { shut() }; gone(); return }; brain.say(t, own: own); if !brain.busy { if box { wanted = true; show() } else { result() } }; release() }
    func answer(_ y: Bool) { brain.answer(y); release() }

    // ---- which window, and where ----
    /// Where the sign is, in the box's dots: there its first move begins.
    func lies() { let f = Fit(), s = NSScreen.screens.first?.frame ?? .zero; line.lies(marks.lies.map { [Int(f.x($0.x - s.minX).rounded()), Int(f.y(s.maxY - $0.y).rounded())] }) }
    func arrange() {
        let busy = brain.busy, ask = brain.question != nil; if ask != asked { asked = ask; ripe = false; if ask { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.ripe = self.asked } } }
        if busy != was { was = busy; if busy { if !brain.theirs || !bar.isKeyWindow { away = true }; tell = false; hush?.cancel(); done = ""; if !brain.theirs { due = "" } } else { finish() } }; if away, !busy, !working { away = false }; marks.keep(busy)
        let on = later.mode == .working, soon = later.mode == .counting; dot.hidden = on || busy || working; dot.lent = marks.out; lies()
        let a = ask || wanted && !away && done.isEmpty && (box || settings || tell || past), c = !a && (working || busy && away || on || soon || !done.isEmpty || listening || brain.survey?.isEmpty == false); if c { let s = saying(), x = task(); if x != aim { aim = x }; let q = !done.isEmpty && hearing.isEmpty || !busy && !working && !on && !soon; if s != now { now = s }; if q != still { still = q }; let r = q && hearing.isEmpty && !done.isEmpty, m = r && step.map({ $0.0 == done }) != true && (tells || done.trimmingCharacters(in: CharacterSet(charactersIn: " 。")) != s), w = r && !due.isEmpty && done == due; if m != more { more = m }; let g = r && step.map { $0.0 == done } == true; if g != leads { leads = g }; if w != waits { waits = w } }
        if a { chip.orderOut(nil); if !bar.isVisible { place(); bar.orderFrontRegardless() } } else if bar.isVisible { bar.wants = false; bar.orderOut(nil); over = false }  // a window that is gone does not tell that the mouse left it
        if c { if !chip.isVisible { pin(); chip.orderFrontRegardless() } } else if chip.isVisible { DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if !self.working && self.later.mode == .here && !(self.brain.busy && self.away) && self.done.isEmpty && !self.listening && (self.brain.survey ?? "").isEmpty { self.chip.orderOut(nil); self.over = false; self.report() } } }  // another agent gives one round after the other
        report()
    }
    /// Nothing comes up over the screen, whatever it has to say: the last words stand in the chip for a while, a click on them brings the whole answer. Only those who called the bar meanwhile get
    /// it there. The one window that comes by itself is the question before something is sent, paid or deleted.
    func finish() { if brain.theirs { done = due; return }; if away || !wanted { result() } else { show() } }
    func result() {
        let l = brain.items.last { $0.who != .step }, t = l.map { $0.who == .me ? "已完成" : $0.text.split(whereSeparator: \.isNewline).joined(separator: " ") } ?? "已完成"
        done = t; fine = brain.did; poor = l?.who == .note; due = l?.who == .ai && !brain.stopped && Self.asks(t) ? t : ""; wanted = false; box = false; last = brain.stopped || brain.did && l?.who != .note && !Self.asks(t) ? 8 : 25; linger()  // an answer, a question and a trouble are longer to read than that it is done
    }
    /// A question waits for its answer. Gone it is with the next thing that is said, a click, its ✕, or Esc twice.
    static func asks(_ t: String) -> Bool { t.trimmingCharacters(in: .whitespacesAndNewlines).last.map { "?？".contains($0) } ?? false }
    func linger() { fade?.cancel(); if !due.isEmpty { return }; let w = DispatchWorkItem { [weak self] in guard let self, !self.done.isEmpty else { return }; if self.over { self.linger() } else { self.done = ""; self.arrange() } }; fade = w; DispatchQueue.main.asyncAfter(deadline: .now() + last, execute: w) }
    /// The answer stays long enough to be read, longer when the mouse is on it.
    func show() { tell = true; hush?.cancel(); let w = DispatchWorkItem { [weak self] in guard let self else { return }; if self.over { self.show() } else { self.tell = false; if !self.box, !self.settings, self.wanted { self.shut() } } }; hush = w; DispatchQueue.main.asyncAfter(deadline: .now() + 14, execute: w) }
    func place() {
        guard let f = NSScreen.screens.first, big.width > 10 else { return }; let v = f.visibleFrame, s = CGSize(width: min(big.width, v.width - 8), height: min(big.height, v.height - 8))
        let at = { (x: CGFloat, y: CGFloat) in NSRect(x: max(v.minX + 4, min(v.maxX - s.width - 4, x - s.width / 2)), y: max(v.minY + 4, min(v.maxY - s.height - 4, y)), width: s.width, height: s.height) }
        let R = marks.rects.map { NSRect(x: f.frame.minX + $0.minX, y: f.frame.maxY - $0.maxY, width: $0.width, height: $0.height).insetBy(dx: -10, dy: -10) }, free = { (r: NSRect) in !R.contains { $0.intersects(r) } }  // not over what it points at
        let home = spot.map { at($0.x, $0.y - s.height) } ?? at(v.midX, v.maxY - Self.gap - s.height), L = [home, at(v.midX, v.minY + 10), at(v.minX, v.minY + 10), at(v.maxX, v.minY + 10), at(v.minX, v.maxY), at(v.maxX, v.maxY)], r = L.first(where: free) ?? home
        placing = true; if bar.frame != r { bar.setFrame(r, display: true) }; face.frame = NSRect(origin: .zero, size: s); bar.invalidateShadow(); placing = false; report()
    }
    func windowDidMove(_ n: Notification) { if !placing, NSEvent.pressedMouseButtons & 1 == 1 { spot = CGPoint(x: bar.frame.midX, y: bar.frame.maxY); report() } }
    /// The chip and the bar stand in the same place, a little below the menu bar as with Skydive. They lie over the window that is worked on there, so the box is told where and leaves it out.
    static let gap: CGFloat = 16, tall: CGFloat = 30, high: CGFloat = 38, short: CGFloat = 260, long: CGFloat = 460
    func report() {
        guard let f = NSScreen.screens.first else { return }; let top = f.visibleFrame.maxY - Self.gap, dots = { (r: NSRect) in Fit().box(CGRect(x: r.minX, y: f.frame.maxY - r.maxY, width: r.width, height: r.height).insetBy(dx: -3, dy: -3)) }
        let z = { (w: CGFloat, h: CGFloat) in dots(NSRect(x: f.frame.midX - w / 2, y: top - h, width: w, height: h)) }  // always as wide as it may become: a word more or less in it is no change of the screen
        let chipBounds = (working || indicatorTarget != nil) ? dots(chip.frame) : (still ? z(Self.long, Self.tall) : z(Self.short, Self.high))
        line.ours(z(Self.short, Self.high), chip.isVisible ? chipBounds : bar.isVisible ? dots(bar.frame) : [])
    }
    // The box takes its final observation *after* releasing the mouse.
    // Keep the same exclusion until this indicator actually disappears.
    private var indicatorTarget: CGRect?
    func pin() {
        guard let f = NSScreen.screens.first, little.width > 10 else { return }; let s = little
        if !chip.isVisible { indicatorTarget = nil }
        if working, let w = windows().first(where: { $0.2 == 0 && $0.1.width >= 100 && $0.1.height >= 100 })?.1 {
            indicatorTarget = CGRect(x:f.frame.minX+w.minX, y:f.frame.maxY-w.maxY, width:w.width, height:w.height)
        }
        let frame = indicatorFrame(s,f.visibleFrame,indicatorTarget,Self.gap)
        if chip.frame != frame { chip.setFrame(frame,display:true) }
        mini.frame = NSRect(origin:.zero,size:s)
        report()
    }
    /// What is being done, from beginning to end: the steps alone do not tell. Empty when nobody knows, or when the chip has something else to say.
    func task() -> String {
        if !hearing.isEmpty || listening && until { return "" }; if later.mode == .working { return later.aim }; if !done.isEmpty { return "" }
        return brain.busy ? brain.aim : working ? line.aim : ""
    }
    /// The first thing that is said about it, when nobody has given it a name.
    nonisolated static func headline(_ t: String) -> String {
        let l = t.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? "", s = l.replacingOccurrences(of: "^(请你?|麻烦你?)?(帮我|帮忙)", with: "", options: .regularExpression)
        let cut = { (x: String, at: String, least: Int) -> String in x.indices.dropFirst(least).first { at.contains(x[$0]) }.map { String(x[..<$0]) } ?? x }
        let a = cut(s, "。；！？;!?", 1); return (a.count > 16 ? cut(a, "，：", 4) : a).trimmingCharacters(in: .whitespaces)
    }
    func saying() -> String {
        let mic = opening ? "正在启动麦克风" : "正在聆听"; if !hearing.isEmpty { return hearing }; if listening, until { return mic }; if later.mode == .working, !later.doing.isEmpty { return later.doing }; if later.mode == .counting { return "\(later.left) 秒后开始 \(later.queue.going.count) 项任务" }
        if !done.isEmpty, later.mode != .working { return tells || own == done ? done : Self.brief(done, did: fine, bad: poor) }; let d = brain.doing; if !brain.busy, !working, !listening, let s = brain.survey { return s }; if !brain.busy, !working, later.mode != .working { return mic }; if d.isEmpty { return brain.busy && brain.phase != .acting ? "正在思考" : "正在执行" }
        return Self.plain(d, names: true)
    }
    nonisolated static let words = ["open": "打开 ", "url": "打开网页 ", "click": "点击 ", "at": "点击位置 ", "fill": "填写 ", "paste": "输入：", "key": "按键 ", "wait": "等待出现 ", "gone": "等待消失 ", "find": "查找 ", "down": "向下滚动 ", "up": "向上滚动 ", "left": "向左滚动 ", "right": "向右滚动 ", "drag": "拖动 ", "sleep": "等待 ", "chat": "会话 ", "close": "关闭 ", "quit": "退出 "]
    /// Steps for a person to read. The box lists things as `[button] 搜索@372,242` and they are written back to it like that; the kind and the place are for the box alone.
    /// What is typed or sent stays as it is, and so does a place without a name: there is nothing else to tell it by.
    nonisolated static func tidy(_ steps: String) -> String {
        let name = "((?:(?! = | \\| ).)+?)", end = "(?=\\s*$|\\s*✓| = | \\| )"
        return steps.replacingOccurrences(of: "(?im)^(\\s*(?:click|fill|wait|gone|find|close)\\s+)(?:\\[[a-z]+\\]\\s*)?\(name)(?:\\s*@\\s*\\d{1,4}\\s*[,，]\\s*\\d{1,4})?\(end)", with: "$1$2", options: .regularExpression)
    }
    /// What the person is asked to agree to: every step with nothing left out.
    static func whole(_ steps: String) -> String {
        return tidy(steps).components(separatedBy: "\n").map { l in let t = l.trimmingCharacters(in: .whitespaces), i = t.firstIndex(of: " ") ?? t.endIndex; return words[t[..<i].lowercased()].map { $0 + t[i...].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " | file ", with: "　文件：") } ?? l }.joined(separator: "\n")
    }
    /// A step in a few words for the chip.
    static func plain(_ step: String, names: Bool) -> String {
        let s = tidy(step).components(separatedBy: " | ")[0], i = s.firstIndex(of: " ") ?? s.endIndex, verb = s[..<i].lowercased(), rest = s[i...].trimmingCharacters(in: .whitespaces), one = (rest.components(separatedBy: " = ")[0]).trimmingCharacters(in: .whitespaces)
        let bare = one.range(of: "^(\\[\\w+\\]\\s*)?@?\\s*[(（]?\\d{1,4}\\s*[,，\\s]\\s*\\d{1,4}[)）]?$", options: .regularExpression) != nil, n = bare ? "" : one.count > 14 ? one.prefix(13) + "…" : one[...]  // only a place: nothing to name
        let with = { (a: String, b: String) in names && !n.isEmpty ? "\(a) \(n)" : b }
        switch verb {
        case "open": return with("打开", "打开应用")
        case "url": return "打开网页"
        case "click": return with("点击", "点击")
        case "at": return "点击"
        case "fill": return with("填写", "输入文字")
        case "paste": return "输入文字"
        case "key": return "按 \(keys(one))"
        case "wait", "gone": return "等待画面"
        case "find": return with("查找", "查找")
        case "down", "up": return "滚动页面"
        case "left", "right": return "横向滚动"
        case "drag": return "拖动"
        case "sleep": return "等待"
        case "chat": return names ? with("打开会话", "打开会话") : "打开会话"
        case "os": return "识别系统"
        case "close": return with("关闭", "关闭窗口")
        case "quit": return with("退出", "退出应用")
        default: return step
        }
    }
    /// As they stand on the keys.
    static func keys(_ t: String) -> String {
        let P = t.lowercased().split(whereSeparator: { "+ ".contains($0) }).map(String.init), N = ["ctrl": "⌃", "control": "⌃", "alt": "⌥", "option": "⌥", "opt": "⌥", "shift": "⇧", "cmd": "⌘", "command": "⌘", "win": "⊞", "enter": "回车", "return": "回车", "esc": "Esc", "escape": "Esc", "tab": "Tab", "space": "空格", "backspace": "退格", "delete": "删除", "up": "↑", "down": "↓", "left": "←", "right": "→"]
        return P.map { N[$0] ?? ($0.count == 1 ? $0.uppercased() : $0.prefix(1).uppercased() + $0.dropFirst()) }.joined()
    }
    /// What came of it, in so few words that they fit: the whole of it only when it is short, else how it stands. A click shows the rest.
    static func brief(_ t: String, did: Bool, bad: Bool) -> String {
        let fits = { (x: String) in x.count <= 18 }, s = t.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " 。")); if fits(s) { return s }
        if asks(s) { let q = String(s.reversed().dropFirst().prefix { !"。！？!?；;，,：:".contains($0) }.reversed()).trimmingCharacters(in: .whitespaces) + "？"; return q.count > 3 && fits(q) ? q : "等待回复" }
        return bad || s.range(of: "没做成|未能|没能|没找到|找不到|没成功|未完成|做不到|做不了|无法|失败", options: .regularExpression) != nil ? "未完成" : did ? "已完成" : "已回复"
    }

    // ---- voice ----
    /// The button with the microphone, in the bar and in the chip.
    func hear() { if listening { enough() } else { listen(false) } }
    let typist = Typist(); private var pressed = -1  // keys that are held call twice, the line comes once
    @objc func speak() { hear() }
    /// `held`: until the keys are let go of. `called`: with the keys, then the microphone goes off again when nobody says anything; it may have been pressed without meaning to.
    func listen(_ held: Bool, called: Bool = false) {
        if Cloud.kind == .type { dictate(); return }
        guard #available(macOS 26.0, *) else { wait = "语音需要 macOS 26 或更高版本"; if !bar.isVisible { open() }; return }
        if listening { return }; fit(); if called, !brain.ready { open(); return }
        turn += 1; let k = turn, q = due, e = Ear.make(); ear = e; until = held; said = ""; ending = false; opening = true; ours = true; listening = true; told = 0; if bar.isVisible { wait = "正在启动麦克风…" } else { shut(); due = q }; if brain.busy { brain.hold(true) }; arrange()
        e.part = { t in guard k == self.turn else { return }
            self.unsaid?.cancel(); if self.hearing.isEmpty { self.brain.glance() }; self.hearing = self.said + t
            if self.brain.busy { if Brain.isStop(t) { self.brain.halt() } else { self.brain.hold(true) } }
        }
        e.early = { t in if k == self.turn { self.brain.guess(self.said + t) } }
        e.none = { if k == self.turn, self.said.isEmpty { self.hearing = ""; if !self.until { self.brain.nothing() } } }
        e.whole = { t in guard k == self.turn else { return }; if self.until || self.ending { let w = { (c: Character?) in c.map { $0.isLetter || $0.isNumber } ?? false }; self.said += (w(self.said.last) && w(t.first) ? "，" : "") + t; self.hearing = self.said } else { self.hearing = ""; self.begin(t) } }
        e.level = { v in DispatchQueue.main.async { guard k == self.turn else { return }; self.level = self.level * 0.6 + min(1, v * 12) * 0.4; if self.until, self.brain.busy, uptime() - self.told > 0.8 { self.told = uptime(); self.brain.hold(true) } } }
        begun = Task {
            do {
                try await e.open(); guard k == self.turn else { e.stop(); return }
                self.opening = false; self.wait = ""; if self.bar.isVisible { self.release(); if self.typed.isEmpty { self.shut(); self.due = q } }; if called, !self.until { self.lonely() }; self.arrange()
                if await Ear.missing() { if k == self.turn { self.mute(); self.pack = true; self.open() } else { e.stop() }; return }
                try await e.prepare(Array(programs().map { $0.1 }.prefix(100))); if k != self.turn { e.stop() }
            } catch { e.stop(); if k == self.turn { self.mute(); self.wait = error.localizedDescription; self.open() } }
        }
    }
    /// Whom they have written to of late, the last one first.
    func friends() -> [String] {
        var L = ["文件传输助手"]; let Q = later.queue; let all = Q.open.compactMap(\.send).map(\.to) + Q.sent.reversed().map(\.to.to)
        for n in all { if !n.isEmpty, n.count < 20, !L.contains(n), L.count < 30 { L.append(n) } }; return L
    }
    /// Nobody says anything.
    private func lonely() { unsaid?.cancel(); let k = turn, w = DispatchWorkItem { [weak self] in guard let self, k == self.turn, self.listening, self.hearing.isEmpty else { return }; self.mute() }; unsaid = w; DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience, execute: w) }
    static var patience = 10.0
    /// It was a short press: the microphone stays on, and every sentence goes off by itself.
    func keepOn() { guard listening, until, !ending else { return }; until = false; let t = said; said = ""; if !t.isEmpty { hearing = ""; begin(t) } else if hearing.isEmpty { lonely() }; arrange() }
    /// That was all. What was said until now counts, the sentence that is not finished too.
    func enough() {
        guard listening, !ending, #available(macOS 26.0, *), let e = ear as? Ear else { return }; let k = turn, b = begun; ending = true; unsaid?.cancel()
        Task {
            try? await Task.sleep(nanoseconds: 120_000_000); await b?.value; guard k == self.turn else { return }; let heard = !self.hearing.isEmpty  // the last syllable is still on its way
            await e.close(); guard k == self.turn else { return }; let t = (self.said + e.rest).trimmingCharacters(in: .whitespacesAndNewlines); if t.isEmpty || !heard && !e.voiced { self.mute() } else { self.off(); self.begin(t) }
        }
    }
    /// Off, and whatever was said is forgotten. A question that was waiting for its answer is there again.
    func mute() { guard listening else { return }; if #available(macOS 26.0, *) { (ear as? Ear)?.stop() }; off(); brain.nothing(); if !due.isEmpty, !brain.busy, !working { done = due }; arrange() }
    private func off() { turn += 1; unsaid?.cancel(); ear = nil; listening = false; opening = false; until = false; ending = false; ours = false; said = ""; hearing = ""; level = 0; wait = ""; arrange() }
    func fetch() {
        guard #available(macOS 26.0, *) else { return }; pack = false; wait = "正在下载语音识别包…"
        Task { do { try await Ear.fetch(); wait = ""; listen(false) } catch { wait = "下载失败：\(error.localizedDescription)" } }
    }
}

let amber = Color(nsColor: Sign.hue)
struct Card: ViewModifier {
    var round: CGFloat = 16
    func body(content: Content) -> some View { let s = RoundedRectangle(cornerRadius: round, style: .continuous); content.background(.regularMaterial, in: s).overlay(s.strokeBorder(.primary.opacity(0.12))) }
}
/// The usual one turns grey while another program is in front, and that is always so here.
struct Strong: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.font(.system(size: 13, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 4).background(amber.opacity(c.isPressed ? 0.7 : 1), in: RoundedRectangle(cornerRadius: 7)) } }
struct Chip: View {
    @ObservedObject var t: Talk
    var body: some View {
        HStack(spacing: 7) {
            HStack(spacing: 6) {
                if t.listening && (t.until || t.still || !t.hearing.isEmpty) { Image(systemName: "waveform").font(.system(size: 11, weight: .bold)).foregroundStyle(amber) } else { Arrow().fill(amber).frame(width: 11, height: 11) }
                VStack(alignment: .leading, spacing: 0) {
                    if !t.aim.isEmpty { Text(verbatim: t.aim).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.tail).foregroundStyle(.white) }
                    Text(verbatim: t.now).font(.system(size: t.aim.isEmpty ? 12 : 10, weight: .medium)).lineLimit(1).truncationMode(t.hearing.isEmpty ? .tail : .head).foregroundStyle(.white.opacity(t.aim.isEmpty ? 1 : 0.65))
                }
                if t.more || t.leads { Image(systemName: t.leads ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.55)) }
            }.contentShape(Rectangle()).onTapGesture { t.read() }.help(t.aim)
            if t.listening { knob("mic.fill", "关闭麦克风") { t.hear() } }
            if !t.still { knob("stop.fill", "停止（双击 Esc）") { t.stop() } } else if t.waits { knob("xmark", "关闭") { t.shut() } }
        }.padding(.leading, 11).padding(.trailing, t.still && !t.waits && !t.listening ? 12 : 6).frame(height: t.aim.isEmpty ? Talk.tall : Talk.high).frame(maxWidth: t.still && (!t.hearing.isEmpty || t.leads) ? Talk.long : Talk.short).modifier(Dark()).onHover { t.over = $0 }
    }
    func knob(_ i: String, _ n: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: i).font(.system(size: 8, weight: .bold)).foregroundStyle(.white).frame(width: 18, height: 18).background(Circle().fill(.white.opacity(0.18))).contentShape(Circle()) }.buttonStyle(.plain).help(n).accessibilityLabel(n)
    }
}
struct Face: View {
    @ObservedObject var t: Talk; @ObservedObject var b: Brain; @FocusState var typing: Bool
    /// The last answer, once there is one to the last thing that was said.
    var last: Brain.Item? { b.items.last { $0.who != .step }.flatMap { $0.who == .me ? nil : $0 } }
    var body: some View {
        VStack(spacing: 8) {
            if t.settings && b.question == nil { Settings(b: b, t: t, close: { t.close() }, leave: { t.leave() }, keep: { t.keep = $0 }, up: { t.up = $0 }).modifier(Card()) } else {
                if b.question == nil && t.box { slim }
                if b.question == nil && t.box && b.busy { HStack(spacing: 8) { if !t.task().isEmpty { Text(verbatim: t.task()).foregroundStyle(.primary) }; Text(t.saying()).foregroundStyle(.secondary).layoutPriority(1) }.font(.system(size: 12)).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 5).frame(maxWidth: 300).fixedSize(horizontal: true, vertical: false).background(.regularMaterial, in: Capsule(style: .circular)).overlay(Capsule(style: .circular).strokeBorder(.primary.opacity(0.12))) }
                if t.past && !b.items.isEmpty { past.modifier(Card()) } else if t.tell, b.question == nil, let l = last {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top, spacing: 4) {
                            Text(l.text).font(.system(size: 13)).foregroundStyle(l.who == .note ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary)).lineLimit(8).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                            if !t.box { HStack(spacing: 4) { dot("keyboard", "回复") { t.open() }; dot("xmark", "关闭") { t.shut() } }.padding(.vertical, -4) }
                        }
                        if !l.cost.isEmpty { price(l.cost) }
                    }.padding(.horizontal, 14).padding(.vertical, 9).frame(width: 340).modifier(Card(round: 14))
                }
                if let q = b.question { ask(q).modifier(Card()) }
                if t.pack { HStack { Text(verbatim: "首次使用语音需下载识别包").font(.callout).fixedSize(horizontal: false, vertical: true); Button("下载") { t.fetch() } }.padding(12).frame(width: 340).modifier(Card()) }
                if !t.wait.isEmpty { Text(t.wait).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 14).padding(.vertical, 8).frame(width: 340).modifier(Card()) }
            }
        }.onHover { t.over = $0 }.onChange(of: t.focus) { _ in DispatchQueue.main.async { typing = !t.settings } }
    }
    func dot(_ icon: String, _ help: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).frame(width: 20, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).help(help) }
    /// As Skydive has it: one line at the top, the words, the microphone and one round button. Everything else is in the menu of the icon in the menu bar.
    var slim: some View {
        let empty = t.typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, full = b.busy || !empty
        return HStack(spacing: 8) {
            if t.listening && t.typed.isEmpty && !typing { Text(t.hearing.isEmpty ? "正在聆听" : t.hearing).font(.system(size: 14)).foregroundStyle(t.hearing.isEmpty ? .secondary : .primary).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).onTapGesture { t.open() } }
            else { TextField(b.busy ? "补充或修改" : Cloud.kind == .type ? "说完按回车发送" : "输入任务", text: $t.typed, axis: .vertical).textFieldStyle(.plain).font(.system(size: 14)).lineLimit(1...4).focused($typing).onSubmit { t.send() } }
            if Cloud.kind != .type { Button { t.hear() } label: { Image(systemName: t.listening ? "waveform" : "mic").font(.system(size: 14)).foregroundStyle(t.listening ? AnyShapeStyle(amber) : AnyShapeStyle(.primary)).frame(width: 22, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).help(t.listening ? "关闭麦克风" : "语音输入") }
            Button { if b.busy { t.stop() } else if empty { t.close() } else { t.send() } } label: {
                Group { if b.busy { RoundedRectangle(cornerRadius: 2).frame(width: 8, height: 8) } else { Image(systemName: empty ? "xmark" : "arrow.up").font(.system(size: empty ? 10 : 12, weight: .bold)) } }
                    .foregroundStyle(full ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor)) : AnyShapeStyle(.secondary)).frame(width: 24, height: 24).background(Circle().fill(Color.primary.opacity(full ? 0.9 : 0.08)))
            }.buttonStyle(.plain).help(b.busy ? "停止（双击 Esc）" : empty ? "关闭" : "发送")
        }.padding(.leading, 16).padding(.trailing, 7).padding(.vertical, 6).frame(width: 340).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17.5, style: .circular)).overlay(RoundedRectangle(cornerRadius: 17.5, style: .circular).strokeBorder(typing ? amber.opacity(0.75) : Color.primary.opacity(0.14), lineWidth: typing ? 1.5 : 1))
    }
    func ask(_ q: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: b.asker.isEmpty ? (b.inside.map { "请确认在 \($0) 中的操作" } ?? "请确认以下操作") : "\(b.asker) 请求执行以下操作").font(.system(size: 13, weight: .semibold)); ScrollView { Text(Talk.whole(q)).font(.system(size: 12)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(width: 314, alignment: .leading) }.frame(maxHeight: 300).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); /* it may come up just where somebody is clicking */ Button("取消") { t.answer(false) }; Button { t.answer(true) } label: { Text(verbatim: "确认") }.buttonStyle(Strong()) }.disabled(!t.ripe).opacity(t.ripe ? 1 : 0.45)
        }.padding(13).frame(width: 340)
    }
    var past: some View {
        ScrollViewReader { r in
            ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 7) { ForEach(b.items.suffix(40)) { row($0).id($0.id) }; Color.clear.frame(height: 1).id("end") }.padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 4).frame(width: 340, alignment: .leading) }.frame(maxHeight: 280).fixedSize(horizontal: false, vertical: true)
                .onChange(of: b.items.last?.text) { _ in r.scrollTo("end", anchor: .bottom) }.onAppear { r.scrollTo("end", anchor: .bottom) }
        }
    }
    func price(_ s: String) -> some View { Text(s).font(.system(size: 11)).foregroundStyle(.secondary).help("模型费用估算") }
    @ViewBuilder func row(_ i: Brain.Item) -> some View { VStack(alignment: .leading, spacing: 3) { line(i); if !i.cost.isEmpty { price(i.cost) } } }
    @ViewBuilder func line(_ i: Brain.Item) -> some View {
        switch i.who {
        case .me: HStack { Spacer(minLength: 40); Text(i.text).font(.system(size: 13)).padding(.horizontal, 10).padding(.vertical, 5).background(amber.opacity(0.18), in: RoundedRectangle(cornerRadius: 11)) }
        case .ai: Text(i.text).font(.system(size: 13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        case .step: Text(Talk.tidy(i.text)).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(4)
        case .note: Text(i.text).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
    }
}

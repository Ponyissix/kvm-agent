// The sign on the desktop: the pointer itself, big, always in the same place, to be dragged anywhere. It says how many things wait until the person is away and counts down before it
// begins. A click opens the list: what is to be done, what goes out to whom, the click that allows it, and what came of the things that are done. While the box works the sign is out there as its
// pointer, and the list is closed: it would lie over what is being worked on, and the box reads the screen. Then the chip at the top says what is going on (Talk.swift).
import AppKit
import Combine
import QuickLookThumbnailing
import SwiftUI

/// The sign at rest, and the label in its notch: how many things are on the list, how many seconds are left, or that something is finished. At work there is nothing of it here (Marks.swift).
struct Orb: View {
    @ObservedObject var a: Away; @ObservedObject var q: Queue; let near: Bool, busy: Bool, active: Bool
    static let size = CGSize(width: 76, height: 56), tip = CGPoint(x: 6, y: 6)
    var body: some View {
        ZStack(alignment: .topLeading) {
            Pointer(active: active).scaleEffect(near ? 1.06 : 1, anchor: .topLeading).animation(.easeOut(duration: 0.15), value: near).offset(x: Self.tip.x, y: Self.tip.y)
            if !busy { label.offset(x: Self.tip.x + Sign.big * 0.68, y: Self.tip.y + Sign.big * 0.68) }
        }.frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
            .accessibilityElement().accessibilityLabel(q.open.isEmpty ? "KVMBox" : "KVMBox，\(q.open.count) 项任务").accessibilityHint("打开任务列表").accessibilityAddTraits(.isButton)
    }
    @ViewBuilder var label: some View {
        if let s = Self.says(a, q) { Tag { HStack(spacing: 2) { if !s.text.isEmpty { Text(verbatim: s.text) }; if !s.mark.isEmpty { Image(systemName: s.mark).font(.system(size: 9, weight: .heavy)) } } } }
    }
    /// The seconds, else how many wait. Nothing that is finished may hide that number: the tick is there only when nothing waits. What went wrong is marked either way.
    @MainActor static func says(_ a: Away, _ q: Queue) -> (text: String, mark: String)? {
        if a.mode == .counting { return ("\(a.left) 秒", "") }; let n = q.open.count, F = q.fresh; if n == 0, F.isEmpty { return nil }
        return (n > 99 ? "99+" : n > 0 ? "\(n)" : "", F.contains { $0.state != .done } ? "exclamationmark" : n > 0 ? "" : "checkmark")
    }
}

/// A file that goes out: what it is, how big, where it lies. Unfolded with a look at it.
struct Parcel: View {
    let f: Due.File, open: Bool; @State private var look: NSImage?
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) { Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 26, height: 26); VStack(alignment: .leading, spacing: 1) { Text(verbatim: f.name).font(.system(size: 12.5)).lineLimit(open ? nil : 1).truncationMode(.middle); Text(verbatim: f.big + " · " + f.folder).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(open ? nil : 1).truncationMode(.middle) }; Spacer(minLength: 0) }
            if open, let look { Image(nsImage: look).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 170).clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityLabel("文件预览") }
        }.padding(.horizontal, 8).padding(.vertical, 6).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7)).fixedSize(horizontal: false, vertical: true)
            .task(id: "\(open) \(f.path) \(f.time)") { if !open { return }; let r = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: f.path), size: CGSize(width: 290, height: 170), scale: 2, representationTypes: .thumbnail); look = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: r).nsImage }
    }
}

/// A press that goes nowhere is a click, one that goes somewhere moves it.
final class Knob: NSView {
    var pressed: () -> Void = {}, moved: () -> Void = {}, near: (Bool) -> Void = { _ in }, menus: () -> NSMenu? = { nil }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { let c = convert(p, from: superview); return CGRect(x: 0, y: bounds.height - 52, width: 52, height: 52).contains(c) ? self : nil }
    /// A click counts when the button comes up, and only if the mouse has stayed where it was: whoever drags the sign wants to move it and nothing else.
    /// Not performDrag: it returns at once, before anything has moved, so every drag looked like a click.
    var dragged: () -> Void = {}
    var mouse: () -> NSPoint = { NSEvent.mouseLocation }
    private var from: (mouse: NSPoint, at: NSPoint)?
    private(set) var dragging = false
    override func mouseDown(with e: NSEvent) { dragging = false; from = window.map { (mouse(), $0.frame.origin) } }
    override func mouseDragged(with e: NSEvent) {
        guard let f = from, let w = window else { return }; let m = mouse(), x = m.x - f.mouse.x, y = m.y - f.mouse.y
        if !dragging { if hypot(x, y) < 4 { return }; dragging = true; dragged() }; w.setFrameOrigin(NSPoint(x: f.at.x + x, y: f.at.y + y))
    }
    override func mouseUp(with e: NSEvent) { guard from != nil else { return }; let d = dragging; from = nil; dragging = false; d ? moved() : pressed() }
    override func rightMouseDown(with e: NSEvent) { if let m = menus() { NSMenu.popUpContextMenu(m, with: e, for: self) } }
    override func updateTrackingAreas() { super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)) }
    override func mouseEntered(with e: NSEvent) { near(true) }
    override func mouseExited(with e: NSEvent) { near(false) }
}

@MainActor final class Dot: NSObject, ObservableObject {
    let away: Away, queue: Queue, pin: NSPanel, sheet: Bar; @Published var near = false; @Published var open = false; private var seen: Set<AnyCancellable> = [], out: Any?, big = CGSize.zero, high: NSView!; let knob = Knob()
    /// The way into the settings, and the menu of a right click.
    var setup: () -> Void = {}, menu: () -> NSMenu? = { nil }
    /// Something is being done: no list, no label. `lent`: the sign is out, it is the pointer the box works with. `put`: it lies somewhere else now.
    @Published var active = false
    @Published var hidden = false { didSet { if hidden != oldValue { arrange() } } }
    var lent = false { didSet { if lent != oldValue { arrange() } } }
    var put: () -> Void = {}
    /// Where the tip is at rest, on the screen. Nil: the person does not want the sign.
    var tip: CGPoint? { if !Self.on { return nil }; let o = home; return CGPoint(x: o.x + Orb.tip.x, y: o.y + Orb.size.height - Orb.tip.y) }
    static var on: Bool { get { UserDefaults.standard.object(forKey: "dot") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "dot") } }
    init(_ a: Away) {
        away = a; queue = a.queue; pin = NSPanel(contentRect: NSRect(origin: .zero, size: Orb.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); sheet = Bar(contentRect: NSRect(x: 0, y: 0, width: 372, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); super.init()
        if env["KVM_API"] != nil { for p in [pin, sheet] { p.alphaValue = 0; p.ignoresMouseEvents = true } } else { pin.ignoresMouseEvents = false }  // a test: nothing of it on the person's desktop
        for p in [pin, sheet] { p.level = .statusBar; p.isOpaque = false; p.backgroundColor = .clear; p.hidesOnDeactivate = false; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary] }; pin.hasShadow = false; sheet.hasShadow = true
        pin.animationBehavior = .none  // or macOS lets it fade for a quarter of a second, and there are two of them: this one, and the pointer that has set out from it
        let h = NSHostingView(rootView: Round(d: self, a: away, q: queue)), c = NSView(frame: NSRect(origin: .zero, size: Orb.size)); h.sizingOptions = []; h.frame = c.bounds; knob.frame = c.bounds; knob.autoresizingMask = [.width, .height]; c.addSubview(h); c.addSubview(knob); pin.contentView = c
        knob.pressed = { [weak self] in self?.toggle() }; knob.moved = { [weak self] in self?.keep() }; knob.dragged = { [weak self] in self?.close() }; knob.near = { [weak self] n in self?.near = n }; knob.menus = { [weak self] in self?.menu() }
        high = fill(sheet, List(d: self, a: away, q: queue).modifier(Hans())) { [weak self] z in self?.big = z; self?.place() }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in self?.arrange() }.store(in: &seen)
        arrange()
    }
    func arrange() { if hidden { close() }; if lent || !Self.on { pin.orderOut(nil) } else { if !knob.dragging { pin.setFrameOrigin(home) }; pin.orderFrontRegardless() }; place(); put() }
    /// Where the person put it, as long as there is a screen there. At first on the right, above the Dock's corner.
    private var home: NSPoint {
        if let a = UserDefaults.standard.array(forKey: "dot at") as? [Double], a.count == 2, let v = NSScreen.screens.first(where: { $0.visibleFrame.insetBy(dx: -8, dy: -8).contains(NSPoint(x: a[0] + 24, y: a[1] + 30)) })?.visibleFrame { return NSPoint(x: max(v.minX, min(v.maxX - Orb.size.width, a[0])), y: max(v.minY, min(v.maxY - Orb.size.height, a[1]))) }
        let v = NSScreen.screens.first?.visibleFrame ?? .zero; return NSPoint(x: v.maxX - Orb.size.width - 8, y: v.minY + 96)
    }
    private func keep() {
        let s = pin.screen ?? NSScreen.screens.first, v = s?.visibleFrame ?? .zero, p = NSPoint(x: max(v.minX, min(v.maxX - Orb.size.width, pin.frame.minX)), y: max(v.minY, min(v.maxY - Orb.size.height, pin.frame.minY))); pin.setFrameOrigin(p); UserDefaults.standard.set([p.x, p.y], forKey: "dot at"); place(); put()
    }
    func toggle() { open ? close() : show() }
    func show() {
        if hidden { return }; open = true; place(); sheet.orderFrontRegardless()
        if out == nil { out = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in if Source.box(e) != true { self?.close() } } }
    }
    func close() { if !open { return }; open = false; sheet.wants = false; sheet.orderOut(nil); if let o = out { NSEvent.removeMonitor(o); out = nil }; queue.look() }
    /// Beside the sign, where its tip points: to the left, both standing on one line. Where there is no room, to the right. Without the sign where the bar is.
    private func place() {
        guard big.width > 10, let v = (pin.isVisible ? pin.screen : nil)?.visibleFrame ?? NSScreen.screens.first?.visibleFrame else { return }; let p = pin.frame, s = CGSize(width: big.width, height: min(big.height, v.height - 16)); var o = NSPoint(x: v.midX - s.width / 2, y: v.maxY - 54 - s.height)
        if pin.isVisible { o.x = p.minX - s.width - 4 >= v.minX ? p.minX - s.width - 4 : p.minX + 56; o.y = max(v.minY + 8, min(v.maxY - s.height - 8, p.maxY - Orb.tip.y - Sign.big)) }
        let r = NSRect(origin: o, size: s); if sheet.frame != r { sheet.setFrame(r, display: true) }; high.frame = NSRect(origin: .zero, size: s); sheet.invalidateShadow()
    }
}
struct Round: View { @ObservedObject var d: Dot; let a: Away, q: Queue; var body: some View { Orb(a: a, q: q, near: d.near || d.open, busy: d.hidden, active: d.active) } }

// ---- the list ----
struct List: Rows {
    @ObservedObject var d: Dot; @ObservedObject var a: Away; @ObservedObject var q: Queue; @Environment(\.colorScheme) var scheme
    /// `at`: the one that is unfolded. `undo`: what was deleted last, and the way back. `says`: what came of the button.
    @State private var at: Int?; @State private var draft = ""; @State private var editing = false; @State private var undo: (String, () -> Void)?; @State private var says = ""; @FocusState private var typing: Bool
    var body: some View {
        let O = q.open, D = q.items.filter(\.over).reversed() as [Due], asks = O.filter { $0.state == .waiting && $0.asks }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) { Text(verbatim: "任务").font(.system(size: 15, weight: .semibold)); if !O.isEmpty { Text(verbatim: "\(O.count) 项" + (asks > 0 ? "，\(asks) 项待确认" : "")).font(.system(size: 11)).foregroundStyle(asks > 0 ? AnyShapeStyle(amber) : AnyShapeStyle(.secondary)) } }
                Spacer(minLength: 8); if !O.isEmpty { Button("立即执行") { says = a.leave() }.buttonStyle(Strong()) }
                Button { d.close() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).frame(width: 22, height: 22).background(.primary.opacity(0.07), in: Circle()).contentShape(Circle()) }.buttonStyle(.plain).help("关闭").accessibilityLabel("关闭")
            }.padding(.leading, 2)
            if a.mode == .counting { say("\(a.left) 秒后开始，操作鼠标或键盘可取消", amber) } else if !says.isEmpty, !says.hasPrefix("10 秒") { say(says, .orange) } else if !a.note.isEmpty { say(a.note, .secondary) }
            if O.isEmpty, D.isEmpty { group { Text(verbatim: "暂无任务").font(.system(size: 13)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 64) } }
            ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 10) {
                if !O.isEmpty { group { ForEach(Array(O.enumerated()), id: \.element.id) { i, x in if i > 0 { rule }; line(x) } } }
                if !D.isEmpty { HStack { Text(verbatim: "已处理").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary); Spacer(); Button("清空") { q.sweep() }.buttonStyle(Plain()) }.padding(.horizontal, 12).padding(.bottom, -4); group { ForEach(Array(D.enumerated()), id: \.element.id) { i, x in if i > 0 { rule }; past(x) } } }
            } }.frame(maxHeight: 430).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let u = undo { Text(verbatim: "已删除「\(u.0)」").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1); Spacer(); Button("撤销") { u.1(); undo = nil }.buttonStyle(Quiet()) }
                else { Text(verbatim: Away.on ? "闲置 \(Away.after / 60) 分钟后自动执行" : "手动执行").font(.system(size: 11)).foregroundStyle(.secondary); Spacer(); Button { d.close(); d.setup() } label: { Image(systemName: "gearshape").font(.system(size: 12)).frame(width: 22, height: 22) }.buttonStyle(Plain()).help("设置").accessibilityLabel("设置") }
            }.padding(.horizontal, 2).frame(minHeight: 24)
        }.padding(14).frame(width: 372).modifier(Card()).environment(\.locale, Locale(identifier: "zh-Hans")).onChange(of: d.open) { o in if !o { at = nil; editing = false; says = ""; undo = nil } }
    }
    func say(_ t: String, _ c: Color) -> some View { Text(verbatim: t).font(.system(size: 12)).foregroundStyle(c).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2) }
    func whose(_ w: String) -> String { w == "用户" ? "我" : w }
    func unfold(_ x: Due) { editing = false; at = at == x.id ? nil : x.id }
    func words(_ t: String) -> some View { Text(verbatim: t).font(.system(size: 12.5)).lineSpacing(2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 9).padding(.vertical, 6).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7)) }

    /// One that waits. What goes out stands there in full, unfolded or not: the click is for exactly that.
    func line(_ x: Due) -> some View {
        let why = q.hurdle(x), out = x.send != nil
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 10) {
                Button { unfold(x) } label: { HStack(alignment: .top, spacing: 10) {
                    Group { if x.state == .running { Arrow().fill(amber).frame(width: 12, height: 12) } else if out { Image(systemName: x.send?.group == true ? "bubble.left.and.bubble.right" : "bubble.left").font(.system(size: 13)) } else { Arrow().stroke(lineWidth: 1.2).frame(width: 11.5, height: 11.5) } }.foregroundStyle(.secondary).frame(width: 18, height: 18)
                    VStack(alignment: .leading, spacing: 2) { Text(verbatim: x.title).font(.system(size: 13)).lineLimit(at == x.id ? nil : 2).multilineTextAlignment(.leading); Text(verbatim: whose(x.who) + " · " + (x.state == .running ? "执行中" : why ?? (!x.note.isEmpty ? x.note : x.yes != nil && out ? "已确认" : "待执行"))).font(.system(size: 11)).foregroundStyle(why == Queue.asks ? AnyShapeStyle(amber) : AnyShapeStyle(.secondary)).multilineTextAlignment(.leading) }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle()) }.buttonStyle(.plain)
                if q.stuck(x) { Button("单独执行") { q.alone(x.id) }.buttonStyle(Quiet()).help("不等前序任务") }
                else if out, Level.now == .ask, x.state == .waiting, !(editing && at == x.id) { if x.asks { Button("确认发送") { q.allow(x.id, true) }.buttonStyle(Strong()).help("执行时自动发送") } else { Button("取消确认") { q.allow(x.id, false) }.buttonStyle(Quiet()) } }
            }
            if let f = x.send?.file { Parcel(f: f, open: at == x.id).padding(.leading, 28) }  // it goes out first, so it stands first
            if editing, at == x.id { box(TextField("", text: $draft, axis: .vertical).focused($typing), 320).padding(.leading, 28) } else if let s = x.send, !s.text.isEmpty { words(s.text).padding(.leading, 28) } else if at == x.id, x.goal != x.title { words(x.goal).padding(.leading, 28) }
            if at == x.id { HStack(spacing: 12) {
                if let s = x.send { Text(verbatim: s.group == true ? "微信群" : s.id.lowercased().hasPrefix("wxid_") ? "联系人标识 \(s.id)" : "微信号 \(s.id)").font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(1) }; Spacer()
                if editing { Button("取消") { editing = false }.buttonStyle(Plain()); Button("保存") { let t = draft.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces); if !t.isEmpty || x.send?.file != nil { q.reword(x.id, x.send == nil ? draft.trimmingCharacters(in: .whitespacesAndNewlines) : t) }; editing = false }.buttonStyle(Quiet()) }
                else if x.state == .waiting { Button("编辑") { draft = x.send?.text ?? x.goal; editing = true; d.sheet.wants = true; d.sheet.makeKey(); typing = true }.buttonStyle(Plain()); Button("删除") { if let b = q.remove(x.id) { undo = (x.title, b) }; at = nil }.buttonStyle(Plain()) }
            }.padding(.leading, 28) }
        }.padding(.horizontal, 12).padding(.vertical, 10)
    }
    /// One that is over.
    func past(_ x: Due) -> some View {
        VStack(alignment: .leading, spacing: 7) { HStack(alignment: .top, spacing: 10) {
            Button { unfold(x) } label: { HStack(alignment: .top, spacing: 10) {
                Image(systemName: x.state == .done ? "checkmark.circle.fill" : "exclamationmark.circle.fill").font(.system(size: 13)).foregroundStyle(x.state == .done ? Color.green : .orange).frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 2) { Text(verbatim: x.title + (x.send == nil || at == x.id ? "" : "：" + x.short)).font(.system(size: 13)).lineLimit(x.state == .done ? 1 : 2).multilineTextAlignment(.leading); Text(verbatim: x.result).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(at == x.id ? nil : 2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
                Spacer(minLength: 0); if let e = x.ended { Text(e, format: Calendar.current.isDateInToday(e) ? .dateTime.hour(.twoDigits(amPM: .omitted)).minute() : .dateTime.month(.defaultDigits).day()).font(.system(size: 11)).foregroundStyle(.secondary) }
            }.contentShape(Rectangle()) }.buttonStyle(.plain)
            if x.state == .failed { Button("重试") { q.again(x.id); at = nil }.buttonStyle(Quiet()) } }
            if at == x.id {
                if let s = x.send, let f = s.file { Parcel(f: f, open: false).padding(.leading, 28) }
                if let p = NSImage(contentsOfFile: q.shot(x.id)) { Image(nsImage: p).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.1))).padding(.leading, 28).accessibilityLabel("截图") }
                HStack(spacing: 12) { Spacer(); if x.state == .unsure { Button("重试") { q.again(x.id); at = nil }.buttonStyle(Quiet()) }; Button("删除") { if let b = q.remove(x.id) { undo = (x.title, b) }; at = nil }.buttonStyle(Plain()) }
            }
        }.padding(.horizontal, 12).padding(.vertical, 9)
    }
}

/// The page 「你走开时」 in the settings.
struct Leaving: Rows {
    @ObservedObject var b: Brain; let changed: () -> Void; @Environment(\.colorScheme) var scheme; @State private var word = ""; @State private var note = ""; @State private var good = true; @State private var trying = false; @State private var there = Door.there
    func small(_ t: String) -> some View { Text(verbatim: t).font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
    func flip(_ t: String, _ s: String, _ on: Binding<Bool>) -> some View { Toggle(isOn: on) { VStack(alignment: .leading, spacing: 2) { Text(verbatim: t).font(.system(size: 13)); if !s.isEmpty { small(s) } } }.toggleStyle(Flip()).padding(.horizontal, 12).padding(.vertical, 9) }
    func told(_ f: () -> Void) { f(); changed(); b.objectWillChange.send() }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            group {
                flip("自动执行", "闲置且无语音、视频播放时开始", Binding(get: { Away.on }, set: { v in told { Away.on = v } })); rule
                row("闲置时间") { Pick(names: ["1 分钟", "3 分钟", "10 分钟"], at: Away.waits.firstIndex(of: Away.after) ?? 1) { i in told { Away.after = Away.waits[i] } } }; rule
                flip("桌面图标", "", Binding(get: { Dot.on }, set: { v in told { Dot.on = v } }))
            }
            group {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(verbatim: "锁屏时执行").font(.system(size: 13)).fixedSize(); Spacer(minLength: 12)
                        if there { Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.green); Text(verbatim: "密码已保存").font(.system(size: 12)).foregroundStyle(.secondary); Button("删除") { Vault.put(Door.id, ""); there = false; note = ""; told {} }.buttonStyle(Quiet()) }
                        else { box(SecureField("", text: $word, prompt: Text(verbatim: "开机密码").foregroundColor(.gray)).onSubmit { keep() }, 180); Button("保存") { keep() }.buttonStyle(Try(strong: !word.isEmpty)).disabled(trying) }
                    }
                    if !note.isEmpty { Text(verbatim: note).font(.system(size: 11)).foregroundStyle(good ? Color.green : .orange) }
                    small("执行时自动解锁，完成后重新锁屏。密码仅存于本机钥匙串。")
                }.padding(.horizontal, 12).padding(.vertical, 10)
            }
            Spacer(minLength: 0)
        }
    }
    func keep() { let w = word; trying = true; Task { let no = await Task.detached { Door.keep(w) }.value; trying = false; good = no == nil; note = no ?? "已保存"; if no == nil { word = ""; there = true }; told {} } }
}

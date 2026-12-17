// The settings: which model thinks, what is remembered, the keys to press. Groups of rows, as the Mac's own settings have them.
// Everything is drawn here and not left to the system's controls: those turn grey while another program is in front, and that is always so with our windows.
import AppKit
import SwiftUI

/// A maker's little sign: a letter on a colour, no logos.
struct Badge: View {
    let m: Maker
    static let looks: [String: (String, UInt32)] = ["claude": ("C", 0xD97757), "openai": ("O", 0x202123), "gemini": ("G", 0x3B78E7), "deepseek": ("D", 0x4D6BFE), "qwen": ("千", 0x615CED), "kimi": ("K", 0x16181D), "glm": ("智", 0x2F54EB), "ark": ("豆", 0x1F9D8A), "openrouter": ("R", 0x6467F2)]
    var body: some View {
        let l = Self.looks[m.id], c = l.map { Color(red: Double($0.1 >> 16 & 255) / 255, green: Double($0.1 >> 8 & 255) / 255, blue: Double($0.1 & 255) / 255) } ?? Color(white: 0.45)
        Group { if let l { Text(l.0).font(.system(size: 17, weight: .bold, design: .rounded)) } else { Image(systemName: m.near ? "desktopcomputer" : "server.rack").font(.system(size: 15, weight: .medium)) } }
            .foregroundStyle(.white).frame(width: 36, height: 36).background(c.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.16)))
    }
}
struct Quiet: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 4).background(.primary.opacity(c.isPressed ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle()) } }
/// Strong as long as there is something to find out.
struct Try: ButtonStyle { let strong: Bool; @ViewBuilder func makeBody(configuration c: Configuration) -> some View { if strong { Strong().makeBody(configuration: c) } else { Quiet().makeBody(configuration: c) } } }
struct Plain: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.font(.system(size: 12)).foregroundStyle(.secondary).opacity(c.isPressed ? 0.5 : 1).contentShape(Rectangle()) } }
struct Flip: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { c.isOn.toggle() } } label: {
            HStack(spacing: 10) { c.label; Spacer(minLength: 8); Capsule().fill(c.isOn ? AnyShapeStyle(amber) : AnyShapeStyle(.primary.opacity(0.18))).frame(width: 34, height: 20).overlay(alignment: c.isOn ? .trailing : .leading) { Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5).padding(2) } }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
    }
}
/// One of a few.
struct Pick: View {
    @Environment(\.colorScheme) private var scheme; let names: [String], at: Int, choose: (Int) -> Void
    var body: some View {
        HStack(spacing: 2) { ForEach(Array(names.enumerated()), id: \.offset) { i, n in
            Button { choose(i) } label: { Text(n).font(.system(size: 12, weight: i == at ? .semibold : .regular)).foregroundStyle(i == at ? .primary : .secondary).padding(.horizontal, 8).frame(minWidth: 40).padding(.vertical, 3).background { if i == at { RoundedRectangle(cornerRadius: 6).fill(scheme == .dark ? Color(white: 0.45) : .white).shadow(color: .black.opacity(0.18), radius: 1, y: 0.5) } }.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(i == at ? .isSelected : [])
        } }.padding(2).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
    }
}
/// The words are in simplified Chinese: on a Mac set to the traditional kind the commas would stand in the middle.
struct Hans: ViewModifier { func body(content: Content) -> some View { if #available(macOS 14.0, *) { content.typesettingLanguage(.init(languageCode: .chinese, script: .hanSimplified)) } else { content } } }
struct Cap: View { let s: String; init(_ s: String) { self.s = s }; var body: some View { Text(s).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).padding(.horizontal, 6).frame(minWidth: 22, minHeight: 20).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.1))) } }

/// Any model can be put in here: one of the known makers, or an address of one's own. The button asks it a small question and says what it can do.
struct Settings: Rows {
    enum Page: Equatable { case main, learned, way(String), leaving, box, icons, roads }
    /// `keep` and `up` give away what takes over the fields and what goes back one page; that says no when there is none.
    @ObservedObject var b: Brain; @ObservedObject var t: Talk; let close: () -> Void, leave: () -> Void, keep: (@escaping () -> Void) -> Void, up: (@escaping () -> Bool) -> Void
    @State private var page = Page.main; @State private var high: CGFloat = 400
    @State private var id = ""; @State private var key = ""; @State private var model = ""; @State private var url = ""; @State private var name = ""; @State private var note = ""; @State private var good = true; @State private var trying = false; @State private var names: [String] = []
    /// `byHand`: the model's name is being typed. `renew`: another key instead of the one that is kept. `sure`: the next click deletes.
    @State private var byHand = false; @State private var renew = false; @State private var sure = false; @State private var copied = false; @Environment(\.colorScheme) var scheme
    var m: Maker { b.makers.first { $0.id == b.maker } ?? known[0] }
    var has: Bool { b.holds(m) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) { if page != .main { Button { _ = back() } label: { Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).frame(width: 22, height: 22).background(.primary.opacity(0.07), in: Circle()).contentShape(Circle()) }.buttonStyle(.plain).help("返回").accessibilityLabel("返回") }; Text(verbatim: heading).font(.system(size: 15, weight: .semibold)).lineLimit(1); Spacer(); Button(action: close) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).frame(width: 22, height: 22).background(.primary.opacity(0.07), in: Circle()).contentShape(Circle()) }.buttonStyle(.plain).help("关闭").accessibilityLabel("关闭") }.padding(.leading, 2)
            if page == .leaving { Leaving(b: b) { t.dot.arrange(); t.later.tick() } } else if page == .box { Chest(b: b) } else if page == .icons { Icons(b: b, high: high) { t.survey() } } else if page == .roads { Roads(b: b, high: high) } else if page != .main { Ways(b: b, page: $page, high: high) } else { ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 12) {
            group { who; if m.own { rule; row("名称") { field("例如：公司模型", $name) }; rule; row("接口地址") { field("https://…/v1", $url) } }; rule; which; rule; depth; rule; secret; if m.own { rule; gone } }
            group { level }
            group { memory }
            group { calls; rule; if Press.able { manner; rule; ears; rule }; row("停止") { HStack(spacing: 4) { Cap("Esc"); Cap("Esc") } } }
            group { Button { page = .leaving } label: { row("离开时执行") { Text(verbatim: Away.on ? "闲置 \(Away.after / 60) 分钟" : "手动").font(.system(size: 12)).foregroundStyle(.secondary); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain) }
            group { others }
            if b.seat != nil { group { Button { store(); page = .box } label: { row("盒子") { Text(verbatim: Chest.state(b)).font(.system(size: 12)).foregroundStyle(b.seat?.missing.isEmpty == false && Seat.on ? .orange : .secondary); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain) } }
            HStack(alignment: .bottom, spacing: 14) { Text(privacy).font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading); Button("完成", action: leave).buttonStyle(Quiet()) }.padding(.horizontal, 2)
            }.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { high = min($0, room) } }.frame(maxHeight: room).fixedSize(horizontal: false, vertical: true) }
        }.padding(14).frame(width: 400).environment(\.locale, Locale(identifier: "zh-Hans")).modifier(Hans()).onAppear { load(); keep { store() }; up { back() }; if t.deep { t.deep = false; page = .leaving } }.onDisappear { store() }
    }
    /// What the screen has for the page under its heading; with a model of one's own it was more than that, and the ✕ was cut off.
    var room: CGFloat { (NSScreen.screens.first?.visibleFrame.height ?? 900) - 72 }
    var heading: String { switch page { case .main: return "设置"; case .learned: return "学习内容"; case .way(let n): return n; case .leaving: return "离开时执行"; case .box: return "盒子"; case .icons: return "图标"; case .roads: return "按钮" } }
    func back() -> Bool { switch page { case .main: return false; case .learned, .leaving, .box, .icons: page = .main; case .way, .roads: page = .learned }; return true }
    /// The maker, how it stands with it, and the button that finds out.
    var who: some View {
        HStack(spacing: 10) {
            Badge(m: m)
            VStack(alignment: .leading, spacing: 2) {
                Menu {
                    ForEach(known) { k in Button { go(k.id) } label: { if k.id == m.id { Label(k.name, systemImage: "checkmark") } else { Text(k.name) } } }; Divider()
                    ForEach(b.own) { k in Button(k.name.isEmpty ? "未命名" : k.name) { go(k.id) } }; Button("添加自定义模型…") { store(); b.add(); load() }
                } label: { HStack(spacing: 4) { Text(m.name.isEmpty ? "自定义模型" : m.name).font(.system(size: 14, weight: .semibold)); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("更换模型")
                HStack(alignment: .firstTextBaseline, spacing: 5) { Circle().fill(lamp).frame(width: 6, height: 6).offset(y: -1.5); Text(state).font(.system(size: 11)).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button { attempt() } label: { ZStack { Text("测试").opacity(trying ? 0 : 1); if trying { ProgressView().controlSize(.small).scaleEffect(0.7).frame(height: 12) } } }.disabled(trying).buttonStyle(Try(strong: note.isEmpty || !good || !key.isEmpty)).help("保存并测试连接")
        }.padding(12)
    }
    var lamp: Color { trying ? .secondary : note.isEmpty ? (b.ready ? .secondary : .orange) : good ? .green : .orange }
    var state: String {
        if trying { return "测试中…" }; if !note.isEmpty { return good ? note.replacingOccurrences(of: "可用：", with: "可用 · ").replacingOccurrences(of: "，", with: " · ") : note }
        if b.ready { return "待测试" }; return m.own && url.isEmpty ? "请填写接口地址和型号" : model.isEmpty ? "请选择型号" : "请填写 API 密钥"
    }
    var which: some View {
        row("型号") {
            if names.isEmpty || byHand { field("输入型号", $model).onSubmit { note = ""; store() }; if !names.isEmpty { Button { byHand = false; store() } label: { Image(systemName: "list.bullet").font(.system(size: 11)) }.buttonStyle(Plain()).help("从列表选择") } } else {
                Menu { ForEach(names, id: \.self) { n in Button { model = n; note = ""; store() } label: { let s = hints[n].map { n + "　" + $0 } ?? n; if n == model { Label(s, systemImage: "checkmark") } else { Text(s) } } }; Divider(); Button("手动输入…") { byHand = true } }
                label: { HStack(spacing: 6) { if let h = hints[model] { Text(h).font(.system(size: 12)).foregroundStyle(.secondary) }; Text(model.isEmpty ? "选择" : model).font(.system(size: 13)).lineLimit(1).truncationMode(.middle); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
    }
    @ViewBuilder var depth: some View {
        let n = model.trimmingCharacters(in: .whitespacesAndNewlines), d = Depth.of(m, n)
        row("思考") {
            Pick(names: Depth.names(m, n), at: d) { x in guard x != d, store() else { return }; Depth.put(m, n, x); note = ""; b.fresh(); b.chosen(); b.objectWillChange.send() }.disabled(n.isEmpty).opacity(n.isEmpty ? 0.5 : 1)
        }
    }
    var secret: some View {
        row("API 密钥") {
            if has && !renew { Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.green); Text(verbatim: Vault.has(m.id) ? "已保存" : "已存于盒子").font(.system(size: 12)).foregroundStyle(.secondary); Button("更换") { renew = true }.buttonStyle(Quiet()) } else {
                box(SecureField("", text: $key, prompt: Text(verbatim: m.keyless ? "可留空" : "粘贴密钥").foregroundColor(.gray)).onSubmit { attempt() })
                if !m.keys.isEmpty, let u = URL(string: m.keys) { Button { NSWorkspace.shared.open(u) } label: { HStack(spacing: 2) { Text("获取"); Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .semibold)) } }.buttonStyle(Quiet()).help("打开 \(m.name) 密钥页面") }
                if renew { Button("取消") { renew = false; key = "" }.buttonStyle(Plain()) }
            }
        }
    }
    var gone: some View { HStack { Spacer(); Button { if sure { b.drop(m.id); load() } else { sure = true } } label: { Text(verbatim: sure ? "再次点击确认删除" : "删除模型").contentShape(Rectangle()) }.buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.red); Spacer() }.frame(minHeight: 34) }
    /// How much it may do without asking.
    var level: some View {
        let l = Level.now, free = l == .free
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) { Text("权限").font(.system(size: 13)).fixedSize(); Spacer(minLength: 12); Pick(names: Level.allCases.map(\.name), at: Level.allCases.firstIndex(of: l)!) { Level.now = Level.allCases[$0]; b.seat?.set(); b.objectWillChange.send() } }
            HStack(alignment: .firstTextBaseline, spacing: 4) { if free { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9)) }; Text(verbatim: l.means).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true) }.foregroundStyle(free ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }.padding(.horizontal, 12).padding(.vertical, 9)
    }
    /// The keys that call it. A click, then the new ones are pressed (Hot.swift).
    var calls: some View {
        let h = Hot.now
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("快捷键").font(.system(size: 13)).fixedSize(); Spacer(minLength: 12)
                if t.taking {
                    Text(verbatim: t.held.isEmpty ? "请按键" : t.held + "…").font(.system(size: 12, weight: .medium)).foregroundStyle(amber).padding(.horizontal, 10).frame(minWidth: 116, minHeight: 24).background(amber.opacity(0.1), in: RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(amber.opacity(0.75), lineWidth: 1.5))
                    if h != .usual { Button("默认") { t.take(.usual) }.buttonStyle(Quiet()).padding(.leading, 4) }
                    Button("取消") { t.taking = false; t.keys = "" }.buttonStyle(Plain()).padding(.leading, 4)
                } else { Button { t.choose() } label: { HStack(spacing: 4) { ForEach(Array(h.caps.enumerated()), id: \.offset) { Cap($1) } }.contentShape(Rectangle()) }.buttonStyle(.plain).help("更改快捷键").accessibilityLabel("快捷键 \(h.text)，更改"); Button("更改") { t.choose() }.buttonStyle(Quiet()).padding(.leading, 4) }
            }
            Text(verbatim: !t.keys.isEmpty ? t.keys : t.taking ? "支持组合键，或单独的 ⌘、⌥、⌃" : Press.speaks ? Press.Way.now.means : "按下打开输入框").font(.system(size: 11)).foregroundStyle(t.keys.isEmpty ? AnyShapeStyle(.secondary) : t.amiss ? AnyShapeStyle(.orange) : AnyShapeStyle(.green)).fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 12).padding(.vertical, 9)
    }
    /// The other agents on this Mac that can use the box, and the line that any further one needs.
    var others: some View {
        let who = FileManager.default.contents(atPath: met).flatMap(object)?["agents"] as? [String] ?? []
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) { Text(verbatim: "已连接的 AI").font(.system(size: 13)).fixedSize(); Spacer(minLength: 12); Button(copied ? "已复制" : "复制 MCP 命令") { let p = NSPasteboard.general; p.clearContents(); p.setString(home + "/Contents/MacOS/KVMBox mcp", forType: .string); copied = true }.buttonStyle(Quiet()) }
            Text(verbatim: (who.isEmpty ? "" : who.joined(separator: "、") + "。") + "其他 AI 可通过 MCP 命令接入").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 12).padding(.vertical, 9)
    }
    /// What happens then, and how they are pressed.
    @ViewBuilder var manner: some View {
        Toggle(isOn: Binding(get: { Press.speaks }, set: { Press.speaks = $0; t.name(); b.objectWillChange.send() })) { Text(verbatim: "唤起即语音输入").font(.system(size: 13)) }.toggleStyle(Flip()).padding(.horizontal, 12).padding(.vertical, 9)
        rule; HStack(spacing: 8) { Text("触发方式").font(.system(size: 13)).fixedSize(); Spacer(minLength: 12); Pick(names: Press.Way.allCases.map(\.name), at: Press.Way.now.rawValue) { Press.Way.now = Press.Way(rawValue: $0)!; b.objectWillChange.send() } }.padding(.horizontal, 12).padding(.vertical, 9)
    }
    /// Who makes out what is said (Cloud.swift).
    var ears: some View {
        let k = Cloud.kind, no = !Cloud.on ? "" : !Cloud.able(b) ? "请先选择千问并填写密钥，目前在本机识别" : Cloud.trouble, bare = !no.isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) { Text("听写").font(.system(size: 13)).fixedSize(); Spacer(minLength: 12); Pick(names: Cloud.Kind.allCases.map(\.name), at: Cloud.Kind.allCases.firstIndex(of: k)!) { Cloud.kind = Cloud.Kind.allCases[$0]; b.objectWillChange.send(); Cloud.check(b, t.line) { b.objectWillChange.send() } } }
            Text(verbatim: bare ? no : k.means).font(.system(size: 11)).foregroundStyle(bare ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)).fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 12).padding(.vertical, 9)
    }
    @ViewBuilder var memory: some View {
        Toggle(isOn: Binding(get: { Book.on }, set: { Book.on = $0; b.seat?.set(); b.objectWillChange.send() })) { VStack(alignment: .leading, spacing: 2) { Text("自动学习").font(.system(size: 13)); Text("记录操作方法和使用习惯").font(.system(size: 11)).foregroundStyle(.secondary) } }.toggleStyle(Flip()).padding(.horizontal, 12).padding(.vertical, 9)
        rule; Button { store(); page = .learned } label: { HStack { Text(verbatim: learned).font(.system(size: 13)); Spacer(); Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary) }.padding(.horizontal, 12).frame(minHeight: 38).contentShape(Rectangle()) }.buttonStyle(.plain)
        if b.seat?.known == true { rule; Button { store(); page = .icons } label: { row("图标") { if let n = b.seat?.about["icons"] as? Int, n > 0 { Text(verbatim: "\(n) 个").font(.system(size: 12)).foregroundStyle(.secondary) }; Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain) }
    }
    var learned: String { let a = b.book.all().count, k = b.book.known().count, r = b.seat?.about["roads"] as? Int ?? 0; return [a > 0 ? "\(a) 个方法" : "", k > 0 ? "\(k) 条记忆" : "", r > 0 ? "\(r) 个按钮" : ""].filter { !$0.isEmpty }.joined(separator: "，") + (a + k + r == 0 ? "学习内容" : "") }
    var privacy: String { m.near ? "模型在本机或局域网运行，数据不会外传。" : "对话、屏幕内容\(Book.on ? "和相关记忆" : "")会发送至\(m.name.isEmpty ? "此接口" : (m.name.first!.isASCII ? " " : "") + m.name)。密钥\(b.boxed ? "加密存于盒子" : "仅存于本机")，语音\(Cloud.on ? "发送至阿里云识别" : Cloud.kind == .type ? "由你的输入法处理" : "在本机识别")。" }

    // ---- what they do ----
    func go(_ id: String) { store(); b.use(id); load() }
    func load() {
        let x = m; id = x.id; key = ""; note = ""; byHand = false; renew = false; sure = false; model = b.model; url = x.url; name = x.name; names = x.own ? [] : x.models; guard !x.url.isEmpty, x.keyless || b.holds(x) else { return }
        Task { let n = await b.names(x); if m.id == x.id, !n.isEmpty { names = x.own ? n : x.models + n.filter { !x.models.contains($0) } } }
    }
    /// What stands in the fields counts as soon as one leaves them.
    @discardableResult func store() -> Bool {
        if id != m.id { return false }; let k = key.trimmingCharacters(in: .whitespacesAndNewlines), n = model.trimmingCharacters(in: .whitespacesAndNewlines); var x = m; if !k.isEmpty { guard Vault.put(x.id, k) else { note = "保存失败"; good = false; return false }; if Seat.on, let s = b.seat { let i = x.id; Task { await s.put(i, k) } }; key = ""; renew = false }
        if x.own { let (u, w) = tidy(url); if u != x.url { x.way = w ?? .chat; x.url = u }; x.models = n.isEmpty ? [] : [n]; x.name = name.isEmpty ? n : name; if x != m { b.change(x) } }; if n != b.model { b.use(x.id, n) }; return true
    }
    func attempt() {
        guard store() else { return }; let x = m, n = b.model; trying = true; note = ""; Learned().keep(x, n)
        Task { let r = await b.tried(x, n); trying = false; guard m.id == x.id else { return }; note = r.says; good = r.good; if r.good, x.own, r.maker != x { b.change(r.maker); url = r.maker.url }; let l = await b.names(r.maker); if m.id == x.id, !l.isEmpty { names = x.own ? l : x.models + l.filter { !x.models.contains($0) } } }
    }
}

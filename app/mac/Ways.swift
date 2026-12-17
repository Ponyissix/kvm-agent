// What the assistant has learned, to be looked at, changed and thrown away right in the settings: a list, and a page for every way. Nobody is sent to a folder for it.
// Underneath they stay plain files (Skills.swift). Nothing is gone at once: what was deleted can be taken back as long as the settings are open.
import SwiftUI

/// The pieces all pages of the settings are made of.
protocol Rows: View { var scheme: ColorScheme { get } }
extension Rows {
    func group<V: View>(@ViewBuilder _ v: () -> V) -> some View { let s = RoundedRectangle(cornerRadius: 11, style: .continuous); return VStack(spacing: 0) { v() }.background(.white.opacity(scheme == .dark ? 0.06 : 0.66)).clipShape(s).overlay(s.strokeBorder(.primary.opacity(0.07))) }
    func row<V: View>(_ l: String, @ViewBuilder _ v: () -> V) -> some View { HStack(spacing: 8) { Text(l).font(.system(size: 13)).fixedSize(); Spacer(minLength: 12); v() }.padding(.horizontal, 12).frame(minHeight: 38) }
    var rule: some View { Rectangle().fill(.primary.opacity(0.07)).frame(height: 1).padding(.leading, 12).padding(.trailing, 1) }
    func box<V: View>(_ v: V, _ wide: CGFloat = 264) -> some View { let s = RoundedRectangle(cornerRadius: 6); return v.textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 8).padding(.vertical, 4).frame(maxWidth: wide).background(scheme == .dark ? Color.black.opacity(0.22) : .white, in: s).overlay(s.strokeBorder(.primary.opacity(0.13))) }
    func field(_ hint: String, _ t: Binding<String>, _ wide: CGFloat = 264) -> some View { box(TextField("", text: t, prompt: Text(verbatim: hint).foregroundColor(.gray), axis: wide > 264 ? .vertical : .horizontal), wide) }
}

/// One line of a way. Only its words can be changed here; what kind of step it is stays, and so does what hangs on it.
struct Piece: Identifiable {
    enum Kind { case step, note, other }
    let id: Int, kind: Kind, head: String, tail: String; var text: String
    init(_ i: Int, _ l: String) {
        let t = l.trimmingCharacters(in: .whitespaces); id = i
        if !Skill.steps(t).isEmpty, let k = t.firstIndex(of: " ") { let r = t[k...].trimmingCharacters(in: .whitespaces), o = r.range(of: " | ")?.lowerBound ?? r.endIndex; kind = .step; head = String(t[..<k]); text = String(r[..<o]); tail = String(r[o...]) }
        else if t.hasPrefix("- ") { kind = .note; head = ""; tail = ""; text = String(t.dropFirst(2)) } else { kind = .other; head = ""; tail = ""; text = l }
    }
    var line: String { let t = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces); return kind == .step ? "\(head) \(t)\(tail)" : kind == .note ? "- " + t : text }
    var word: String { (Talk.words[head.lowercased()] ?? head).trimmingCharacters(in: CharacterSet(charactersIn: " ：")) }
    /// It waits for the person's yes before this one.
    var asks: Bool { tail.components(separatedBy: "|").contains { $0.trimmingCharacters(in: .whitespaces) == "ok" } }
    /// The way one would say it, the blanks in colour.
    var shown: Text {
        var t = text; if head.lowercased() == "key", t.range(of: "^[A-Za-z0-9+]+$", options: .regularExpression) != nil { t = t.split(separator: "+").map { ["cmd": "⌘", "command": "⌘", "shift": "⇧", "ctrl": "⌃", "control": "⌃", "alt": "⌥", "option": "⌥", "enter": "回车", "return": "回车", "esc": "Esc", "space": "空格", "tab": "Tab"][$0.lowercased()] ?? ($0.count == 1 ? $0.uppercased() : String($0)) }.joined(separator: " ") } else if ["fill", "chat"].contains(head.lowercased()) { t = t.replacingOccurrences(of: " = ", with: "：") }
        var o = Text(verbatim: ""), rest = t[...]; while let r = rest.range(of: "〈[^〉]*〉", options: .regularExpression) { o = o + Text(verbatim: String(rest[..<r.lowerBound])) + Text(verbatim: String(rest[r])).foregroundColor(amber); rest = rest[r.upperBound...] }; return o + Text(verbatim: String(rest))
    }
}

struct Ways: Rows {
    @ObservedObject var b: Brain; @Binding var page: Settings.Page; let high: CGFloat; @Environment(\.colorScheme) var scheme
    /// `was`: the fact that is being reworded. `undo`: what was deleted last, and how it comes back.
    @State private var more = ""; @State private var was: String?; @State private var draft = ""; @State private var say = ""; @State private var undo: (what: String, back: () -> Void)?; @State private var editing = false; @State private var pieces: [Piece] = []; @State private var about = ""; @FocusState private var typing: Bool
    var book: Book { b.book }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 12) { if case .way(let n) = page { if let s = book.all().first(where: { $0.name == n }) { way(s) } } else { list } }.padding(.top, 2).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: high - 40).fixedSize(horizontal: false, vertical: true)
            if !say.isEmpty { Text(verbatim: say).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2) }
            if case .way(let n) = page { foot(n) } else if let u = undo { HStack(spacing: 8) { Text(verbatim: "已删除「\(u.what)」").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1); Spacer(); Button("撤销") { u.back(); undo = nil; changed() }.buttonStyle(Quiet()) }.padding(.horizontal, 2) }
        }.onChange(of: page) { _ in editing = false; say = ""; was = nil }
    }
    /// What it knows goes along with the next question already, not only with the next conversation.
    func changed() { say = ""; if !b.msgs.isEmpty, !b.onJob { b.wise = book.head() }; b.seat?.push(); b.objectWillChange.send() }
    func title(_ t: String) -> some View { Text(verbatim: t).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).padding(.leading, 12).padding(.bottom, -6) }
    func icon(_ n: String, _ help: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: n).font(.system(size: 11)).frame(width: 22, height: 22) }.buttonStyle(Plain()).help(help).accessibilityLabel(help) }

    // ---- the list ----
    @ViewBuilder var list: some View {
        let W = book.all().sorted { (book.marks[$0.name]?.last ?? 0) > (book.marks[$1.name]?.last ?? 0) }, F = book.known()
        if b.seat?.known == true, b.seat?.about["roads"] != nil { group { Button { page = .roads } label: { row("按钮") { if let n = b.seat?.about["roads"] as? Int, n > 0 { Text(verbatim: "\(n) 个").font(.system(size: 12)).foregroundStyle(.secondary) }; Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain) } }
        title("方法")
        group {
            if W.isEmpty { Text(verbatim: "暂无").font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(12) }
            ForEach(Array(W.enumerated()), id: \.element.name) { i, s in
                if i > 0 { rule }
                Button { page = .way(s.name) } label: { HStack(spacing: 8) { VStack(alignment: .leading, spacing: 2) { Text(verbatim: s.name).font(.system(size: 13)).lineLimit(1); Text(verbatim: s.about).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }; Spacer(minLength: 4); if let m = book.marks[s.name], m.used > 0 { Text(verbatim: "\(m.used) 次").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize() }; Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary) }.padding(.horizontal, 12).padding(.vertical, 8).contentShape(Rectangle()) }.buttonStyle(.plain)
            }
        }
        title("记忆")
        group {
            ForEach(F, id: \.self) { f in
                HStack(spacing: 6) {
                    if was == f { field("", $draft, 400).focused($typing).onSubmit { reword(f) }; Button("保存") { reword(f) }.buttonStyle(Quiet()) } else {
                        Text(verbatim: f).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        icon("pencil", "编辑") { draft = f; was = f; typing = true }; icon("trash", "删除") { if let i = book.strike(f) { undo = (f, { book.restore(f, at: i) }); changed() } }
                    }
                }.padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 6).frame(minHeight: 38); rule
            }
            HStack(spacing: 6) { field("添加，例如：默认使用必应搜索", $more, 400).onSubmit { add() }; if !more.isEmpty { Button("添加") { add() }.buttonStyle(Quiet()) } }.padding(.horizontal, 12).padding(.vertical, 7)
        }
    }
    static let no = "最多 160 字，不可包含密码、密钥或证件号"
    func add() { let t = more.trimmingCharacters(in: .whitespacesAndNewlines); if t.isEmpty { return }; if book.note(t) { more = ""; changed() } else { say = Self.no } }
    func reword(_ f: String) { if book.reword(f, draft) { was = nil; changed() } else { say = Self.no } }

    // ---- one way ----
    @ViewBuilder func way(_ s: Skill) -> some View {
        let P = editing ? pieces : Self.cut(s.body), S = P.filter { $0.kind == .step }, N = P.filter { $0.kind == .note }, num = Dictionary(uniqueKeysWithValues: S.enumerated().map { ($1.id, $0 + 1) })
        title("适用场景"); group { if editing { field("", $about, 400).padding(10) } else { Text(verbatim: s.about).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(12) } }
        title("步骤")
        group { ForEach(S) { p in
            if num[p.id] != 1 { rule }
            HStack(spacing: 8) {
                Text(verbatim: "\(num[p.id] ?? 0)").font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.secondary).frame(width: 16, alignment: .trailing); Text(verbatim: p.word).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize()
                if editing { field("", text(p.id), 400) } else { p.shown.font(.system(size: 13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
                if p.asks, Level.now == .ask { Text(verbatim: "需确认").font(.system(size: 11, weight: .medium)).foregroundStyle(amber).padding(.horizontal, 6).padding(.vertical, 2).background(amber.opacity(0.14), in: Capsule()).fixedSize() }
                if editing { icon("trash", "删除步骤") { pieces.removeAll { $0.id == p.id } } }
            }.padding(.leading, 8).padding(.trailing, 10).padding(.vertical, editing ? 4 : 7)
        }.padding(.vertical, 1) }
        if !N.isEmpty {
            title("注意"); group { VStack(alignment: .leading, spacing: 7) { ForEach(N) { p in
                HStack(alignment: .firstTextBaseline, spacing: 6) { if editing { field("", text(p.id), 400); icon("trash", "删除") { pieces.removeAll { $0.id == p.id } } } else { Text(verbatim: "·").foregroundStyle(.secondary); Text(verbatim: p.text).foregroundStyle(.secondary).lineSpacing(2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) } }.font(.system(size: 12))
            } }.frame(maxWidth: .infinity, alignment: .leading).padding(12) }
        }
    }
    static func cut(_ body: String) -> [Piece] { body.components(separatedBy: "\n").enumerated().map { Piece($0, $1) } }
    func text(_ id: Int) -> Binding<String> { Binding(get: { pieces.first { $0.id == id }?.text ?? "" }, set: { v in if let i = pieces.firstIndex(where: { $0.id == id }) { pieces[i].text = v } }) }
    func foot(_ n: String) -> some View {
        HStack(spacing: 8) {
            let m = book.marks[n]; Text(verbatim: m.map { $0.used > 0 ? "使用 \($0.used) 次，成功 \($0.well) 次" : "尚未使用" } ?? "").font(.system(size: 11)).foregroundStyle(.secondary); Spacer()
            if editing { Button("取消") { editing = false; say = "" }.buttonStyle(Quiet()); Button("保存") { save(n) }.buttonStyle(Strong()) } else {
                Button { if let back = book.remove(n) { undo = (n, back); page = .learned; changed() } } label: { Text(verbatim: "删除").foregroundColor(.red) }.buttonStyle(Quiet())
                Button("编辑") { if let s = book.all().first(where: { $0.name == n }) { pieces = Self.cut(s.body); about = s.about; editing = true } }.buttonStyle(Quiet())
            }
        }.padding(.horizontal, 2)
    }
    func save(_ n: String) {
        let notes = pieces.contains { $0.kind == .note }, l = pieces.filter { notes || $0.text.trimmingCharacters(in: .whitespaces) != "注意：" }.map(\.line)
        if pieces.contains(where: { $0.kind == .step && $0.text.trimmingCharacters(in: .whitespaces).isEmpty }) { say = "步骤不能为空"; return }
        if let why = book.edit(Skill(n, about.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces), l.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))) { say = why; return }; editing = false; changed()
    }
}

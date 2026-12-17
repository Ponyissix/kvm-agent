// The buttons the box knows the way to (box/src/atlas.py): a list for every program, right in the settings. One can be deleted and taken back. A name cannot be changed: it is what stands on the button.
import AppKit
import SwiftUI

struct Road: Identifiable, Equatable {
    let id: String, app: String, act: String, name: String, n: Int
    init?(_ j: J) { guard let i = j["id"] as? String, let a = j["app"] as? String, let w = j["name"] as? String, !w.isEmpty else { return nil }; id = i; app = a; name = w; act = j["act"] as? String ?? "click"; n = j["n"] as? Int ?? 1 }
    var shown: String { act == "key" ? name.split(separator: "+").map { ["cmd": "⌘", "command": "⌘", "shift": "⇧", "ctrl": "⌃", "control": "⌃", "alt": "⌥", "option": "⌥", "enter": "回车", "return": "回车", "esc": "Esc", "space": "空格", "tab": "Tab"][$0.lowercased()] ?? ($0.count == 1 ? $0.uppercased() : String($0)) }.joined(separator: " ") : name }
}

struct Roads: Rows {
    @ObservedObject var b: Brain; let high: CGFloat; @Environment(\.colorScheme) var scheme
    @State private var all: [Road]?; @State private var say = ""; @State private var undo: Road?
    var apps: [String] { var o: [String] = []; for i in all ?? [] where !o.contains(i.app) { o.append(i.app) }; return o }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "用过的按钮会记住在哪一步之后出现，下次直接走到。只记按钮名称，不记位置和画面").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
            ScrollView(showsIndicators: false) { LazyVStack(alignment: .leading, spacing: 12) {
                if all == nil || all?.isEmpty == true { group { Text(verbatim: all == nil ? "盒子未连接" : "暂无").font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(12) } }
                ForEach(apps, id: \.self) { a in
                    let L = (all ?? []).filter { $0.app == a }
                    Text(verbatim: a).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).padding(.leading, 12).padding(.bottom, -6)
                    group { LazyVStack(spacing: 0) { ForEach(L) { i in if i != L.first { rule }; line(i) } } }
                }
            }.padding(.top, 2).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: high - 80).fixedSize(horizontal: false, vertical: true)
            if !say.isEmpty { Text(verbatim: say).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2) }
            if let u = undo { HStack(spacing: 8) { Text(verbatim: "已删除「\(u.shown)」").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1); Spacer(); Button("撤销") { Task { if await b.seat?.road(u.id, back: true) == true { undo = nil; say = ""; await load() } else { say = "撤销失败，请重试" } } }.buttonStyle(Quiet()) }.padding(.horizontal, 2) }
        }.task { await load() }
    }
    func line(_ i: Road) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: i.shown).font(.system(size: 13)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading); Text(verbatim: "\(i.n) 次").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
            Button { Task { if await b.seat?.road(i.id) == true { undo = i; say = ""; await load() } else { say = "删除失败，请重试" } } } label: { Image(systemName: "trash").font(.system(size: 11)).frame(width: 22, height: 22) }.buttonStyle(Plain()).help("删除").accessibilityLabel("删除")
        }.padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 6).frame(minHeight: 34)
    }
    func load() async { all = await b.seat?.roads() }
}

extension Seat {
    // ---- the buttons the box knows the way to ----
    func roads() async -> [Road]? { (await line.mind("roads") as? J).flatMap { $0["roads"] as? [J] }?.compactMap(Road.init) }
    func road(_ id: String, back: Bool = false) async -> Bool { (await line.mind("road", ["id": id, "back": back] as J) as? J)?["ok"] as? Bool == true }
}

// The icons the box knows again (box/src/icons.py): a list for every program, right in the settings. A name can be changed, an icon deleted and taken back.
// 「认一下」 learns those of the window in front from one picture: our own window goes first, nothing is clicked, and what came of it stands in the chip.
import AppKit
import SwiftUI

struct Known: Identifiable, Equatable {
    let id: String, app: String, names: [String], look: String, risky: Bool
    init?(_ j: J) { guard let i = j["id"] as? String, let a = j["app"] as? String, let n = j["names"] as? [String], !n.isEmpty else { return nil }; id = i; app = a; names = n; look = j["look"] as? String ?? ""; risky = j["risky"] as? Bool ?? false }
    /// 28 x 28 dots of grey, as the box keeps it.
    var image: NSImage? {
        guard let d = Data(base64Encoded: look), d.count == 784, let p = CGDataProvider(data: d as CFData), let c = CGImage(width: 28, height: 28, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 28, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: c, size: NSSize(width: 28, height: 28))
    }
}

struct Icons: Rows {
    @ObservedObject var b: Brain; let high: CGFloat, learn: () -> Void; @Environment(\.colorScheme) var scheme
    @State private var all: [Known]?; @State private var asked = false; @State private var was: String?; @State private var draft = ""; @State private var say = ""; @State private var undo: Known?; @FocusState private var typing: Bool
    var apps: [String] { var o: [String] = []; for i in all ?? [] where !o.contains(i.app) { o.append(i.app) }; return o }
    var body: some View {
        let target = front()?.localizedName ?? ""
        VStack(alignment: .leading, spacing: 10) {
            if b.seat?.ready == true { group { HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) { Text(verbatim: target.isEmpty ? "识别当前软件的图标" : "识别「\(target)」的图标").font(.system(size: 13)).lineLimit(1); Text(verbatim: "仅识别当前画面，不点击。截图会发送至\(b.of.name)").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                Spacer(minLength: 8); Button(b.survey == nil ? "开始" : "识别中") { learn() }.buttonStyle(Quiet()).disabled(b.survey != nil || target.isEmpty)
            }.padding(.horizontal, 12).padding(.vertical, 9) } }
            ScrollView(showsIndicators: false) { VStack(alignment: .leading, spacing: 12) {
                if let l = all, l.isEmpty { group { Text(verbatim: "暂无").font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(12) } }
                if all == nil, asked { group { Text(verbatim: b.seat?.there == true ? "盒子无响应，请稍后重试" : "盒子未连接").font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(12) } }
                ForEach(apps, id: \.self) { a in
                    let L = (all ?? []).filter { $0.app == a }
                    Text(verbatim: a).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).padding(.leading, 12).padding(.bottom, -6)
                    group { LazyVStack(spacing: 0) { ForEach(L) { i in if i != L.first { rule }; line(i) } } }
                }
            }.padding(.top, 2).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: high - 100).fixedSize(horizontal: false, vertical: true)
            if !say.isEmpty { Text(verbatim: say).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2) }
            if let u = undo { HStack(spacing: 8) { Text(verbatim: "已删除「\(u.names[0])」").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1); Spacer(); Button("撤销") { Task { if await b.seat?.icon(u.id, back: true) == true { undo = nil; await load() } else { say = "撤销失败，请重试" } } }.buttonStyle(Quiet()) }.padding(.horizontal, 2) }
        }.task(id: b.survey == nil) { await load() }
    }
    func line(_ i: Known) -> some View {
        HStack(spacing: 10) {
            Group { if let m = i.image { Image(nsImage: m).resizable().interpolation(.high) } else { Color.gray.opacity(0.2) } }.frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.1)))
            if was == i.id { field("", $draft, 400).focused($typing).onSubmit { rename(i) }; Button("保存") { rename(i) }.buttonStyle(Quiet()) } else {
                VStack(alignment: .leading, spacing: 2) { Text(verbatim: i.names[0]).font(.system(size: 13)).lineLimit(1); if i.names.count > 1 { Text(verbatim: "也叫：" + i.names.dropFirst().joined(separator: "、")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) } }.frame(maxWidth: .infinity, alignment: .leading)
                if i.risky, Level.now == .ask { Text(verbatim: "需确认").font(.system(size: 11, weight: .medium)).foregroundStyle(amber).padding(.horizontal, 6).padding(.vertical, 2).background(amber.opacity(0.14), in: Capsule()).fixedSize() }
                tool("pencil", "改名") { draft = i.names[0]; was = i.id; typing = true }; tool("trash", "删除") { Task { if await b.seat?.icon(i.id) == true { undo = i; say = ""; await load() } else { say = "删除失败，请重试" } } }
            }
        }.padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 6)
    }
    func tool(_ n: String, _ help: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: n).font(.system(size: 11)).frame(width: 22, height: 22) }.buttonStyle(Plain()).help(help).accessibilityLabel(help) }
    func rename(_ i: Known) { Task { if let no = await b.seat?.rename(i.id, draft) { say = no } else { was = nil; say = ""; await load() } } }
    func load() async { all = await b.seat?.icons(); asked = true }
}

extension Brain {
    /// Nil: it has begun. Else why not. Never `await seat?.survey() ?? "盒子未连接"`: nil is the good answer there, and ?? made the bad one of it every time.
    func beginSurvey() async -> String? { guard let s = seat, s.there else { return "盒子未连接" }; return await s.survey() }
    /// What the menu says about it, and whether it can be clicked. Nil: there is nothing to offer.
    func surveyItem(_ app: String) -> (title: String, on: Bool)? { if let s = survey { return (s.isEmpty ? "正在识别图标" : s, false) }; return seat?.ready != true || app.isEmpty ? nil : ("识别「\(app)」的图标", !busy) }
}

extension Seat {
    // ---- the icons the box knows again ----
    func icons() async -> [Known]? { (await line.mind("icons") as? J).flatMap { $0["icons"] as? [J] }?.compactMap(Known.init) }
    func icon(_ id: String, back: Bool = false) async -> Bool { (await line.mind("icon", ["id": id, "back": back] as J) as? J)?["ok"] as? Bool == true }
    /// Nil when it is done, else why not.
    func rename(_ id: String, _ name: String) async -> String? { guard let r = await line.mind("icon", ["id": id, "name": name]) as? J, let w = r["why"] as? String else { return "保存失败，请重试" }; return w.isEmpty ? nil : w }
    /// Nil: the picture is taken and it has begun. Else why not.
    func survey() async -> String? { guard ready, let r = await line.mind("survey", wait: 20) as? J else { return "盒子无响应，请重试" }; return r["app"] == nil ? r["why"] as? String ?? "识别失败，请重试" : nil }
    func surveyed(_ e: J) {
        let app = e["app"] as? String ?? ""
        if e["end"] as? Bool == true {
            brain.survey = nil; let n = e["kept"] as? Int ?? 0, cost = e["cost"] as? String ?? ""
            if let w = e["why"] as? String { brain.learnt?("识别失败：\(w)", true) } else if e["stopped"] as? Bool == true { brain.learnt?("已停止识别", false) } else { brain.learnt?(n == 0 ? "未识别到可用图标" : "已记住 \(app) \(n) 个图标" + (cost.isEmpty ? "" : "，\(cost)"), n == 0) }
        } else if brain.survey != nil { let a = e["all"] as? Int ?? 0; brain.survey = a == 0 ? "正在识别 \(app) 图标" : "正在识别图标 \(e["done"] as? Int ?? 0)/\(a)" }
    }
}

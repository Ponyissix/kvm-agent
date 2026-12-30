// What waits until the person is away: things that need the keyboard and the mouse while they are using them. One list for this computer, whoever put something on it: any agent that speaks MCP, the person
// themselves. It is kept in a file, so it outlives the agent that asked, and a restart. When it is done and by what rules: Away.swift. What it looks like: Dot.swift.
// The same thing to the same person stands here once, and goes out once: whatever way it has gone out, it is off the list then (Sent.swift).
// What goes out to somebody needs the person's yes beforehand, for exactly these words to exactly this person. Change one letter and the yes is gone.
import AppKit

struct Due: Identifiable, Codable, Equatable {
    /// unsure: it was cut off when the message may have gone out already. Never done again by itself.
    enum State: String, Codable { case waiting, running, done, failed, unsure }
    /// A file as it was when the person looked at it. Saved anew since then it is another one.
    struct File: Codable, Equatable {
        let path: String, size: Int, time: Double
        init?(_ p: String) { let q = (p as NSString).expandingTildeInPath, f = URL(fileURLWithPath: q).resolvingSymlinksInPath().path; guard q.hasPrefix("/"), let a = try? FileManager.default.attributesOfItem(atPath: f), a[.type] as? FileAttributeType == .typeRegular, let n = a[.size] as? Int, n > 0, FileManager.default.isReadableFile(atPath: f) else { return nil }; path = q; size = n; time = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0 }
        var name: String { (path as NSString).lastPathComponent }; var big: String { ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file) }
        var folder: String { ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath }
    }
    /// To one person, by their WeChat ID, or to a group, by its name. Words, a file, or both.
    struct Send: Codable, Equatable {
        var to: String, id = "", text = "", group: Bool?, file: File?
        init(to: String, id: String = "", text: String = "", group: Bool = false, file: File? = nil) { self.to = to; self.id = id; self.text = text; self.group = group ? true : nil; self.file = file }
        /// As an agent writes it down.
        init?(_ v: Any?) { guard let j = v as? J else { return nil }; let w = { (k: String) in (j[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }, g = j["group"] as? Bool == true; lost = nil; to = w("to"); id = g ? "" : w("id"); text = w("text"); group = g ? true : nil; let f = w("file"); file = f.isEmpty ? nil : File(f); if !f.isEmpty, file == nil { lost = f } }
        /// A file that is not there.
        private(set) var lost: String?
        var who: String { group == true ? "群「\(to)」" : to }
        var what: String { [file.map { "文件 \($0.name)" } ?? "", text].filter { !$0.isEmpty }.joined(separator: "，") }
        /// The steps for the box: the first one only opens the chat.
        var open: String { group == true ? "chat 群:\(to)" : "chat \(to) \(id)" }
        var step: String { open + (text.isEmpty ? "" : " = \(text)") + (file.map { " | file \($0.path)" } ?? "") + " | ok" }
    }
    let id: Int; var who: String, goal: String, send: Send?, after: [Int], state = State.waiting
    /// What exactly the person has agreed to.
    var yes: Send?
    /// `result`: what came of it. `did`: the steps of a try that was broken off. `note`: why it is still here. `from`: the conversation that asked, to tell it later, `wake`: even if it sleeps. `told`: it knows. `seen`: the person knows.
    var result = "", did = "", note = "", from = "", wake = false, told = false, seen = false, at = Date(), ended: Date?
    /// `tries`: how often it could not be sent, with nothing gone out. `sure`: the person has read why it was held back and wants it all the same, so nobody judges it again.
    var tries: Int?, sure: Bool?
    /// What the agent calls it, in a few words.
    var name: String?
    var title: String { send.map { "微信发\($0.group == true ? "到" : "给 ")\($0.who)" } ?? name ?? goal.split(whereSeparator: \.isNewline).first.map(String.init) ?? goal }
    /// Which one it is, where several go to the same person.
    var short: String { send.map { $0.file?.name ?? $0.text } ?? title }
    var over: Bool { state == .done || state == .failed || state == .unsure }
    /// It waits for the person's yes.
    var asks: Bool { send != nil && yes != send && Level.now == .ask }
}

/// What the conversations that put something on the list are told the next time they use the box. Asked from the threads of the agents' connections.
final class News {
    private let lock = NSLock(); private var kept: [String: [String]] = [:]
    func put(_ from: String, _ t: String) { if from.isEmpty { return }; lock.lock(); kept[from, default: []].append(t); lock.unlock() }
    func take(_ from: String) -> String? { if from.isEmpty { return nil }; lock.lock(); defer { lock.unlock() }; return kept.removeValue(forKey: from)?.joined(separator: "\n") }
}

@MainActor final class Queue: ObservableObject {
    @Published private(set) var items: [Due] = []
    /// The book of what has gone out in the last two weeks.
    private(set) var sent: [Gone] = []
    let file: String, shots: String, news = News(); private var last = 0
    /// Something was finished, whoever waits for it may go on.
    var ended: (Due) -> Void = { _ in }
    init(_ folder: String = data) {
        file = folder + "/queue.json"; shots = folder + "/shots"
        guard let d = FileManager.default.contents(atPath: file), let k = try? JSONDecoder().decode(Kept.self, from: d) else { return }
        last = k.last; items = k.items; sent = k.sent ?? []; forget(Set(items.filter { $0.over && ($0.ended ?? $0.at).timeIntervalSinceNow < -3 * 86400 }.map(\.id)))
        // the program went away in the middle of it
        for i in items.indices where items[i].state == .running { if let s = items[i].send { items[i].ended = Date(); if out(s, since: items[i].at)?.sure == true { items[i].state = .done; items[i].result = "已发送"; continue }; items[i].state = .unsure; items[i].result = "发送结果未知，请查看聊天记录" } else { items[i].state = .waiting; items[i].note = "上次中断，待继续" } }
    }
    private struct Kept: Codable { let last: Int, items: [Due]; var sent: [Gone]? }
    private func save() {
        guard let d = try? JSONEncoder().encode(Kept(last: last, items: items, sent: sent)) else { return }; let f = FileManager.default; try? f.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? d.write(to: URL(fileURLWithPath: file), options: .atomic); try? f.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
    }

    subscript(_ id: Int) -> Due? { items.first { $0.id == id } }
    var open: [Due] { items.filter { !$0.over } }
    /// Finished while they were away and not looked at yet.
    var fresh: [Due] { items.filter { $0.over && !$0.seen } }
    /// What could be done now.
    var ready: [Due] { items.filter { $0.state == .waiting && hurdle($0) == nil } }
    /// The same and what comes right behind it, when all goes well.
    var going: [Due] {
        var S = Set(ready.map(\.id)), n = -1; while n != S.count { n = S.count; for d in items where d.state == .waiting && !d.asks && d.after.allSatisfy({ S.contains($0) || self[$0]?.state == .done }) { S.insert(d.id) } }
        return items.filter { S.contains($0.id) }
    }
    /// Why it is not its turn yet, for the person and for the agent.
    static let asks = "待确认"
    func hurdle(_ d: Due) -> String? {
        for a in d.after { guard let p = self[a] else { return "前序任务已删除" }; if p.state == .done { continue }; return (p.state == .unsure ? "前序结果未知：" : p.over ? "前序未完成：" : "等待：") + p.short.brief(16) }
        return d.asks ? Self.asks : nil
    }

    /// What it waits for will not come by itself: that one did not work, or is no longer there.
    func stuck(_ d: Due) -> Bool { d.state == .waiting && d.after.contains { self[$0].map { $0.over && $0.state != .done } ?? true } }
    /// The person says it goes without the ones that did not work.
    func alone(_ id: Int) { let gone = Set(self[id]?.after.filter { self[$0].map { $0.over && $0.state != .done } ?? true } ?? []); change(id) { $0.after.removeAll(where: gone.contains) } }
    /// The person says: go on now. What others wait for and did not work is tried once more, when it is certain that nothing went out.
    func revive() { while let f = items.first(where: { $0.state == .waiting && stuck($0) && $0.after.contains(where: lame) })?.after.first(where: lame) { again(f, person: false) } }
    /// It did not work, and may be tried again without asking. Not what was held back for the person to look at, nor what was taken back.
    private func lame(_ id: Int) -> Bool { self[id].map { $0.state == .failed && !$0.result.hasPrefix(Self.held) && !$0.result.hasPrefix(Self.off) } ?? false }

    // ---- what has gone out, by whatever way ----
    /// For a lagging private-chat index only. The latest actual delivery
    /// must have both its own successful box receipt and a matching ledger entry.
    func confirmed(_ account: String, _ name: String, now: Date = Date()) -> String? {
        guard !account.isEmpty, !name.isEmpty,
              let last = sent.last(where: { $0.to.id == account && $0.to.group != true }),
              last.sure, last.to.to == name, last.what.long, last.what.words != nil,
              (0...900).contains(now.timeIntervalSince(last.at)),
              !sent.contains(where: { ($0.to.id != account || $0.to.group == true) && $0.what.same(last.what) }) else { return nil }
        for item in items.reversed() where item.state == .done {
            guard let send = item.send, send.id == account, send.to == name, send.group != true,
                  send.file == nil, let end = item.ended, abs(end.timeIntervalSince(last.at)) < 30,
                  item.result == "已发送：" + send.what, last.what.same(Part(words:send.text)) else { continue }
            return send.text
        }
        return nil
    }
    /// All of this has gone to them since then: when, by whom, and whether it was seen to. Nil: not, or not all of it.
    func out(_ s: Due.Send, since: Date) -> Gone? {
        var L: [Gone] = []; for p in s.pieces { let G = sent.filter { $0.at >= since && $0.to.reaches(s) && p.same($0.what) }; guard let g = G.last(where: \.sure) ?? G.last else { return nil }; L.append(g) }
        guard let g = L.min(by: { $0.at < $1.at }) else { return nil }; return Gone(to: s.whom, what: g.what, at: g.at, by: g.by, sure: L.allSatisfy(\.sure))
    }
    @discardableResult func went(_ s: Due.Send, sure: Bool, by: String) -> Set<Int> { went(s.whom, s.pieces, sure: sure, by: by) }
    /// Into the book with it. Whoever on the list waits for just that is done, also one that had failed before: somebody has found another way. Gives their numbers.
    @discardableResult func went(_ to: Due.Send, _ P: [Part], sure: Bool, by: String) -> Set<Int> {
        sent.removeAll { $0.at.timeIntervalSinceNow < -14 * 86400 }; sent += P.map { Gone(to: to, what: $0, by: by, sure: sure) }; if sent.count > 400 { sent.removeFirst(sent.count - 400) }; var hit: Set<Int> = []
        for d in items { guard let s = d.send, d.state != .running, d.state != .done, s.reaches(to), s.pieces.contains(where: { p in P.contains(where: p.same) }) else { continue }; hit.insert(d.id)  // the one that is running hears it from the box itself
            let g = out(s, since: d.at); if g?.sure == true { change(d.id) { $0.state = .done; $0.seen = false; $0.result = by.isEmpty ? "已发送" : "已由 \(by) 发出"; $0.note = "" } } else { doubt(d.id, g != nil ? "同样的内容刚发过一次，没看到结果" : "其中一部分已单独发出") }
        }
        save(); return hit
    }
    /// It may have gone out already. Then nothing goes out by itself, the person has to look.
    func doubt(_ id: Int, _ why: String) { change(id) { $0.state = .failed; $0.seen = false; $0.result = "\(Self.held)：\(why)"; $0.note = "" } }
    private func ago(_ g: Gone) -> (String, String) { let m = Int(Date().timeIntervalSince(g.at) / 60); return (m < 1 ? "刚才" : m < 60 ? "\(m) 分钟前" : "\(m / 60) 小时前", g.by.isEmpty ? "" : "（\(g.by) 发的）") }
    /// An agent is about to press the button itself, and to whom is not known: has this gone to anybody today?
    func repeated(_ P: [Part]) -> String? {
        guard let g = sent.last(where: { g in g.at.timeIntervalSinceNow > -86400 && P.contains { $0.long && $0.same(g.what) } }) else { return nil }; let (when, by) = ago(g)
        return "\(g.what.file.map { "「\($0.name)」" } ?? "这段话")\(when)已经发给 \(g.to.who) 了\(by)\(g.sure ? "" : "，没看到结果")。这次是发给别人，或者用户明确说要再发一遍，才加 again: true"
    }
    /// Not long ago the same went to the same one. Said to whoever wants to send it once more.
    func repeated(_ s: Due.Send) -> String? {
        guard let g = out(s, since: Date().addingTimeInterval(s.pieces.contains(where: \.long) ? -86400 : -600)) else { return nil }; let (when, by) = ago(g)
        return g.sure ? "同样的内容\(when)已经发给 \(s.who) 了\(by)。用户明确说要再发一遍，才加 again: true" : "同样的内容\(when)可能已经发给 \(s.who) 了\(by)，没看到结果。先让用户看一眼聊天；他说没发出去，才加 again: true"
    }

    /// Why this cannot go out as one message.
    static func unfit(_ s: Due.Send) -> String? {
        if s.to.isEmpty || s.text.isEmpty && s.file == nil && s.lost == nil { return "send 里要有 to（微信里的名字或群名），还要有 text（原文）或 file（文件）" }; if let l = s.lost { return "电脑上没有这个文件：\(l)。file 要写完整路径，只能是单个文件，不能是文件夹" }
        if s.group != true, s.id.range(of: "^[A-Za-z][A-Za-z0-9_-]{5,19}$", options: .regularExpression) == nil { return "send 里的 id 要填查证过的微信号或原始 wxid_ 标识，不能用昵称代替。发到群就填 group: true，不用填 id" }
        if (s.to + s.text + (s.file?.path ?? "")).contains(where: \.isNewline) { return "to 和 text 都只能是一行，把换行去掉" }
        if (s.to + s.text + (s.file?.path ?? "")).contains(" | ") || s.to.contains(" = ") { return "to、text 和文件路径里不能有「 | 」，to 里不能有「 = 」" }; return nil
    }
    /// The same thing twice is one thing, whoever says it: agents that hear "not yet" like to ask again, and a second one may have been given the same job. One that had failed is taken up again. One that was held
    /// back, or may have gone out, stays as it is. `new`: it was not waiting yet. `again`: the person has said that it is to go out once more, although it did already.
    func add(_ who: String, _ goal: String, send: Due.Send? = nil, after: [Int] = [], from: String = "", wake: Bool = false, again anew: Bool = false, name: String = "") -> (due: Due, new: Bool) {
        if let d = items.first(where: { d in !d.over && (send != nil ? d.send.map { $0.same(send!) } == true : d.send == nil && d.goal == goal && d.after == after) }) { return (d, false) }
        if let s = send, let d = items.last(where: { $0.over && $0.state != .done && $0.send.map { $0.same(s) } == true }) {
            if !anew, d.state == .unsure || d.result.hasPrefix(Self.held) { return (d, false) }
            again(d.id, person: false); change(d.id) { $0.after = after; $0.from = from; $0.wake = wake; if anew { $0.sure = true; $0.at = Date() } }; return (self[d.id]!, true)
        }
        last += 1; var d = Due(id: last, who: who, goal: goal, send: send, after: after, from: from, wake: wake); if anew { d.sure = true }; if !name.isEmpty { d.name = name }; items.append(d); trim(); save(); return (d, true)
    }
    func change(_ id: Int, _ f: (inout Due) -> Void) { guard let i = items.firstIndex(where: { $0.id == id }) else { return }; let was = items[i].over; f(&items[i]); if items[i].over, !was { items[i].ended = Date(); let d = items[i]; save(); ended(d) } else { save() } }
    /// The person's click, for what stands there now.
    func allow(_ id: Int, _ on: Bool) { change(id) { $0.yes = on ? $0.send : nil } }
    /// Words changed by the person: the yes has to be given anew.
    func reword(_ id: Int, _ t: String) { change(id) { if $0.send != nil { $0.send!.text = t; $0.yes = nil } else { $0.goal = t; $0.name = nil } } }
    /// Takes them off. What waited for one that was done needs not wait any more; for one that did not work it still may not go on.
    private func forget(_ g: Set<Int>) {
        let fine = Set(items.filter { g.contains($0.id) && $0.state == .done }.map(\.id)); for i in g { try? FileManager.default.removeItem(atPath: shot(i)) }
        items.removeAll { g.contains($0.id) }; for i in items.indices { items[i].after.removeAll(where: fine.contains) }
    }
    /// Gone, and the way back.
    func remove(_ id: Int) -> (() -> Void)? { guard let i = items.firstIndex(where: { $0.id == id }), items[i].state != .running else { return nil }; let d = items.remove(at: i); if d.state == .done { for k in items.indices { items[k].after.removeAll { $0 == id } } }; save(); return { [weak self] in guard let self, self[d.id] == nil else { return }; self.items.insert(d, at: min(i, self.items.count)); self.save() } }
    /// Once more. When nothing has gone out, the yes still stands: it was given for exactly these words. When the chat was what spoke against it, they have read that.
    func again(_ id: Int, person: Bool = true) { change(id) { if $0.state != .failed { $0.yes = nil }; $0.sure = person && $0.state == .failed && $0.result.hasPrefix(Self.held) ? true : nil; $0.tries = nil; $0.state = .waiting; $0.result = ""; $0.note = ""; $0.ended = nil; $0.seen = false; $0.told = false }; try? FileManager.default.removeItem(atPath: shot(id)) }
    static let held = "未发送，请确认", off = "已撤回"
    func look() { if fresh.isEmpty { return }; for i in items.indices where items[i].over { items[i].seen = true }; save() }
    /// They have had time to see the tick. What went wrong stays until they open the list.
    func glanced() { for i in items.indices where items[i].state == .done { items[i].seen = true }; save() }
    func sweep() { forget(Set(items.filter(\.over).map(\.id))); save() }
    private func trim() { let o = items.filter(\.over); if o.count > 30 { forget(Set(o.prefix(o.count - 30).map(\.id))) } }
    func shot(_ id: Int) -> String { shots + "/\(id).jpg" }
    func keep(_ id: Int, _ picture: Data) { try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try? picture.write(to: URL(fileURLWithPath: shot(id)), options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: shot(id)) }

    /// How it stands with one, for the agent that asks.
    func told(_ e: Due) -> String {
        let d = (id: e.id, title: e.title + (e.send.map { "：" + $0.what.brief(40) } ?? ""), state: e.state, note: e.note, result: e.result)
        switch d.state {
        case .waiting: return "还没做：#\(d.id)「\(d.title)」在排队。\(hurdle(e).map { $0 == Self.asks ? "等用户在任务列表里点「确认发送」" : $0 } ?? "等用户走开就做")\(d.note.isEmpty ? "" : "。\(d.note)")。不要自己另做一遍：用户要它现在就做，填 act: now；已经用别的办法做成了，填 act: sent 销掉"
        case .running: return "还没做完：#\(d.id)「\(d.title)」正在做"
        case .done: return "做完了：#\(d.id)「\(d.title)」。\(d.result)"
        case .failed: return "没做成：#\(d.id)「\(d.title)」。\(d.result)"
        case .unsure: return "不确定：#\(d.id)「\(d.title)」。\(d.result)。不要重发，先让用户看一眼"
        }
    }
}

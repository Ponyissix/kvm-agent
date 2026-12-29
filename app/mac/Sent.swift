// What has gone out, whoever sent it. A message on the list is only a wish; what ends it is that the thing is with the other one, not that the list has sent it. On 2026-12-17 an agent was told 「你现在发吧」, sent two
// files with its own clicks, and both stayed on the list, ready to go out a second time: the list knew only what it had done itself.
// So there is one book for all ways out. The box tells of every step that may have sent something, because every one of them is pressed there (`sends` in steps.py): the list, an agent with `do`, the assistant in the
// box or here. What the person sends with their own hand nobody tells us: that is looked for in the chat itself, right before something goes out (`Chat`).
// Three answers: it has gone out, then the list lets go of it. It has not. Nobody knows: then it is not sent, and the person is asked.
import AppKit
import CryptoKit

/// Only letters and digits, the way two readings of the same words are compared.
func letters(_ t: String) -> String { String(String.UnicodeScalarView(t.precomposedStringWithCompatibilityMapping.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })) }

/// One thing that goes out: a file, or words. Of the words only a fingerprint is kept.
struct Part: Codable, Equatable {
    var words: String?, file: Due.File?
    init(words t: String) { words = SHA256.hash(data: Data(t.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + (letters(t).count > 8 ? "+" : "") }
    init(file f: Due.File) { file = f }
    /// A file that was moved or given another name is still the same one. The size in both cases: one that was saved anew under the same name is another.
    func same(_ p: Part) -> Bool { if let a = file, let b = p.file { return a.size == b.size && (a.name == b.name || abs(a.time - b.time) < 1) }; return words != nil && words == p.words }
    /// 「好」 is said again after a few minutes. A file or a whole sentence is not.
    var long: Bool { file != nil || words?.hasSuffix("+") == true }
}

/// One line of the book. `sure`: it was seen to go. `by`: who sent it, nothing when it was the list.
struct Gone: Codable, Equatable { let to: Due.Send, what: Part; var at = Date(), by = "", sure = true }

extension Due.Send {
    var pieces: [Part] { (file.map { [Part(file: $0)] } ?? []) + (text.isEmpty ? [] : [Part(words: text)]) }
    /// Only who it goes to.
    var whom: Due.Send { Due.Send(to: to, id: id, group: group == true) }
    /// The same person or group. By the WeChat ID when both have one. A name that is nothing but signs (🥰🥰) has no letters: then it is the signs that count.
    func reaches(_ s: Due.Send) -> Bool { (group == true) == (s.group == true) && (id.isEmpty || s.id.isEmpty || group == true ? letters(to) == letters(s.to) && (!letters(to).isEmpty || to == s.to) : id.lowercased() == s.id.lowercased()) }
    func same(_ s: Due.Send) -> Bool { let a = pieces, b = s.pieces; return reaches(s) && a.count == b.count && a.allSatisfy { p in b.contains(where: p.same) } }
    /// A step for the box, read back: `chat 小明 xiaoming_1 = 你好 | file /a/b.mp4 | ok`. Nil when it sends nothing.
    init?(step l: String) {
        let P = l.components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespaces) }; guard P[0].hasPrefix("chat "), P.dropFirst().contains("ok") else { return nil }
        let h = P[0].dropFirst(5).components(separatedBy: " = "), who = h[0].trimmingCharacters(in: .whitespaces), t = h.dropFirst().joined(separator: " = ").trimmingCharacters(in: .whitespaces), f = P.dropFirst().first { $0.hasPrefix("file ") }.flatMap { Due.File(String($0.dropFirst(5)).trimmingCharacters(in: .whitespaces)) }
        if t.isEmpty && f == nil { return nil }
        if let r = who.range(of: "^群[:：]\\s*", options: .regularExpression) { self.init(to: String(who[r.upperBound...]), text: t, group: true, file: f) }
        else if let r = who.range(of: "\\s+[A-Za-z][A-Za-z0-9_-]{5,19}$", options: .regularExpression) { self.init(to: String(who[..<r.lowerBound]), id: who[r].trimmingCharacters(in: .whitespaces), text: t, file: f) }
        else { self.init(to: who, text: t, file: f) }
    }
}

/// An open chat in WeChat as the box reads it: `words@x,y`, two spaces between them, on a picture of 1920×1080. On the left the list of chats, each with its last message and when that was; on the right who is
/// open, at the top; below it what was said, our own on the right side, the times in the middle. Where it all stands is found out each time, the person moves it about.
struct Chat {
    struct Bit { let t: String, x: Int, y: Int }
    private let pane: [Bit], mid: Int?, marks: [(y: Int, at: Date)], row: (at: Date, last: String)?
    /// It really is the one that is open: their name stands at the top, beside the list of chats and not in it, nor in the search field above it. `near`: something like their name is somewhere to be seen.
    let open: Bool, near: Bool
    init(_ s: String, _ who: Due.Send, window: [Int]? = nil, now: Date = Date()) {
        var win = window; if win == nil, let r = s.range(of: "窗口 \\([\\d, ]+\\)", options: .regularExpression) { win = s[r].split { !$0.isNumber }.compactMap { Int($0) } }
        let B = Self.bits(s)
        let name = letters(who.to), N = B.filter { let t = who.group == true ? $0.t.replacingOccurrences(of: "\\s*[（(]\\s*\\d{1,4}\\s*[)）]\\s*$", with: "", options: .regularExpression) : $0.t; return !name.isEmpty && letters(t) == name }
        let beside = { (b: Bit) in B.first { abs($0.y - b.y) <= 8 && $0.x > b.x + 30 && $0.x < b.x + 260 && Self.when($0.t, now) != nil } }, line = N.first { beside($0) != nil }, clock = line.flatMap(beside)
        let edge = clock?.x ?? Self.edge(B, now)
        let top = N.filter { b in beside(b) == nil && (edge.map { b.x > $0 } ?? true) && (win.map { $0.count == 4 && b.y <= $0[1] + 50 } ?? true) }.min { $0.y < $1.y }; open = top != nil && edge != nil
        near = B.contains { b in var k = Array(letters(b.t)), n = 0; let m = k.count; for c in name { if let i = k.firstIndex(of: c) { k.remove(at: i); n += 1 } }; return n >= 2 && m <= name.count * 2 + 2 && Double(n) >= 0.6 * Double(name.count) }
        let wide = who.to.reduce(0) { $0 + ($1.isASCII ? 8 : 16) }, left = edge.map { $0 + 25 } ?? top.map { $0.x - wide / 2 - 16 }, from = (top?.y ?? 0) + 14
        mid = win.flatMap { w in w.count == 4 ? left.map { ($0 + w[2]) / 2 } : nil }; let m = mid; pane = B.filter { $0.y > from && $0.x > left ?? 0 }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
        marks = pane.compactMap { b in m.map { abs(b.x - $0) <= 45 } ?? false ? Self.when(b.t, now).map { (b.y, $0) } : nil }
        row = line.flatMap { l in clock.flatMap { c in Self.when(c.t, now).map { ($0, B.filter { $0.y > l.y + 10 && $0.y < l.y + 34 && $0.x < c.x + 10 }.map(\.t).joined()) } } }
    }
    private static func bits(_ s: String) -> [Bit] { s.components(separatedBy: "\n").flatMap { $0.components(separatedBy: "  ") }.compactMap { p in guard let r = p.range(of: "@\\d{1,4},\\d{1,4}$", options: .regularExpression) else { return nil }; let n = p[r].dropFirst().split(separator: ",").compactMap { Int($0) }; return Bit(t: p[..<r.lowerBound].trimmingCharacters(in: .whitespaces), x: n[0], y: n[1]) } }
    /// Where the list of chats ends: the times in it stand one below the other, and it ends right behind them.
    private static func edge(_ B: [Bit], _ now: Date) -> Int? { let T = B.filter { when($0.t, now) != nil }; return T.filter { b in T.filter { abs($0.x - b.x) <= 12 }.count >= 3 }.map(\.x).min() }
    /// Whose chat is open, when nobody has told us: what stands at the top beside the list. A group has its number of people behind the name.
    static func title(_ s: String, window w: [Int]?, now: Date = Date()) -> Due.Send? {
        let B = bits(s); guard let w, w.count == 4, let e = edge(B, now), let t = B.filter({ $0.x > e + 25 && $0.x < w[2] && $0.y >= w[1] && $0.y <= w[1] + 50 && letters($0.t).count > 1 }).min(by: { $0.x < $1.x })?.t else { return nil }
        if let r = t.range(of: "\\s*[（(]\\s*\\d{1,4}\\s*[)）]\\s*$", options: .regularExpression) { return Due.Send(to: String(t[..<r.lowerBound]), group: true) }; return Due.Send(to: t)
    }
    /// 02:48 is today, 昨天 15:32 yesterday, 星期一 and 12/08 some day before. A minute has sixty seconds: the end of it counts.
    static func when(_ t: String, _ now: Date) -> Date? {
        let s = t.replacingOccurrences(of: "：", with: ":").filter { !$0.isWhitespace }, c = Calendar.current; guard s.range(of: "^(昨天|昨日|yesterday)?([01]?\\d|2[0-3]):[0-5]\\d$", options: [.regularExpression, .caseInsensitive]) != nil else { return s.range(of: "^(昨天|昨日|yesterday|(星期|週|周)[一二三四五六日天](\\d{1,2}:\\d{2})?|(\\d{2,4}[/年])?\\d{1,2}[/月]\\d{1,2}日?(\\d{1,2}:\\d{2})?)$", options: [.regularExpression, .caseInsensitive]) != nil ? c.startOfDay(for: now).addingTimeInterval(-1) : nil }
        let n = s.split { !$0.isNumber }.compactMap { Int($0) }, day = c.date(byAdding: .day, value: s.first!.isNumber ? 0 : -1, to: now)!; return c.date(bySettingHour: n[0], minute: n[1], second: 59, of: day)
    }
    /// When what stands there was said, at the earliest: the time above it. Nil: that has gone out of sight.
    private func said(_ y: Int) -> Date? { marks.last { $0.y < y }?.at }
    /// Perhaps since then. A talk without a pause gets no new time above it, so a little before counts as well when the list says that something came afterwards.
    private func late(_ y: Int, _ since: Date) -> Bool { said(y).map { $0 >= since || $0 > since.addingTimeInterval(-1800) && (row?.at ?? .distantPast) >= since } != false }
    private func ours(_ b: Bit) -> Bool { mid.map { b.x > $0 } ?? false }
    /// Where these words stand. Long ones are broken into several lines.
    private func find(_ w: String) -> [Bit] {
        if w.count < 4 { return [] }; return pane.indices.filter { i in letters(pane[i].t).isEmpty == false && { var a = ""; for j in i..<min(i + 14, pane.count) { a += letters(pane[j].t); if a.count > w.count + 80 { break }; if let r = a.range(of: w) { return a.distance(from: a.startIndex, to: r.lowerBound) < letters(pane[i].t).count } }; return false }() }.map { pane[$0] }
    }
    enum Found: Equatable { case no, maybe(String), yes }
    static let films = ["mp4", "mov", "m4v", "avi", "mkv", "webm"], pictures = ["png", "jpg", "jpeg", "gif", "webp", "heic", "bmp"]
    /// Has the person sent this themselves since `since`? `sent`: what the book has of this chat, that is no news. A picture or a film stands in a chat without its name.
    func has(_ s: Due.Send, since: Date, sent: [Gone]) -> Found {
        var F: [Found] = []; let words = s.text.isEmpty ? [] : [(s.text, false)], names = s.file.map { f in [(f.name, true)] } ?? []
        for (w, file) in names + words {
            let kind = file ? (w as NSString).pathExtension.lowercased() : "", film = Self.films.contains(kind), dumb = film || Self.pictures.contains(kind), L = find(letters(w)), what = file ? "同名文件" : "相同内容"
            if L.contains(where: { b in ours(b) && said(b.y).map { $0 >= since } == true }) { F.append(.yes); continue }
            // a file of this name from before: the same one, unless it was saved anew since then
            if L.contains(where: { b in late(b.y, since) || file && said(b.y).map { $0.timeIntervalSince1970 > s.file!.time } == true }) { F.append(.maybe("聊天中已有\(what)")); continue }
            let booked = sent.filter { g in g.at > since.addingTimeInterval(-86400) && g.what.file.map { let k = ($0.name as NSString).pathExtension.lowercased(); return film ? Self.films.contains(k) : dumb ? Self.pictures.contains(k) : !Self.films.contains(k) && !Self.pictures.contains(k) } == file }
            if film, let m = mid { let N = pane.filter { b in b.x > m + 45 && b.t.range(of: "^\\d{1,2}[:：][0-5]\\d$", options: .regularExpression) != nil && late(b.y, since) }
                // between two times in the chat there may be as many as we have sent in that while. One more, and it is not ours
                if let b = N.last(where: { b in let t = said(b.y), end = marks.first { $0.y > b.y }?.at ?? .distantFuture; return N.filter { said($0.y) == t }.count > booked.filter { $0.at > (t ?? .distantPast).addingTimeInterval(-120) && $0.at <= end.addingTimeInterval(60) }.count }) { F.append(.maybe("聊天中已有一个 \(b.t) 的视频")); continue } }
            if let r = row, r.at >= since, !booked.contains(where: { abs($0.at.timeIntervalSince(r.at)) < 240 }) {
                let p = letters(r.last), sign = film ? "影片|视频|視頻|視訊|video" : "图片|圖片|照片|photo|image"; if dumb, r.last.range(of: "^\\W*(\(sign))\\W*$", options: [.regularExpression, .caseInsensitive]) != nil { F.append(.maybe("聊天中刚有\(film ? "视频" : "图片")")); continue }
                if !file, p.count >= 4, letters(w).hasPrefix(p) { F.append(.maybe("聊天中已有相同内容")); continue }
                if file, !dumb, let k = p.range(of: "^(檔案|档案|文件|file)", options: .regularExpression), p[k.upperBound...].count >= 4, letters(w).hasPrefix(p[k.upperBound...]) { F.append(.maybe("聊天中已有同名文件")); continue }
            }; F.append(.no)
        }
        if !F.isEmpty, F.allSatisfy({ $0 == .yes }) { return .yes }; return F.first { if case .maybe = $0 { return true }; return false } ?? (F.contains(.yes) ? .maybe("聊天中已有其中一部分") : .no)
    }
}

/// Puts together what went out, from what the box tells of its steps.
@MainActor final class Witness {
    private let queue: Queue; private var held: [(what: Part, at: Double)] = [], loose: [Part] = [], all = false, notes: [(text: String, at: Double)] = []
    /// Who is at the keyboard through the box. What the list itself sends has no name.
    var who: () -> String = { "" }, board: () -> [Part] = { Witness.copied() }, chatting: () -> Bool = { ["wechat", "微信"].contains((NSWorkspace.shared.frontmostApplication?.localizedName ?? "").lowercased()) }
    init(_ q: Queue) { queue = q }
    /// What lies on the clipboard.
    static func copied() -> [Part] { let p = NSPasteboard.general, F = (p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).compactMap { Due.File($0.path) }; return F.isEmpty ? p.string(forType: .string).map { [Part(words: $0)] } ?? [] : F.map { Part(file: $0) } }
    /// What this step puts into an input box.
    private func puts(_ l: String) -> [Part] {
        if l.range(of: "^key (cmd|command)\\+v\\b", options: [.regularExpression, .caseInsensitive]) != nil { return board() }; if l.hasPrefix("paste ") { return [Part(words: String(l.dropFirst(6)))] }
        if l.hasPrefix("fill "), let r = l.range(of: " = ") { return [Part(words: l[r.upperBound...].components(separatedBy: " | ")[0])] }; return []
    }
    /// What would go out with these steps, when an agent presses the button itself: what they put in, and what was put in before.
    func about(_ L: [String]) -> [Part] {
        guard let k = L.lastIndex(where: { !$0.hasPrefix("chat ") && $0.range(of: "\\|\\s*ok\\b", options: .regularExpression) != nil }), chatting() || L.contains(where: { $0.range(of: "^open (微信|wechat)", options: [.regularExpression, .caseInsensitive]) != nil }) else { return [] }
        let t = uptime(); return held.filter { t - $0.at < 600 }.map(\.what) + L[...k].flatMap(puts)
    }
    /// A step begins. What is put into an input box now may go out with the button after it, perhaps in a later list of steps and with something else on the clipboard by then.
    func doing(_ l: String) {
        let t = uptime(), P = puts(l), has = { (p: String) in l.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }; held.removeAll { t - $0.at > 600 }
        if l.hasPrefix("open ") || all && (!P.isEmpty || has("^key (backspace|delete)\\b")) { held = [] }; all = has("^key (cmd|command)\\+a\\b")  // everything chosen and written over: it is not there any more
        held += P.map { ($0, t) }; if held.count > 12 { held.removeFirst(held.count - 12) }
    }
    /// The box has pressed something that may send.
    func went(_ l: String, _ sure: Bool, _ front: String) {
        if let s = Due.Send(step: l) { tell(queue.went(s, sure: sure, by: who())); return }; if l.hasPrefix("chat ") { return }
        if !["wechat", "微信"].contains(front.lowercased()) || l.range(of: "删除|刪除|清空|撤回|delete|转账|轉帳|付款|红包|紅包", options: [.regularExpression, .caseInsensitive]) != nil { held = []; return }
        loose += held.map(\.what); held = []
    }
    /// What stood on the screen afterwards: in which chat that was.
    func seen(_ s: String, _ window: [Int]?) {
        let P = loose; loose = []; if P.isEmpty { return }; var told: Set<Int> = [], booked = false
        for d in queue.items { guard let x = d.send, d.state != .running, d.state != .done, !told.contains(d.id), x.pieces.contains(where: { p in P.contains(where: p.same) }) else { continue }
            let c = Chat(s, x, window: window); if c.open { booked = true; told.formUnion(queue.went(x.whom, P, sure: true, by: who())) }
            else if c.near { queue.doubt(d.id, "\(who()) 刚在微信发过同样的内容"); told.insert(d.id) }  // the name is there, but not at the top: it may have gone to somebody else
        }
        if !booked, let t = Chat.title(s, window: window) { told.formUnion(queue.went(t, P, sure: true, by: who())) }  // not on the list, but somebody may put it there later
        tell(told)
    }
    private func tell(_ told: Set<Int>) {
        if who().isEmpty { return }; let t = uptime(); for n in told.sorted() { queue.change(n) { $0.told = true }; if let d = queue[n] { notes.append((d.state == .done ? "清单里的 #\(n)「\(d.short.brief(30))」就是刚才发出去的这个，已经销掉，不会再发" : "清单里的 #\(n)「\(d.short.brief(30))」跟刚才发的像是同一个，先停下了。是同一个就用 task 填 number: \(n)、act: sent 销掉；不是就告诉用户在任务列表里点「重试」", t)) } }
    }
    /// For the agent whose steps these were, with the answer to them.
    func note() -> String? { let t = uptime(), n = notes.filter { t - $0.at < 20 }.map(\.text); notes = []; return n.isEmpty ? nil : n.joined(separator: "\n") }
}

// The assistant lives in the box (box/src/brain.py): what it has learned, the keys of the model makers and the thinking are in there and go along when the box is plugged into another computer.
// Here is its seat on this Mac: the window, the voice, the question before something is sent, and a copy of all it has learned, kept up to date. Without a box that has a key the assistant in this
// program does the same by itself, with the same words and the same files.
//   we → the box    {"mind": number, "do": "say", …}, answered with {"mcp": number, "r": …}        the box → us    {"mind": {"ev": "show", …}}: what is to be seen here, and questions through Line.asks
// Only this program gets to the box's assistant that way, nothing an agent says does. Every computer has a word of its own that opens the keys in the box; the box alone gives nothing away.
import AppKit
import CryptoKit
import Network
import SwiftUI

/// The way out for the box when a maker does not answer to it directly, and to a model on this Mac. What passes through is locked between the box and the maker.
final class Relay {
    private unowned let line: Line; private let q = DispatchQueue(label: "relay"); private var open: [Int: NWConnection] = [:]
    init(_ l: Line) { line = l }
    /// Makers answer on 443. Anything in the house only when the person has put that very address into the settings.
    static func may(_ h: String, _ p: Int) -> Bool { p == 443 && !isNear(h) || Shelf.read().contains { $0.host == h.lowercased() && (URL(string: $0.url)?.port ?? ($0.url.hasPrefix("https") ? 443 : 80)) == p } }
    func got(_ m: J) { q.async { [self] in
        guard let n = m["net"] as? Int else { return }
        if let o = m["open"] as? [Any], o.count == 2, let h = o[0] as? String, let p = (o[1] as? NSNumber)?.intValue {
            guard open.count < 40, Self.may(h, p), let port = NWEndpoint.Port(rawValue: UInt16(clamping: p)) else { line.send(["net": n, "end": "no"] as J); return }
            let c = NWConnection(host: NWEndpoint.Host(h), port: port, using: .tcp); open[n] = c
            c.stateUpdateHandler = { [self] s in switch s { case .ready: line.send(["net": n, "ok": 1]); read(n, c); case .waiting, .failed: shut(n, "no"); default: break } }; c.start(queue: q)
        } else if let c = open[n] {
            if let d = (m["d"] as? String).flatMap({ Data(base64Encoded: $0) }) { c.send(content: d, completion: .contentProcessed { [self] e in if e != nil { shut(n, "lost") } }) } else { open[n] = nil; c.cancel() }
        }
    } }
    private func read(_ n: Int, _ c: NWConnection) { c.receive(minimumIncompleteLength: 1, maximumLength: 12288) { [self] d, _, over, e in
        if let d, !d.isEmpty { line.send(["net": n, "d": d.base64EncodedString()] as J) }; if over || e != nil { shut(n, "over") } else if open[n] != nil { read(n, c) }
    } }
    private func shut(_ n: Int, _ why: String) { if let c = open.removeValue(forKey: n) { c.cancel(); line.send(["net": n, "end": why] as J) } }
    func lost() { q.async { [self] in open.values.forEach { $0.cancel() }; open = [:] } }
}

@MainActor final class Seat {
    let line: Line; unowned let brain: Brain; private var timer: Timer?, open = false, next = 0.0, tries = 0, names: [Int: UUID] = [:], early: [J] = []
    /// What the box said last about itself: see `about` in brain.py.
    private(set) var about: J = [:] { didSet { brain.objectWillChange.send() } }
    /// Is this Mac's assistant the one in the box? Off: the box is keyboard and mouse only, and gets what is learned here.
    static var on: Bool { get { UserDefaults.standard.object(forKey: "in the box") as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: "in the box") } }
    /// The model was changed here while the box was not there: then this counts, else what the box says.
    private var mine: Bool { get { UserDefaults.standard.bool(forKey: "chosen here") } set { UserDefaults.standard.set(newValue, forKey: "chosen here") } }
    var safe: String { about["safe"] as? String ?? "" }; var there: Bool { open && line.there }; var known: Bool { there && safe == "open" }
    var ready: Bool { Self.on && known && about["ready"] as? Bool == true }
    var keys: [String] { about["keys"] as? [String] ?? [] }
    func has(_ id: String) -> Bool { known && keys.contains(id) }

    /// `word`: what opens the box for this Mac. `has`: every file as it was when both had the same; `rev`, `box`: which state of which box that was.
    private struct Kept: Codable { var word = "", box = "", rev = 0, has: [String: String] = [:] }
    private var kept: Kept; private let file: String, copies: String
    init(_ l: Line, _ b: Brain) {
        line = l; brain = b; file = data + "/seat.json"; copies = data + "/copies"; kept = FileManager.default.contents(atPath: file).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
        if kept.word.count < 20 { kept.word = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64EncodedString() }; save() }
        l.seated = true; l.mind = { [weak self] m in self?.got(m) }; l.greeted = { [weak self] in DispatchQueue.main.async { self?.lost(); self?.tries = 0; self?.next = 0; self?.tick() } }; l.asks = { [weak self] q, m in await self?.asked(q, m) ?? NSNull() }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }; RunLoop.main.add(t, forMode: .common); timer = t
    }
    private func save() { try? FileManager.default.createDirectory(atPath: data, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try? JSONEncoder().encode(kept).write(to: URL(fileURLWithPath: file), options: .atomic); try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file) }

    // ---- sitting down ----
    private func tick() {
        guard line.there else { lost(); return }; if open || tries >= 5 || uptime() < next || !line.known && locked() { return }  // plugged in while the screen is locked: anybody could have done that, with anything
        tries += 1; next = uptime() + 10; Task { await enter() }
    }
    /// What goes along with everything that says who we are.
    private var me: J { ["word": kept.word, "name": Host.current().localizedName ?? "Mac"] }
    private func enter() async {
        early = []; let F = brain.book.files(), now = F.mapValues(Book.digest); var edits: J = [:]; if kept.rev > 0 { for (p, t) in F where kept.has[p] != now[p] { edits[p] = t }; for p in kept.has.keys where now[p] == nil { edits[p] = NSNull() } }
        guard let r = await line.mind("open", me.merging(["level": Level.now.rawValue, "on": Book.on, "time": Date().timeIntervalSince1970, "have": now, "rev": kept.rev, "box": kept.box, "edits": edits, "tools": [markTool, laterTool]] as J) { a, _ in a }) as? J else { return }  // a box with an older program says nothing
        open = true; about = r; guard safe == "open" else { early = []; return }; await settled(r, F, now)
    }
    /// The box knows this Mac: from here on both have the same.
    private func settled(_ r: J, _ F: [String: String], _ now: [String: String]) async {
        copy(F); kept.box = r["box"] as? String ?? ""; kept.rev = r["rev"] as? Int ?? 0; kept.has = now; save(); let e = early; early = []; e.forEach(got)
        if r["send"] as? Bool == true, let a = await line.mind("files", ["files": F, "merge": true] as J, wait: 30) as? J { about = a; kept.rev = a["rev"] as? Int ?? 0; save() }
        if r["set"] as? Bool == true, !mine { adopt(r) } else { await choose() }
    }
    /// The cable is out, or the box was started anew. What it was doing has ended there.
    private func lost() {
        guard open || brain.inBox else { return }; open = false; about = [:]; names = [:]; line.way.lost(); broke(); if brain.survey != nil { brain.survey = nil; brain.learnt?("盒子已断开，识别中断", true) }
    }
    /// Something was going on in there, and no more word of it.
    private func broke() { if brain.inBox { if brain.yesno != nil { brain.answer(false) }; brain.show(.note, "盒子已断开，任务中断"); brain.job = nil; rest() } }
    private func rest() { brain.phase = .rest; brain.doing = ""; brain.ended = uptime(); brain.inBox = false }

    // ---- which model ----
    private func adopt(_ r: J) {
        let own = (r["own"] as? [J] ?? []).compactMap(Shelf.maker); if own != Shelf.read() { Shelf.write(own) }; let id = r["maker"] as? String ?? "", n = r["model"] as? String ?? ""
        brain.adopt(id, n); if let d = r["depth"] as? Int, d != Depth.of(brain.of, n) { Depth.put(brain.of, n, d) }
    }
    /// What is chosen here counts in the box too.
    func choose() async {
        guard known else { mine = true; return }; let m = brain.of
        if let r = await line.mind("use", ["maker": brain.maker, "model": brain.model, "own": brain.own.filter { !$0.url.isEmpty }.map(Shelf.plain), "depth": Depth.of(m, brain.model)] as J) as? J, r["locked"] == nil { about = r; mine = false } else { mine = true }
    }
    /// The permission and whether it may remember. Only the person changes them, in the settings.
    func set() { guard known else { return }; Task { if let r = await line.mind("set", ["level": Level.now.rawValue, "on": Book.on]) as? J { about = r } } }

    // ---- keys ----
    /// Those that this Mac has and the box does not.
    var missing: [Maker] { known ? brain.makers.filter { Vault.has($0.id) && !keys.contains($0.id) } : [] }
    /// Into the box with them. Nil: all are there now, else why not.
    func give() async -> String? { for m in missing { guard let k = await Vault.read(m.id), !k.isEmpty else { return "无法读取 \(m.name) 密钥，请在钥匙串窗口点「始终允许」" }; if !(await put(m.id, k)) { return "\(m.name) 密钥存入失败，请重试" } }; return nil }
    @discardableResult func put(_ id: String, _ key: String) async -> Bool { guard known, let r = await line.mind("key", ["maker": id, "key": key]) as? J, r["ok"] as? Bool == true else { return false }; about = r; return true }
    func code() async -> String { (await line.mind("code") as? J)?["code"] as? String ?? "" }
    func pair(_ c: String) async -> Bool {
        guard let r = await line.mind("pair", me.merging(["code": c]) { a, _ in a }) as? J, r["ok"] as? Bool == true else { return false }
        tries = 0; open = false; kept.rev = 0; await enter(); return known
    }
    /// The keys in the box are gone, and with them every computer it knew. When it does not know this one, all that it had learned as well.
    func forget() async { if let r = await line.mind("forget", me) as? J { about = r; if known { kept.rev = 0; kept.has = [:]; open = false; await enter() } } }

    // ---- what it has learned, and the copy of it here ----
    /// Something was changed here: by hand in the settings, or by the assistant of this Mac. Without the box it goes over the next time.
    func push() {
        guard known else { return }; let F = brain.book.files(), now = F.mapValues(Book.digest); var d: J = [:]; for (p, t) in F where kept.has[p] != now[p] { d[p] = t }; for p in kept.has.keys where now[p] == nil { d[p] = NSNull() }
        if d.isEmpty { return }; kept.has = now; Task { if let r = await line.mind("files", ["files": d, "merge": false] as J, wait: 30) as? J, let v = r["rev"] as? Int { about = r; kept.rev = v; save() } }
    }
    /// One for every day on which something changed, the last seven. The way back when something has gone wrong.
    private func copy(_ F: [String: String]) {
        let f = FileManager.default, day = DateFormatter(); day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd"; let d = copies + "/" + day.string(from: Date()); if F.isEmpty || f.fileExists(atPath: d) { return }
        for (p, t) in F { let q = d + "/" + p; try? f.createDirectory(atPath: (q as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try? Data(t.utf8).write(to: URL(fileURLWithPath: q)) }; for old in days.dropFirst(7) { try? f.removeItem(atPath: copies + "/" + old) }
    }
    var days: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: copies)) ?? []).filter { $0.count == 10 && $0.hasPrefix("20") }.sorted(by: >) }
    /// As it was on that day. How it is now is put away first.
    func restore(_ day: String) {
        let old = Book.files(in: copies + "/" + day), now = brain.book.files(); if old.isEmpty { return }; let away = copies + "/before " + day; try? FileManager.default.removeItem(atPath: away)
        for (p, t) in now { let q = away + "/" + p; try? FileManager.default.createDirectory(atPath: (q as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try? Data(t.utf8).write(to: URL(fileURLWithPath: q)) }
        var d: [String: String?] = old.mapValues { $0 }; for p in now.keys where old[p] == nil { d[p] = .some(nil) }; brain.book.mirror(d); push(); brain.objectWillChange.send()
    }

    // ---- the person, and other agents ----
    private func tell(_ how: String, _ j: J = [:]) { if known { line.send(["mind": 0, "do": how].merging(j) { a, _ in a }) } }
    func say(_ t: String) {
        let j: J = ["text": t, "there": brain.there ?? ""]; brain.mine = t
        if !brain.busy { brain.aim = Talk.headline(t); brain.stopped = false; brain.did = false; brain.theirs = false; brain.phase = .thinking; brain.doing = ""; brain.inBox = true }
        Task { guard let r = await line.mind("say", j, wait: .infinity) as? J else { broke(); return }; if r["busy"] == nil, brain.inBox, !brain.onJob { rest() } }
    }
    func halt() { tell("halt") }
    func unsurvey() { tell("survey", ["stop": true]) }
    func fresh() { tell("fresh") }
    func glance() { tell("glance") }
    func guess(_ t: String) { tell("guess", ["text": t]) }
    func nothing() { tell("nothing") }
    /// As Brain.hand, which has looked already whether there is time for it.
    func hand(_ goal: String, _ who: String, _ picture: Bool, _ title: String) async -> [J] {
        if !goal.isEmpty { brain.aim = title.isEmpty ? Talk.headline(goal) : title; brain.there = nil; brain.stopped = false; brain.did = false; brain.theirs = true; brain.phase = .thinking; brain.doing = ""; brain.job = Brain.Job(who: who, goal: goal); brain.inBox = true }
        let r = await line.mind("hand", ["goal": goal, "who": who, "picture": picture, "gate": brain.gate != nil, "away": brain.cameBack != nil] as J, wait: 75) as? [J] ?? [["type": "text", "text": "没做成：盒子中途断开了，做到哪一步不知道。先 look 看一眼，再决定要不要重做"]], t = r.first?["text"] as? String ?? ""
        if t.contains("盒子中途断开了") { broke() }; if !t.hasPrefix("还在做") { brain.job = nil; if brain.inBox { rest() } }; return r
    }
    /// One question without tools. Nil: no answer.
    func think(_ rules: String, _ text: String) async -> String? { (await line.mind("think", ["rules": rules, "text": text], wait: 60) as? J)?["text"] as? String }
    func offered(_ m: Maker) async -> [String] { (await line.mind("offered", ["maker": Shelf.plain(m)], wait: 30) as? J)?["names"] as? [String] ?? [] }
    func probe(_ m: Maker, _ n: String) async -> (maker: Maker, good: Bool, says: String) {
        guard let r = await line.mind("try", ["maker": Shelf.plain(m), "model": n], wait: 120) as? J, let s = r["says"] as? String else { return (m, false, "盒子无响应，请重试") }; var x = m
        if m.own, let y = (r["maker"] as? J).flatMap(Shelf.maker) { x.url = y.url; x.way = y.way }; return (x, r["good"] as? Bool ?? false, s)
    }

    // ---- what the box says ----
    /// What comes before the answer that we are known is kept until then: the answer takes a way of its own through this program, and is sometimes overtaken.
    private func got(_ e: J) {
        guard open else { early.append(e); return }; let t = e["text"] as? String ?? ""
        switch e["ev"] as? String ?? "" {
        case "show": brain.show(["me": Brain.Who.me, "ai": .ai, "step": .step][e["who"] as? String ?? ""] ?? .note, t); if let n = e["id"] as? Int { if names.count > 300 { names = [:] }; names[n] = brain.items.last?.id }
        case "grow": if let u = (e["id"] as? Int).flatMap({ names[$0] }), let i = brain.items.lastIndex(where: { $0.id == u }) { brain.items[i].text += t }
        case "drop": if let u = (e["id"] as? Int).flatMap({ names[$0] }) { brain.items.removeAll { $0.id == u } }  // it says it again when it has tidied up
        case "cost": let step = e["step"] as? Bool == true; if let i = brain.items.lastIndex(where: { step ? $0.who == .step : $0.who == .ai || $0.who == .note }) { brain.items[i].cost = t }
        case "state":
            brain.did = e["did"] as? Bool ?? false; brain.stopped = e["stopped"] as? Bool ?? false; brain.theirs = e["theirs"] as? Bool ?? false
            if e["busy"] as? Bool == true { brain.phase = ["acting": Brain.Phase.acting, "asking": .asking][e["phase"] as? String ?? ""] ?? .thinking; if let d = e["doing"] as? String { brain.doing = d }; if !brain.inBox { brain.aim = ""; brain.inBox = true } } else if brain.inBox { brain.job?.out = []; rest() }
        case "files":
            let F = (e["files"] as? J ?? [:]).mapValues { $0 as? String }; brain.book.mirror(F); for (p, t) in F { kept.has[p] = t.map(Book.digest) }; if let v = e["rev"] as? Int { kept.rev = v }; save(); copy(brain.book.files()); brain.objectWillChange.send()
        case "back": brain.cameBack?()
        case "survey": surveyed(e)
        default: break
        }
    }
    private func asked(_ q: String, _ m: J) async -> Any {
        let i = m["input"] as? J ?? [:], steps = m["steps"] as? String ?? ""
        switch q {
        case "clear": await brain.clear(); return true
        case "mark": return await brain.draw(i)
        case "later": return brain.queued?(i) ?? "现在排不了"
        case "gate": return brain.gate?(steps) ?? NSNull()
        case "confirm":
            guard known, brain.yesno == nil else { return NSNull() }; brain.phase = .asking; let w = brain.onJob ? Task { try await Task.sleep(nanoseconds: UInt64((Double(env["KVM_WAIT"] ?? "") ?? 120) * 1e9)); if brain.yesno != nil { brain.missed = true; brain.answer(false) } } : nil
            let yes = await withCheckedContinuation { c in brain.yesno = c; brain.question = steps }; w?.cancel(); if brain.missed { brain.missed = false; return [:] as J }; return ["yes": yes]
        default: return NSNull()
        }
    }
}

extension Brain {
    /// One question without tools, to the model that is chosen. Nil: it could not be asked.
    func quick(_ rules: String, _ text: String) async -> String? {
        if boxed { return await seat?.think(rules, text) }; let m = of, k = env["KVM_API"] != nil ? "test" : await Vault.read(m.id)
        return (try? await think(m, model, key: k, rules: rules, msgs: [["role": "user", "content": [["type": "text", "text": text]]]], tools: [])).map { said($0.content) }
    }
    /// Asked from where the assistant is: what can be reached from this Mac says nothing about the box.
    private func fromBox(_ m: Maker) -> Bool { Seat.on && (seat?.known ?? false) && (m.keyless || seat!.has(m.id)) }
    func names(_ m: Maker) async -> [String] { fromBox(m) ? await seat!.offered(m) : await offered(m, key: Vault.read(m.id)) }
    func tried(_ m: Maker, _ n: String) async -> (maker: Maker, good: Bool, says: String) { fromBox(m) ? await seat!.probe(m, n) : await probe(m, n, key: Vault.read(m.id)) }
    func holds(_ m: Maker) -> Bool { Vault.has(m.id) || seat?.has(m.id) == true }
}

extension Book {
    static func digest(_ t: String) -> String { String(Insecure.SHA1.hash(data: Data(t.utf8)).map { String(format: "%02x", $0) }.joined().prefix(12)) }
    /// memory.md, the ways and how they have done: what the box has a copy of, by its path.
    nonisolated static func ours(_ p: String) -> Bool { p.range(of: "^(memory\\.md|skills/\\.record\\.json|skills/[^./][^/]*/(SKILL|before)\\.md)$", options: .regularExpression) != nil }
    static func files(in root: String) -> [String: String] {
        var o: [String: String] = [:]; let add = { (p: String) in if let t = try? String(contentsOfFile: root + "/" + p, encoding: .utf8), !t.isEmpty { o[p] = t } }; add("memory.md"); add("skills/.record.json")
        for d in (try? FileManager.default.contentsOfDirectory(atPath: root + "/skills")) ?? [] where !d.hasPrefix(".") { let d = d.precomposedStringWithCanonicalMapping; add("skills/\(d)/SKILL.md"); add("skills/\(d)/before.md") }; return o
    }
    func files() -> [String: String] { Self.files(in: root) }
}

/// The page about the box in the settings.
struct Chest: Rows {
    @ObservedObject var b: Brain; @Environment(\.colorScheme) var scheme; @State private var code = ""; @State private var typed = ""; @State private var note = ""; @State private var good = true; @State private var busy = false; @State private var sure = false; @State private var day = ""
    var s: Seat { b.seat! }
    func small(_ t: String) -> some View { Text(verbatim: t).font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
    func value(_ t: String, _ warn: Bool = false) -> some View { Text(verbatim: t).font(.system(size: 12)).foregroundStyle(warn ? .orange : .secondary) }
    func work(_ f: @escaping () async -> String?, done: String) { busy = true; note = ""; Task { let no = await f(); busy = false; good = no == nil; note = no ?? done } }
    static func state(_ b: Brain) -> String {
        guard let s = b.seat, s.there else { return "未连接" }; if s.safe == "shut" { return "未配对" }; return !s.known || !Seat.on ? "仅键盘鼠标" : s.ready ? "助手运行中" : "未存入密钥"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            group {
                row("助手运行于") { Pick(names: ["盒子", "本机"], at: Seat.on ? 0 : 1) { i in guard !b.busy else { note = "请等待当前任务完成"; good = false; return }; note = ""; Seat.on = i == 0; b.fresh(); b.objectWillChange.send() } }
                if s.known { rule; row("密钥") {
                    if !s.missing.isEmpty { Button(busy ? "正在存入…" : "存入盒子") { work({ await s.give() }, done: "已存入") }.buttonStyle(Try(strong: true)).disabled(busy) }
                    else if s.keys.isEmpty { value("未填写") } else { Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.green); value("已存于盒子") }
                } } else if s.there, s.safe == "shut" { rule; row("配对码") { box(TextField("", text: $typed, prompt: Text(verbatim: "XXXX-XXXX-XXXX-XXXX").foregroundColor(.gray)).onSubmit { pair() }, 190); Button("配对") { pair() }.buttonStyle(Try(strong: !typed.isEmpty)).disabled(busy || typed.isEmpty) }
                    small("请在已配对的电脑上生成配对码。").frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.bottom, 10) }
                if !note.isEmpty { Text(verbatim: note).font(.system(size: 11)).foregroundStyle(good ? Color.green : .orange).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.bottom, 10) }
            }
            group {
                if s.known {
                    row("配对码") { if code.isEmpty { Button("生成") { Task { code = await s.code() } }.buttonStyle(Quiet()) } else { Text(verbatim: code).font(.system(size: 13, weight: .medium, design: .monospaced)).textSelection(.enabled) } }
                    if !code.isEmpty { small("在新电脑的此页面输入，仅最新一个有效。").frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.bottom, 10) }
                    rule; row("存储") { value("已用 \(Int((used * 100).rounded()))%", used >= 0.8) }; rule
                }
                row("备份") { let D = s.days
                    if !day.isEmpty { value("恢复到 \(day)？"); Button("取消") { day = "" }.buttonStyle(Plain()); Button("恢复") { s.restore(day); note = "已恢复到 \(day)"; good = true; day = "" }.buttonStyle(Quiet()) }
                    else { value(D.isEmpty ? "暂无" : "\(D.count) 天"); if !D.isEmpty { Menu { ForEach(D, id: \.self) { d in Button(d) { day = d } } } label: { Text(verbatim: "恢复…") }.menuStyle(.button).buttonStyle(Quiet()).menuIndicator(.hidden).fixedSize() } } }
            }
            if s.known || s.safe == "shut" { group { Button { if sure { sure = false; code = ""; work({ await s.forget(); return s.keys.isEmpty ? nil : "操作失败，请重试" }, done: "已清除") } else { sure = true } } label: {
                Text(verbatim: !sure ? (s.known ? "清除盒子中的密钥" : "清空盒子") : s.known ? "再次点击确认，其他电脑需重新配对" : "再次点击确认，学习内容和密钥将全部删除").font(.system(size: 12)).foregroundStyle(.red).frame(maxWidth: .infinity, minHeight: 34).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(busy) } }
            Spacer(minLength: 0)
        }
    }
    func pair() { let c = typed; work({ await s.pair(c) ? nil : "配对码无效" }, done: "已配对"); typed = "" }
    private var used: Double { let f = s.about["free"] as? Double ?? 0, t = s.about["total"] as? Double ?? 0; return t > 0 ? 1 - f / t : 0 }
}

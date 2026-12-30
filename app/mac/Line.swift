// The line to the box over the USB cable (one JSON message per line), and the door for the agents on this Mac.
import AppKit

let data = NSHomeDirectory() + "/Library/Application Support/KVMBox", sock = data + "/sock", home = NSHomeDirectory() + "/Applications/KVMBox.app", version = 2
/// Always in the same order. Swift writes a dictionary down in another order each time, and to a maker's cache that is another beginning: everything read anew, at the full price.
func json(_ o: Any) -> Data { (try? JSONSerialization.data(withJSONObject: o, options: [.withoutEscapingSlashes, .sortedKeys])) ?? Data("{}".utf8) }
let hi: J = ["protocolVersion": "2025-06-18", "capabilities": [:] as J, "clientInfo": ["name": "KVMBox", "version": "1"]]
func object(_ d: Data) -> J? { (try? JSONSerialization.jsonObject(with: d)) as? J }

/// Cuts what comes in into lines.
struct Lines { var b = Data(); mutating func add(_ d: Data) -> [Data] { b.append(d); var L: [Data] = []; while let i = b.firstIndex(of: 10) { L.append(b.subdata(in: b.startIndex..<i)); b = b.subdata(in: (i + 1)..<b.endIndex) }; return L } }
func all(_ fd: Int32, _ d: Data) -> Bool { d.withUnsafeBytes { p in var i = 0; while i < d.count { let n = Darwin.write(fd, p.baseAddress! + i, d.count - i); if n <= 0 { if n < 0 && (errno == EAGAIN || errno == EINTR) { usleep(500); continue }; return false }; i += n }; return true } }

final class Line {
    var fd: Int32 = -1, watching = false, heard = 0.0, trusted = false, quit = false; let lock = NSLock(), clip = Clip(), work = DispatchQueue(label: "ask", attributes: .concurrent)
    var waiting: [Int: (Data?) -> Void] = [:], n = 0; var changed: () -> Void = {}, step: (String) -> Void = { _ in }, watched: (Bool) -> Void = { _ in }, said: (String) -> Void = { _ in }, point: (String, Data) async -> J = { _, _ in [:] }, task: (String, String, Bool, String) async -> [J] = { _, _, _, _ in [["type": "text", "text": "没有动：KVMBox 还没装好"]] }, allow: (String, String) async -> String? = { _, _ in "没有动：KVMBox 还没装好" }, dropped: () -> Void = {}
    /// "watch" only streams screen status. Permission to take the pointer is
    /// checked on the main thread, before the first input report.
    var draftOrder: Due.Send?
    var confirmed: @MainActor (String, String) -> String? = { _,_ in nil }
    var control: @MainActor () -> String = { "off" }
    /// Where our own line lies over the screen, for the box to leave out: `zone` while it works, `mine` what is there now. Both in the box's dots.
    private var zone: [Int] = [], mine: [Int] = []
    func ours(_ z: [Int], _ m: [Int]) { lock.lock(); let new = z != zone, told = m != mine; zone = z; mine = m; lock.unlock(); if new { hello() } else if told { send(["ours": m]) } }
    /// Where the sign lies (Marks.swift), in the box's dots; it goes along with everything the box is told about this computer.
    private var sign: [Int]?
    func lies(_ p: [Int]?) { lock.lock(); sign = p; lock.unlock() }
    func told() -> J {
        var r = now()
        if let t = r["t"] as? Double, let quiet = r["idle"] as? Double, Source.confirmed(t - quiet) {
            r["ownInput"] = true
        }
        lock.lock(); if let s = sign { r["sign"] = s }; lock.unlock(); return r
    }
    /// The assistant in the box (Seat.swift): what it says, what it asks, and that the box has just come or was started anew. `seated`: there is a window here for it. `way`: its way out to the makers.
    var mind: (J) -> Void = { _ in }, asks: (String, J) async -> Any = { _, _ in NSNull() }, greeted: () -> Void = {}, seated = false; lazy var way = Relay(self); private var far: [String: Caller] = [:]
    var there: Bool { fd >= 0 && uptime() - heard < 6 }
    /// What the box brings up, see Trace.swift.
    let trace = Trace()
    /// It was connected while the screen was open, so with the person there. Anybody can plug something into a locked Mac that calls itself our box, and would be told the password.
    var known = false
    var installed: Bool { Bundle.main.bundlePath == home || ProcessInfo.processInfo.environment["KVM_TRY"] != nil }

    func send(_ o: Any) { let d = json(o) + Data([10]); lock.lock(); defer { lock.unlock() }; if fd >= 0 { _ = all(fd, d) } }  // when the cable is out, read() notices and closes
    func hello() { lock.lock(); let z = zone, m = mine; lock.unlock(); let f = Fit(); trusted = AXIsProcessTrusted(); let nat = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
        send(["hello": ["os": "mac", "natural": nat, "screen": [f.w, f.h], "area": f.area, "ax": trusted, "installed": installed, "version": version, "can": ["quit", "trace", "raise", "control", "draft"] + (Peer.executable == nil ? [] : ["peer"]) + (seated ? ["confirm", "net", "agent"] : []), "ours": z] as J]); if !m.isEmpty { send(["ours": m]) } }

    func start() {
        Thread.detachNewThread { [self] in while !quit { if fd < 0 { connect() }; if fd >= 0 { read() } else { sleep(1) } } }
        Thread.detachNewThread { [self] in
            var last = 0.0
            while !quit {
                if fd >= 0, watching || uptime() - last > 1.5 { last = uptime(); if AXIsProcessTrusted() != trusted { hello(); DispatchQueue.main.async { self.changed() } }; send(["now": told()]) }
                usleep(watching ? 30_000 : 200_000)
            }
        }
    }
    /// Lets go of the port, for the installed one.
    func leave() { send(["bye": true]); usleep(200_000); quit = true; for _ in 0..<30 { if fd < 0 { break }; usleep(100_000) } }
    func connect() {
        guard let name = (try? FileManager.default.contentsOfDirectory(atPath: "/dev"))?.first(where: { $0.hasPrefix("cu.usbmodemKVM") }) else { return }
        let f = Darwin.open("/dev/" + name, O_RDWR | O_NOCTTY | O_NONBLOCK); guard f >= 0 else { return }; guard ioctl(f, TIOCEXCL) == 0 else { Darwin.close(f); return }
        var t = termios(); tcgetattr(f, &t); cfmakeraw(&t); t.c_cc.16 = 1; t.c_cc.17 = 0; tcsetattr(f, TCSANOW, &t); tcflush(f, TCIOFLUSH); _ = fcntl(f, F_SETFL, 0)
        known = false; fd = f; _ = all(f, Data([10])); mirror(); hello(); greeted()
        if installed { work.asyncAfter(deadline: .now() + 3) { [self] in if there { for (i, how) in ["initialize", "tools/list"].enumerated() { mcp(["jsonrpc": "2.0", "id": i, "method": how, "params": i == 0 ? hi : [:]] as J) { _ in } } } } }  // kept for agents that start before the box is plugged in
    }
    func read() {
        var L = Lines(), b = [UInt8](repeating: 0, count: 1 << 16)
        while !quit {  // never sit in read(): closing the port would wait for it for ever
            var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0); let k = poll(&p, 1, 300); if k == 0 || (k < 0 && errno == EINTR) { continue }; if k < 0 || p.revents & Int16(POLLIN) == 0 { break }
            let n = Darwin.read(fd, &b, b.count); if n <= 0 { break }
            for l in L.add(Data(b[0..<n])) where !l.isEmpty { if let m = object(l) { heard = uptime(); got(m, l) } }
        }
        lock.lock(); if fd >= 0 { tcflush(fd, TCIOFLUSH); Darwin.close(fd); fd = -1 }; known = false; watching = false; lock.unlock(); watched(false); drop(); DispatchQueue.main.async { self.changed() }
    }
    /// Nobody will answer these any more.
    func drop() { lock.lock(); let w = waiting; waiting = [:]; lock.unlock(); for f in w.values { f(nil) } }
    func got(_ m: J, _ raw: Data) {
        if m["hello"] != nil { watching = false; watched(false); drop(); hello(); greeted(); return }  // the box was started anew and asks who is there
        if let s = m["doing"] as? String { step(s); DispatchQueue.main.async { self.out(m) } }
        else if m["went"] != nil || m["seen"] != nil { DispatchQueue.main.async { self.out(m) } }
        else if let w = m["watch"] as? Bool { watching = w; watched(w); if !w { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if !self.watching { self.clip.back() } } } }
        else if let i = m["mcp"] as? Int { lock.lock(); let f = waiting.removeValue(forKey: i); lock.unlock(); f?(m["r"].map { $0 is NSNull ? Data() : json($0) } ?? Data()) }
        else if let e = m["mind"] as? J { DispatchQueue.main.async { self.mind(e) } }
        else if m["net"] != nil { way.got(m) }
        else if let i = m["id"] as? Int, let q = m["ask"] as? String {
            if q == "control" {
                DispatchQueue.main.async { [self] in
                    let state = watching && !locked() ? control() : "off"
                    send(["id": i, "data": state] as J)
                }
                return
            }
            if ["confirm", "clear", "mark", "later", "gate"].contains(q) { Task { send(["id": i, "data": await asks(q, m)] as J) }; return }
            if q == "agent" {  // it came to the box over the network, and is treated like those on this Mac. `sid`: the number of its conversation
                let s = m["sid"] as? String ?? ""; lock.lock(); if far.count > 100 { far = [:] }; let c = far[s] ?? Caller(); if !s.isEmpty { c.from = "net " + s }; far[s] = c; lock.unlock()
                agent(m["m"] as? J ?? [:], c) { [self] d in send(["id": i, "data": object(d) ?? NSNull()] as J) }; return
            }
            work.async { [self] in
                var r: Any = NSNull()
                switch q {
                case "now": r = told()
                case "tree": r = tree()
                case "clip": r = DispatchQueue.main.sync { (m["file"] as? String).map { clip.put(file: $0) } ?? clip.put(m["text"] as? String ?? "") }
                case "open": r = open(m["name"] as? String ?? "")
                case "quit": r = shut(m["name"] as? String ?? "")
                case "trace", "close": r = trace.answer(m)
                case "state": r = ["state": state(m["name"] as? String ?? "")]
                case "draft":
                    r = DispatchQueue.main.sync { () -> Bool in
                        guard self.watching, !locked(), let order = self.draftOrder,
                              order.file == nil, order.group != true, !order.text.isEmpty,
                              order.id == m["account"] as? String, order.to == m["name"] as? String,
                              !windowsOf(["WeChat","微信"]).isEmpty,
                              let pid = front()?.processIdentifier,
                              running("WeChat").contains(where: { $0.processIdentifier == pid }) else { return false }
                        switch m["stage"] as? String {
                        case "begin": return self.clip.beginDraft()
                        case "match": return self.clip.matchDraft(order.text)
                        default: return false
                        }
                    }
                case "peer":
                    // Local comparison only, on an active, unlocked connection.
                    if DispatchQueue.main.sync(execute: { self.watching && !locked() }) {
                        let evidence = DispatchQueue.main.sync {
                            self.confirmed(m["account"] as? String ?? "", m["name"] as? String ?? "")
                        }
                        let reply = Peer.check(m, confirmed: evidence)
                        if DispatchQueue.main.sync(execute: { self.watching && !locked() }) { r = reply }
                    }
                case "wins": r = windowsOf(m["names"] as? [String] ?? ["WeChat", "微信"])
                case "raise": r = lift(m["name"] as? String ?? "")
                case "over": let f = Fit(); r = floating(over: running(m["name"] as? String ?? "").first?.processIdentifier ?? 0).map { o in ["name": o.name, "boxes": o.boxes.map { f.box($0) }] as J }
                case "point": let t = self.point, s = DispatchSemaphore(value: 0); Task { r = await t(m["thing"] as? String ?? "", Data(base64Encoded: m["picture"] as? String ?? "") ?? Data()); s.signal() }; s.wait()
                default: break
                }
                send(["id": i, "data": r])
            }
        }
    }
    /// An agent's message goes to the box as it is. What the box said about itself is kept, so that an agent may start before the box is plugged in.
    /// `more`: the list in it is still being written, its next lines follow under the number that is given back (Live.swift).
    /// `there`: the window of another computer it may press in (Far.swift). Stands next to the message and not in it: an agent cannot say that.
    @discardableResult func mcp(_ m: J, more: Bool = false, there inside: String? = nil, _ back: @escaping (Data) -> Void) -> Int {
        let how = m["method"] as? String ?? "", keep = data + "/mcp-" + how.replacingOccurrences(of: "/", with: "-") + ".json", id = m["id"] ?? NSNull()
        let lost = { (why: String) in
            if m["id"] == nil { return back(Data()) }
            if ["initialize", "tools/list"].contains(how), let d = FileManager.default.contents(atPath: keep), var o = object(d) { o["id"] = id; return back(json(o)) }
            back(json(how == "tools/call" ? ["jsonrpc": "2.0", "id": id, "result": ["isError": true, "content": [["type": "text", "text": why]]] as J] as J : ["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": why] as J]))
        }
        guard there else { lost("没找到键鼠盒子：看看它的 USB 线插好没有。"); return 0 }
        lock.lock(); n += 1; let i = n; waiting[i] = { d in guard let d else { return lost("盒子中途断开了，这一步做没做完不知道。先 look 看一眼，再决定要不要重做。") }; if ["initialize", "tools/list"].contains(how), !d.isEmpty { try? d.write(to: URL(fileURLWithPath: keep), options: .atomic) }; back(how == "tools/call" ? Level.told(d) : d) }; lock.unlock(); var o: J = ["mcp": i, "m": m]; if more { o["more"] = 1 }; if let inside { o["there"] = inside }; send(o); return i
    }
    /// To the assistant in the box, see `got` in brain.py. Nil: no answer, or the cable came out.
    func mind(_ how: String, _ j: J = [:], wait: Double = 8) async -> Any? {
        guard there else { return nil }; let d: Data? = await withCheckedContinuation { c in
            lock.lock(); n += 1; let i = n; waiting[i] = { c.resume(returning: $0) }; lock.unlock(); send(j.merging(["mind": i, "do": how]) { _, b in b })
            if wait.isFinite { work.asyncAfter(deadline: .now() + wait) { [self] in lock.lock(); let f = waiting.removeValue(forKey: i); lock.unlock(); f?(nil) } }
        }; return d.flatMap { try? JSONSerialization.jsonObject(with: $0) }
    }
    /// The lock screen. Only Away.swift calls this; what agents say never gets here. "open", "wrong", "hand", "busy", "failed", or "" when the box does not answer.
    func unlock(_ word: String) async -> String {
        guard there, known else { return "busy" }; let d: Data? = await withCheckedContinuation { c in
            lock.lock(); n += 1; let i = n; waiting[i] = { c.resume(returning: $0) }; lock.unlock(); send(["unlock": i, "word": word] as J)
            work.asyncAfter(deadline: .now() + 40) { [self] in lock.lock(); let f = waiting.removeValue(forKey: i); lock.unlock(); f?(nil) }
        }; return d.flatMap(object)?["state"] as? String ?? ""
    }
    /// What an agent says: ours is the tool `task`, everything else goes to the box. `who` and `mine` belong to this agent's connection.
    /// `from`: the conversation on the other side, as far as it says which one it is.
    /// Whatever speaks MCP may come, we only write the names we know the way people do. Most do not say which conversation it is: then what they had put on the list is told to the next one with the same name.
    final class Caller {
        var who = "另一个 AI", doing: String?, from = "", named = false
        var home: String { from.isEmpty && named ? "by " + who : from }
        static let names: KeyValuePairs = ["claude": "Claude", "codex": "Codex", "cursor": "Cursor", "gemini": "Gemini CLI", "windsurf": "Windsurf", "deepseek": "DeepSeek", "opencode": "OpenCode", "qwen": "Qwen Code", "kimi": "Kimi", "cline": "Cline", "trae": "Trae", "visual studio code": "VS Code"]
        func name(_ i: J?) {
            guard let n = (i?["title"] as? String ?? i?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return }; let l = ((i?["name"] as? String ?? "") + " " + n).lowercased(); named = true
            who = Self.names.first { l.range(of: "\\b" + $0.key + "\\b", options: .regularExpression) != nil }?.value ?? String(n.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(30))
        }
    }
    /// The list of what waits (Away.swift): its answer, or nil when it is a job for now. `fresh`: what came of things that this conversation had put there.
    var waits: (J, Caller) async -> [J]? = { _, _ in nil }, fresh: (String) -> String? = { _ in nil }
    /// What the box tells of its steps goes to the book of what has gone out (Sent.swift). `twice`: has this gone out already? `noted`: what an agent has to know about the list after its own steps.
    var out: (J) -> Void = { _ in }, twice: ([String]) async -> String? = { _ in nil }, noted: (Caller, Bool) async -> String? = { _, _ in nil }
    /// The agents that use the keyboard and the mouse themselves just now, the first one really does, the others are told to wait. `used`: when one last did.
    private var hands: [(id: Int, who: String, about: String)] = [], turn = 0, lately = -999.0
    /// What that one is doing, as it says itself, or at least who it is.
    var aim: String { lock.lock(); defer { lock.unlock() }; return hands.first.map { $0.about.isEmpty ? "\($0.who) 正在操作" : $0.about } ?? "" }
    private static func words(_ v: Any?) -> String { (v as? String ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
    var hand: String? { lock.lock(); defer { lock.unlock() }; return hands.first?.who }; var used: Double { lock.lock(); defer { lock.unlock() }; return hands.isEmpty ? lately : uptime() }
    private func takes(_ who: String, _ about: String) -> Int { lock.lock(); defer { lock.unlock() }; turn += 1; hands.append((turn, who, about)); return turn }
    private func gives(_ n: Int) { lock.lock(); hands.removeAll { $0.id == n }; lately = uptime(); lock.unlock() }
    private func news(_ o: [J], _ c: Caller) -> [J] { fresh(c.home).map { o + [["type": "text", "text": "（你之前排队的事）" + $0]] } ?? o }
    func agent(_ m: J, _ c: Caller, _ back: @escaping (Data) -> Void) {
        var m = m; let how = m["method"] as? String ?? "", p = m["params"] as? J ?? [:], a = p["arguments"] as? J ?? [:], id = m["id"] ?? NSNull()
        if how == "notifications/cancelled", let d = c.doing, d == "\(p["requestId"] ?? "")" { c.doing = nil; DispatchQueue.main.async { self.dropped() } }
        if how == "initialize" { c.name(p["clientInfo"] as? J) }
        if c.from.isEmpty, let t = p["_meta"] as? J { c.from = t["threadId"] as? String ?? (t["x-codex-turn-metadata"] as? J)?["thread_id"] as? String ?? "" }
        if how == "tools/call", p["name"] as? String == "task" {
            var g = (a["goal"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines); if g.isEmpty, let s = Due.Send(a["send"]) { g = "用 chat 这一步在微信里发，一个字都不要改：\(s.step)" }; let goal = g
            Task { if let o = await self.waits(a, c) { return back(json(["jsonrpc": "2.0", "id": id, "result": ["content": self.news(o, c)]] as J)) }; c.doing = "\(id)"; let o = self.news(await self.task(goal, c.who, a["picture"] as? Bool ?? true, Self.words(a["title"])), c); if !((o.first?["text"] as? String ?? "").hasPrefix("还在做")) { c.doing = nil }; back(json(["jsonrpc": "2.0", "id": id, "result": ["content": o]] as J)) }; return
        }
        let does = how == "tools/call" && p["name"] as? String == "do", S = does && Level.marked(Brain.lines(a["steps"])) ? Brain.lines(a["steps"]).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) } : []
        if !S.isEmpty, a["again"] as? Bool != true { Task { if let no = await self.twice(S) { back(json(["jsonrpc": "2.0", "id": id, "result": ["content": [["type": "text", "text": "没有动：" + no]]] as J] as J)) } else { self.go(m, c, back) } }; return }
        go(m, c, back)
    }
    private func go(_ m0: J, _ c: Caller, _ back: @escaping (Data) -> Void) {
        var m = m0; let how = m["method"] as? String ?? "", p = m["params"] as? J ?? [:], id = m["id"] ?? NSNull(), does = how == "tools/call" && p["name"] as? String == "do"; var a = p["arguments"] as? J ?? [:]; let about = Self.words(a["about"]); a["again"] = nil; a["about"] = nil  // both are for us, the box does not know them
        if does {  // what the agent says about a yes does not count, only the click or the setting does (Level.swift)
            let steps = Brain.lines(a["steps"]), said = (a["approved"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), free = Level.now == .free
            let with = { (yes: String?) -> J in var a = a, p = p, m = m; a["steps"] = steps; a["approved"] = yes; p["arguments"] = a; m["params"] = p; return m }
            if free || !Level.marked(steps) { m = with(free ? Level.yes(.free, said) : nil) } else {
                let me = "\(id)", first = c.doing == nil; if first { c.doing = me }; Task {
                    let no = await self.allow(steps, c.who), gone = first && c.doing != me; if c.doing == me { c.doing = nil }
                    if no == nil, !gone { self.press(with(Level.yes(.ask, said)), c, about, back) } else { back(json(["jsonrpc": "2.0", "id": id, "result": ["content": [["type": "text", "text": no ?? "没有动：已经取消了"]]] as J] as J)) }
                }; return
            }
        }
        if does { press(m, c, about, back) } else { pass(m, c, back) }
    }
    /// An agent's own steps. With the answer it hears what they mean for the list.
    private func press(_ m: J, _ c: Caller, _ about: String, _ back: @escaping (Data) -> Void) {
        let n = takes(c.who, about), steps = Brain.lines(((m["params"] as? J)?["arguments"] as? J)?["steps"]), did = steps.split(whereSeparator: \.isNewline).contains { $0.range(of: "^\\s*(click|fill|paste|key|chat|at|drag)\\b", options: .regularExpression) != nil }
        pass(m, c) { d in Task {
            let t = await self.noted(c, did); self.gives(n); guard let t, var o = object(d), var r = o["result"] as? J, let l = r["content"] as? [J] else { return back(d) }; r["content"] = l + [["type": "text", "text": "（清单）" + t]]; o["result"] = r; back(json(o))
        } }
    }
    private func pass(_ m: J, _ c: Caller, _ back: @escaping (Data) -> Void) {
        let how = m["method"] as? String ?? ""
        mcp(m) { d in
            guard var o = object(d), var r = o["result"] as? J else { return back(d) }
            if how == "tools/call", var l = r["content"] as? [J] {
                if let t = l.first?["text"] as? String, t.hasPrefix("有人在用电脑，等了") || t.hasPrefix("控制已暂停：等了") { l[0]["text"] = t + "。不急的事用 task 排队（when: away），等他走开再做" }
                r["content"] = self.news(l, c)
            } else if how == "tools/list", let l = r["tools"] as? [J] { r["tools"] = [taskTool] + l.map { Level.told($0) } } else if how == "initialize", let s = r["instructions"] as? String { r["instructions"] = "要办一件完整的事，用 task 交代清楚就行，屏幕上的操作由这台电脑上的操作员来做。" + s } else { return back(d) }
            o["result"] = r; back(json(o))
        }
    }
    /// Agents' processes (KVMBox mcp) come in here.
    func door() {
        try? FileManager.default.createDirectory(atPath: data, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); unlink(sock); let s = unix { bind($0, $1, $2) }; guard s >= 0, listen(s, 16) == 0 else { return }; chmod(sock, 0o600)
        Thread.detachNewThread { [self] in
            while true {
                let c = accept(s, nil, nil); if c < 0 { continue }
                Thread.detachNewThread { [self] in
                    var L = Lines(), b = [UInt8](repeating: 0, count: 1 << 16); let w = NSLock(), who = Caller(); var alive = true
                    while true { let n = Darwin.read(c, &b, b.count); if n <= 0 { break }; for l in L.add(Data(b[0..<n])) { if let m = object(l) { if let t = m["say"] as? String { DispatchQueue.main.async { self.said(t) }; continue }; if let f = m["from"] as? String, m["method"] == nil { who.from = String(f.prefix(80)); continue }; agent(m, who) { d in if !d.isEmpty { w.lock(); if alive { _ = all(c, d + Data([10])) }; w.unlock() } } } } }
                    w.lock(); alive = false; Darwin.close(c); w.unlock(); if who.doing != nil { DispatchQueue.main.async { self.dropped() } }  // the agent is gone, nobody waits for it
                }
            }
        }
    }
}
/// Only one of us at a time: two would take each other's words off the cable.
func alone() -> Bool { try? FileManager.default.createDirectory(atPath: data, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); let f = Darwin.open(data + "/lock", O_RDWR | O_CREAT | O_CLOEXEC, 0o600); return f < 0 || flock(f, LOCK_EX | LOCK_NB) == 0 }
func unix(_ f: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
    let s = socket(AF_UNIX, SOCK_STREAM, 0); var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX); withUnsafeMutablePointer(to: &a.sun_path) { $0.withMemoryRebound(to: CChar.self, capacity: 104) { _ = strlcpy($0, sock, 104) } }
    let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }; if r != 0 { Darwin.close(s); return -1 }; return s
}
/// To the background program; started when it is not there.
func reach() -> Int32 {
    for k in 0..<100 { let s = unix { Darwin.connect($0, $1, $2) }; if s >= 0 { return s }; if k % 30 == 0, tool("/bin/launchctl", "kickstart", "gui/\(getuid())/\(label)") != 0, k > 0 || !FileManager.default.fileExists(atPath: agent) { tool("/usr/bin/open", "-g", FileManager.default.fileExists(atPath: home) ? home : Bundle.main.bundlePath) }; usleep(100_000) }
    return -1
}
func bridge() -> Never {
    let s = reach(); if s < 0 { FileHandle.standardError.write(Data("KVMBox does not start\n".utf8)); exit(1) }
    if let f = env["CLAUDE_CODE_SESSION_ID"] ?? env["CODEX_THREAD_ID"], !f.isEmpty { _ = all(s, json(["from": f]) + Data([10])) }  // so that this conversation hears of what it has put on the list
    Thread.detachNewThread { var b = [UInt8](repeating: 0, count: 1 << 16); while true { let n = read(s, &b, b.count); if n <= 0 { exit(0) }; _ = all(1, Data(b[0..<n])) } }
    var b = [UInt8](repeating: 0, count: 1 << 16), L = Lines()
    while true { let n = read(0, &b, b.count); if n <= 0 { break }; for l in L.add(Data(b[0..<n])) where !l.isEmpty { _ = all(s, l + Data([10])) } }
    sleep(1); exit(0)
}
/// Ends when that thing on the list is done. Run in the background by an agent that wants to go on afterwards. A new version of the program in between does not end it.
func waitFor(_ n: Int) -> Int32 {
    while true {
        let s = reach(); if s < 0 { print("KVMBox 没有启动"); return 1 }; defer { Darwin.close(s) }; var L = Lines(), b = [UInt8](repeating: 0, count: 1 << 16)
        let ask = { _ = all(s, json(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "task", "arguments": ["number": n, "wait": true, "picture": false] as J] as J] as J) + Data([10])) }; ask()
        reading: while true { let k = read(s, &b, b.count); if k <= 0 { break reading }; for l in L.add(Data(b[0..<k])) { let t = said((object(l)?["result"] as? J)?["content"]); if t.hasPrefix("还没做") { usleep(200_000); ask() } else { print(t); return t.hasPrefix("做完了") ? 0 : 2 } } }
        sleep(2)
    }
}
func byHand(_ a: [String]) -> Int32 {
    if a[0] == "wait" { guard a.count == 2, let n = Int(a[1].replacingOccurrences(of: "#", with: "")) else { print("KVMBox wait 号码"); return 1 }; return waitFor(n) }
    let s = reach(); if s < 0 { print("KVMBox 没有启动"); return 1 }; var arg: J = ["picture": a.contains("--picture")]
    if a[0] == "say" { _ = all(s, json(["say": a.dropFirst().joined(separator: " ")]) + Data([10])); usleep(100_000); return 0 }
    if a[0] == "do" { arg["steps"] = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self); arg["approved"] = a.dropFirst().filter { $0 != "--picture" }.joined(separator: " ") }
    if a[0] == "task" { arg = ["goal": a.dropFirst().joined(separator: " ")] }
    let ask = { _ = all(s, json(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": a[0], "arguments": arg] as J] as J) + Data([10])) }; ask(); var L = Lines(), b = [UInt8](repeating: 0, count: 1 << 16)
    while true {
        let n = read(s, &b, b.count); if n <= 0 { return 1 }
        for l in L.add(Data(b[0..<n])) { var more = false; for c in ((object(l)?["result"] as? J)?["content"] as? [J]) ?? [["text": String(decoding: l, as: UTF8.self)]] { if let t = c["text"] as? String { print(t); if a[0] == "task", t.hasPrefix("还在做") { arg = [:]; ask(); more = true } } else if let p = c["data"] as? String, let d = Data(base64Encoded: p) { try? d.write(to: URL(fileURLWithPath: data + "/screen.jpg")); print("截图 " + data + "/screen.jpg") } }; if !more { return 0 } }
    }
}

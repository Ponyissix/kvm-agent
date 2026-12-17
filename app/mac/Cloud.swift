// Ears at Alibaba Cloud, one of two. `live`: a model that listens and thinks at once; back comes what was said and whether it was meant for the computer.
// It never speaks and does nothing itself, the assistant in the box does the work. `words`: the recognizer, which only writes down and gets more right. The owner's voice, 20 sentences: macOS 8 right, live 13 to 15, words 15 to 17. So `words` is the default (the owner, the same day: 默认换成 3.1).
// `type`: neither, they speak with an input method of their own (Typist.swift).
// The box has the key and gives us a pass for half an hour; nothing is read from the keychain, so macOS has nothing to ask. Without a pass, without the net, or when no answer comes, the recognizer of macOS goes on (Voice.swift).
import Foundation

final class Cloud: NSObject {
    enum Kind: String, CaseIterable { case words, live, mac, type
        var name: String { switch self { case .live: return "实时模型"; case .words: return "语音识别 3.1"; case .mac: return "本机"; case .type: return "输入法" } }
        var means: String { switch self { case .live: return "边听边判断是不是在跟电脑说话，断网时改用本机"; case .words: return "只把话写成字，更准，断网时改用本机"; case .mac: return "声音不离开这台电脑，准确度较低"; case .type: return "弹出输入框，用你的语音输入法说，可以分几段，按回车发送" } }
    }
    static let maker = "qwen", host = "wss://dashscope.aliyuncs.com/api-ws/v1/"
    static var kind: Kind { get { UserDefaults.standard.string(forKey: "ears").flatMap(Kind.init) ?? .words } set { UserDefaults.standard.set(newValue.rawValue, forKey: "ears") } }
    static var on: Bool { kind == .live || kind == .words }
    static var address: URL?
    /// What opens the door there. Nil: no key, or it cannot be reached now.
    static var pass: () async -> String? = { nil }
    private static var kept: (String, Double)?
    /// From the box, and the same one again for the next twenty minutes.
    @MainActor static func ticket(_ b: Brain, _ l: Line) async -> String? {
        if let k = kept, uptime() < k.1 { return k.0 }; guard on, able(b) else { return nil }
        guard let t = (await l.mind("pass", wait: 6) as? J)?["pass"] as? String else { return nil }; kept = (t, uptime() + 1200); return t
    }
    /// Why it does not stand, for the settings. Tried once when the program starts and when the person chooses: not only when they speak.
    @MainActor static var trouble = ""; private static var trial: Cloud?
    @MainActor static func check(_ b: Brain, _ l: Line, again: Int = 0, _ told: @escaping () -> Void = {}) {
        guard on else { trouble = ""; return }; let say = { (w: String) in trouble = w; trial = nil; UserDefaults.standard.set(w.isEmpty ? "ok" : w, forKey: "ears state"); told() }
        guard able(b) else { if again > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 10) { check(b, l, again: again - 1, told) } } else { trouble = "" }; return }
        Task { @MainActor in
            guard let p = await ticket(b, l) else { say("连不上阿里云，目前在本机识别"); return }
            let c = Cloud([]); trial = c; c.stood = { say(""); c.close() }; c.lost = { say("连不上阿里云，目前在本机识别：" + $0) }; c.dial(p)
        }
    }
    @MainActor static func able(_ b: Brain) -> Bool { b.seat?.has(maker) == true }
    /// Whom they write to: names that nobody can spell from the sound alone.
    static var people: () -> [String] = { [] }
    static let pause = 800  // ms of silence that end a sentence. With 650 下午就行 became 下午六点

    /// The words as they come; a sentence is over, and that is what is wanted ("" when it was nothing for us); it is gone. `upTo`: how far into the sound that goes, in seconds. All on the main thread.
    var part: (String) -> Void = { _ in }
    var wish: (_ t: String, _ upTo: Double) -> Void = { _, _ in }
    var lost: (String) -> Void = { _ in }
    /// The line stands.
    var stood: () -> Void = {}

    private let q = DispatchQueue(label: "cloud"), names: [String]; private var net: URLSession?, task: URLSessionWebSocketTask?
    private let live = Cloud.kind == .live, id = UUID().uuidString; private var waits: [Data] = [], rest = Data(), ready = false, over = false
    private struct Turn { var id = "", end = 0.0, text = "", skip = false, stopped = false, written = false, judged = false }
    /// Sentences that were begun and have no answer yet. The answers come in the same order.
    private var turns: [Turn] = []
    init(_ n: [String]) { names = n }

    /// It only says whether something is meant for us. The words are the ones it has written down: what it hands over in its own words is wrong far too often (先问我再发 became 先给我，我再发, and 窗口也关了 was left out).
    private static let rules = "你替这台电脑上的助手听用户说话。用户每说完一句，马上调用一次工具，自己不说话、不回答、不反问。\n- 用户要电脑做事、提问、回答助手的问题（比如「可以」「不要」「发」）、喊停、补充或改口：调用 do。\n- 只有明显不是说给电脑听的（跟旁边的人说话、视频或音乐里的声音、咳嗽、单独一声「嗯」）才调用 skip。拿不准就调用 do。"
    private static let tools: [J] = [("do", "这句话是说给电脑听的，交给助手"), ("skip", "这一段不是说给电脑听的")].map { ["type": "function", "function": ["name": $0.0, "description": $0.1, "parameters": ["type": "object", "properties": [:] as J] as J] as J] }
    /// Names that nobody can spell from the sound alone.
    private var words: J { var w = J(); for n in names { let t = n.trimmingCharacters(in: .whitespaces); if t.count > 1, t.count < 16 { w[t] = t == n && first.contains(t) ? 50 : 4 } }; return w }
    private let first = Set(Cloud.people().prefix(40))

    func dial(_ pass: String) { q.async { [self] in
        guard !over else { return }; var r = URLRequest(url: Self.address ?? URL(string: Self.host + (live ? "realtime?model=qwen-audio-3.1-realtime-flash" : "inference"))!); r.setValue("Bearer " + pass, forHTTPHeaderField: "Authorization"); r.timeoutInterval = 8
        let n = URLSession(configuration: .ephemeral), t = n.webSocketTask(with: r); t.maximumMessageSize = 4 << 20; net = n; task = t; t.resume(); read(t)
        if !live { order("run-task", ["task_group": "audio", "task": "asr", "function": "recognition", "model": "qwen-audio-3.1-asr-flash-streaming", "input": [:] as J, "parameters": ["format": "pcm", "sample_rate": 16000, "max_sentence_silence": Self.pause, "vad_model": "near_meeting_16k", "vocabulary": words] as J]) }
        else { send(["type": "session.update", "session": ["modalities": ["text"], "instructions": Self.rules, "input_audio_format": "pcm", "input_audio_transcription": ["corpus": ["vocabulary": words] as J] as J, "max_history_turns": 4, "turn_detection": ["type": "server_vad", "silence_duration_ms": Self.pause] as J, "tools": Self.tools] as J]) }
        q.asyncAfter(deadline: .now() + 6) { [weak self] in if let self, !self.ready { self.fail("没有连上") } }
    } }
    /// 16000 a second, one channel, 16 bits. What is said before the line stands waits here.
    func hear(_ d: Data) { q.async { [self] in
        guard !over else { return }; rest.append(d)
        while rest.count >= 1600 { let p = Data(rest.prefix(1600)); rest = Data(rest.dropFirst(1600)); if ready { push(p) } else if waits.count < 1200 { waits.append(p) } }
    } }
    private func order(_ a: String, _ p: J) { send(["header": ["action": a, "task_id": id, "streaming": "duplex"] as J, "payload": p]) }
    private func push(_ p: Data) { if !live { task?.send(.data(p)) { [weak self] e in if let e, let self { self.q.async { self.fail(e.localizedDescription) } } }; return }; send(["type": "input_audio_buffer.append", "audio": p.base64EncodedString()]) }
    /// Nothing more comes. A second of silence at once: so it does not wait for one.
    func end() { let z = Data(count: 32000); hear(z); if !live { q.async { if self.ready, !self.over { self.order("finish-task", ["input": [:] as J]) } } } }
    func cut() { q.async { self.fail("断开") } }
    func close() { q.async { [self] in over = true; hang() } }
    private func hang() { task?.cancel(with: .normalClosure, reason: nil); task = nil; net?.finishTasksAndInvalidate(); net = nil; waits = [] }
    private func fail(_ why: String) { guard !over else { return }; over = true; hang(); DispatchQueue.main.async { self.lost(why) } }

    private func send(_ j: J) {
        guard let t = task, let d = try? JSONSerialization.data(withJSONObject: j.merging(["event_id": UUID().uuidString]) { a, _ in a }) else { return }
        t.send(.string(String(decoding: d, as: UTF8.self))) { [weak self] e in if let e, let self { self.q.async { self.fail(e.localizedDescription) } } }
    }
    private func read(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] r in guard let self else { return }; self.q.async {
            switch r {
            case .failure(let e): self.fail(e.localizedDescription)
            case .success(let m): if case .string(let s) = m, let j = object(Data(s.utf8)) { self.got(j) }; if !self.over { self.read(t) }
            }
        } }
    }
    private func answered() {
        let t = turns.removeFirst(), w = t.skip ? "" : t.text.trimmingCharacters(in: .whitespacesAndNewlines); DispatchQueue.main.async { self.wish(w, t.end) }  // when it does not say what to do with it the words count: nothing that was said may get lost
    }
    private func through() { while let t = turns.first, t.written, t.judged { answered() } }
    /// What the recognizer says.
    private func wrote(_ h: J, _ j: J) {
        switch h["event"] as? String ?? "" {
        case "task-started": if !ready { ready = true; DispatchQueue.main.async { self.stood() }; let w = waits; waits = []; w.forEach(push) }
        case "result-generated":
            guard let s = ((j["payload"] as? J)?["output"] as? J)?["sentence"] as? J, s["heartbeat"] as? Bool != true, let t = s["text"] as? String, !t.isEmpty else { return }
            let end = ((s["end_time"] as? NSNumber)?.doubleValue ?? 0) / 1000; if s["sentence_end"] as? Bool == true { DispatchQueue.main.async { self.wish(t.trimmingCharacters(in: .whitespacesAndNewlines), end) } } else { DispatchQueue.main.async { self.part(t) } }
        case "task-failed": fail(h["error_message"] as? String ?? "出错")
        default: break
        }
    }
    private func got(_ j: J) {
        if let h = j["header"] as? J { wrote(h, j); return }
        let id = j["item_id"] as? String ?? "", i = turns.firstIndex { $0.id == id }
        switch j["type"] as? String ?? "" {
        case "session.updated": if !ready { ready = true; DispatchQueue.main.async { self.stood() }; let w = waits; waits = []; w.forEach(push) }
        case "input_audio_buffer.speech_started": turns.append(Turn(id: id))
        case "input_audio_buffer.speech_stopped": if let i { turns[i].stopped = true; turns[i].end = ((j["audio_end_ms"] as? NSNumber)?.doubleValue ?? 0) / 1000 }
        case "conversation.item.input_audio_transcription.delta":
            let t = (j["text"] as? String ?? "") + (j["stash"] as? String ?? ""); if let i, !t.isEmpty { turns[i].text = t; DispatchQueue.main.async { self.part(t) } }
        case "conversation.item.input_audio_transcription.completed", "conversation.item.input_audio_transcription.failed":
            if let i { if let t = j["transcript"] as? String { turns[i].text = t }; turns[i].written = true; through() }
        case "response.created":  // it is about the last one that is over. An earlier one that got no answer counts as it is
            guard let k = turns.lastIndex(where: \.stopped) else { return }; for i in 0..<k { turns[i].judged = true }; through()
        case "response.function_call_arguments.done":
            if let i = turns.firstIndex(where: { $0.stopped && !$0.judged }), j["name"] as? String == "skip" { turns[i].skip = true }
            if let c = j["call_id"] as? String { send(["type": "conversation.item.create", "item": ["type": "function_call_output", "call_id": c, "output": "好"]]) }
        case "response.done": if let i = turns.firstIndex(where: { $0.stopped && !$0.judged }) { turns[i].judged = true; through() }
        case "error": fail(((j["error"] as? J)?["message"] as? String) ?? "出错")
        default: break
        }
    }
}

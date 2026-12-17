// Which model does the thinking, and how to talk to it. Any model will do: three ways of talking cover practically all there are,
//   messages    Anthropic's Messages
//   chat        OpenAI's Chat Completions, which nearly everybody else copies, the programs that run a model on one's own computer too
//   responses   OpenAI's Responses: their newest models use tools only there
// The conversation is kept in Anthropic's form. The other two are translated on the way out and on the way back, here and nowhere else.
import Foundation
import Security

enum Way: String, CaseIterable {
    case messages, chat, responses
    var tail: String { self == .messages ? "/messages" : self == .chat ? "/chat/completions" : "/responses" }
    var name: String { self == .messages ? "Anthropic" : self == .chat ? "OpenAI Chat" : "OpenAI Responses" }
}

/// Where a model lives. `url` is where the API begins (…/v1). `keys` is the page that gives out keys.
struct Maker: Identifiable, Equatable {
    var id, name, url: String, way: Way, keys = "", models: [String] = [], extra: J = [:], own = false
    static func == (a: Maker, b: Maker) -> Bool { a.id == b.id && a.name == b.name && a.url == b.url && a.way == b.way && a.models == b.models }
    var host: String { URL(string: url)?.host?.lowercased() ?? "" }
    var near: Bool { isNear(host) }
    /// Those on one's own computer ask for none; somebody's own server may or may not.
    var keyless: Bool { own || near }
}
let known = [
    Maker(id: "claude", name: "Claude", url: "https://api.anthropic.com/v1", way: .messages, keys: "https://platform.claude.com/settings/keys", models: ["claude-sonnet-5-5", "claude-opus-5-5", "claude-haiku-5-5"]),
    Maker(id: "openai", name: "OpenAI", url: "https://api.openai.com/v1", way: .responses, keys: "https://platform.openai.com/api-keys", models: ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"]),
    Maker(id: "gemini", name: "Gemini", url: "https://generativelanguage.googleapis.com/v1beta/openai", way: .chat, keys: "https://aistudio.google.com/apikey"),
    Maker(id: "deepseek", name: "DeepSeek", url: "https://api.deepseek.com/anthropic/v1", way: .messages, keys: "https://platform.deepseek.com/api_keys", models: ["deepseek-flash", "deepseek-v4-pro"]),
    Maker(id: "qwen", name: "千问（百炼）", url: "https://dashscope.aliyuncs.com/compatible-mode/v1", way: .chat, keys: "https://bailian.console.aliyun.com/model/settings/api-key", models: ["qwen4-max"]),
    Maker(id: "kimi", name: "Kimi", url: "https://api.moonshot.cn/v1", way: .chat, keys: "https://platform.kimi.com/console/api-keys"),
    Maker(id: "glm", name: "智谱 GLM", url: "https://open.bigmodel.cn/api/paas/v4", way: .chat, keys: "https://bigmodel.cn/usercenter/apikeys"),
    Maker(id: "ark", name: "豆包（火山方舟）", url: "https://ark.cn-beijing.volces.com/api/v3", way: .chat, keys: "https://ark.volcengine.com/region:cn-beijing/apikey"),
    Maker(id: "openrouter", name: "OpenRouter", url: "https://openrouter.ai/api/v1", way: .chat, keys: "https://openrouter.ai/keys"),
    Maker(id: "ollama", name: "Ollama（这台电脑）", url: "http://localhost:11434/v1", way: .chat),
    Maker(id: "lmstudio", name: "LM Studio（这台电脑）", url: "http://localhost:1234/v1", way: .chat),
]
let hints = ["claude-sonnet-5-5": "均衡", "claude-opus-5-5": "能力最强", "claude-haiku-5-5": "价格最低", "gpt-6.3-astra": "能力最强", "gpt-6.1-terra": "速度快", "gpt-6-luna": "价格最低", "deepseek-flash": "速度快", "deepseek-v4-pro": "不支持图片", "qwen4-max": "价格较高", "qwen3.8-omni-flash": "速度快，价格低"]

/// The models people add themselves: a file that may be edited by hand and passed on, there is no key in it.
enum Shelf {
    static let file = data + "/models.json"
    static func read() -> [Maker] {
        (FileManager.default.contents(atPath: file).flatMap(object)?["models"] as? [J] ?? []).compactMap(maker)
    }
    static func maker(_ j: J) -> Maker? {
            guard let u = j["url"] as? String, !u.isEmpty else { return nil }; let (url, way) = tidy(u), model = j["model"] as? String ?? "", name = j["name"] as? String ?? ""
            return Maker(id: j["id"] as? String ?? "own-" + url, name: name.isEmpty ? (model.isEmpty ? url : model) : name, url: url, way: (j["way"] as? String).flatMap(Way.init) ?? way ?? .chat, models: model.isEmpty ? [] : [model], extra: j["extra"] as? J ?? [:], own: true)
    }
    static func plain(_ m: Maker) -> J { var j: J = ["id": m.id, "name": m.name, "url": m.url, "way": m.way.rawValue, "model": m.models.first ?? ""]; if !m.extra.isEmpty { j["extra"] = m.extra }; return j }
    static func write(_ l: [Maker]) {
        let d = try? JSONSerialization.data(withJSONObject: ["models": l.map(plain)], options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys])
        try? FileManager.default.createDirectory(atPath: data, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]); try? d?.write(to: URL(fileURLWithPath: file), options: .atomic)
    }
}
/// API keys live in the Mac's keychain, and locked in the box when the person has put them there (Seat.swift).
enum Vault {
    static func q(_ id: String) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "KVMBox", kSecAttrAccount: id] }
    /// Whether there is one. Does not read it, so the system has nothing to ask the person.
    static func has(_ id: String) -> Bool { var q = q(id); q[kSecReturnAttributes] = true; return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess }
    /// Once for every start of the program. After an update the system asks the person whether the new copy may have it, and whoever calls this stands still until they have answered: never on the main thread.
    static func get(_ id: String) -> String? {
        guard Bundle.main.bundlePath == home else { return env["KVM_KEY"] }  // a build tried out from another folder: to the system that is a stranger, and the person would be asked each time
        lock.lock(); defer { lock.unlock() }; if let k = kept[id] { return k }; var q = q(id); q[kSecReturnData] = true; var r: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }; kept[id] = String(decoding: d, as: UTF8.self); return kept[id]
    }
    /// It was read already, nobody will be asked.
    static func held(_ id: String) -> Bool { if Bundle.main.bundlePath != home { return env["KVM_KEY"] != nil }; lock.lock(); defer { lock.unlock() }; return kept[id] != nil }
    static func read(_ id: String) async -> String? { await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: get(id)) } } }
    private static let lock = NSLock(); private static var kept: [String: String] = [:]
    @discardableResult static func put(_ id: String, _ v: String) -> Bool { lock.lock(); kept[id] = nil; lock.unlock(); SecItemDelete(q(id) as CFDictionary); if v.isEmpty { return true }; var q = q(id); q[kSecValueData] = Data(v.utf8); q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly; return SecItemAdd(q as CFDictionary, nil) == errSecSuccess }
}
struct Trouble: LocalizedError { let why: String, code: Int; init(_ w: String, _ c: Int = 0) { why = w; code = c }; var errorDescription: String? { why } }

// ---- addresses ----
/// On this computer or in the same house: no key needed as a rule, and http is all right.
func isNear(_ h: String) -> Bool { !h.isEmpty && (!h.contains(".") || h.hasSuffix(".local") || h.range(of: "^(127|10|192\\.168|172\\.(1[6-9]|2\\d|3[01]))\\.[\\d.]+$", options: .regularExpression) != nil) }
/// Whatever somebody pastes ("api.example.com", "…/v1/", "…/v1/chat/completions") becomes the beginning of the API and, where it can be seen, the way to talk.
func tidy(_ s: String) -> (String, Way?) {
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines), way: Way?; if let i = t.firstIndex(where: { "?#".contains($0) }) { t = String(t[..<i]) }; if t.isEmpty { return ("", nil) }
    if !t.contains("://") { let h = t.hasPrefix("[") ? "" : String(t.prefix { !":/".contains($0) }); t = (isNear(h.lowercased()) || h.isEmpty ? "http://" : "https://") + t }
    while t.hasSuffix("/") { t.removeLast() }
    for w in Way.allCases where t.lowercased().hasSuffix(w.tail) { t.removeLast(w.tail.count); way = w }
    let u = URL(string: t), h = u?.host?.lowercased() ?? "", p = u?.path ?? ""
    if way == nil { way = h.hasSuffix("anthropic.com") || p.lowercased().contains("anthropic") ? .messages : h == "api.openai.com" ? .responses : nil }
    if p.isEmpty || way == .messages && p.range(of: "/v\\d+[a-z]*$", options: .regularExpression) == nil { t += "/v1" }
    return (t, way)
}

// ---- what a model does not take ----
/// Found out by asking once and then kept. `calm`: which way of asking for little thinking it knows. `blind`: no pictures. `bare`: nothing but what is needed.
struct Learned: Codable, Equatable {
    var calm = 0, blind = false, bare = false, still = false
    static func id(_ m: Maker, _ model: String) -> String { "learned \(m.url) \(model)" }
    static func of(_ m: Maker, _ model: String) -> Learned { UserDefaults.standard.data(forKey: id(m, model)).flatMap { try? JSONDecoder().decode(Learned.self, from: $0) } ?? Learned() }
    func keep(_ m: Maker, _ model: String) { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.id(m, model)) }
    /// What to leave out after the server said no; nil when nothing is left that could help.
    func after(_ why: String, _ m: Maker, _ model: String, pictures: Bool) -> Learned? {
        var l = self; let has = { (p: String) in why.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        if has("context.{0,20}(length|window|size)|too long|too many tokens|maximum.{0,30}tokens") { return nil }
        if has("inappropriate content") { return nil }  // Bailian's check of what is said, also a 400: asking for more thinking would not help, and would stay
        if pictures && !blind && has("image|vision|visual|modal|图片|图像|视觉") { l.blind = true; return l }
        if !still && has("stream") && !has("stream_options") { l.still = true; return l }
        if calm < calms(m, model).count - 1 { l.calm += 1; return l }
        if !bare { l.bare = true; return l }
        if pictures && !blind { l.blind = true; return l }
        return nil
    }
}
/// How much a model thinks first. Only the person sets it, for each model on its own: 0 as little as there can be, 1 a little, 2 a lot. Nothing raises it by itself.
enum Depth {
    static func id(_ m: Maker, _ model: String) -> String { "depth \(m.id) \(model)" }
    /// Looking for a place in a picture goes without: the box waits 12 seconds for it, and our numbers were measured that way.
    @TaskLocal static var least = false
    static func of(_ m: Maker, _ model: String) -> Int { least ? 0 : max(0, min(2, env["KVM_DEPTH"].flatMap { Int($0) } ?? UserDefaults.standard.integer(forKey: id(m, model)))) }
    static func put(_ m: Maker, _ model: String, _ n: Int) { UserDefaults.standard.set(n, forKey: id(m, model)); var l = Learned.of(m, model); if l.calm != 0 { l.calm = 0; l.keep(m, model) } }
    /// Some cannot leave it altogether: Claude, and those that said no when they were asked to.
    static func names(_ m: Maker, _ model: String) -> [String] { m.host.hasSuffix("anthropic.com") ? ["最少", "中", "多"] : [of(m, model) == 0 && Learned.of(m, model).calm > 0 ? "最少" : "关", "少", "多"] }
}
/// Ways to ask for that, the best one first. As little as there can be is what the owner wants unless somebody says otherwise: quick.
func calms(_ m: Maker, _ model: String) -> [J] {
    let off: J = ["thinking": ["type": "disabled"] as J], on: J = ["thinking": ["type": "enabled"] as J], h = m.host, at = { (l: String...) in l.contains { h.hasSuffix($0) } }, d = Depth.of(m, model), e = d == 1 ? "low" : "high"
    if d > 0 {
        switch m.way {
        case .messages: return at("anthropic.com") ? [["output_config": ["effort": d == 1 ? "medium" : "high"] as J], [:]] : [on.merging(["output_config": ["effort": e] as J]) { a, _ in a }, on, [:]]
        case .responses: return [["reasoning": ["effort": e] as J], [:]]
        case .chat:
            if at("openrouter.ai") { return [["reasoning": ["effort": e] as J], [:]] }
            if at("aliyuncs.com") {  // the older Qwens take an effort without a word and think on for a minute; a limit they all keep to. The others there are the other way round
                let much: J = ["enable_thinking": true, "reasoning_effort": e], most: J = ["enable_thinking": true, "thinking_budget": d == 1 ? 1024 : 16384]; return (model.hasPrefix("qwen") ? [most, much] : [much, most]) + [["enable_thinking": true], [:]]
            }
            return (at("bigmodel.cn", "z.ai", "volces.com", "deepseek.com") ? [on.merging(["reasoning_effort": e]) { a, _ in a }, on] : at("moonshot.cn", "moonshot.ai") ? [["reasoning_effort": e], on] : [["reasoning_effort": e]]) + [[:]]
        }
    }
    switch m.way {
    case .messages: return at("anthropic.com") ? [["output_config": ["effort": "low"] as J], [:]] : [off, ["output_config": ["effort": "low"] as J], [:]]  // Claude's thinking cannot be switched off
    case .responses: return [["reasoning": ["effort": "none"] as J], ["reasoning": ["effort": "low"] as J], [:]]
    case .chat:
        if at("openrouter.ai") { return [["reasoning": ["enabled": false] as J], ["reasoning": ["effort": "low"] as J], [:]] }
        return (at("aliyuncs.com") ? [["enable_thinking": false]] : at("moonshot.cn", "moonshot.ai", "bigmodel.cn", "z.ai", "volces.com", "deepseek.com") ? [off] : [["reasoning_effort": "none"]]) + [["reasoning_effort": "low"], [:]]
    }
}

// ---- the way out ----
func said(_ c: Any?) -> String { (c as? String) ?? (c as? [J] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n") }
/// Pictures in what a tool gave back.
func shots(_ c: Any?) -> [String] { (c as? [J] ?? []).compactMap { b in (b["source"] as? J).flatMap { s in (s["data"] as? String).map { "data:\(s["media_type"] as? String ?? "image/jpeg");base64,\($0)" } } } }
/// Some servers stumble over what others ask for in the description of a tool.
func slim(_ x: Any) -> Any { if let j = x as? J { return j.reduce(into: J()) { if $1.key != "default" || $1.value is J { $0[$1.key] = slim($1.value) } } }; if let l = x as? [Any] { return l.map(slim) }; return x }

func body(_ m: Maker, _ model: String, _ l: Learned, rules: String, msgs: [J], tools: [J]) -> J {
    var q: J = ["model": model, "stream": !l.still]; let ways = calms(m, model); q.merge(ways[min(l.calm, ways.count - 1)]) { _, b in b }
    let unseen = "（有一张截图，但这个型号看不了图）"
    /// A turn of the person: first what the tools gave back, then the words, pictures last. Only Anthropic allows pictures inside a tool's answer.
    func turn(_ c: [J]) -> (results: [(String, String)], words: [String], pics: [String]) {
        var r: [(String, String)] = [], w: [String] = [], p: [String] = []
        for b in c {
            if b["type"] as? String == "tool_result" { let s = shots(b["content"]); p += s; r.append((b["tool_use_id"] as? String ?? "", said(b["content"]) + (l.blind && !s.isEmpty ? "\n" + unseen : ""))) }
            else if let t = b["text"] as? String { w.append(t) } else { p += shots([b]) }
        }
        return (r, w, l.blind ? [] : p)
    }
    switch m.way {
    case .messages:
        q["max_tokens"] = Depth.of(m, model) > 0 ? 32000 : 8000; if !rules.isEmpty { q["system"] = rules }
        q["messages"] = !l.blind ? msgs : msgs.map { m in var m = m; m["content"] = (m["content"] as? [J] ?? []).map { b -> J in var b = b; if !shots(b["content"]).isEmpty { b["content"] = said(b["content"]) + "\n" + unseen }; return b["type"] as? String == "image" ? ["type": "text", "text": unseen] : b }; return m }
        if m.host.hasSuffix("anthropic.com") { q["tools"] = tools.map { $0.merging(["eager_input_streaming": true]) { a, _ in a } }; q["cache_control"] = ["type": "ephemeral"]; if !model.contains("haiku") { q["fallbacks"] = "default" } }  // when the safety check declines, another Claude answers
        else { q["tools"] = tools }
    case .chat:
        var o: [J] = rules.isEmpty ? [] : [["role": "system", "content": rules]]
        for m in msgs {
            let c = m["content"] as? [J] ?? []
            if m["role"] as? String == "assistant" {
                var a: J = l.bare ? [:] : c.first { $0["type"] as? String == "also" }?["fields"] as? J ?? [:]; let t = c.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
                let calls = c.filter { $0["type"] as? String == "tool_use" }.map { u -> J in var k: J = u["also"] as? J ?? [:]; k["id"] = u["id"]; k["type"] = "function"; k["function"] = ["name": u["name"] ?? "", "arguments": String(decoding: json(u["input"] ?? [:] as J), as: UTF8.self)] as J; return k }
                if t.isEmpty && calls.isEmpty { continue }; a["role"] = "assistant"; a["content"] = t.isEmpty ? NSNull() : t; if !calls.isEmpty { a["tool_calls"] = calls }; o.append(a)
            } else {
                let (r, w, p) = turn(c); for (id, t) in r { o.append(["role": "tool", "tool_call_id": id, "content": t]) }
                let t = (w + (p.isEmpty || r.isEmpty ? [] : ["（上一步的截图）"])).joined(separator: "\n"); if t.isEmpty && p.isEmpty { continue }
                o.append(["role": "user", "content": p.isEmpty ? t as Any : (t.isEmpty ? [] : [["type": "text", "text": t] as J]) + p.map { ["type": "image_url", "image_url": ["url": $0]] as J }])
            }
        }
        q["messages"] = o; q["tools"] = tools.map { t -> J in ["type": "function", "function": ["name": t["name"] ?? "", "description": t["description"] ?? "", "parameters": slim(t["input_schema"] ?? [:] as J)] as J] }
        if !l.bare && !l.still { q["stream_options"] = ["include_usage": true] }
        if !l.bare, m.host.hasSuffix("aliyuncs.com"), model.hasPrefix("qwen4") { q["prompt_cache_options"] = ["mode": "implicit"] }  // kept for sure, up to the last message; what it finds by itself is a matter of luck
    case .responses:
        var o: [J] = []
        for m in msgs {
            let c = m["content"] as? [J] ?? []
            if m["role"] as? String == "assistant" { o += c.compactMap { $0["item"] as? J } }  // word for word as they came, the locked thoughts too
            else { let (r, w, p) = turn(c); for (id, t) in r { o.append(["type": "function_call_output", "call_id": id, "output": t]) }; let t = (w + (p.isEmpty || r.isEmpty ? [] : ["（上一步的截图）"])).joined(separator: "\n")
                if !(t.isEmpty && p.isEmpty) { o.append(["role": "user", "content": (t.isEmpty ? [] : [["type": "input_text", "text": t] as J]) + p.map { ["type": "input_image", "image_url": $0] as J }]) } }
        }
        if !rules.isEmpty { q["instructions"] = rules }; q["input"] = o; q["store"] = false
        q["tools"] = tools.map { t -> J in ["type": "function", "name": t["name"] ?? "", "description": t["description"] ?? "", "parameters": slim(t["input_schema"] ?? [:] as J), "strict": false] }
    }
    if tools.isEmpty { q["tools"] = nil }; q.merge(m.extra) { _, b in b }; return q  // some do not take an empty list
}

// ---- the way back ----
/// One step a line, as the box reads them: no empty ones, no remarks.
func listed(_ s: String) -> [String] { s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && !$0.hasPrefix("#") } }
/// Takes the steps out of a `do` while its JSON is still being written: every line is handed on as soon as it ends. Only the plain form, one text with a step a line;
/// a list, or a list written down as text, waits for the end (Brain.lines).
struct Peel {
    private enum At { case start, key, colon, value, skip, quoted, steps, off }
    private var at = At.start, key: [UInt8] = [], line: [UInt8] = [], bare = true, escaped = false
    /// What stands between two quotes, with its escapes.
    private static func plain(_ b: [UInt8]) -> String? { (try? JSONSerialization.jsonObject(with: Data([34] + b + [34]), options: .fragmentsAllowed)) as? String }
    private mutating func end() -> [String] {
        guard let p = Self.plain(line) else { at = .off; return [] }; line = []; let l = listed(p); if bare, let f = l.first, f.hasPrefix("[") { at = .off; return [] }; bare = bare && l.isEmpty; return l  // not readable: whatever comes after it must not be done without it
    }
    mutating func take(_ s: String) -> [String] {
        var out: [String] = []
        for c in s.utf8 {
            let blank = c == 32 || c == 10 || c == 13 || c == 9
            switch at {
            case .off: return out
            case .start: if c == 123 { at = .key } else if !blank { at = .off }
            case .key: if c == 34 { at = .quoted; key = [] } else if !blank && c != 44 { at = .off }
            case .quoted: if escaped { escaped = false; key.append(c) } else if c == 92 { escaped = true; key.append(c) } else if c == 34 { at = .colon } else { key.append(c) }
            case .colon: if c == 58 { at = .value } else if !blank { at = .off }
            case .value:
                if blank { continue }
                if Self.plain(key) == "steps" { at = c == 34 ? .steps : .off } else if c == 34 { at = .skip; line = [1] } else if c == 123 || c == 91 { at = .off } else { at = .skip; line = [] }
            case .skip:  // another field: a text up to its quote (line is not empty), anything else up to the comma
                if line.isEmpty { if c == 44 { at = .key } else if c == 125 { at = .off } } else if escaped { escaped = false } else if c == 92 { escaped = true } else if c == 34 { line = []; }
            case .steps:
                if escaped { escaped = false; if c == 110 { line.removeLast(); out += end() } else { line.append(c) } }
                else if c == 92 { escaped = true; line.append(c) } else if c == 34 { out += end(); at = .off } else { line.append(c) }
            }
        }
        return out
    }
}
/// Puts an answer together from what comes in bit by bit. `content` is in Anthropic's form; what the others need to get back unchanged travels with it ("also", "item").
struct Answer {
    enum Bit { case words(String), end(String), step(String) }  // more words; a piece of text is complete; one line of a `do` is
    let way: Way; var content: [J] = [], stop = "", ended = false, use = Use(), first = 0.0; var read: Int { use.read }
    private var B: [Int: J] = [:], part: [Int: String] = [:], order: [Int] = [], raw = "", shown = 0, told = false, also: J = [:], peel = Peel(), lead: Int?
    init(_ w: Way) { way = w }
    /// Only of the first thing it wants done: what comes after that waits for what came of it.
    private mutating func lines(_ i: Int, _ d: String) -> [Bit] { if lead == nil { lead = i }; guard lead == i, B[i]?["name"] as? String == "do" else { return [] }; return peel.take(d).map { .step($0) } }
    private mutating func grow(_ i: Int, _ k: String, _ d: J) { let was = B[i]?[k] as? String ?? ""; B[i]?[k] = was + (d[k] as? String ?? "") }
    private static func input(_ p: String) -> J { p.isEmpty ? [:] : object(Data(p.utf8)) ?? ["unreadable": p] }
    /// Models on one's own computer often think aloud, between <think> and </think>, before they answer.
    private static func clean(_ s: String) -> String {
        let t = s.drop { $0.isWhitespace }; if t.isEmpty || "<think>".hasPrefix(t) { return "" }; guard t.hasPrefix("<think>") else { return s }
        return t.range(of: "</think>").map { String(t[$0.upperBound...].drop { $0.isWhitespace }) } ?? ""
    }
    private mutating func tell() -> [Bit] { if told || way != .chat { return [] }; let t = Self.clean(raw); if t.isEmpty { return [] }; told = true; return [.end(t)] }

    mutating func take(_ e: J) throws -> [Bit] {
        if let x = e["error"], !(x is NSNull) { throw Trouble((x as? J)?["message"] as? String ?? x as? String ?? "未知错误", -1) }
        switch way {
        case .messages:
            let i = e["index"] as? Int ?? 0
            switch e["type"] as? String ?? "" {
            case "message_start": use.take((e["message"] as? J)?["usage"] as? J, way)
            case "content_block_start": B[i] = e["content_block"] as? J ?? [:]; order.append(i)
            case "content_block_delta":
                let d = e["delta"] as? J ?? [:]
                switch d["type"] as? String ?? "" {
                case "text_delta": grow(i, "text", d); return [.words(d["text"] as? String ?? "")]
                case "input_json_delta": let t = d["partial_json"] as? String ?? ""; part[i, default: ""] += t; return lines(i, t)
                case "thinking_delta": grow(i, "thinking", d)
                case "signature_delta": grow(i, "signature", d)
                default: break
                }
            case "content_block_stop":
                if B[i]?["type"] as? String == "tool_use", let p = part[i] { B[i]?["input"] = Self.input(p) }
                if B[i]?["type"] as? String == "text", let t = B[i]?["text"] as? String { return [.end(t)] }
            case "message_delta": use.take(e["usage"] as? J, way); stop = (e["delta"] as? J)?["stop_reason"] as? String ?? stop
            case "message_stop": ended = true
            default: if let c = e["content"] as? [J] { use.take(e["usage"] as? J, way); content = c; stop = e["stop_reason"] as? String ?? ""; ended = true; return c.compactMap { $0["text"] as? String }.flatMap { [.words($0), .end($0)] } }  // all at once
            }
        case .chat:
            use.take(e["usage"] as? J, way)
            guard let c = (e["choices"] as? [J])?.first else { return [] }; let d = c["delta"] as? J ?? c["message"] as? J ?? [:]; var out: [Bit] = []
            if let t = d["content"] as? String ?? (d["content"] as? [J]).map(said) ?? d["refusal"] as? String, !t.isEmpty { raw += t; let v = Self.clean(raw); if v.count > shown { out.append(.words(String(v.dropFirst(shown)))); shown = v.count } }
            for (k, v) in d where !["role", "content", "tool_calls", "function_call", "refusal", "annotations", "audio"].contains(k) && !(v is NSNull) {  // its thoughts under whatever name: some want them back
                if let s = v as? String { if !s.isEmpty { also[k] = (also[k] as? String ?? "") + s } } else if let l = v as? [Any] { also[k] = (also[k] as? [Any] ?? []) + l } else { also[k] = v }
            }
            for t in d["tool_calls"] as? [J] ?? [] {
                let f = t["function"] as? J ?? [:], id = t["id"] as? String ?? "", name = f["name"] as? String ?? ""
                let i = t["index"] as? Int ?? order.first { !id.isEmpty && B[$0]?["id"] as? String == id } ?? (name.isEmpty ? order.last ?? 0 : order.count)  // some do not number them
                if B[i] == nil { out += tell(); order.append(i); B[i] = ["type": "tool_use", "id": id.isEmpty ? "call_\(UUID().uuidString.prefix(8))" : id, "name": name] } else if !name.isEmpty, (B[i]?["name"] as? String ?? "").isEmpty { B[i]?["name"] = name }
                if let a = f["arguments"] as? String { part[i, default: ""] += a; out += lines(i, a) } else if let a = f["arguments"] as? J { part[i] = String(decoding: json(a), as: UTF8.self) }
                let more = t.filter { !["index", "id", "type", "function"].contains($0.key) && !($0.value is NSNull) }; if !more.isEmpty { let was = B[i]?["also"] as? J ?? [:]; B[i]?["also"] = was.merging(more) { _, b in b } }  // Gemini signs its calls
            }
            if let s = c["finish_reason"] as? String { stop = s == "length" ? "max_tokens" : s == "content_filter" ? "refusal" : s; ended = true; out += tell() }
            return out
        case .responses:
            let r = e["response"] as? J ?? (e["object"] as? String == "response" ? e : [:]); use.take(r["usage"] as? J, way); let kind = e["type"] as? String ?? "response.\(r["status"] as? String ?? "")"
            switch kind {
            case "response.output_text.delta", "response.refusal.delta": return [.words(e["delta"] as? String ?? "")]
            case "response.output_item.added": if let x = e["item"] as? J, x["type"] as? String == "function_call" { B[e["output_index"] as? Int ?? 0] = x }
            case "response.function_call_arguments.delta": return lines(e["output_index"] as? Int ?? 0, e["delta"] as? String ?? "")
            case "response.output_item.done": if let x = e["item"] as? J { return item(x) }
            case "response.completed", "response.incomplete":
                ended = true; if kind.hasSuffix("incomplete") { stop = (r["incomplete_details"] as? J)?["reason"] as? String == "content_filter" ? "refusal" : "max_tokens" }
                if content.isEmpty { return (r["output"] as? [J] ?? []).flatMap { x in item(x).flatMap { b -> [Bit] in if case .end(let t) = b, e["type"] == nil { return [.words(t), b] }; return [b] } } }
            case "response.failed": throw Trouble((r["error"] as? J)?["message"] as? String ?? "未知错误", -1)
            case "error": throw Trouble(e["message"] as? String ?? "未知错误", -1)
            default: break
            }
        }
        return []
    }
    private mutating func item(_ x: J) -> [Bit] {
        switch x["type"] as? String ?? "" {
        case "message": let t = (x["content"] as? [J] ?? []).compactMap { $0["text"] as? String ?? $0["refusal"] as? String }.joined(); content.append(["type": "text", "text": t, "item": x]); return t.isEmpty ? [] : [.end(t)]
        case "function_call": content.append(["type": "tool_use", "id": x["call_id"] ?? "", "name": x["name"] ?? "", "input": Self.input(x["arguments"] as? String ?? ""), "item": x])
        default: content.append(["type": "also", "item": x])
        }
        return []
    }
    /// Everything is there.
    mutating func close() -> [Bit] {
        var out: [Bit] = []
        if way == .messages, content.isEmpty { content = order.compactMap { B[$0] }.filter { !($0["type"] as? String == "text" && ($0["text"] as? String ?? "").isEmpty) } }
        if way == .chat {
            out = tell(); let t = Self.clean(raw); content = (also.isEmpty ? [] : [["type": "also", "fields": also]]) + (t.isEmpty ? [] : [["type": "text", "text": t]]) + order.compactMap { i in B[i].map { var b = $0; b["input"] = Self.input(part[i] ?? ""); return b } }
            if content.allSatisfy({ $0["type"] as? String == "also" }) { content = [] }
        }
        return out
    }
}

// ---- one thought ----
struct Refused: Error { let code: Int, why: String }
func reason(_ d: Data) -> String {
    guard let o = object(d) ?? ((try? JSONSerialization.jsonObject(with: d)) as? [J])?.first else { let t = String(decoding: d.prefix(300), as: UTF8.self); return t.contains("<") ? "" : t }; let x = o["error"] ?? o["detail"] ?? o["message"]
    let t = (x as? J)?["message"] as? String ?? x as? String ?? o["message"] as? String ?? ""; let raw = (((x as? J)?["metadata"] as? J)?["raw"] as? String).map { " " + String($0.prefix(200)) } ?? ""; return String((t + raw).prefix(400))
}
/// Sends the conversation, hands the words on as they come and gives back the whole answer. What the model does not take is left out the next time.
func think(_ m: Maker, _ model: String, key: String?, rules: String, msgs: [J], tools: [J], bit: @escaping @MainActor (Answer.Bit) -> Void = { _ in }) async throws -> Answer {
    let known = Learned.of(m, model); var l = known; if Depth.least { l.calm = 0 }; let before = l, pics = msgs.contains { ($0["content"] as? [J] ?? []).contains { !shots($0["content"]).isEmpty || !shots([$0]).isEmpty } }
    while true {
        do { let a = try await once(m, model, key, l, body(m, model, l, rules: rules, msgs: msgs, tools: tools), bit); if l != before { if Depth.least { l.calm = known.calm }; l.keep(m, model) }; return a }  // how it is told to think less is kept for the depth the person chose
        catch let x as Refused {
            if x.why.range(of: "(tool|function).{0,60}(not support|unsupported|requires)|support.{0,20}(tool|function)|不支持.{0,10}(工具|函数)", options: [.regularExpression, .caseInsensitive]) != nil, l.bare { throw Trouble("此型号不支持工具调用：\(x.why)", x.code) }
            guard let n = l.after(x.why, m, model, pictures: pics) else { throw Trouble("\(m.name) 错误\(x.code == 200 ? "" : " \(x.code)")：\(x.why)", x.code) }; l = n
        }
    }
}
private func once(_ m: Maker, _ model: String, _ key: String?, _ l: Learned, _ q: J, _ bit: @escaping @MainActor (Answer.Bit) -> Void) async throws -> Answer {
    guard let u = URL(string: m.url + m.way.tail), u.host != nil else { throw Trouble("接口地址无效：\(m.url)") }; let key = key ?? ""
    if u.scheme != "https", !m.near { throw Trouble("请使用 https 地址") }
    var r = URLRequest(url: u, timeoutInterval: m.near ? 300 : 60); r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "content-type"); r.httpBody = json(q)  // one's own computer may have to load the model first
    if m.way == .messages { r.setValue(key, forHTTPHeaderField: "x-api-key"); r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version"); if q["fallbacks"] != nil { r.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") } }
    if !key.isEmpty, !m.host.hasSuffix("anthropic.com") { r.setValue("Bearer " + key, forHTTPHeaderField: "authorization") }
    let began = uptime(), (bytes, resp) = try await URLSession.shared.bytes(for: r), h = resp as? HTTPURLResponse, code = h?.statusCode ?? 0
    if code != 200 {
        var d = Data(); for try await b in bytes { d.append(b); if d.count > 20_000 { break } }; let why = reason(d)
        if code == 400 || code == 422 || code == 404 && why.range(of: "image|tool|reasoning|parameter", options: .caseInsensitive) != nil { throw Refused(code: code, why: why) }
        if code == 429 || code >= 500 { if code == 429 { try await Task.sleep(nanoseconds: 2_000_000_000) }; throw NSError(domain: "KVMBox", code: code, userInfo: [NSLocalizedDescriptionKey: "\(m.name) 繁忙（\(code)）\(why)"]) }
        throw Trouble(code == 401 ? "\(m.name) 密钥无效" : code == 402 ? "\(m.name) 余额不足" : code == 404 || code == 405 ? "地址或型号有误（\(code)）\(why)" : "\(m.name) 错误 \(code)：\(why)", code)
    }
    var a = Answer(m.way), line = Data(), all = Data(), got = false; let flow = (h?.value(forHTTPHeaderField: "content-type") ?? "").contains("event-stream")
    func one(_ d: Data) async throws {
        guard let e = object(d) else { return }; if a.first == 0 { a.first = uptime() - began }
        do { for b in try a.take(e) { got = true; await bit(b) } } catch let x as Trouble { if x.code == -1, !got, a.content.isEmpty { throw Refused(code: 200, why: x.why) }; throw Trouble("\(m.name)：\(x.why)") }
    }
    for try await b in bytes {  // by hand: what Swift offers for lines also cuts at signs that may stand inside the text
        if !flow { all.append(b); if all.count > 4 << 20 { break }; continue }; if b != 10 { line.append(b); continue }
        if line.starts(with: Data("data:".utf8)) { let d = line.dropFirst(5).drop { $0 == 32 }; if d.starts(with: Data("[DONE]".utf8)) { a.ended = true } else { try await one(Data(d)) } }; line.removeAll(keepingCapacity: true)
    }
    try Task.checkCancellation(); if !flow { guard object(all) != nil else { throw Trouble("接口地址有误", 404) }; try await one(all) }
    for b in a.close() { await bit(b) }; guard a.ended else { throw NSError(domain: "KVMBox", code: 2, userInfo: [NSLocalizedDescriptionKey: "\(m.name) 连接中断"]) }
    return a
}

// ---- trying a model out ----
/// The names a maker offers, the newest first when it tells. Empty when it does not say.
func offered(_ m: Maker, key: String?) async -> [String] {
    for base in [m.url, m.url.replacingOccurrences(of: "/anthropic/v1", with: "")] {
        guard let u = URL(string: base + "/models" + (m.host.hasSuffix("anthropic.com") ? "?limit=200" : "")), u.scheme == "https" || m.near else { continue }; var r = URLRequest(url: u, timeoutInterval: 12); let k = key ?? ""
        if m.host.hasSuffix("anthropic.com") { r.setValue(k, forHTTPHeaderField: "x-api-key"); r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version") } else if !k.isEmpty { r.setValue("Bearer " + k, forHTTPHeaderField: "authorization") }
        guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200, let o = object(d), let l = (o["data"] ?? o["models"]) as? [J] else { continue }
        let n = l.sorted { ($0["created"] as? Int ?? 0) > ($1["created"] as? Int ?? 0) }.compactMap { ($0["id"] ?? $0["name"]) as? String }.map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }
            .filter { $0.range(of: "embed|tts|whisper|dall|moderation|realtime|transcri|rerank|speech|audio|image|video|live|asr|ocr|imagen|veo|sora", options: [.regularExpression, .caseInsensitive]) == nil }
        if !n.isEmpty { return n }
    }
    return []
}
/// A small picture of one colour, PNG.
func swatch() -> String {
    func be(_ n: UInt32) -> [UInt8] { [24, 16, 8, 0].map { UInt8(n >> $0 & 255) } }
    func crc(_ b: [UInt8]) -> UInt32 { var c = ~UInt32(0); for x in b { c ^= UInt32(x); for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 } }; return ~c }
    func chunk(_ n: String, _ b: [UInt8]) -> [UInt8] { let x = Array(n.utf8) + b; return be(UInt32(b.count)) + x + be(crc(x)) }
    let w = 160, raw = [UInt8]((0..<w).flatMap { _ in [0] + (0..<w).flatMap { _ in [128, 0, 160] as [UInt8] } }); var z: [UInt8] = [0x78, 1], i = 0, a: UInt32 = 1, b: UInt32 = 0
    while i < raw.count { let n = min(65535, raw.count - i); z += [i + n == raw.count ? 1 : 0, UInt8(n & 255), UInt8(n >> 8), UInt8(~n & 255), UInt8(~n >> 8 & 255)] + raw[i..<i + n]; i += n }
    for x in raw { a = (a + UInt32(x)) % 65521; b = (b + a) % 65521 }; z += be(b << 16 | a)
    return Data([137, 80, 78, 71, 13, 10, 26, 10] + chunk("IHDR", be(UInt32(w)) + be(UInt32(w)) + [8, 2, 0, 0, 0]) + chunk("IDAT", z) + chunk("IEND", [])).base64EncodedString()
}
/// A question that needs a tool and a look at a picture. Comes back with the address and the way of talking that worked, and with what to tell the person.
func probe(_ m: Maker, _ model: String, key: String?) async -> (maker: Maker, good: Bool, says: String) {
    if m.url.isEmpty { return (m, false, "请填写接口地址") }; if model.isEmpty { return (m, false, "请填写型号") }
    var tries = [m]; if m.own { let (u, w) = tidy(m.url); tries = (w.map { [$0] } ?? [.chat, .messages, .responses]).map { w in var x = m; x.way = w; x.url = w == .messages ? tidy(u + w.tail).0 : u; return x } }
    let tool: J = ["name": "answer", "description": "回答用户的问题", "input_schema": ["type": "object", "required": ["colour"], "properties": ["colour": ["type": "string", "enum": ["red", "orange", "yellow", "green", "blue", "purple", "black", "white"]] as J] as J] as J]
    let ask: [J] = [["role": "user", "content": [["type": "text", "text": "这张图是什么颜色？不要写字，只调用工具 answer 来回答。"] as J, ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": swatch()] as J] as J]]]; var why = ""
    for x in tries {
        do {
            let t = uptime(), a = try await think(x, model, key: key, rules: "你是一个助手，用工具回答问题。", msgs: ask, tools: [tool]), s = String(format: "%.1f", uptime() - t)
            guard let u = a.content.first(where: { $0["type"] as? String == "tool_use" }) else { return (x, false, "此型号不支持工具调用") }
            _ = try await think(x, model, key: key, rules: "你是一个助手，用工具回答问题。", msgs: ask + [["role": "assistant", "content": a.content], ["role": "user", "content": [["type": "tool_result", "tool_use_id": u["id"] ?? "", "content": "收到。现在只说一个字：好"] as J]]], tools: [tool])  // and it can go on from there
            var l = Learned.of(x, model); let sees = (u["input"] as? J)?["colour"] as? String == "purple" && !l.blind; if !sees, !l.blind { l.blind = true; l.keep(x, model) }
            return (x, true, "可用：\(s) 秒，" + (sees ? "支持图片" : "不支持图片"))
        } catch let e as Trouble { if why.isEmpty || e.code != 404 { why = e.why }; if ![404, 405].contains(e.code) { break } }
        catch let e as URLError { why = [.cannotConnectToHost, .cannotFindHost].contains(e.code) ? (x.near ? "\(x.name) 未运行" : "无法连接") : e.localizedDescription; break }
        catch { why = error.localizedDescription; break }
    }
    return (m, false, why)
}

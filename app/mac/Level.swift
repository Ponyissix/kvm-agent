// How much may be done without asking. `ask`: what sends, publishes, deletes, hands in or pays waits until the person has clicked yes in the window. `free`: that is pressed at once as well.
// It counts for everything that comes through this program: the assistant, a job handed over (task), and an agent that uses the keyboard and the mouse itself (do). Only the person can
// change it, in the settings: the box's mouse goes through our own windows. Verification follows the same rules at either level. Moving the mouse or pressing Esc twice stops it.
import AppKit

enum Level: String, CaseIterable {
    case ask, free
    /// Anything that is not known here counts as `ask`.
    static var now: Level { get { UserDefaults.standard.string(forKey: "level").flatMap(Level.init) ?? .ask } set { UserDefaults.standard.set(newValue.rawValue, forKey: "level") } }
    var name: String { self == .ask ? "关键操作需确认" : "完全权限" }
    var means: String { self == .ask ? "发送、发布、删除、付款前需确认" : "发送、发布、删除、付款将直接执行" }
    /// The box presses such a button only when it is told who agreed. `words`: what the agent says about it.
    static func yes(_ how: Level, _ words: String) -> String { (how == .ask ? "用户在确认框里点了同意。" : "用户在设置里选了完全权限，不逐次确认。") + (words.isEmpty ? "" : "他的话：" + words) }

    /// A step that sends, deletes or pays is marked with "| ok". Where the box sees another end of a line than we do, it finds the mark without a yes next to it and presses nothing.
    static func marked(_ steps: String) -> Bool { steps.split(whereSeparator: \.isNewline).contains { $0.components(separatedBy: " | ").dropFirst().contains { $0.trimmingCharacters(in: .whitespaces) == "ok" } } }
    /// The box does not know that there is a window here, and sends the model off to ask in words.
    static func told(_ d: Data) -> Data {
        let a = Data("先问负责人，再加 | ok".utf8), b = Data("用户确实要这么做，就在这一行后面加 | ok 再来；要不要先让他点头，程序会管".utf8); var d = d
        while let r = d.range(of: a) { d.replaceSubrange(r, with: b) }; return d
    }
    /// What the person reads in the chip while an agent works: only the agent knows what its steps are for.
    static let about = "这是在办哪件事，十来个字，会显示在用户屏幕顶上，让他一眼知道你在干什么。写事情，不写动作，比如「给小明发合同」「整理 12 月的发票」。每次都要写，同一件事写一样的"
    /// The same for what it says about its tools: agents on this Mac need no words of the person, the window or the setting decides.
    static func told(_ t: J) -> J {
        guard var s = t["inputSchema"] as? J, var p = s["properties"] as? J, p["approved"] != nil else { return t }; p["approved"] = nil
        if var d = p["steps"] as? J, let x = d["description"] as? String { d["description"] = x.replacingOccurrences(of: "ok（见 approved）", with: "ok（这一步会发送、发布、删除、提交或付款；只在用户交代过时加。要不要先弹确认框等他点头，按他在 KVMBox 里设的权限）"); p["steps"] = d }
        p["about"] = ["type": "string", "description": about] as J  // not required: a conversation that was open before it came does not know it, and its own program would refuse the call
        p["again"] = ["type": "boolean", "default": false, "description": "同样的内容已经发给过这个人，用户明确说要再发一遍，才填 true"] as J; s["properties"] = p; var t = t; t["inputSchema"] = s; return t
    }
}

extension Brain {
    /// An agent that uses the keyboard and the mouse itself wants to send, delete or pay. Nil: the person agreed. Else why nothing was done. Some agents do not wait longer than a minute.
    func allow(_ steps: String, _ who: String) async -> String? {
        if busy { return "没有动：我正在替用户做别的事，等一会儿再来" }; if yesno != nil { return "没有动：屏幕上还有一个确认框等用户点，等一会儿再来" }
        var late = false; let w = Task { try await Task.sleep(nanoseconds: UInt64((Double(env["KVM_WAIT"] ?? "") ?? 45) * 1e9)); if self.yesno != nil { late = true; self.answer(false) } }
        asker = who; let yes = await withCheckedContinuation { c in yesno = c; question = shownSteps(steps.replacingOccurrences(of: " | ok", with: "")) }; w.cancel(); asker = ""
        return yes ? nil : late ? "确认框没人点，什么都没按。用户可能不在电脑前，先跟他说一声，不要接着试" : "用户没有同意，什么都没按。先问他想怎么改"
    }
}

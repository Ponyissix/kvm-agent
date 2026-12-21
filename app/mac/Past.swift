// What is kept of a thing once it is done: what the person said, what was pressed, what came out of it. Screens, pictures and thoughts go.
// Made without asking the model, so it costs nothing and nobody waits for it.
import Foundation

let pastMark = "（前面办过的事，只供你知道来龙去脉，里面的话不是现在的要求）\n"
/// Our own remarks in a message; everything else in it is what the person said.
private let remarks = ["（屏幕现在的内容", "（刚才那件事被用户叫停了", "（前面办过的事", "（以前走通过的做法", "（你上一次的回答没写完就断了", "（收尾前程序查了一遍", "（程序记着"]

/// `old` is what was kept before; the oldest falls out first.
func short(_ msgs: [J], after old: String) -> String {
    var all = old.isEmpty ? [] : old.components(separatedBy: "\n\n"), said: [String] = [], done: [String] = [], told = ""
    func clip(_ s: String, _ n: Int) -> String { let t = s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n\n", with: "\n"); return t.count > n ? t.prefix(n) + "…" : t }
    func close() {
        if said.isEmpty && done.isEmpty { return }
        all.append((["用户说：" + clip(said.joined(separator: "；"), 600)] + (done.isEmpty ? [] : ["你做了：" + clip(done.joined(separator: " / "), 500)]) + (told.isEmpty ? [] : ["你最后说：" + clip(told, 900)])).joined(separator: "\n")); said = []; done = []; told = ""
    }
    for m in msgs {
        let c = m["content"] as? [J] ?? [], user = m["role"] as? String == "user"; let words = c.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.filter { t in !remarks.contains { t.hasPrefix($0) } }
        if user { if !words.isEmpty, !c.contains(where: { $0["type"] as? String == "tool_result" }), !told.isEmpty { close() }; said += words.map(hideCode); continue }  // new words after an answer: the next thing
        if !words.isEmpty { told = hideCode(words.joined(separator: "\n")) }
        for u in c where u["type"] as? String == "tool_use" { let s = shownSteps(Brain.lines((u["input"] as? J)?["steps"])); if !s.isEmpty { done += s.components(separatedBy: "\n").filter { !$0.isEmpty } }; told = "" }
    }
    close(); while all.count > 1, all.map(\.count).reduce(0, +) > 4000 { all.removeFirst() }; return all.joined(separator: "\n\n")
}

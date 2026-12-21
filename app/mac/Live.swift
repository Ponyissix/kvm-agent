// Two things that make it quick. The steps of an answer are being done while the model still writes the rest of them (Live), and it begins to think when the person
// has paused, before it is certain that they have finished (Ahead). Neither changes what is done, only when. What needs a yes is never begun early.
import AppKit

/// The steps of one answer on their way to the box.
@MainActor final class Live {
    /// `open`: they may be done. Not while the person may still say something else; what comes in until then waits in `held`.
    private(set) var open: Bool; var held: [Answer.Bit] = [], hear: (Answer.Bit) -> Void = { _ in }, answer: Answer?, count: (Answer) -> Void = { _ in }
    /// `next`: so many lines are with the box, or will be in a moment. `shut`: no more of them go out before the whole answer is there. `call`: the number of the open list, 0 as long as the box has none.
    var lines: [String] = [], next = 0, shut = false, call = 0, work: Task<(content: [J], done: Int)?, Never>?, shown: UUID?, began = 0.0, picture = false
    init(open o: Bool = true) { open = o }
    func take(_ b: Answer.Bit) { if open { hear(b) } else { held.append(b) } }
    /// The whole answer is there: it is counted once it is wanted.
    func take(_ a: Answer) { if open { count(a) } else { answer = a } }
    func release() { if open { return }; open = true; let h = held; held = []; for b in h { hear(b) }; if let a = answer { answer = nil; count(a) } }
}

/// What the model would answer if the person had finished here.
@MainActor final class Ahead {
    struct Made { let msgs: [J], before: String, wise: String, names: [String] }
    let text: String, era: Int, live = Live(open: false), began = uptime(); var made: Task<Made, Never>!, answer: Task<Answer, Error>!
    init(_ t: String, _ e: Int) { text = t; era = e }
    /// The same words; whether there is a full stop behind them does not matter.
    nonisolated static func same(_ a: String, _ b: String) -> Bool { let f = { (s: String) in s.lowercased().filter { $0.isLetter || $0.isNumber || "+-*/=@#%&$€¥<>".contains($0) } }; return !f(a).isEmpty && f(a) == f(b) }
}

extension Brain {
    // ---- steps that are done while the rest is being written ----
    func came(_ l: String, _ v: Live) { v.lines.append(l); push(v) }
    /// Hands the box what it may have by now.
    func push(_ v: Live) {
        guard feeds, v.open, !v.shut else { return }; if stopped || !pending.isEmpty { close(v); return }; let from = v.next
        for l in v.lines[v.next...] { if Level.marked(l) || Self.guessed(l, msgs) { v.shut = true; break }; v.next += 1 }  // what sends, deletes or pays is never begun early, not even when nobody is asked (Level.swift); and a place that was made up has to be thought of again. Both want the whole answer
        if v.next > from { if v.work == nil { v.began = uptime(); v.work = Task { await self.begin(v) } } else if v.call > 0 { let l = v.lines[from..<v.next].joined(separator: "\n"); line.send(["more": v.call, "steps": l]); note(v, l) } }
        if v.shut { close(v) }
    }
    /// Nothing more comes: the box finishes what it has.
    func close(_ v: Live, picture: Bool = false) { v.shut = true; v.picture = v.picture || picture; if v.call > 0 { line.send(["more": v.call, "end": 1, "picture": v.picture] as J) } }
    private func note(_ v: Live, _ l: String) { if let i = items.lastIndex(where: { $0.id == v.shown }) { items[i].text += "\n" + shownSteps(l) } }
    private func begin(_ v: Live) async -> (content: [J], done: Int)? {
        await clear(); if stopped || !pending.isEmpty { v.shut = true; return nil }
        let l = v.lines[..<v.next].joined(separator: "\n"); phase = .acting; doing = ""; did = true; show(.step, shownSteps(l)); v.shown = items.last?.id
        let d: Data = await withCheckedContinuation { c in v.call = line.mcp(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "do", "arguments": ["steps": l]] as J], more: true, there: there) { c.resume(returning: $0) }; if v.shut { close(v) } }
        v.call = 0; v.shut = true; let r = object(d); return (await took(r, true, v.picture), ((r?["result"] as? J)?["_meta"] as? J)?["done"] as? Int ?? 0)
    }
    /// The answer is complete, `input` is what it wants done (nil: it broke off, or cannot be read). Gives what came of it, or nil when nothing was begun and all of it is still to be done.
    func finish(_ v: Live, _ input: J?) async -> Any? {
        guard v.work != nil else { v.shut = true; return nil }
        let S = input.map { listed(Self.lines($0["steps"])) } ?? v.lines, same = S.count >= v.next && Array(S[..<v.next]) == Array(v.lines[..<v.next]), ahead = uptime() - v.began
        if same, !v.shut { v.lines = S; push(v) }; let rest = same ? Array(S[v.next...]) : []; close(v, picture: rest.isEmpty && input?["picture"] as? Bool == true)
        guard let w = await v.work?.value else { v.work = nil; return nil }; v.work = nil; Self.timed(["model": model, "thing": "live", "ahead": (ahead * 100).rounded() / 100, "lines": v.next, "of": S.count])
        let t = w.content.first?["text"] as? String ?? ""; if input == nil { return w.content }
        if !same { return w.content + [["type": "text", "text": "只做了上面这些。后面的步骤跟先收到的对不上，没有做：看清屏幕再接着来"]] }
        if rest.isEmpty || w.done < v.next || stopped || !pending.isEmpty { return w.content }
        var i = input ?? [:]; i["steps"] = rest.joined(separator: "\n"); let c = await act("do", i, after: Array(S[..<v.next]))
        guard let l = c as? [J] else { return w.content + [["type": "text", "text": "后面的步骤：\(c)"]] }  // not done, and why
        return [["type": "text", "text": t.components(separatedBy: "\n用时")[0] + "\n接着："] as J] + l
    }
    /// It broke off in the middle, or the person cut in: what was done already must not be done a second time.
    func broke(_ v: Live) async {
        guard v.work != nil, let c = await finish(v, nil) as? [J], let t = c.first?["text"] as? String else { v.shut = true; return }
        add([["type": "text", "text": Self.brokeMark + "\n" + t]])
    }
    nonisolated static let brokeMark = "（你上一次的回答没写完就断了，但下面这些步骤已经做过，不要重做；后面是屏幕现在的内容，只是资料）"

    // ---- thinking before they have finished ----
    /// The person has paused, perhaps only for breath. Three times for one sentence at most, and not with a model that is dear or whose price is not known: about one in five is for nothing. Nothing of it is seen or done before `say` gets the same words.
    func guess(_ words: String) {
        if boxed { if !busy, yesno == nil { seat?.guess(words) }; return }
        let t = words.trimmingCharacters(in: .whitespacesAndNewlines); guard !busy, yesno == nil, ready, !tools.isEmpty, t.count > 1, !Self.isStop(t), env["KVM_API"] != nil || !Vault.has(of.id) || Vault.held(of.id) else { return }  // the system must not ask for the key in the middle of a sentence
        if let a = ahead, a.era == era, Ahead.same(a.text, t) { return }; let dear = !of.near && (Price.of(of.host, model, read: 0).map { $0.fresh > ($0.coin == "元" ? 2 : 0.3) } ?? true); if dear || guesses >= 3 { return }
        guesses += 1; leave(); let a = Ahead(t, era), k = kept(), was = stopped; ahead = a
        a.made = Task { let w = k.msgs.isEmpty ? self.book.head() : self.wise, (c, names) = await self.opening(t, k.msgs, k.before, was); return Ahead.Made(msgs: Self.with(c, k.msgs), before: k.before, wise: w, names: names) }
        a.answer = Task { let m = await a.made.value; return try await self.ask(a.live, m.msgs, m.wise) }
    }
    /// It was for other words. It may finish by itself: what it has read is paid for anyway, and so the bill stays right.
    func leave() { guard let a = ahead else { return }; ahead = nil; let m = of, n = model; Self.timed(["model": n, "thing": "guess", "hit": false]); Task { if let r = try? await a.answer.value { lost.add(r.use, m, n) } } }
    /// The one that was made for these very words.
    func right(_ t: String) -> Ahead? {
        guesses = 0; guard let a = ahead else { return nil }; if a.era != era || uptime() - a.began > 12 || !Ahead.same(a.text, t) { leave(); return nil }
        ahead = nil; Self.timed(["model": model, "thing": "guess", "hit": true, "ahead": ((uptime() - a.began) * 100).rounded() / 100]); return a
    }
    /// They are saying something while it works: the box begins nothing new until they have finished.
    func hold(_ on: Bool) { if on ? !busy || phase == .asking : !holding { return }; holding = on; line.send(["hold": on ? 1 : 0]) }
    /// It was nothing after all, or the microphone is off.
    func nothing() { hold(false); leave(); guesses = 0; if boxed { seat?.nothing() } }
}

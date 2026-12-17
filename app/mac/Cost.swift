// What the thinking costs. How much was read and written comes with every answer; the prices stand on the makers' own pages:
//   https://api-docs.deepseek.com/zh-cn/quick_start/pricing      https://platform.claude.com/docs/en/about-claude/pricing      https://help.aliyun.com/zh/model-studio/billing-for-model-studio      (all as of 16 December 2026)
// For any other model there is no price in here: then it says how much was read and written, and nothing is guessed.
import Foundation

/// Tokens of one answer: read anew, read from the maker's cache, put into that cache, written.
struct Use {
    var fresh = 0, hit = 0, put = 0, out = 0
    var read: Int { fresh + hit + put }
    /// Some say it at the beginning, some at the end, some both times: the larger number counts.
    mutating func take(_ u: J?, _ way: Way) {
        guard let u else { return }; let n = { (k: String) in u[k] as? Int ?? 0 }
        if way == .messages { fresh = max(fresh, n("input_tokens")); hit = max(hit, n("cache_read_input_tokens")); put = max(put, n("cache_creation_input_tokens")); out = max(out, n("output_tokens")); return }
        let all = max(n("prompt_tokens"), n("input_tokens")), more = (u["prompt_tokens_details"] ?? u["input_tokens_details"]) as? J  // here what came from the cache is part of the whole
        if all > 0 { hit = min(all, max(more?["cached_tokens"] as? Int ?? 0, n("prompt_cache_hit_tokens"))); put = min(all - hit, max(put, more?["cache_creation_input_tokens"] as? Int ?? 0)); fresh = all - hit - put }; out = max(out, n("completion_tokens"), n("output_tokens"))
    }
}
/// For a million tokens.
struct Price {
    let hit, fresh, put, out: Double, coin: String
    func of(_ u: Use) -> Double { (Double(u.hit) * hit + Double(u.fresh) * fresh + Double(u.put) * put + Double(u.out) * out) / 1e6 }
    static func of(_ host: String, _ model: String, read: Int, at: Date = Date()) -> Price? {
        if host == "api.deepseek.com" {
            let k = rush(at) ? 2.0 : 1
            if ["deepseek-flash", "deepseek-v4-flash", "deepseek-v4-flash-vision-exp"].contains(model) { return Price(hit: 0.02 * k, fresh: k, put: k, out: 4 * k, coin: "元") }
            if model == "deepseek-v4-pro" { return Price(hit: 0.15 * k, fresh: 4.5 * k, put: 4.5 * k, out: 13.5 * k, coin: "元") }
        }
        if host == "dashscope.aliyuncs.com", model == "qwen3.8-omni-flash" { return Price(hit: 0.1, fresh: 0.8, put: 0.8, out: 2.7, coin: "元") }
        if host == "dashscope.aliyuncs.com", model == "qwen4-max" { return Price(hit: 0.5, fresh: 10, put: 12.5, out: 30, coin: "元") }
        if host == "api.anthropic.com" {
            if model == "claude-sonnet-5-5" { return Price(hit: 0.1, fresh: 2, put: 2.5, out: 10, coin: "美元") }
            if model == "claude-opus-5-5" { return Price(hit: 0.2, fresh: 4, put: 5, out: 20, coin: "美元") }
            if model == "claude-haiku-5-5" { let k = read > 100_000 ? 5.0 : 1; return Price(hit: 0.01 * k, fresh: 0.1 * k, put: 0.125 * k, out: 0.5 * k, coin: "美元") }
        }
        return nil
    }
    /// DeepSeek takes twice as much on working days from 9 to 12 and from 14 to 18 in Beijing. Public holidays are not known here: on those it says too much.
    static func rush(_ d: Date) -> Bool {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; let x = c.dateComponents([.weekday, .hour], from: d)
        return (2...6).contains(x.weekday!) && ((9..<12).contains(x.hour!) || (14..<18).contains(x.hour!))
    }
}
/// All the thoughts about one thing together.
struct Bill {
    var money = 0.0, coin = "", read = 0, out = 0, unknown = false, free = true
    mutating func add(_ u: Use, _ m: Maker, _ model: String) {
        read += u.read; out += u.out; if m.near { return }; free = false
        if let p = Price.of(m.host, model, read: u.read), coin.isEmpty || coin == p.coin { money += p.of(u); coin = p.coin } else { unknown = true }
    }
    /// Empty when nothing was thought, or on one's own computer.
    var text: String {
        if free || read + out == 0 { return "" }
        if unknown { return "输入 \(Bill.much(read))，输出 \(Bill.much(out)) token" }
        return money < 0.01 ? (coin == "元" ? "不到 1 分钱" : "不到 1 美分") : String(format: "约 %.2f ", money) + coin
    }
    static func much(_ n: Int) -> String { n < 10_000 ? "\(n)" : String(format: "%.1f 万", Double(n) / 1e4) }
}

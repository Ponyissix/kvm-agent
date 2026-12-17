// Things without a name, most of all icons, are found by looking at the picture. Asked in the middle of a conversation full of places, models are far off: some count in
// thousandths, some in pixels, and they mix the two up. So they are asked for nothing but this, without a word more (one sentence of rules in front cost DeepSeek half of
// its hits): once about the whole screen, once about the part around it twice as large, and then in two ways whether the ring is round the right thing. When one of them
// says no, the screen is looked through again in four parts. Nothing is clicked without two that say yes.
import AppKit

private let find = "在这张屏幕截图里找到：%@。只输出它的中心点，格式 <point>x y</point>，x、y 都是 0 到 1000 的千分比（左上角 0 0，右下角 1000 1000）。不要输出别的。"
private let checks: [(String, Double)] = [("这是电脑屏幕的一小块，放大了。红圈圈住的是不是：%@？只答「是」或「不是」。", 320), ("红圈里的是「%@」吗？只答「是」或「不是」。", 640)]
/// An icon has no name that the box could check for sending or deleting, so the model says what kind it is. Of 24 such icons it knew 22, of 72 others it took none or one for it.
private let kind = "红圈里的图标是什么？从这些里选一个，只答这个词：发送、删除、付款、其他。"
private func bare(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: "「\"“ \n")) }
/// The first two numbers in an answer, however they are wrapped up; thousandths become 0…1.
func place(_ s: String) -> CGPoint? {
    let t = s as NSString, r = try! NSRegularExpression(pattern: "(\\d+(?:\\.\\d+)?)[^\\d.]{1,12}?(\\d+(?:\\.\\d+)?)")
    guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: t.length)), let x = Double(t.substring(with: m.range(at: 1))), let y = Double(t.substring(with: m.range(at: 2))), x <= 1000, y <= 1000 else { return nil }
    return CGPoint(x: x / 1000, y: y / 1000)
}
/// A part of the picture around p, inside its edges.
func around(_ p: CGPoint, _ w: Double, _ h: Double) -> CGRect { CGRect(x: min(max(0, (p.x - w / 2).rounded()), 1920 - w), y: min(max(0, (p.y - h / 2).rounded()), 1080 - h), width: w, height: h) }
/// That part as large as `size`, with a ring round one place of it.
func cut(_ i: CGImage, _ r: CGRect, _ size: CGSize, ring: CGPoint? = nil) -> Data? {
    guard let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let part = i.cropping(to: r) else { return nil }
    c.interpolationQuality = .high; c.draw(part, in: CGRect(origin: .zero, size: size)); let s = size.width / r.width
    if let p = ring { c.setStrokeColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); c.setLineWidth(2 * s); c.strokeEllipse(in: CGRect(x: (p.x - r.minX - 15) * s, y: size.height - (p.y - r.minY + 15) * s, width: 30 * s, height: 30 * s)) }
    return c.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) }
}

/// Where `what` stands in the box's picture: x and y, and whether that is sure. `why` when there is no answer.
func sight(_ m: Maker, _ model: String, key: String?, _ what: String, _ jpeg: Data, used: @escaping @Sendable (Use) -> Void = { _ in }) async -> J {
    let cannot = "\(m.name) 的 \(model) 看不了图，换一个能看图的型号，或者用别的办法", all = CGRect(x: 0, y: 0, width: 1920, height: 1080), near = CGSize(width: 1280, height: 720)
    if Learned.of(m, model).blind { return ["why": cannot] }; guard let i = NSBitmapImageRep(data: jpeg)?.cgImage, i.width == 1920, i.height == 1080 else { return ["why": "没拿到画面"] }
    @Sendable func ask(_ r: CGRect, _ size: CGSize, _ t: String, ring: CGPoint? = nil, last: Bool = true) async throws -> String {
        guard let d = r == all && ring == nil ? jpeg : cut(i, r, size, ring: ring) else { throw Trouble("没拿到画面") }; let p: J = ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": d.base64EncodedString()] as J], w: J = ["type": "text", "text": t]
        let a = try await Depth.$least.withValue(true) { try await think(m, model, key: key, rules: "", msgs: [["role": "user", "content": last ? [p, w] : [w, p]]], tools: []) }; used(a.use); if Learned.of(m, model).blind { throw Trouble(cannot) }; return said(a.content)
    }
    /// One try that begins with this part of the screen: the place, how many of the two checks say yes, and whether it may send, delete or pay. The three are asked at once,
    /// to save time. Anything but a clear "其他" counts as risky.
    @Sendable func look(_ r: CGRect, last: Bool = true) async throws -> (p: CGPoint, yes: Int, risky: Bool)? {
        let q = String(format: find, what); guard let a = place(try await ask(r, all.size, q, last: last)) else { return nil }
        let n = around(CGPoint(x: r.minX + a.x * r.width, y: r.minY + a.y * r.height), 640, 360); guard let b = place(try await ask(n, near, q)) else { return nil }
        let p = CGPoint(x: n.minX + b.x * 640, y: n.minY + b.y * 360)
        async let k = ask(around(p, 320, 180), near, kind, ring: p)
        let yes = try await withThrowingTaskGroup(of: Bool.self) { g in
            for (t, w) in checks { g.addTask { bare(try await ask(around(p, w, w * 9 / 16), near, String(format: t, what), ring: p)).hasPrefix("是") } }
            return try await g.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
        return (p, yes, !bare(try await k).hasPrefix("其他"))
    }
    /// What goes back to the box. `risky`: looks like something that sends, deletes or pays.
    func found(_ z: (p: CGPoint, yes: Int, risky: Bool), _ sure: Bool) -> J { ["x": Int(z.p.x.rounded()), "y": Int(z.p.y.rounded()), "sure": sure, "risky": z.risky] }
    do {
        let a = try await look(all); if let a, a.yes == 2 { return found(a, true) }
        var G = a.map { [$0] } ?? []
        for b in await withTaskGroup(of: (p: CGPoint, yes: Int, risky: Bool)?.self, returning: [(p: CGPoint, yes: Int, risky: Bool)].self, body: { g in
            g.addTask { try? await look(all, last: false) }; for x in [0.0, 800] { for y in [0.0, 450] { g.addTask { try? await look(CGRect(x: x, y: y, width: 1120, height: 630)) } } }
            return await g.reduce(into: []) { if let b = $1 { $0.append(b) } }
        }) { if let k = G.firstIndex(where: { abs($0.p.x - b.p.x) <= 14 && abs($0.p.y - b.p.y) <= 14 }) { G[k].yes += b.yes; G[k].risky = G[k].risky || b.risky } else { G.append(b) } }
        guard let z = G.max(by: { $0.yes < $1.yes }) else { return ["why": "看了图，没找到「\(what)」"] }
        return found(z, z.yes >= 2 && G.filter { $0.yes == z.yes }.count == 1)
    } catch { return ["why": error.localizedDescription] }
}
/// What several questions at a time have used.
final class Uses: @unchecked Sendable { private let lock = NSLock(); private(set) var all: [Use] = []; func add(_ u: Use) { lock.lock(); all.append(u); lock.unlock() } }
extension Brain {
    /// The box asks while it carries out `click … | see`.
    func point(_ what: String, _ jpeg: Data) async -> J {
        guard ready else { return ["why": "KVMBox 里还没填大模型的钥匙，不能看图找东西"] }; let m = of, name = model, t = uptime(), r = Uses()
        let o = await sight(m, name, key: env["KVM_API"] != nil ? "test" : Vault.read(m.id), what, jpeg) { r.add($0) }
        for u in r.all { bill.add(u, m, name) }; Self.timed(["model": name, "thing": "see", "looks": r.all.count, "whole": ((uptime() - t) * 100).rounded() / 100, "sure": o["sure"] as? Bool ?? false]); return o
    }
}

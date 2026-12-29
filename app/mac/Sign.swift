// The one sign of this program: a pointer, slate at rest and orange in control. It lies big on the desktop, comes out from there as the pointer that works (Marks.swift) and goes back; the same shape stands in the chip,
// in the menu bar and in the program's icon. No gradient, no gloss, no shadow: a white rim is all that keeps it apart from what lies below.
import AppKit
import SwiftUI

enum Sign {
    static let hue = NSColor(red: 1, green: 0.42, blue: 0.21, alpha: 1)
    static let idle = NSColor(srgbRed: 0.32, green: 0.44, blue: 0.58, alpha: 1)
    static func ink(active: Bool) -> NSColor { active ? hue : idle }
    /// Its side on the desktop, and while it works. Not bigger than that: the box leaves out 45 dots to the right of the tip and below.
    static let big: CGFloat = 36, small: CGFloat = 24
    /// Even on both sides of the line from its tip to the notch, 45 degrees down to the right, with the tip at the top left of a square of that side.
    static func path(_ side: CGFloat) -> CGPath {
        let a = 45.0 * .pi / 180, h = 27.0 * .pi / 180, d = cos(h) * 0.77, at = { (w: Double, l: Double) in CGPoint(x: cos(w) * l, y: sin(w) * l) }
        let L = [CGPoint.zero, at(a - h, 1), at(a, d), at(a + h, 1)], R = [0.05, 0.085, 0.04, 0.085], p = CGMutablePath(); p.move(to: CGPoint(x: L[3].x / 2, y: L[3].y / 2))
        for i in 0..<4 { p.addArc(tangent1End: L[i], tangent2End: L[(i + 1) % 4], radius: R[i]) }; p.closeSubpath()
        let b = p.boundingBoxOfPath, k = side / max(b.width, b.height); var t = CGAffineTransform(translationX: -b.minX, y: -b.minY).concatenating(CGAffineTransform(scaleX: k, y: k)); return p.copy(using: &t)!
    }
    /// For the menu bar, which colours it itself.
    static func menu() -> NSImage {
        let i = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in let c = NSGraphicsContext.current!.cgContext; c.translateBy(x: 2.5, y: 2.5); c.addPath(path(13.5)); c.setFillColor(.black); c.fillPath(); return true }
        i.isTemplate = true; i.accessibilityDescription = "KVMBox"; return i
    }
}
extension String { func brief(_ n: Int) -> String { count > n + 1 ? prefix(n) + "…" : self } }
struct Arrow: Shape { func path(in r: CGRect) -> Path { let s = min(r.width, r.height); return Path(Sign.path(s)).offsetBy(dx: r.minX + (r.width - s) / 2, dy: r.minY + (r.height - s) / 2) } }
/// With its rim.
struct Pointer: View {
    var size = Sign.big
    var active = true
    var body: some View { ZStack { Arrow().stroke(.white, style: StrokeStyle(lineWidth: size * 0.1, lineJoin: .round)); Arrow().fill(Color(nsColor: Sign.ink(active: active))) }.frame(width: size, height: size) }
}
/// The little label that goes with it, dark as the chip is.
struct Tag<V: View>: View {
    @ViewBuilder let v: () -> V
    var body: some View { v().font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(.white).fixedSize().padding(.horizontal, 5.5).frame(minWidth: 18, minHeight: 18).modifier(Dark()) }
}
struct Dark: ViewModifier { func body(content: Content) -> some View { content.background(Color.black.opacity(0.84), in: Capsule(style: .circular)).overlay(Capsule(style: .circular).inset(by: 0.25).stroke(.white.opacity(0.16), lineWidth: 0.5)) } }

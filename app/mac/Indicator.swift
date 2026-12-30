import Foundation
import CoreGraphics

/// AppKit coordinates. Keep the progress indicator visible, and off the
/// target window whenever there is room. The box masks the actual frame.
func indicatorFrame(_ size: CGSize, _ visible: CGRect, _ target: CGRect?, _ gap: CGFloat) -> CGRect {
    let mid = (visible.midX-size.width/2).rounded()
    let top = visible.maxY-gap-size.height, low = visible.minY+gap
    func at(_ x:CGFloat,_ y:CGFloat) -> CGRect {
        CGRect(x:x,y:y,width:size.width,height:size.height)
    }
    let home = at(mid,top)
    guard let target else { return home }
    let left=visible.minX+gap, right=visible.maxX-gap-size.width
    let choices=[home,at(left,top),at(right,top),at(mid,low),at(left,low),at(right,low)]
    let protected = target.insetBy(dx:-8,dy:-8)
    return choices.first { visible.contains($0) && !$0.intersects(protected) } ?? home
}

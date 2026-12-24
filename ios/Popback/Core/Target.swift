import Foundation

// Vision reports normalized points with a bottom-left origin.
// The center stays invariant when the centered preview is cropped to fill the screen.
struct Torso {
    let left: CGPoint
    let right: CGPoint
    let hips: CGPoint?

    func centered(aspect: CGFloat) -> Bool {
        let width = abs(left.x - right.x)
        let shoulderY = (left.y + right.y) / 2
        let shoulderX = (left.x + right.x) / 2
        guard width > 0.045, abs(left.y - right.y) < width * aspect * 0.8 else { return false }
        let bottom = hips ?? CGPoint(x: shoulderX, y: shoulderY - width * aspect * 1.18)
        let height = shoulderY - bottom.y
        guard height > 0.05 else { return false }
        let fraction = (shoulderY - 0.5) / height
        guard fraction >= 0, fraction <= 1 else { return false }
        let center = shoulderX + fraction * (bottom.x - shoulderX)
        return abs(0.5 - center) <= width * (0.53 - 0.09 * fraction)
    }
}

struct Sight: Equatable {
    var locked = false
    var crowded = false
    var capturedAt = -Double.infinity
    func valid(_ now: Double) -> Bool {
        locked && !crowded && (0...0.28).contains(now - capturedAt)
    }
}

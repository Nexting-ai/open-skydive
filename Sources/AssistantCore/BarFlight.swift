import Foundation

/// A reversible path in AppKit screen coordinates. Only the plane travels
/// from the Dock. The capsule unfolds around the landing point.
package struct BarFlight {
    package static let openDuration = 0.34
    package static let closeDuration = 0.30

    package let center: CGPoint
    package let size: CGSize
    package let logoOffset: CGFloat
    package let rotation: CGFloat
    package let planeSize: CGFloat
    package let shellOpacity: CGFloat
    package let surfaceMix: CGFloat
    package let logo: CGFloat
    package let controls: CGFloat

    package init(progress: CGFloat, from tile: CGRect, to bar: CGRect, bend: CGFloat) {
        func unit(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
        func smooth(_ x: CGFloat) -> CGFloat {
            let t = unit(x)
            return t * t * (3 - 2 * t)
        }
        let p = unit(progress)
        let t = unit(p / 0.76)
        let travel = t * t * (6 + t * (-8 + 3 * t))
        let arc = sin(.pi * travel)
        let dx = bar.midX - tile.midX, dy = bar.midY - tile.midY
        let length = max(1, hypot(dx, dy))
        let curve = bend * min(34, length * 0.25) * arc
        center = CGPoint(x: tile.midX + dx * travel + curve * dy / length,
                         y: tile.midY + dy * travel - curve * dx / length
                            + 2.2 * sin(.pi * unit((p - 0.55) / 0.28)))
        // Reach the live panel's bounds before revealing it under the flight overlay.
        let spread = smooth((p - 0.36) / 0.47)
        size = CGSize(width: 43 + (bar.width - 43) * spread + 5 * sin(.pi * unit((p - 0.58) / 0.25)),
                      height: 43 + (bar.height - 43) * smooth((p - 0.26) / 0.52))
        logoOffset = (35 - bar.width / 2) * spread
        rotation = 0.76 * sin(.pi * unit(p / 0.53))
        let start = min(32, max(19, min(tile.width, tile.height) * 0.40))
        planeSize = start + (41 - start) * smooth((p - 0.14) / 0.48)
        shellOpacity = smooth((p - 0.25) / 0.26)
        surfaceMix = smooth((p - 0.33) / 0.35)
        logo = smooth((p - 0.42) / 0.16)
        controls = smooth((p - 0.83) / 0.16)
    }
}

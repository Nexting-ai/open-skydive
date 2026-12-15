import AssistantCore
import Foundation
import Testing

struct BarFlightTests {
    let tile = CGRect(x: -760, y: -125, width: 38, height: 48)
    let bar = CGRect(x: -1040, y: 180, width: 388, height: 64)

    @Test func onlyThePlaneLiftsOff() {
        let frame = BarFlight(progress: 0.2, from: tile, to: bar, bend: 1)
        #expect(frame.center.y > tile.midY)
        #expect(frame.shellOpacity == 0 && frame.logo == 0 && frame.controls == 0)
        #expect(frame.rotation > 0 && frame.planeSize > 0)
    }

    @Test func thePillOpensBeforeTheControlsAppear() {
        let frame = BarFlight(progress: 0.7, from: tile, to: bar, bend: 1)
        #expect(frame.shellOpacity == 1 && frame.logo == 1 && frame.controls == 0)
        #expect(frame.size.width > 43 && frame.size.width < bar.width)
        let end = BarFlight(progress: 1, from: tile, to: bar, bend: 1)
        #expect(end.size == bar.size)
        #expect(abs(end.center.x - bar.midX) < 0.001 && abs(end.center.y - bar.midY) < 0.001)
        #expect(end.controls == 1 && end.logoOffset == -159)
    }

    @Test func controlsAppearOverAFullyFormedOpaqueBar() {
        for step in 84...99 {
            let frame = BarFlight(progress: CGFloat(step) / 100, from: tile, to: bar, bend: 1)
            #expect(frame.controls > 0)
            #expect(frame.shellOpacity == 1 && frame.surfaceMix == 1)
            #expect(frame.size == bar.size && frame.logoOffset == -159)
            #expect(abs(frame.center.x - bar.midX) < 0.001 && abs(frame.center.y - bar.midY) < 0.001)
        }
    }

    @Test func returnLandsAtTheDockOnEitherSideOfTheBar() {
        for dx in [-300.0, 0, 500] {
            let origin = tile.offsetBy(dx: dx, dy: 0)
            let frame = BarFlight(progress: 0, from: origin, to: bar, bend: -1)
            #expect(frame.center == CGPoint(x: origin.midX, y: origin.midY))
            #expect(frame.shellOpacity == 0 && frame.controls == 0)
        }
    }
}

import CoreGraphics
import Testing
@testable import SimWall

@Suite struct TouchGeometryTests {
    private let screen = CGRect(x: 100, y: 50, width: 400, height: 800)

    @Test func mapsCornersToRatios() {
        #expect(TouchGeometry.ratio(of: CGPoint(x: 100, y: 850), in: screen) == CGPoint(x: 0, y: 0))
        #expect(TouchGeometry.ratio(of: CGPoint(x: 500, y: 50), in: screen) == CGPoint(x: 1, y: 1))
        #expect(TouchGeometry.ratio(of: CGPoint(x: 300, y: 450), in: screen) == CGPoint(x: 0.5, y: 0.5))
    }

    @Test func clampsPointsOutsideTheScreen() {
        #expect(TouchGeometry.ratio(of: CGPoint(x: -50, y: 2000), in: screen) == CGPoint(x: 0, y: 0))
        #expect(TouchGeometry.ratio(of: CGPoint(x: 900, y: -10), in: screen) == CGPoint(x: 1, y: 1))
    }

    @Test func rejectsEmptyScreen() {
        #expect(TouchGeometry.ratio(of: .zero, in: .zero) == nil)
    }

    @Test(arguments: [(0.5, TouchEdge.none), (0.97, .none), (0.971, .bottom), (1.0, .bottom)])
    func detectsBottomEdge(y: CGFloat, edge: TouchEdge) {
        #expect(TouchGeometry.edge(for: CGPoint(x: 0.5, y: y)) == edge)
    }

    @Test func bottomEdgeUsesTheHomeIndicatorCode() {
        #expect(TouchEdge.bottom.rawValue == 3)
        #expect(TouchEdge.none.rawValue == 0)
    }

    @Test func preciseScrollMovesByPoints() {
        let r = TouchGeometry.scrolled(CGPoint(x: 0.5, y: 0.5), deltaX: 40, deltaY: -80,
                                       screen: CGSize(width: 400, height: 800), precise: true)
        #expect(r == CGPoint(x: 0.6, y: 0.4))
    }

    @Test func lineScrollIsAmplified() {
        let r = TouchGeometry.scrolled(CGPoint(x: 0.5, y: 0.5), deltaX: 0, deltaY: 1,
                                       screen: CGSize(width: 400, height: 800), precise: false)
        #expect(abs(r.y - (0.5 + TouchGeometry.lineScrollMultiplier / 800)) < 1e-9)
    }

    @Test func scrollStaysOnScreen() {
        let r = TouchGeometry.scrolled(CGPoint(x: 0.9, y: 0.1), deltaX: 1000, deltaY: -1000,
                                       screen: CGSize(width: 400, height: 800), precise: true)
        #expect(r == CGPoint(x: 1, y: 0))
    }
}

@Suite struct HIDMessageTests {
    @Test func writesRatioIntoBothTouchPayloads() {
        let size = 384
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
        defer { buffer.deallocate() }
        buffer.initializeMemory(as: UInt8.self, repeating: 0xAB, count: size)
        #expect(HIDClient.messageSizeNeeded <= size)

        HIDClient.writeTouchRatio(CGPoint(x: 0.25, y: 0.75), into: buffer)

        for offset in [60, 220] {
            #expect(buffer.loadUnaligned(fromByteOffset: offset, as: Double.self) == 0.25)
            #expect(buffer.loadUnaligned(fromByteOffset: offset + 8, as: Double.self) == 0.75)
        }
        let touched = Set([60, 220].flatMap { $0..<($0 + 16) })
        for i in 0..<size where !touched.contains(i) {
            #expect(buffer.load(fromByteOffset: i, as: UInt8.self) == 0xAB)
        }
    }
}

@Suite struct FrameThrottleTests {
    @Test func rendersImmediatelyWhenIdle() {
        #expect(FrameThrottle.delay(now: 10, lastRender: 0, maxFPS: 30) == 0)
    }

    @Test func waitsForTheRestOfTheFrame() {
        let d = FrameThrottle.delay(now: 10.01, lastRender: 10, maxFPS: 50)
        #expect(abs(d - 0.01) < 1e-9)
    }

    @Test func treatsNonsenseFrameRatesAsOneFPS() {
        #expect(FrameThrottle.delay(now: 0, lastRender: 0, maxFPS: 0) == 1)
        #expect(FrameThrottle.delay(now: 0, lastRender: 0, maxFPS: -5) == 1)
    }
}

@Suite struct DeviceFilterTests {
    private let names = ["iPhone 17 Pro", "ci-pool-1", "ci-pool-2", "iPad Air"]

    @Test(arguments: [nil, ""] as [String?])
    func keepsEverythingWithoutPattern(pattern: String?) {
        #expect(DeviceFilter.visible(names, name: { $0 }, excluding: pattern) == names)
    }

    @Test func excludesMatchingNames() {
        #expect(DeviceFilter.visible(names, name: { $0 }, excluding: "^ci-pool-") == ["iPhone 17 Pro", "iPad Air"])
    }

    @Test func supportsAlternation() {
        #expect(DeviceFilter.visible(names, name: { $0 }, excluding: "iPad|pool-2") == ["iPhone 17 Pro", "ci-pool-1"])
    }

    @Test func ignoresInvalidRegex() {
        #expect(DeviceFilter.visible(names, name: { $0 }, excluding: "([") == names)
    }
}

import CoreGraphics
import Testing
@testable import SimWall

private let phoneAspect: CGFloat = 436.0 / 908.0

@Suite struct LayoutModeTests {
    @Test(arguments: [
        ("fit", LayoutMode.fit),
        ("cols:3", .columns(3)),
        ("cols:8", .columns(8)),
        ("size:small", .size(.small)),
        ("size:medium", .size(.medium)),
        ("size:large", .size(.large)),
    ])
    func parsesStoredValue(raw: String, expected: LayoutMode) {
        #expect(LayoutMode(storage: raw) == expected)
        #expect(LayoutMode(storage: raw).storage == raw)
    }

    @Test(arguments: ["", "garbage", "cols:", "cols:abc", "size:huge", "size"])
    func fallsBackToFitForInvalidValues(raw: String) {
        #expect(LayoutMode(storage: raw) == .fit)
    }

    @Test func clampsColumnCountToAtLeastOne() {
        #expect(LayoutMode(storage: "cols:0") == .columns(1))
        #expect(LayoutMode(storage: "cols:-4") == .columns(1))
    }

    @Test func tileSizesGrowMonotonically() {
        let heights = LayoutMode.TileSize.allCases.map(\.bodyHeight)
        #expect(heights == heights.sorted())
        #expect(Set(heights).count == heights.count)
    }
}

@Suite struct GridLayoutTests {
    private func bodyAspect(_ frame: CGRect) -> CGFloat {
        frame.width / (frame.height - GridLayout.labelHeight - GridLayout.labelSpacing)
    }

    private func assertNoOverlap(_ frames: [CGRect]) {
        for (i, a) in frames.enumerated() {
            for b in frames[(i + 1)...] {
                #expect(!a.intersects(b), "\(a) overlaps \(b)")
            }
        }
    }

    @Test func emptyGridHasNoFrames() {
        let r = GridLayout.compute(count: 0, aspect: phoneAspect, viewport: CGSize(width: 800, height: 600), mode: .fit)
        #expect(r.frames.isEmpty)
        #expect(r.contentSize == CGSize(width: 800, height: 600))
    }

    @Test func zeroAspectIsIgnored() {
        let r = GridLayout.compute(count: 3, aspect: 0, viewport: CGSize(width: 800, height: 600), mode: .fit)
        #expect(r.frames.isEmpty)
    }

    @Test(arguments: [1, 2, 5, 6, 9, 16])
    func fitKeepsEveryTileInsideViewport(count: Int) {
        let viewport = CGSize(width: 1859, height: 1049)
        let r = GridLayout.compute(count: count, aspect: phoneAspect, viewport: viewport, mode: .fit)
        #expect(r.frames.count == count)
        #expect(r.contentSize == viewport)
        let bounds = CGRect(origin: .zero, size: viewport)
        for f in r.frames { #expect(bounds.contains(f), "\(f) escapes \(bounds)") }
        assertNoOverlap(r.frames)
    }

    @Test func fitPutsPhonesInOneRowOnAWideScreen() {
        let r = GridLayout.compute(count: 6, aspect: phoneAspect, viewport: CGSize(width: 3000, height: 900), mode: .fit)
        #expect(r.columns == 6)
        #expect(Set(r.frames.map(\.minY)).count == 1)
    }

    @Test func fitStacksPhonesOnATallScreen() {
        let r = GridLayout.compute(count: 4, aspect: phoneAspect, viewport: CGSize(width: 500, height: 3000), mode: .fit)
        #expect(r.columns == 1)
    }

    @Test func fitPreservesDeviceAspectRatio() {
        let r = GridLayout.compute(count: 5, aspect: phoneAspect, viewport: CGSize(width: 1600, height: 1000), mode: .fit)
        for f in r.frames { #expect(abs(bodyAspect(f) - phoneAspect) < 0.01) }
    }

    @Test func fixedColumnsWrapIntoRowsAndScroll() {
        let viewport = CGSize(width: 900, height: 600)
        let r = GridLayout.compute(count: 7, aspect: phoneAspect, viewport: viewport, mode: .columns(3))
        #expect(r.columns == 3)
        #expect(Set(r.frames.map(\.minY)).count == 3)
        #expect(Set(r.frames.map(\.width)).count == 1)
        #expect(r.contentSize.height > viewport.height)
        #expect(r.frames.map(\.maxY).max()! <= r.contentSize.height)
        assertNoOverlap(r.frames)
    }

    @Test func fixedColumnsFillTheWidth() {
        let r = GridLayout.compute(count: 3, aspect: phoneAspect, viewport: CGSize(width: 1200, height: 4000), mode: .columns(3))
        let used = r.frames.map(\.maxX).max()! - r.frames.map(\.minX).min()!
        #expect(used > 1200 - 4 * GridLayout.gap - 3)
    }

    @Test func contentNeverShrinksBelowViewport() {
        let viewport = CGSize(width: 2000, height: 1500)
        let r = GridLayout.compute(count: 1, aspect: phoneAspect, viewport: viewport, mode: .size(.small))
        #expect(r.contentSize.height == viewport.height)
    }

    @Test(arguments: LayoutMode.TileSize.allCases)
    func fixedSizeUsesRequestedHeight(size: LayoutMode.TileSize) {
        let r = GridLayout.compute(count: 10, aspect: phoneAspect, viewport: CGSize(width: 1800, height: 900), mode: .size(size))
        let expected = floor(size.bodyHeight + GridLayout.labelHeight + GridLayout.labelSpacing)
        for f in r.frames { #expect(abs(f.height - expected) <= 1) }
        #expect(r.frames.map(\.maxX).max()! <= 1800)
        assertNoOverlap(r.frames)
    }

    @Test func fixedSizeAlwaysShowsAtLeastOneColumn() {
        let r = GridLayout.compute(count: 2, aspect: phoneAspect, viewport: CGSize(width: 100, height: 400), mode: .size(.large))
        #expect(r.columns == 1)
    }

    @Test func framesAreIntegral() {
        let r = GridLayout.compute(count: 7, aspect: phoneAspect, viewport: CGSize(width: 1333, height: 777), mode: .fit)
        for f in r.frames { #expect(f == f.integral) }
    }
}

@Suite struct BezelGeometryTests {
    private let bezel = CGSize(width: 436, height: 908)
    private let surface = CGSize(width: 1206, height: 2622)

    @Test func matchesXcodeChromeAtNaturalSize() {
        let body = CGRect(origin: .zero, size: bezel)
        let g = BezelGeometry.screen(in: body, bezelSize: bezel, outerCornerRadius: 80, surfacePixels: surface)
        #expect(g.frame == body.insetBy(dx: 17, dy: 17))
        #expect(g.cornerRadius == 63)
    }

    @Test func scalesWithTheTile() {
        let body = CGRect(x: 10, y: 20, width: bezel.width / 2, height: bezel.height / 2)
        let g = BezelGeometry.screen(in: body, bezelSize: bezel, outerCornerRadius: 80, surfacePixels: surface)
        #expect(g.frame == body.insetBy(dx: 8.5, dy: 8.5))
        #expect(g.cornerRadius == 31.5)
    }

    @Test func detectsTwoTimesDisplays() {
        let g = BezelGeometry.screen(in: CGRect(x: 0, y: 0, width: 450, height: 950),
                                     bezelSize: CGSize(width: 450, height: 950), outerCornerRadius: 60,
                                     surfacePixels: CGSize(width: 828, height: 1792))
        #expect(g.frame.minX == 18)
    }

    @Test func degenerateBezelReturnsBody() {
        let body = CGRect(x: 0, y: 0, width: 100, height: 200)
        let g = BezelGeometry.screen(in: body, bezelSize: .zero, outerCornerRadius: 10, surfacePixels: surface)
        #expect(g.frame == body)
        #expect(g.cornerRadius == 0)
    }
}

@Suite struct MixedDeviceLayoutTests {
    private let phone: CGFloat = 1206.0 / 2622.0
    private let tablet: CGFloat = 2064.0 / 2752.0
    private let bodyExtra = GridLayout.labelHeight + GridLayout.labelSpacing

    @Test(arguments: [LayoutMode.fit, .columns(2), .columns(3), .size(.medium)])
    func everyTileKeepsItsOwnAspect(mode: LayoutMode) {
        let aspects = [phone, tablet, phone, tablet, phone]
        let r = GridLayout.compute(aspects: aspects, viewport: CGSize(width: 1800, height: 1000), mode: mode)
        #expect(r.frames.count == aspects.count)
        for (frame, aspect) in zip(r.frames, aspects) {
            #expect(abs(frame.width / (frame.height - bodyExtra) - aspect) < 0.01)
        }
        for (i, a) in r.frames.enumerated() {
            for b in r.frames[(i + 1)...] { #expect(!a.intersects(b)) }
        }
    }

    @Test func fitKeepsMixedTilesOnScreen() {
        let viewport = CGSize(width: 1400, height: 800)
        let r = GridLayout.compute(aspects: [phone, tablet, tablet], viewport: viewport, mode: .fit)
        for f in r.frames { #expect(CGRect(origin: .zero, size: viewport).contains(f)) }
    }

    @Test func narrowTilesAreCenteredInTheirCell() {
        let r = GridLayout.compute(aspects: [tablet, phone], viewport: CGSize(width: 900, height: 600), mode: .columns(1))
        #expect(r.frames[1].width < r.frames[0].width)
        #expect(abs(r.frames[0].midX - r.frames[1].midX) <= 1)
    }

    @Test func uniformAspectsMatchTheSingleAspectOverload() {
        let a = GridLayout.compute(aspects: [phone, phone, phone], viewport: CGSize(width: 1200, height: 700), mode: .fit)
        let b = GridLayout.compute(count: 3, aspect: phone, viewport: CGSize(width: 1200, height: 700), mode: .fit)
        #expect(a == b)
    }

    @Test func ignoresInvalidAspects() {
        let r = GridLayout.compute(aspects: [0, -1], viewport: CGSize(width: 800, height: 600), mode: .fit)
        #expect(r.frames.isEmpty)
    }
}

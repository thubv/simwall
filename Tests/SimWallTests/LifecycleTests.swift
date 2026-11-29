import AppKit
import IOSurface
import Testing
@testable import SimWall

private func surface(width: Int, height: Int) -> IOSurface {
    IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4,
                           .pixelFormat: UInt32(0x4247_5241)])!
}

private let iPhone = SimDevice(udid: UUID().uuidString, name: "iPhone", runtime: "iOS 27.2", chromeID: nil)
private let iPad = SimDevice(udid: UUID().uuidString, name: "iPad", runtime: "iOS 27.2", chromeID: nil)

@MainActor
@Suite struct TileViewTests {
    @Test func screenOnlyAspectFollowsTheFramebuffer() {
        let tile = TileView(device: iPhone)
        tile.style = .screenOnly
        tile.show(surface(width: 828, height: 1792))
        #expect(abs(tile.aspect - 828.0 / 1792.0) < 1e-9)
        tile.show(surface(width: 2064, height: 2752))
        #expect(abs(tile.aspect - 2064.0 / 2752.0) < 1e-9)
    }

    @Test func keepsLastSizeWhenFramebufferIsMissing() {
        let tile = TileView(device: iPhone)
        tile.style = .screenOnly
        tile.show(surface(width: 1000, height: 2000))
        tile.show(nil)
        #expect(tile.surfaceSize == CGSize(width: 1000, height: 2000))
    }

    @Test func gridGivesEachDeviceItsOwnShape() {
        let phone = TileView(device: iPhone)
        let tablet = TileView(device: iPad)
        for t in [phone, tablet] { t.style = .screenOnly }
        phone.show(surface(width: 1206, height: 2622))
        tablet.show(surface(width: 2064, height: 2752))
        let grid = GridView(frame: NSRect(x: 0, y: 0, width: 1600, height: 900))
        grid.tiles = [phone, tablet]
        grid.layoutSubtreeIfNeeded()
        let body = GridLayout.labelHeight + GridLayout.labelSpacing
        #expect(abs(phone.frame.width / (phone.frame.height - body) - phone.aspect) < 0.01)
        #expect(abs(tablet.frame.width / (tablet.frame.height - body) - tablet.aspect) < 0.01)
        #expect(!phone.frame.intersects(tablet.frame))
    }

    @Test func disablingInteractionIsSafeWithoutAClient() {
        let tile = TileView(device: iPhone)
        tile.interactive = false
        tile.endInteractions()
        #expect(tile.hid == nil)
    }
}

private let developerMac = ProcessInfo.processInfo.environment["CI"] == nil
    && FileManager.default.fileExists(atPath: "/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator")

private func anyBootedDevice() -> AnyObject? { developerMac ? CoreSim.bootedDevices().first?.1 : nil }

@Suite(.enabled(if: developerMac, "needs Xcode's simulator service"))
struct SimulatorKitIntegrationTests {
    @Test func locatesDeviceHub() {
        let url = DeviceHub.url
        #expect(url?.lastPathComponent == "DeviceHub.app")
    }

    @Test(.enabled(if: HIDClient.isAvailable))
    func realTouchMessageIsLargeEnoughAndPatched() throws {
        for phase in [TouchPhase.began, .moved, .ended] {
            let message = try #require(HIDClient.makeTouchMessage(at: CGPoint(x: 0.3, y: 0.7), phase: phase, edge: .none))
            defer { free(message) }
            #expect(malloc_size(message) >= HIDClient.messageSizeNeeded)
            for offset in [60, 220] {
                #expect(message.loadUnaligned(fromByteOffset: offset, as: Double.self) == 0.3)
                #expect(message.loadUnaligned(fromByteOffset: offset + 8, as: Double.self) == 0.7)
            }
        }
    }

    @Test(.enabled(if: HIDClient.isAvailable))
    func touchPhasesAreDistinguishable() throws {
        let down = try #require(HIDClient.makeTouchMessage(at: CGPoint(x: 0.5, y: 0.5), phase: .began, edge: .none))
        let up = try #require(HIDClient.makeTouchMessage(at: CGPoint(x: 0.5, y: 0.5), phase: .ended, edge: .none))
        defer { free(down); free(up) }
        #expect(down.load(fromByteOffset: 100, as: UInt32.self) != up.load(fromByteOffset: 100, as: UInt32.self))
    }

    @Test(.enabled(if: HIDClient.isAvailable && anyBootedDevice() != nil, "needs a booted simulator"))
    func hidClientIsReleased() throws {
        let device = try #require(anyBootedDevice())
        weak var weakClient: AnyObject?
        autoreleasepool {
            let hid = HIDClient(device: device)
            #expect(hid != nil)
            weakClient = hid?.client
        }
        #expect(weakClient == nil, "SimDeviceLegacyHIDClient leaked")
    }

    @Test(.enabled(if: anyBootedDevice() != nil, "needs a booted simulator"))
    func displayStreamRegistersAndUnregisters() throws {
        let device = try #require(anyBootedDevice())
        for _ in 0..<20 {
            autoreleasepool {
                let stream = DisplayStream(device: device, onDamage: {}, onSurfacesChanged: {})
                #expect(stream?.currentSurface() != nil)
            }
        }
    }

    @MainActor
    @Test func wallStartsPausesAndStopsCleanly() {
        let wall = Wall()
        wall.start()
        let count = wall.view.tiles.count
        #expect(count == wall.bootedCount())
        wall.setPaused(true)
        #expect(wall.isPaused)
        #expect(wall.view.tiles.count == count, "pausing must keep tiles")
        wall.setPaused(false)
        #expect(!wall.isPaused)
        wall.stop()
        #expect(wall.view.tiles.isEmpty)
    }
}

@MainActor
@Suite struct WallWindowLayoutTests {
    private func makeWindow(size: CGSize) -> (NSWindow, WallScrollView) {
        let scroll = WallScrollView()
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.contentView = scroll
        return (window, scroll)
    }

    private func tiles() -> [TileView] {
        let phone = TileView(device: iPhone)
        let tablet = TileView(device: iPad)
        for t in [phone, tablet] { t.style = .screenOnly }
        phone.show(surface(width: 1206, height: 2622))
        tablet.show(surface(width: 1668, height: 2420))
        return [tablet, phone]
    }

    @Test func fitFillsTheWindowHeight() {
        let (window, scroll) = makeWindow(size: CGSize(width: 1667, height: 1083))
        scroll.grid.tiles = tiles()
        window.layoutIfNeeded()
        let tallest = scroll.grid.tiles.map(\.frame.height).max() ?? 0
        #expect(tallest > 1083 * 0.8, "tiles are \(tallest)pt tall in a 1083pt window")
    }

    @Test func fitFollowsWindowResize() {
        let (window, scroll) = makeWindow(size: CGSize(width: 600, height: 400))
        scroll.grid.tiles = tiles()
        window.layoutIfNeeded()
        window.setFrame(NSRect(x: 0, y: 0, width: 1667, height: 1083), display: false)
        window.layoutIfNeeded()
        let tallest = scroll.grid.tiles.map(\.frame.height).max() ?? 0
        #expect(tallest > window.contentLayoutRect.height * 0.8, "tiles are \(tallest)pt after resize")
    }

    @Test func gridMatchesViewportWidth() {
        let (window, scroll) = makeWindow(size: CGSize(width: 1200, height: 800))
        scroll.grid.tiles = tiles()
        window.layoutIfNeeded()
        #expect(abs(scroll.grid.frame.width - scroll.contentView.bounds.width) < 1)
    }
}

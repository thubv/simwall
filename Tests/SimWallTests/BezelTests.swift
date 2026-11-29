import AppKit
import Foundation
import Testing
@testable import SimWall

private func makeChrome(named name: String, json: [String: Any], withPDF: Bool = true) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("simwall-chrome-\(UUID().uuidString)")
    let res = root.appendingPathComponent("\(name).devicechrome/Contents/Resources")
    try FileManager.default.createDirectory(at: res, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: json).write(to: res.appendingPathComponent("chrome.json"))
    if withPDF {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 436, height: 908)
        let ctx = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(box)
        ctx.endPDFPage()
        ctx.closePDF()
        try (data as Data).write(to: res.appendingPathComponent("PhoneComposite.pdf"))
    }
    return root
}

private let validJSON: [String: Any] = [
    "images": ["composite": "PhoneComposite"],
    "paths": ["simpleOutsideBorder": ["cornerRadiusX": 80]],
]

@Suite struct BezelLoadTests {
    @Test func loadsCompositeAndCornerRadius() throws {
        let root = try makeChrome(named: "phoneTest", json: validJSON)
        defer { try? FileManager.default.removeItem(at: root) }
        let bezel = try #require(Bezel.load(chromeID: "com.apple.dt.devicekit.chrome.phoneTest", root: root))
        #expect(bezel.outerCornerRadius == 80)
        #expect(bezel.image.size == CGSize(width: 436, height: 908))
    }

    @Test func defaultsCornerRadiusWhenMissing() throws {
        let root = try makeChrome(named: "noRadius", json: ["images": ["composite": "PhoneComposite"]])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(Bezel.load(chromeID: "noRadius", root: root)?.outerCornerRadius == 60)
    }

    @Test func failsWithoutCompositeImage() throws {
        let root = try makeChrome(named: "noPDF", json: validJSON, withPDF: false)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(Bezel.load(chromeID: "noPDF", root: root) == nil)
    }

    @Test func remembersMissingChromeInsteadOfRereadingDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("simwall-miss-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(Bezel.load(chromeID: "late", root: root) == nil)
        let res = root.appendingPathComponent("late.devicechrome/Contents/Resources")
        try FileManager.default.createDirectory(at: res, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: validJSON).write(to: res.appendingPathComponent("chrome.json"))
        #expect(Bezel.load(chromeID: "late", root: root) == nil)
    }

    @Test func isSafeToLoadConcurrently() async throws {
        let root = try makeChrome(named: "concurrent", json: validJSON)
        defer { try? FileManager.default.removeItem(at: root) }
        await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<64 { group.addTask { Bezel.load(chromeID: "concurrent", root: root) != nil } }
            for await loaded in group { #expect(loaded) }
        }
    }

    @Test func failsForUnknownChrome() {
        #expect(Bezel.load(chromeID: "does-not-exist", root: FileManager.default.temporaryDirectory) == nil)
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: Bezel.defaultChromeRoot.appendingPathComponent("phone11.devicechrome").path)))
    func loadsXcodeIPhoneChrome() throws {
        let bezel = try #require(Bezel.load(chromeID: "com.apple.dt.devicekit.chrome.phone11"))
        #expect(bezel.image.size.width > 300)
        #expect(bezel.outerCornerRadius > 0)
    }
}

private let runsOnDeveloperMac = ProcessInfo.processInfo.environment["CI"] == nil
    && FileManager.default.fileExists(atPath: "/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator")

@Suite(.enabled(if: runsOnDeveloperMac, "CI runners have no simulator service running"))
struct CoreSimulatorIntegrationTests {
    @Test func connectsToTheDeviceSet() {
        #expect(CoreSim.deviceSet != nil)
    }

    @Test func listsBootedDevicesWithIdentity() {
        for (device, _) in CoreSim.bootedDevices() {
            #expect(UUID(uuidString: device.udid) != nil)
            #expect(!device.name.isEmpty)
        }
    }

    @Test func bootedDevicesAreSortedByName() {
        let names = CoreSim.bootedDevices().map(\.0.name)
        #expect(names == names.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }
}

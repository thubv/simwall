import AppKit
import IOSurface

struct SimDevice: Hashable {
    let udid: String
    let name: String
    let runtime: String
    let chromeID: String?
}

struct Bezel {
    let image: NSImage
    let outerCornerRadius: CGFloat

    private static var cache: [String: Bezel] = [:]

    static func load(chromeID: String) -> Bezel? {
        if let hit = cache[chromeID] { return hit }
        let name = chromeID.split(separator: ".").last.map(String.init) ?? chromeID
        let res = URL(fileURLWithPath: "/Library/Developer/DeviceKit/Chrome/\(name).devicechrome/Contents/Resources")
        guard let data = try? Data(contentsOf: res.appendingPathComponent("chrome.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let images = json["images"] as? [String: Any],
              let composite = images["composite"] as? String,
              let image = NSImage(contentsOf: res.appendingPathComponent("\(composite).pdf")) else { return nil }
        let border = (json["paths"] as? [String: Any])?["simpleOutsideBorder"] as? [String: Any]
        let radius = (border?["cornerRadiusX"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 60
        let bezel = Bezel(image: image, outerCornerRadius: radius)
        cache[chromeID] = bezel
        return bezel
    }
}

private func sel(_ name: String) -> Selector { NSSelectorFromString(name) }

private func call(_ target: AnyObject, _ name: String, _ a: Any? = nil, _ b: Any? = nil) -> AnyObject? {
    let s = sel(name)
    switch (a, b) {
    case (nil, nil): return target.perform(s)?.takeUnretainedValue()
    case (_, nil): return target.perform(s, with: a)?.takeUnretainedValue()
    default: return target.perform(s, with: a, with: b)?.takeUnretainedValue()
    }
}

// Private CoreSimulator API (same surface idb/FBSimulatorControl use); may change between Xcode releases.
enum CoreSim {
    private static let bootedState = 3

    static let deviceSet: AnyObject? = {
        guard dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", RTLD_NOW) != nil,
              let cls = NSClassFromString("SimServiceContext") else { return nil }
        let ctxSel = sel("sharedServiceContextForDeveloperDir:error:")
        guard (cls as AnyObject).responds(to: ctxSel),
              let ctx = call(cls, "sharedServiceContextForDeveloperDir:error:", developerDir(), nil) else { return nil }
        return call(ctx, "defaultDeviceSetWithError:", nil)
    }()

    static func bootedDevices() -> [(SimDevice, AnyObject)] {
        guard let set = deviceSet, let all = set.value(forKey: "devices") as? [AnyObject] else { return [] }
        return all.compactMap { d in
            guard (d.value(forKey: "state") as? Int) == bootedState,
                  let uuid = d.value(forKey: "UDID") as? NSUUID,
                  let name = d.value(forKey: "name") as? String else { return nil }
            let runtime = (d.value(forKey: "runtime") as AnyObject?).flatMap { $0.value(forKey: "name") as? String } ?? ""
            let chrome = (d.value(forKey: "deviceType") as AnyObject?).flatMap { $0.value(forKey: "chromeIdentifier") as? String }
            return (SimDevice(udid: uuid.uuidString, name: name, runtime: runtime, chromeID: chrome), d)
        }
        .sorted { $0.0.name.localizedStandardCompare($1.0.name) == .orderedAscending }
    }

    private static func developerDir() -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        p.arguments = ["-p"]
        let out = Pipe()
        p.standardOutput = out
        try? p.run()
        p.waitUntilExit()
        let s = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return s.isEmpty ? "/Applications/Xcode.app/Contents/Developer" : s
    }
}

final class DisplayStream {
    private let display: AnyObject
    private let damageID = NSUUID()
    private let surfacesID = NSUUID()
    private(set) var surface: IOSurface?
    private let onChange: @Sendable () -> Void

    init?(device: AnyObject, onChange: @escaping @Sendable () -> Void) {
        guard let io = call(device, "io"), let ports = io.value(forKey: "ioPorts") as? [AnyObject] else { return nil }
        var best: (AnyObject, IOSurface, Int)?
        for port in ports {
            guard let d = call(port, "descriptor"),
                  "\(type(of: d))".contains("SimDisplayIOSurfaceRenderable"),
                  let s = call(d, "framebufferSurface") as? IOSurface else { continue }
            let area = s.width * s.height
            if area > (best?.2 ?? 0) { best = (d, s, area) }
        }
        guard let best else { return nil }
        display = best.0
        surface = best.1
        self.onChange = onChange

        let damage: @convention(block) (AnyObject?) -> Void = { _ in onChange() }
        _ = call(display, "registerCallbackWithUUID:damageRectanglesCallback:", damageID, damage)
        let swapped: @convention(block) (AnyObject?, AnyObject?) -> Void = { [weak self] _, _ in
            guard let self else { return }
            self.surface = call(self.display, "framebufferSurface") as? IOSurface
            onChange()
        }
        _ = call(display, "registerCallbackWithUUID:ioSurfacesChangeCallback:", surfacesID, swapped)
    }

    deinit {
        _ = call(display, "unregisterDamageRectanglesCallbackWithUUID:", damageID)
        _ = call(display, "unregisterIOSurfacesChangeCallbackWithUUID:", surfacesID)
    }
}

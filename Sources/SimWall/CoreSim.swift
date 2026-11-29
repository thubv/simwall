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

    static let defaultChromeRoot = URL(fileURLWithPath: "/Library/Developer/DeviceKit/Chrome")
    private static var cache: [String: Bezel] = [:]
    private static let cacheLock = NSLock()

    static func load(chromeID: String) -> Bezel? { load(chromeID: chromeID, root: defaultChromeRoot) }

    static func load(chromeID: String, root: URL) -> Bezel? {
        let name = chromeID.split(separator: ".").last.map(String.init) ?? chromeID
        let res = root.appendingPathComponent("\(name).devicechrome/Contents/Resources")
        if let hit = cacheLock.withLock({ cache[res.path] }) { return hit }
        guard let data = try? Data(contentsOf: res.appendingPathComponent("chrome.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let images = json["images"] as? [String: Any],
              let composite = images["composite"] as? String,
              let image = NSImage(contentsOf: res.appendingPathComponent("\(composite).pdf")) else { return nil }
        let border = (json["paths"] as? [String: Any])?["simpleOutsideBorder"] as? [String: Any]
        let radius = (border?["cornerRadiusX"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 60
        let bezel = Bezel(image: image, outerCornerRadius: radius)
        cacheLock.withLock { cache[res.path] = bezel }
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
              let ctx = call(cls, "sharedServiceContextForDeveloperDir:error:", developerDir, nil) else { return nil }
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

    static let developerDir: String = resolveDeveloperDir()

    private static func resolveDeveloperDir() -> String {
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

enum TouchPhase {
    case began, moved, ended
}

// Private SimulatorKit HID API (same messages idb sends); layout verified against Xcode 27.
final class HIDClient {
    private typealias MouseMessage = @convention(c) (UnsafeMutablePointer<CGPoint>, UnsafeMutablePointer<CGPoint>?, UInt32, UInt, UInt32) -> UnsafeMutableRawPointer?
    private typealias InitIMP = @convention(c) (AnyObject, Selector, AnyObject, UnsafeMutablePointer<NSError?>?) -> AnyObject?
    private typealias SendIMP = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer, Bool, DispatchQueue?, (@convention(block) (NSError?) -> Void)?) -> Void

    private static let touchTarget: UInt32 = 0x32
    private static let ratioOffsets = [60, 220]

    private static let api: (cls: AnyClass, mouse: MouseMessage)? = {
        let path = URL(fileURLWithPath: CoreSim.developerDir)
            .deletingLastPathComponent()
            .appendingPathComponent("SharedFrameworks/SimulatorKit.framework/SimulatorKit").path
        guard let handle = dlopen(path, RTLD_NOW),
              let sym = dlsym(handle, "IndigoHIDMessageForMouseNSEvent"),
              let cls = NSClassFromString("SimulatorKit.SimDeviceLegacyHIDClient") else { return nil }
        return (cls, unsafeBitCast(sym, to: MouseMessage.self))
    }()

    private let client: AnyObject
    private let sendIMP: SendIMP
    private let sendSel = NSSelectorFromString("sendWithMessage:freeWhenDone:completionQueue:completion:")
    private let queue = DispatchQueue(label: "simwall.hid")

    init?(device: AnyObject) {
        guard let api = Self.api,
              let alloc = call(api.cls, "alloc"),
              let initImp = class_getMethodImplementation(api.cls, NSSelectorFromString("initWithDevice:error:")),
              let sendImp = class_getMethodImplementation(api.cls, sendSel) else { return nil }
        let initFn = unsafeBitCast(initImp, to: InitIMP.self)
        guard let client = initFn(alloc, NSSelectorFromString("initWithDevice:error:"), device, nil) else { return nil }
        self.client = client
        sendIMP = unsafeBitCast(sendImp, to: SendIMP.self)
    }

    func touch(at ratio: CGPoint, phase: TouchPhase, edge: TouchEdge = .none) {
        guard let api = Self.api else { return }
        var point = ratio
        let type: NSEvent.EventType = phase == .ended ? .leftMouseUp : .leftMouseDown
        guard let message = api.mouse(&point, nil, Self.touchTarget, UInt(type.rawValue), edge.rawValue) else { return }
        Self.writeTouchRatio(ratio, into: message)
        sendIMP(client, sendSel, message, true, queue, nil)
    }

    static func writeTouchRatio(_ ratio: CGPoint, into message: UnsafeMutableRawPointer) {
        for offset in ratioOffsets {
            message.storeBytes(of: Double(ratio.x), toByteOffset: offset, as: Double.self)
            message.storeBytes(of: Double(ratio.y), toByteOffset: offset + 8, as: Double.self)
        }
    }

    static var messageSizeNeeded: Int { (ratioOffsets.max() ?? 0) + 16 }

    func swipeHome() {
        let steps = 10
        touch(at: CGPoint(x: 0.5, y: 0.995), phase: .began, edge: .bottom)
        for i in 1...steps {
            let y = 0.995 - 0.45 * Double(i) / Double(steps)
            queue.asyncAfter(deadline: .now() + .milliseconds(12 * i)) { [self] in
                touch(at: CGPoint(x: 0.5, y: y), phase: .moved, edge: .bottom)
            }
        }
        queue.asyncAfter(deadline: .now() + .milliseconds(12 * (steps + 1))) { [self] in
            touch(at: CGPoint(x: 0.5, y: 0.545), phase: .ended, edge: .bottom)
        }
    }
}

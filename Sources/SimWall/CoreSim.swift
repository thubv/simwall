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
    private static var cache: [String: Bezel?] = [:]
    private static let cacheLock = NSLock()

    static func load(chromeID: String) -> Bezel? { load(chromeID: chromeID, root: defaultChromeRoot) }

    static func load(chromeID: String, root: URL) -> Bezel? {
        let name = chromeID.split(separator: ".").last.map(String.init) ?? chromeID
        let res = root.appendingPathComponent("\(name).devicechrome/Contents/Resources")
        if let hit = cacheLock.withLock({ cache[res.path] }) { return hit }
        let bezel = read(from: res)
        cacheLock.withLock { cache[res.path] = .some(bezel) }
        return bezel
    }

    private static func read(from res: URL) -> Bezel? {
        guard let data = try? Data(contentsOf: res.appendingPathComponent("chrome.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let images = json["images"] as? [String: Any],
              let composite = images["composite"] as? String,
              let image = NSImage(contentsOf: res.appendingPathComponent("\(composite).pdf")) else { return nil }
        let border = (json["paths"] as? [String: Any])?["simpleOutsideBorder"] as? [String: Any]
        let radius = (border?["cornerRadiusX"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 60
        return Bezel(image: image, outerCornerRadius: radius)
    }
}

// Typed objc_msgSend wrappers: perform(_:) cannot express error out-params, void returns or +1 initializers.
enum ObjC {
    private static let msgSend: UnsafeMutableRawPointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend")!

    private typealias Getter = @convention(c) (AnyObject, Selector) -> AnyObject?
    private typealias Getter1 = @convention(c) (AnyObject, Selector, AnyObject?) -> AnyObject?
    private typealias GetterError = @convention(c) (AnyObject, Selector, NSErrorPointer) -> AnyObject?
    private typealias Getter1Error = @convention(c) (AnyObject, Selector, AnyObject?, NSErrorPointer) -> AnyObject?
    private typealias Void1 = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
    private typealias Void2 = @convention(c) (AnyObject, Selector, AnyObject?, AnyObject?) -> Void
    private typealias Alloc = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
    private typealias Init1Error = @convention(c) (AnyObject, Selector, AnyObject?, NSErrorPointer) -> Unmanaged<AnyObject>?

    private static func fn<T>(_ type: T.Type) -> T { unsafeBitCast(msgSend, to: type) }

    static func responds(_ target: AnyObject, _ selector: String) -> Bool {
        target.responds(to: NSSelectorFromString(selector))
    }

    static func object(_ target: AnyObject, _ selector: String) -> AnyObject? {
        fn(Getter.self)(target, NSSelectorFromString(selector))
    }

    static func object(_ target: AnyObject, _ selector: String, _ arg: AnyObject?) -> AnyObject? {
        fn(Getter1.self)(target, NSSelectorFromString(selector), arg)
    }

    static func objectOrError(_ target: AnyObject, _ selector: String) -> AnyObject? {
        var error: NSError?
        return fn(GetterError.self)(target, NSSelectorFromString(selector), &error)
    }

    static func objectOrError(_ target: AnyObject, _ selector: String, _ arg: AnyObject?) -> AnyObject? {
        var error: NSError?
        return fn(Getter1Error.self)(target, NSSelectorFromString(selector), arg, &error)
    }

    static func send(_ target: AnyObject, _ selector: String, _ arg: AnyObject?) {
        fn(Void1.self)(target, NSSelectorFromString(selector), arg)
    }

    static func send(_ target: AnyObject, _ selector: String, _ a: AnyObject?, _ b: AnyObject?) {
        fn(Void2.self)(target, NSSelectorFromString(selector), a, b)
    }

    static func make(_ cls: AnyClass, initializer: String, _ arg: AnyObject?) -> AnyObject? {
        guard let allocated = fn(Alloc.self)(cls, NSSelectorFromString("alloc")) else { return nil }
        var error: NSError?
        return fn(Init1Error.self)(allocated.takeUnretainedValue(), NSSelectorFromString(initializer), arg, &error)?
            .takeRetainedValue()
    }

    static func block<T>(_ block: T) -> AnyObject { unsafeBitCast(block, to: AnyObject.self) }
}

// Private CoreSimulator API (same surface idb/FBSimulatorControl use); may change between Xcode releases.
enum CoreSim {
    private static let bootedState = 3

    static let deviceSet: AnyObject? = {
        guard dlopen("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/CoreSimulator", RTLD_NOW) != nil,
              let cls = NSClassFromString("SimServiceContext"),
              ObjC.responds(cls, "sharedServiceContextForDeveloperDir:error:"),
              let ctx = ObjC.objectOrError(cls, "sharedServiceContextForDeveloperDir:error:", developerDir as NSString),
              ObjC.responds(ctx, "defaultDeviceSetWithError:") else { return nil }
        return ObjC.objectOrError(ctx, "defaultDeviceSetWithError:")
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

    static var xcodeContents: URL { URL(fileURLWithPath: developerDir).deletingLastPathComponent() }

    private static func resolveDeveloperDir() -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        p.arguments = ["-p"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
        let s = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return s.isEmpty ? "/Applications/Xcode.app/Contents/Developer" : s
    }
}

enum DeviceHub {
    static let bundleIdentifier = "com.apple.dt.Devices"

    static var url: URL? {
        let bundled = CoreSim.xcodeContents.appendingPathComponent("Applications/DeviceHub.app")
        if FileManager.default.fileExists(atPath: bundled.path) { return bundled }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    static func open() {
        guard let url else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}

final class DisplayStream {
    private let display: AnyObject
    private let damageID = NSUUID()
    private let surfacesID = NSUUID()

    init?(device: AnyObject, onDamage: @escaping @Sendable () -> Void, onSurfacesChanged: @escaping @Sendable () -> Void) {
        guard let io = ObjC.object(device, "io"), let ports = io.value(forKey: "ioPorts") as? [AnyObject] else { return nil }
        var best: (AnyObject, Int)?
        for port in ports {
            guard let d = ObjC.object(port, "descriptor"),
                  "\(type(of: d))".contains("SimDisplayIOSurfaceRenderable"),
                  let s = ObjC.object(d, "framebufferSurface") as? IOSurface else { continue }
            let area = s.width * s.height
            if area > (best?.1 ?? 0) { best = (d, area) }
        }
        guard let best else { return nil }
        display = best.0

        let damage: @convention(block) (AnyObject?) -> Void = { _ in onDamage() }
        ObjC.send(display, "registerCallbackWithUUID:damageRectanglesCallback:", damageID, ObjC.block(damage))
        let swapped: @convention(block) (AnyObject?, AnyObject?) -> Void = { _, _ in onSurfacesChanged() }
        ObjC.send(display, "registerCallbackWithUUID:ioSurfacesChangeCallback:", surfacesID, ObjC.block(swapped))
    }

    func currentSurface() -> IOSurface? {
        ObjC.object(display, "framebufferSurface") as? IOSurface
    }

    deinit {
        ObjC.send(display, "unregisterDamageRectanglesCallbackWithUUID:", damageID)
        ObjC.send(display, "unregisterIOSurfacesChangeCallbackWithUUID:", surfacesID)
    }
}

enum TouchPhase {
    case began, moved, ended
}

// Private SimulatorKit HID API (same messages idb sends); payload offsets verified against Xcode 27.
final class HIDClient {
    private typealias MouseMessage = @convention(c) (UnsafeMutablePointer<CGPoint>, UnsafeMutablePointer<CGPoint>?, UInt32, UInt, UInt32) -> UnsafeMutableRawPointer?
    private typealias SendIMP = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer, Bool, DispatchQueue?, (@convention(block) (NSError?) -> Void)?) -> Void

    private static let touchTarget: UInt32 = 0x32
    private static let ratioOffsets = [60, 220]

    private static let api: (cls: AnyClass, mouse: MouseMessage)? = {
        let path = CoreSim.xcodeContents.appendingPathComponent("SharedFrameworks/SimulatorKit.framework/SimulatorKit").path
        guard let handle = dlopen(path, RTLD_NOW),
              let sym = dlsym(handle, "IndigoHIDMessageForMouseNSEvent"),
              let cls = NSClassFromString("SimulatorKit.SimDeviceLegacyHIDClient") else { return nil }
        return (cls, unsafeBitCast(sym, to: MouseMessage.self))
    }()

    static var isAvailable: Bool { api != nil }

    let client: AnyObject
    private let sendIMP: SendIMP
    private let sendSel = NSSelectorFromString("sendWithMessage:freeWhenDone:completionQueue:completion:")
    private let queue = DispatchQueue(label: "simwall.hid")

    init?(device: AnyObject) {
        guard let api = Self.api,
              let sendImp = class_getMethodImplementation(api.cls, sendSel),
              let client = ObjC.make(api.cls, initializer: "initWithDevice:error:", device) else { return nil }
        self.client = client
        sendIMP = unsafeBitCast(sendImp, to: SendIMP.self)
    }

    static func makeTouchMessage(at ratio: CGPoint, phase: TouchPhase, edge: TouchEdge) -> UnsafeMutableRawPointer? {
        guard let api else { return nil }
        var point = ratio
        let type: NSEvent.EventType = phase == .ended ? .leftMouseUp : .leftMouseDown
        guard let message = api.mouse(&point, nil, touchTarget, UInt(type.rawValue), edge.rawValue) else { return nil }
        guard malloc_size(message) >= messageSizeNeeded else {
            free(message)
            return nil
        }
        writeTouchRatio(ratio, into: message)
        return message
    }

    func touch(at ratio: CGPoint, phase: TouchPhase, edge: TouchEdge = .none) {
        guard let message = Self.makeTouchMessage(at: ratio, phase: phase, edge: edge) else { return }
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

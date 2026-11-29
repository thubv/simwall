import Foundation
import Testing
@testable import SimWall

@objc final class Probe: NSObject {
    @objc var first: AnyObject?
    @objc var second: AnyObject?
    private var callback: (@convention(block) (AnyObject?) -> Void)?

    @objc init(device: AnyObject) throws {
        if (device as? String) == "fail" { throw CocoaError(.featureUnsupported) }
        first = device
        super.init()
    }

    @objc func echo(_ value: AnyObject?) -> AnyObject? { value }

    @objc func store(_ a: AnyObject?, other b: AnyObject?) {
        first = a
        second = b
    }

    @objc func keep(_ block: @escaping @convention(block) (AnyObject?) -> Void) { callback = block }

    @objc func fire(_ value: AnyObject?) { callback?(value) }

    @objc func lookup() throws -> NSString { "found" }

    @objc func lookup(_ key: NSString) throws -> NSString {
        if key == "missing" { throw CocoaError(.fileNoSuchFile) }
        return "value for \(key)" as NSString
    }
}

@Suite struct ObjCBridgeTests {
    @Test func readsAPlainGetter() {
        let probe = try! Probe(device: "a" as NSString)
        #expect(ObjC.object(probe, "first") as? String == "a")
    }

    @Test func passesOneArgument() {
        let probe = try! Probe(device: "a" as NSString)
        #expect(ObjC.object(probe, "echo:", "hello" as NSString) as? String == "hello")
        #expect(ObjC.object(probe, "echo:", nil) == nil)
    }

    @Test func callsVoidMethodsWithTwoArguments() {
        let probe = try! Probe(device: "a" as NSString)
        ObjC.send(probe, "store:other:", "x" as NSString, "y" as NSString)
        #expect(probe.first as? String == "x")
        #expect(probe.second as? String == "y")
    }

    @Test func passesBlocksThatCanBeCalledLater() {
        let probe = try! Probe(device: "a" as NSString)
        var received: String?
        let block: @convention(block) (AnyObject?) -> Void = { received = $0 as? String }
        ObjC.send(probe, "keep:", ObjC.block(block))
        probe.fire("ping" as NSString)
        #expect(received == "ping")
    }

    @Test func returnsValueFromErrorOutMethods() {
        let probe = try! Probe(device: "a" as NSString)
        #expect(ObjC.objectOrError(probe, "lookupAndReturnError:") as? String == "found")
        #expect(ObjC.objectOrError(probe, "lookup:error:", "k" as NSString) as? String == "value for k")
    }

    @Test func returnsNilWhenErrorOutMethodFails() {
        let probe = try! Probe(device: "a" as NSString)
        #expect(ObjC.objectOrError(probe, "lookup:error:", "missing" as NSString) == nil)
    }

    @Test func checksSelectorSupport() {
        let probe = try! Probe(device: "a" as NSString)
        #expect(ObjC.responds(probe, "echo:"))
        #expect(!ObjC.responds(probe, "doesNotExist"))
    }

    @Test func makeReturnsAnOwnedObjectThatIsReleased() {
        weak var weakProbe: AnyObject?
        autoreleasepool {
            let made = ObjC.make(Probe.self, initializer: "initWithDevice:error:", "d" as NSString)
            #expect((made as? Probe)?.first as? String == "d")
            weakProbe = made
        }
        #expect(weakProbe == nil, "object created through ObjC.make leaked")
    }

    @Test func makeReturnsNilWhenInitializerFails() {
        #expect(ObjC.make(Probe.self, initializer: "initWithDevice:error:", "fail" as NSString) == nil)
    }

    @Test func makeDoesNotLeakAcrossManyCalls() {
        weak var last: AnyObject?
        for _ in 0..<200 {
            autoreleasepool { last = ObjC.make(Probe.self, initializer: "initWithDevice:error:", "d" as NSString) }
        }
        #expect(last == nil)
    }
}

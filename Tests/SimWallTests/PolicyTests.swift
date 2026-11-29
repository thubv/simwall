import Foundation
import Testing
@testable import SimWall

@Suite struct ScreenChooserTests {
    private let builtin = ScreenInfo(id: "1", isBuiltin: true, area: 3456 * 2234)
    private let tv = ScreenInfo(id: "2", isBuiltin: false, area: 3840 * 2160)
    private let small = ScreenInfo(id: "3", isBuiltin: false, area: 1920 * 1080)

    @Test func picksTheLargestExternalDisplay() {
        #expect(ScreenChooser.external(in: [builtin, small, tv]) == tv)
    }

    @Test func hasNoExternalWithOnlyBuiltin() {
        #expect(ScreenChooser.external(in: [builtin]) == nil)
    }

    @Test func automaticPrefersExternal() {
        #expect(ScreenChooser.target(preference: ScreenChooser.automatic, screens: [builtin, tv], main: builtin) == tv)
    }

    @Test func automaticFallsBackToMain() {
        #expect(ScreenChooser.target(preference: ScreenChooser.automatic, screens: [builtin], main: builtin) == builtin)
    }

    @Test func honorsExplicitChoice() {
        #expect(ScreenChooser.target(preference: "1", screens: [builtin, tv], main: tv) == builtin)
    }

    @Test func ignoresChoiceForDisconnectedDisplay() {
        #expect(ScreenChooser.target(preference: "99", screens: [builtin, tv], main: builtin) == tv)
    }

    @Test func handlesNoScreens() {
        #expect(ScreenChooser.target(preference: ScreenChooser.automatic, screens: [], main: nil) == nil)
    }
}

@Suite struct DisplayPolicyTests {
    @Test(arguments: [true, false])
    func manualLaunchAlwaysShows(hasExternal: Bool) {
        #expect(DisplayPolicy.onLaunch(byAgent: false, hasExternal: hasExternal, autoOpen: false) == .show(automatic: false))
    }

    @Test func loginLaunchStaysHiddenOnBuiltinDisplay() {
        #expect(DisplayPolicy.onLaunch(byAgent: true, hasExternal: false, autoOpen: true) == .none)
    }

    @Test func loginLaunchOpensOnExternalDisplay() {
        #expect(DisplayPolicy.onLaunch(byAgent: true, hasExternal: true, autoOpen: true) == .show(automatic: true))
    }

    @Test func loginLaunchRespectsAutoOpenSetting() {
        #expect(DisplayPolicy.onLaunch(byAgent: true, hasExternal: true, autoOpen: false) == .none)
    }

    @Test func pluggingInOpensAutomatically() {
        let a = DisplayPolicy.onScreensChanged(hadExternal: false, hasExternal: true, autoOpen: true,
                                               windowVisible: false, shownAutomatically: false)
        #expect(a == .show(automatic: true))
    }

    @Test func pluggingInMovesAManuallyOpenedWallAndKeepsItManual() {
        let a = DisplayPolicy.onScreensChanged(hadExternal: false, hasExternal: true, autoOpen: true,
                                               windowVisible: true, shownAutomatically: false)
        #expect(a == .show(automatic: false))
    }

    @Test func pluggingInDoesNothingWhenAutoOpenIsOff() {
        let a = DisplayPolicy.onScreensChanged(hadExternal: false, hasExternal: true, autoOpen: false,
                                               windowVisible: false, shownAutomatically: false)
        #expect(a == .none)
    }

    @Test func unpluggingHidesAnAutomaticWall() {
        let a = DisplayPolicy.onScreensChanged(hadExternal: true, hasExternal: false, autoOpen: true,
                                               windowVisible: true, shownAutomatically: true)
        #expect(a == .hide)
    }

    @Test func unpluggingMovesAManualWallToBuiltin() {
        let a = DisplayPolicy.onScreensChanged(hadExternal: true, hasExternal: false, autoOpen: true,
                                               windowVisible: true, shownAutomatically: false)
        #expect(a == .moveToTarget)
    }

    @Test func unpluggingWithHiddenWallDoesNothing() {
        let a = DisplayPolicy.onScreensChanged(hadExternal: true, hasExternal: false, autoOpen: true,
                                               windowVisible: false, shownAutomatically: false)
        #expect(a == .none)
    }

    @Test func unrelatedDisplayChangesDoNothing() {
        let a = DisplayPolicy.onScreensChanged(hadExternal: true, hasExternal: true, autoOpen: true,
                                               windowVisible: true, shownAutomatically: true)
        #expect(a == .none)
    }
}

@Suite struct LoginAgentTests {
    private func tempPlist() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("simwall-agent-\(UUID().uuidString)/nested/LaunchAgents/local.simwall.plist")
    }

    @Test func writesIntoMissingFolders() throws {
        let url = tempPlist()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()) }
        try LoginAgent.write(executablePath: "/Apps/A & B/SimWall", to: url)
        let back = try #require(NSDictionary(contentsOf: url) as? [String: Any])
        #expect(back["ProgramArguments"] as? [String] == ["/Apps/A & B/SimWall", "--agent"])
        #expect(back["ThrottleInterval"] as? Int == LoginAgent.restartThrottleSeconds)
    }

    @Test(arguments: [nil, ""] as [String?])
    func refusesMissingExecutable(path: String?) {
        #expect(throws: LoginAgent.Failure.self) { try LoginAgent.write(executablePath: path, to: tempPlist()) }
    }

    @Test func removeIsIdempotent() throws {
        let url = tempPlist()
        try LoginAgent.write(executablePath: "/x", to: url)
        try LoginAgent.remove(at: url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        try LoginAgent.remove(at: url)
    }

    @Test func throttlesCrashLoops() {
        #expect(LoginAgent.plist(executablePath: "/x")["ThrottleInterval"] as? Int ?? 0 >= 10)
    }

    @Test func describesABackgroundMenuBarAgent() throws {
        let plist = LoginAgent.plist(executablePath: "/Apps/SimWall.app/Contents/MacOS/SimWall")
        #expect(plist["Label"] as? String == "local.simwall")
        #expect(plist["ProgramArguments"] as? [String] == ["/Apps/SimWall.app/Contents/MacOS/SimWall", "--agent"])
        #expect(plist["RunAtLoad"] as? Bool == true)
        #expect((plist["KeepAlive"] as? [String: Bool])?["SuccessfulExit"] == false)
    }

    @Test func serializesToAValidPropertyList() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: LoginAgent.plist(executablePath: "/x"),
                                                      format: .xml, options: 0)
        let back = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        #expect(back?["Label"] as? String == LoginAgent.label)
    }

    @Test func installsIntoUserLaunchAgents() {
        #expect(LoginAgent.plistURL.path.hasSuffix("Library/LaunchAgents/local.simwall.plist"))
    }
}

@Suite struct DisplayTrackerTests {
    @Test func plugUnplugCycleForAnAutomaticWall() {
        var t = DisplayTracker(hasExternal: false)
        #expect(t.screensChanged(hasExternal: true, autoOpen: true, windowVisible: false) == .show(automatic: true))
        t.didShow(automatic: true)
        #expect(t.hadExternal)
        #expect(t.screensChanged(hasExternal: false, autoOpen: true, windowVisible: true) == .hide)
        t.didHide()
        #expect(!t.hadExternal)
        #expect(!t.shownAutomatically)
    }

    @Test func manualWallFollowsTheDisplaysButStaysManual() {
        var t = DisplayTracker(hasExternal: false)
        t.didShow(automatic: false)
        #expect(t.screensChanged(hasExternal: true, autoOpen: true, windowVisible: true) == .show(automatic: false))
        t.didShow(automatic: false)
        #expect(t.screensChanged(hasExternal: false, autoOpen: true, windowVisible: true) == .moveToTarget)
    }

    @Test func repeatedNotificationsDoNotRetrigger() {
        var t = DisplayTracker(hasExternal: false)
        _ = t.screensChanged(hasExternal: true, autoOpen: true, windowVisible: false)
        t.didShow(automatic: true)
        #expect(t.screensChanged(hasExternal: true, autoOpen: true, windowVisible: true) == .none)
        #expect(t.screensChanged(hasExternal: true, autoOpen: true, windowVisible: true) == .none)
    }

    @Test func startsWithExternalAlreadyConnected() {
        var t = DisplayTracker(hasExternal: true)
        #expect(t.screensChanged(hasExternal: true, autoOpen: true, windowVisible: false) == .none)
        #expect(t.screensChanged(hasExternal: false, autoOpen: true, windowVisible: false) == .none)
    }
}

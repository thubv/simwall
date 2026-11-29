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

import AppKit

func L(_ key: String) -> String { Localization.bundle.localizedString(forKey: key, value: key, table: nil) }

enum Localization {
    static let systemDefault = "system"
    private static let key = "language"
    private(set) static var bundle = load()

    static var current: String { UserDefaults.standard.string(forKey: key) ?? systemDefault }

    static var available: [String] {
        Bundle.main.localizations.filter { $0 != "Base" }.sorted { displayName($0).localizedStandardCompare(displayName($1)) == .orderedAscending }
    }

    static func displayName(_ code: String) -> String {
        let locale = Locale(identifier: code)
        return locale.localizedString(forIdentifier: code)?.capitalized(with: locale) ?? code
    }

    static func set(_ code: String) {
        UserDefaults.standard.set(code, forKey: key)
        bundle = load()
    }

    private static func load() -> Bundle {
        guard current != systemDefault, let path = Bundle.main.path(forResource: current, ofType: "lproj"),
              let b = Bundle(path: path) else { return .main }
        return b
    }
}

enum Pref {
    static let fps = "fps"
    static let autoOpen = "autoOpenOnExternal"
    static let screen = "preferredScreen"
    static let autoScreen = "auto"
    static let style = "displayStyle"
}

enum LoginAgent {
    static let label = "local.simwall"
    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    static var isEnabled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static func setEnabled(_ on: Bool) {
        guard on else { try? FileManager.default.removeItem(at: plistURL); return }
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [Bundle.main.executablePath ?? "", "--agent"],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false],
            "ProcessType": "Interactive",
        ]
        let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try? data?.write(to: plistURL)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0 }
    var isBuiltin: Bool { CGDisplayIsBuiltin(displayID) != 0 }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let wall = Wall()
    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private var shownAutomatically = false
    private var hadExternal = false
    private var countTimer: Timer?
    private let defaults = UserDefaults.standard

    private var external: NSScreen? {
        NSScreen.screens.filter { !$0.isBuiltin }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    private var targetScreen: NSScreen {
        let pref = defaults.string(forKey: Pref.screen) ?? Pref.autoScreen
        if pref != Pref.autoScreen, let s = NSScreen.screens.first(where: { String($0.displayID) == pref }) { return s }
        return external ?? NSScreen.main ?? NSScreen.screens[0]
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        defaults.register(defaults: [Pref.fps: 30.0, Pref.autoOpen: true, Pref.screen: Pref.autoScreen,
                                      Pref.style: DisplayStyle.bezel.rawValue])
        wall.maxFPS = defaults.double(forKey: Pref.fps)
        wall.style = DisplayStyle(rawValue: defaults.string(forKey: Pref.style) ?? "") ?? .bezel
        wall.onCountChange = { [weak self] n in self?.updateStatusTitle(n) }

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 900),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "SimWall"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary, .managed]
        window.contentView = wall.view
        window.delegate = self

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "iphone.gen3", accessibilityDescription: "SimWall")
        statusItem.button?.imagePosition = .imageLeading
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        hadExternal = external != nil
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let launchedByAgent = CommandLine.arguments.contains("--agent")
        if !launchedByAgent {
            show(automatic: false)
        } else if hadExternal && defaults.bool(forKey: Pref.autoOpen) {
            show(automatic: true)
        } else {
            startCountPolling()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show(automatic: false)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func screensChanged() {
        let hasExternal = external != nil
        defer { hadExternal = hasExternal }
        if hasExternal && !hadExternal && defaults.bool(forKey: Pref.autoOpen) {
            show(automatic: !window.isVisible || shownAutomatically)
        } else if !hasExternal && hadExternal && window.isVisible {
            if shownAutomatically { hide() } else { place(on: targetScreen) }
        }
    }

    private func show(automatic: Bool) {
        shownAutomatically = automatic
        countTimer?.invalidate()
        countTimer = nil
        if window.styleMask.contains(.fullScreen), window.screen != targetScreen { window.toggleFullScreen(nil) }
        if !window.styleMask.contains(.fullScreen) { place(on: targetScreen) }
        wall.start()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func hide() {
        if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        window.orderOut(nil)
        wall.stop()
        startCountPolling()
    }

    private func place(on screen: NSScreen) {
        window.setFrame(screen.visibleFrame, display: true)
    }

    private func startCountPolling() {
        updateStatusTitle(wall.bootedCount())
        countTimer?.invalidate()
        countTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusTitle(self?.wall.bootedCount() ?? 0) }
        }
    }

    private func updateStatusTitle(_ n: Int) {
        statusItem.button?.title = n > 0 ? " \(n)" : ""
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard window.isVisible else { return }
        if window.occlusionState.contains(.visible) { wall.start() } else { wall.stop() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let visible = window.isVisible
        menu.addItem(item(visible ? L("Hide SimWall") : L("Show SimWall"), #selector(toggleWall), key: ""))
        let fs = item(L("Full Screen"), #selector(toggleFullScreen), key: "")
        fs.state = window.styleMask.contains(.fullScreen) ? .on : .off
        fs.isEnabled = visible
        menu.addItem(fs)
        menu.addItem(.separator())

        let styleMenu = NSMenu()
        for (style, title) in [(DisplayStyle.bezel, L("With Device Bezel")), (.screenOnly, L("Screen Only (Grid)"))] {
            let i = item(title, #selector(pickStyle(_:)), key: "")
            i.representedObject = style.rawValue
            i.state = wall.style == style ? .on : .off
            styleMenu.addItem(i)
        }
        let styleItem = NSMenuItem(title: L("Display Style"), action: nil, keyEquivalent: "")
        styleItem.submenu = styleMenu
        menu.addItem(styleItem)

        let screenMenu = NSMenu()
        let pref = defaults.string(forKey: Pref.screen) ?? Pref.autoScreen
        let auto = item(L("Automatic (Prefer External Display)"), #selector(pickScreen(_:)), key: "")
        auto.representedObject = Pref.autoScreen
        auto.state = pref == Pref.autoScreen ? .on : .off
        screenMenu.addItem(auto)
        screenMenu.addItem(.separator())
        for s in NSScreen.screens {
            let i = item(s.isBuiltin ? String(format: L("%@ (Built-in)"), s.localizedName) : s.localizedName, #selector(pickScreen(_:)), key: "")
            i.representedObject = String(s.displayID)
            i.state = pref == String(s.displayID) ? .on : .off
            screenMenu.addItem(i)
        }
        let screens = NSMenuItem(title: L("Display"), action: nil, keyEquivalent: "")
        screens.submenu = screenMenu
        menu.addItem(screens)

        let fpsMenu = NSMenu()
        for fps in [60.0, 30.0, 15.0, 5.0, 1.0] {
            let i = item("\(Int(fps)) fps", #selector(pickFPS(_:)), key: "")
            i.representedObject = fps
            i.state = wall.maxFPS == fps ? .on : .off
            fpsMenu.addItem(i)
        }
        let fpsItem = NSMenuItem(title: L("Frame Rate"), action: nil, keyEquivalent: "")
        fpsItem.submenu = fpsMenu
        menu.addItem(fpsItem)
        menu.addItem(.separator())

        let autoOpen = item(L("Open Automatically on External Display"), #selector(toggleAutoOpen), key: "")
        autoOpen.state = defaults.bool(forKey: Pref.autoOpen) ? .on : .off
        menu.addItem(autoOpen)
        let langMenu = NSMenu()
        let system = item(L("System Default"), #selector(pickLanguage(_:)), key: "")
        system.representedObject = Localization.systemDefault
        langMenu.addItem(system)
        langMenu.addItem(.separator())
        for code in Localization.available {
            let i = item(Localization.displayName(code), #selector(pickLanguage(_:)), key: "")
            i.representedObject = code
            langMenu.addItem(i)
        }
        langMenu.items.forEach { $0.state = ($0.representedObject as? String) == Localization.current ? .on : .off }
        let langItem = NSMenuItem(title: L("Language"), action: nil, keyEquivalent: "")
        langItem.submenu = langMenu
        menu.addItem(langItem)

        let login = item(L("Launch at Login"), #selector(toggleLogin), key: "")
        login.state = LoginAgent.isEnabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item(L("Open Device Hub"), #selector(openDeviceHub), key: ""))
        menu.addItem(item(L("Quit SimWall"), #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func toggleWall() { window.isVisible ? hide() : show(automatic: false) }

    @objc private func toggleFullScreen() {
        if !window.styleMask.contains(.fullScreen) { place(on: targetScreen) }
        window.toggleFullScreen(nil)
    }

    @objc private func pickScreen(_ sender: NSMenuItem) {
        defaults.set(sender.representedObject as? String, forKey: Pref.screen)
        guard window.isVisible else { return }
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                self.place(on: self.targetScreen)
                self.window.toggleFullScreen(nil)
            }
        } else {
            place(on: targetScreen)
        }
    }

    @objc private func pickStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let style = DisplayStyle(rawValue: raw) else { return }
        wall.style = style
        defaults.set(raw, forKey: Pref.style)
    }

    @objc private func pickLanguage(_ sender: NSMenuItem) {
        guard let code = sender.representedObject as? String else { return }
        Localization.set(code)
        wall.refreshTexts()
    }

    @objc private func pickFPS(_ sender: NSMenuItem) {
        guard let fps = sender.representedObject as? Double else { return }
        wall.maxFPS = fps
        defaults.set(fps, forKey: Pref.fps)
    }

    @objc private func toggleAutoOpen() { defaults.set(!defaults.bool(forKey: Pref.autoOpen), forKey: Pref.autoOpen) }
    @objc private func toggleLogin() { LoginAgent.setEnabled(!LoginAgent.isEnabled) }
    @objc private func openDeviceHub() { NSWorkspace.shared.openApplication(at: deviceHubURL, configuration: .init()) }
    @objc private func quit() { NSApp.terminate(nil) }
}

@main
struct SimWallMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

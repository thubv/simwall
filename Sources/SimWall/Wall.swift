import AppKit
import IOSurface

private let labelHeight = GridLayout.labelHeight

enum DisplayStyle: String, CaseIterable {
    case bezel, screenOnly
}

final class TileView: NSView {
    let device: SimDevice
    private let bezelLayer = CALayer()
    private let screen = CALayer()
    private let label: NSTextField
    private var surfaceSize = CGSize(width: 1206, height: 2622)
    private var renderedBezelSize: CGSize = .zero
    private var touchEdge: TouchEdge = .none
    private var touching = false
    private var scrollAnchor: CGPoint?
    private var scrollEndWork: DispatchWorkItem?
    var style: DisplayStyle = .bezel { didSet { renderedBezelSize = .zero; needsLayout = true } }
    var interactive = true
    var hid: HIDClient?
    var onOpenDeviceHub: (() -> Void)?

    private var bezel: Bezel? { style == .bezel ? device.chromeID.flatMap(Bezel.load) : nil }

    init(device: SimDevice) {
        self.device = device
        label = NSTextField(labelWithString: device.runtime.isEmpty ? device.name : "\(device.name) · \(device.runtime)")
        super.init(frame: .zero)
        wantsLayer = true
        for l in [bezelLayer, screen] {
            l.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull()]
            layer?.addSublayer(l)
        }
        screen.contentsGravity = .resizeAspect
        screen.masksToBounds = true
        screen.backgroundColor = NSColor.black.cgColor
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        addSubview(label)
        refreshTexts()
    }

    required init?(coder: NSCoder) { nil }

    func refreshTexts() { toolTip = L("Right-click for more options") }

    var aspect: CGFloat {
        if let b = bezel { return b.image.size.width / b.image.size.height }
        return surfaceSize.width / surfaceSize.height
    }

    func show(_ surface: IOSurface?) {
        if let surface {
            let size = CGSize(width: surface.width, height: surface.height)
            if size != surfaceSize { surfaceSize = size; superview?.needsLayout = true }
        }
        screen.contents = nil
        screen.contents = surface
    }

    override func layout() {
        super.layout()
        label.frame = NSRect(x: 0, y: 0, width: bounds.width, height: labelHeight)
        let body = NSRect(x: 0, y: labelHeight + 4, width: bounds.width, height: max(0, bounds.height - labelHeight - 4))
        let scale = window?.backingScaleFactor ?? 2
        screen.contentsScale = scale
        guard let bezel else {
            bezelLayer.isHidden = true
            screen.frame = body
            screen.cornerRadius = body.width * 0.09
            screen.borderWidth = 1
            screen.borderColor = NSColor.separatorColor.cgColor
            return
        }
        bezelLayer.isHidden = false
        bezelLayer.frame = body
        let k = body.width / bezel.image.size.width
        let geometry = BezelGeometry.screen(in: body, bezelSize: bezel.image.size,
                                            outerCornerRadius: bezel.outerCornerRadius, surfacePixels: surfaceSize)
        screen.frame = geometry.frame
        screen.cornerRadius = geometry.cornerRadius
        screen.borderWidth = 0
        if renderedBezelSize != body.size {
            renderedBezelSize = body.size
            bezelLayer.contentsScale = scale
            bezelLayer.contents = bezel.image.layerContents(forContentsScale: scale * max(1, k))
            bezelLayer.contentsGravity = .resize
        }
    }

    private func screenRatio(_ event: NSEvent) -> CGPoint? {
        TouchGeometry.ratio(of: convert(event.locationInWindow, from: nil), in: screen.frame)
    }

    private func isOnScreen(_ event: NSEvent) -> Bool {
        screen.frame.contains(convert(event.locationInWindow, from: nil))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard interactive, let hid, isOnScreen(event), let r = screenRatio(event) else { return }
        touchEdge = TouchGeometry.edge(for: r)
        touching = true
        hid.touch(at: r, phase: .began, edge: touchEdge)
    }

    override func mouseDragged(with event: NSEvent) {
        guard touching, let hid, let r = screenRatio(event) else { return }
        hid.touch(at: r, phase: .moved, edge: touchEdge)
    }

    override func mouseUp(with event: NSEvent) {
        guard touching, let hid, let r = screenRatio(event) else { return }
        touching = false
        hid.touch(at: r, phase: .ended, edge: touchEdge)
    }

    override func scrollWheel(with event: NSEvent) {
        guard interactive, let hid, isOnScreen(event), screen.frame.height > 0 else {
            super.scrollWheel(with: event)
            return
        }
        let start = scrollAnchor ?? screenRatio(event) ?? CGPoint(x: 0.5, y: 0.5)
        if scrollAnchor == nil {
            scrollAnchor = start
            hid.touch(at: start, phase: .began)
        }
        let next = TouchGeometry.scrolled(start, deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
                                          screen: screen.frame.size, precise: event.hasPreciseScrollingDeltas)
        scrollAnchor = next
        hid.touch(at: next, phase: .moved)
        scrollEndWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let anchor = self.scrollAnchor else { return }
            self.scrollAnchor = nil
            self.hid?.touch(at: anchor, phase: .ended)
        }
        scrollEndWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        let home = NSMenuItem(title: L("Home"), action: #selector(goHome), keyEquivalent: "")
        home.target = self
        home.isEnabled = hid != nil
        menu.addItem(home)
        menu.addItem(.separator())
        let hub = NSMenuItem(title: L("Open in Device Hub"), action: #selector(openHub), keyEquivalent: "")
        hub.target = self
        menu.addItem(hub)
        return menu
    }

    @objc private func goHome() { hid?.swipeHome() }
    @objc private func openHub() { onOpenDeviceHub?() }
}

final class GridView: NSView {
    var tiles: [TileView] = [] {
        didSet {
            subviews.filter { v in v is TileView && !tiles.contains { $0 === v } }.forEach { $0.removeFromSuperview() }
            tiles.filter { $0.superview !== self }.forEach(addSubview)
            emptyLabel.isHidden = !tiles.isEmpty
            needsLayout = true
        }
    }
    var mode: LayoutMode = .fit { didSet { needsLayout = true } }
    private let emptyLabel = NSTextField(labelWithString: L("No simulators are running"))

    override var isFlipped: Bool { true }

    func refreshTexts() {
        emptyLabel.stringValue = L("No simulators are running")
        tiles.forEach { $0.refreshTexts() }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        addSubview(emptyLabel)
    }

    required init?(coder: NSCoder) { nil }

    private var viewport: CGSize { enclosingScrollView?.contentView.bounds.size ?? bounds.size }

    override func layout() {
        super.layout()
        let area = viewport
        emptyLabel.frame = NSRect(x: 0, y: area.height / 2 - 10, width: area.width, height: 20)
        let result = GridLayout.compute(count: tiles.count, aspect: tiles.first?.aspect ?? 0, viewport: area, mode: mode)
        resize(to: result.contentSize)
        zip(tiles, result.frames).forEach { $0.frame = $1 }
    }

    private func resize(to size: CGSize) {
        if frame.size != size { setFrameSize(size) }
    }
}

final class WallScrollView: NSScrollView {
    let grid = GridView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        documentView = grid
        hasVerticalScroller = true
        autohidesScrollers = true
        drawsBackground = true
        backgroundColor = .windowBackgroundColor
        contentView.postsBoundsChangedNotifications = true
        contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(viewportChanged),
                                               name: NSView.frameDidChangeNotification, object: contentView)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func viewportChanged() { grid.needsLayout = true }
}

@MainActor
final class Wall {
    let scrollView = WallScrollView()
    var view: GridView { scrollView.grid }
    var layoutMode: LayoutMode = .fit { didSet { view.mode = layoutMode } }
    var interactive = true { didSet { feeds.values.forEach { $0.tile.interactive = interactive } } }
    var maxFPS: Double = 30
    var style: DisplayStyle = .bezel {
        didSet { feeds.values.forEach { $0.tile.style = style }; view.needsLayout = true }
    }
    var onCountChange: ((Int) -> Void)?
    private var feeds: [String: Feed] = [:]
    private var discoverTimer: Timer?

    var isRunning: Bool { discoverTimer != nil }

    func start() {
        guard discoverTimer == nil else { return }
        discover()
        discoverTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.discover() }
        }
    }

    func stop() {
        discoverTimer?.invalidate()
        discoverTimer = nil
        feeds.removeAll()
        view.tiles = []
    }

    func refreshTexts() { view.refreshTexts() }

    func bootedCount() -> Int { visibleDevices().count }

    private func visibleDevices() -> [(SimDevice, AnyObject)] {
        DeviceFilter.visible(CoreSim.bootedDevices(), name: { $0.0.name },
                             excluding: UserDefaults.standard.string(forKey: "excludePattern"))
    }

    private func discover() {
        let booted = visibleDevices()
        let ids = Set(booted.map(\.0.udid))
        feeds = feeds.filter { ids.contains($0.key) }
        for (device, handle) in booted where feeds[device.udid] == nil {
            let tile = TileView(device: device)
            tile.style = style
            tile.interactive = interactive
            tile.onOpenDeviceHub = { NSWorkspace.shared.openApplication(at: deviceHubURL, configuration: .init()) }
            feeds[device.udid] = Feed(tile: tile, handle: handle, wall: self)
        }
        let ordered = booted.compactMap { feeds[$0.0.udid]?.tile }
        if ordered.map(ObjectIdentifier.init) != view.tiles.map(ObjectIdentifier.init) { view.tiles = ordered }
        onCountChange?(booted.count)
    }
}

let deviceHubURL = URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Applications/DeviceHub.app")

@MainActor
private final class Feed {
    let tile: TileView
    private weak var wall: Wall?
    private var stream: DisplayStream?
    private var lastRender: CFTimeInterval = 0
    private var scheduled = false
    private let handle: AnyObject

    init(tile: TileView, handle: AnyObject, wall: Wall) {
        self.tile = tile
        self.handle = handle
        self.wall = wall
        tile.hid = HIDClient(device: handle)
        attach()
    }

    private func attach() {
        stream = DisplayStream(device: handle) { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.requestRender() } }
        }
        if stream == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                MainActor.assumeIsolated { self?.attach() }
            }
        }
        render()
    }

    private func requestRender() {
        guard !scheduled else { return }
        let wait = FrameThrottle.delay(now: CACurrentMediaTime(), lastRender: lastRender, maxFPS: wall?.maxFPS ?? 30)
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            MainActor.assumeIsolated {
                self?.scheduled = false
                self?.render()
            }
        }
    }

    private func render() {
        lastRender = CACurrentMediaTime()
        tile.show(stream?.surface)
    }
}

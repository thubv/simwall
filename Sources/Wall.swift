import AppKit
import IOSurface

private let labelHeight: CGFloat = 18
private let gap: CGFloat = 16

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
    var style: DisplayStyle = .bezel { didSet { renderedBezelSize = .zero; needsLayout = true } }
    var onDoubleClick: (() -> Void)?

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
        toolTip = L("Double-click to open Device Hub")
    }

    required init?(coder: NSCoder) { nil }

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
        let pointsPerPixel = [3.0, 2.0].first { bezel.image.size.width - surfaceSize.width / $0 >= 0 } ?? 3
        let inset = (bezel.image.size.width - surfaceSize.width / pointsPerPixel) / 2 * k
        screen.frame = body.insetBy(dx: inset, dy: inset)
        screen.cornerRadius = max(0, bezel.outerCornerRadius * k - inset)
        screen.borderWidth = 0
        if renderedBezelSize != body.size {
            renderedBezelSize = body.size
            bezelLayer.contentsScale = scale
            bezelLayer.contents = bezel.image.layerContents(forContentsScale: scale * max(1, k))
            bezelLayer.contentsGravity = .resize
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?() }
    }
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
    private let emptyLabel = NSTextField(labelWithString: L("No simulators are running"))

    func refreshTexts() {
        emptyLabel.stringValue = L("No simulators are running")
        tiles.forEach { $0.toolTip = L("Double-click to open Device Hub") }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        addSubview(emptyLabel)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        emptyLabel.frame = NSRect(x: 0, y: bounds.midY - 10, width: bounds.width, height: 20)
        guard let aspect = tiles.first?.aspect else { return }
        let n = tiles.count
        let extraH = labelHeight + 4
        var best = (cols: 1, bodyH: CGFloat(0))
        for cols in 1...n {
            let rows = (n + cols - 1) / cols
            let cellW = (bounds.width - gap * CGFloat(cols + 1)) / CGFloat(cols)
            let cellH = (bounds.height - gap * CGFloat(rows + 1)) / CGFloat(rows) - extraH
            let h = min(cellH, cellW / aspect)
            if h > best.bodyH { best = (cols, h) }
        }
        let cols = best.cols
        let rows = (n + cols - 1) / cols
        let tileW = floor(best.bodyH * aspect)
        let tileH = floor(best.bodyH + extraH)
        let padX = (bounds.width - tileW * CGFloat(cols)) / CGFloat(cols + 1)
        let padY = (bounds.height - tileH * CGFloat(rows)) / CGFloat(rows + 1)
        for (i, tile) in tiles.enumerated() {
            let col = i % cols
            let row = i / cols
            let y = bounds.height - CGFloat(row + 1) * (tileH + padY)
            tile.frame = NSRect(x: padX + CGFloat(col) * (tileW + padX), y: y, width: tileW, height: tileH).integral
        }
    }
}

@MainActor
final class Wall {
    let view = GridView()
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
        let all = CoreSim.bootedDevices()
        guard let pattern = UserDefaults.standard.string(forKey: "excludePattern"), !pattern.isEmpty,
              let regex = try? NSRegularExpression(pattern: pattern) else { return all }
        return all.filter { d in
            regex.firstMatch(in: d.0.name, range: NSRange(d.0.name.startIndex..., in: d.0.name)) == nil
        }
    }

    private func discover() {
        let booted = visibleDevices()
        let ids = Set(booted.map(\.0.udid))
        feeds = feeds.filter { ids.contains($0.key) }
        for (device, handle) in booted where feeds[device.udid] == nil {
            let tile = TileView(device: device)
            tile.style = style
            tile.onDoubleClick = { NSWorkspace.shared.openApplication(at: deviceHubURL, configuration: .init()) }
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
        let interval = 1 / max(1, wall?.maxFPS ?? 30)
        let wait = max(0, interval - (CACurrentMediaTime() - lastRender))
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

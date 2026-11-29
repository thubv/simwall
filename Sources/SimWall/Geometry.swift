import CoreGraphics
import Foundation

enum LayoutMode: Equatable {
    case fit
    case columns(Int)
    case size(TileSize)

    enum TileSize: String, CaseIterable {
        case small, medium, large

        var bodyHeight: CGFloat {
            switch self {
            case .small: 360
            case .medium: 520
            case .large: 720
            }
        }
    }

    static let columnChoices = [2, 3, 4, 5, 6, 8]

    init(storage: String) {
        let parts = storage.split(separator: ":").map(String.init)
        switch (parts.first, parts.count > 1 ? parts[1] : nil) {
        case ("cols", let n?): self = Int(n).map { .columns(max(1, $0)) } ?? .fit
        case ("size", let n?): self = TileSize(rawValue: n).map { .size($0) } ?? .fit
        default: self = .fit
        }
    }

    var storage: String {
        switch self {
        case .fit: "fit"
        case .columns(let n): "cols:\(n)"
        case .size(let size): "size:\(size.rawValue)"
        }
    }
}

enum GridLayout {
    static let labelHeight: CGFloat = 18
    static let labelSpacing: CGFloat = 4
    static let gap: CGFloat = 16

    struct Result: Equatable {
        let frames: [CGRect]
        let contentSize: CGSize
        let columns: Int
    }

    static func compute(aspects: [CGFloat], viewport: CGSize, mode: LayoutMode) -> Result {
        let valid = aspects.map { $0 > 0 ? $0 : 0 }
        guard let cellAspect = valid.max(), cellAspect > 0 else {
            return Result(frames: [], contentSize: viewport, columns: 0)
        }
        let n = valid.count
        let extraH = labelHeight + labelSpacing
        let cols: Int
        let bodyH: CGFloat
        switch mode {
        case .fit:
            var best = (cols: 1, bodyH: CGFloat(0))
            for c in 1...n {
                let rows = (n + c - 1) / c
                let cellW = (viewport.width - gap * CGFloat(c + 1)) / CGFloat(c)
                let cellH = (viewport.height - gap * CGFloat(rows + 1)) / CGFloat(rows) - extraH
                let h = min(cellH, cellW / cellAspect)
                if h > best.bodyH { best = (c, h) }
            }
            (cols, bodyH) = best
        case .columns(let c):
            cols = max(1, c)
            bodyH = (viewport.width - gap * CGFloat(cols + 1)) / CGFloat(cols) / cellAspect
        case .size(let size):
            bodyH = size.bodyHeight
            cols = max(1, Int((viewport.width - gap) / (bodyH * cellAspect + gap)))
        }
        let rows = (n + cols - 1) / cols
        let height = max(0, bodyH)
        let cellW = floor(height * cellAspect)
        let tileH = floor(height + extraH)
        let contentH = CGFloat(rows) * tileH + gap * CGFloat(rows + 1)
        let totalH = mode == .fit ? viewport.height : max(viewport.height, contentH)
        let usedCols = min(cols, n)
        let padX = mode == .fit ? (viewport.width - cellW * CGFloat(cols)) / CGFloat(cols + 1) : gap
        let padY = mode == .fit ? (viewport.height - tileH * CGFloat(rows)) / CGFloat(rows + 1) : gap
        let rowWidth = cellW * CGFloat(usedCols) + padX * CGFloat(usedCols - 1)
        let originX = mode == .fit ? padX : max(gap, (viewport.width - rowWidth) / 2)
        let frames = valid.enumerated().map { i, aspect in
            let tileW = floor(height * (aspect > 0 ? aspect : cellAspect))
            let cellX = originX + CGFloat(i % cols) * (cellW + padX)
            return CGRect(x: cellX + (cellW - tileW) / 2,
                          y: padY + CGFloat(i / cols) * (tileH + padY),
                          width: tileW, height: tileH).integral
        }
        return Result(frames: frames, contentSize: CGSize(width: viewport.width, height: totalH), columns: cols)
    }

    static func compute(count n: Int, aspect: CGFloat, viewport: CGSize, mode: LayoutMode) -> Result {
        compute(aspects: Array(repeating: aspect, count: max(0, n)), viewport: viewport, mode: mode)
    }
}

enum BezelGeometry {
    private static let candidateScales: [CGFloat] = [3, 2]

    static func screen(in body: CGRect, bezelSize: CGSize, outerCornerRadius: CGFloat, surfacePixels: CGSize) -> (frame: CGRect, cornerRadius: CGFloat) {
        guard bezelSize.width > 0 else { return (body, 0) }
        let k = body.width / bezelSize.width
        let border = candidateScales.map { bezelSize.width - surfacePixels.width / $0 }.filter { $0 >= 0 }.min() ?? 0
        let inset = border / 2 * k
        return (body.insetBy(dx: inset, dy: inset), max(0, outerCornerRadius * k - inset))
    }
}

enum TouchEdge: UInt32 {
    case none = 0
    case bottom = 3
}

enum TouchGeometry {
    static let bottomEdgeThreshold: CGFloat = 0.97
    static let lineScrollMultiplier: CGFloat = 12

    static func ratio(of point: CGPoint, in screen: CGRect) -> CGPoint? {
        guard screen.width > 0, screen.height > 0 else { return nil }
        return CGPoint(x: clamp((point.x - screen.minX) / screen.width),
                       y: clamp(1 - (point.y - screen.minY) / screen.height))
    }

    static func aspectFit(_ content: CGSize, in frame: CGRect) -> CGRect {
        guard content.width > 0, content.height > 0, frame.width > 0, frame.height > 0 else { return frame }
        let scale = min(frame.width / content.width, frame.height / content.height)
        let size = CGSize(width: content.width * scale, height: content.height * scale)
        return CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    static func edge(for ratio: CGPoint) -> TouchEdge {
        ratio.y > bottomEdgeThreshold ? .bottom : .none
    }

    static func scrolled(_ ratio: CGPoint, deltaX: CGFloat, deltaY: CGFloat, screen: CGSize, precise: Bool) -> CGPoint {
        guard screen.width > 0, screen.height > 0 else { return ratio }
        let k = precise ? 1 : lineScrollMultiplier
        return CGPoint(x: clamp(ratio.x + deltaX / screen.width * k),
                       y: clamp(ratio.y + deltaY / screen.height * k))
    }

    private static func clamp(_ v: CGFloat) -> CGFloat { min(1, max(0, v)) }
}

enum FrameThrottle {
    static func delay(now: TimeInterval, lastRender: TimeInterval, maxFPS: Double) -> TimeInterval {
        max(0, 1 / max(1, maxFPS) - (now - lastRender))
    }
}

enum DeviceFilter {
    static func visible<T>(_ items: [T], name: (T) -> String, excluding pattern: String?) -> [T] {
        guard let pattern, !pattern.isEmpty, let regex = try? NSRegularExpression(pattern: pattern) else { return items }
        return items.filter { item in
            let n = name(item)
            return regex.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) == nil
        }
    }
}

enum ScrollTarget: Equatable {
    case simulator, wall
}

enum ScrollRouting {
    static func target(interactive: Bool, wallScrollable: Bool, optionHeld: Bool) -> ScrollTarget {
        guard interactive else { return .wall }
        if !wallScrollable { return .simulator }
        return optionHeld ? .simulator : .wall
    }
}

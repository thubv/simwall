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

    static func compute(count n: Int, aspect: CGFloat, viewport: CGSize, mode: LayoutMode) -> Result {
        guard n > 0, aspect > 0 else { return Result(frames: [], contentSize: viewport, columns: 0) }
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
                let h = min(cellH, cellW / aspect)
                if h > best.bodyH { best = (c, h) }
            }
            (cols, bodyH) = best
        case .columns(let c):
            cols = max(1, c)
            bodyH = (viewport.width - gap * CGFloat(cols + 1)) / CGFloat(cols) / aspect
        case .size(let size):
            bodyH = size.bodyHeight
            cols = max(1, Int((viewport.width - gap) / (bodyH * aspect + gap)))
        }
        let rows = (n + cols - 1) / cols
        let tileW = floor(max(0, bodyH) * aspect)
        let tileH = floor(max(0, bodyH) + extraH)
        let contentH = CGFloat(rows) * tileH + gap * CGFloat(rows + 1)
        let height = mode == .fit ? viewport.height : max(viewport.height, contentH)
        let usedCols = min(cols, n)
        let padX = mode == .fit
            ? (viewport.width - tileW * CGFloat(cols)) / CGFloat(cols + 1)
            : gap
        let padY = mode == .fit ? (viewport.height - tileH * CGFloat(rows)) / CGFloat(rows + 1) : gap
        let rowWidth = tileW * CGFloat(usedCols) + padX * CGFloat(usedCols - 1)
        let originX = mode == .fit ? padX : max(gap, (viewport.width - rowWidth) / 2)
        let frames = (0..<n).map { i in
            CGRect(x: originX + CGFloat(i % cols) * (tileW + padX),
                   y: padY + CGFloat(i / cols) * (tileH + padY),
                   width: tileW, height: tileH).integral
        }
        return Result(frames: frames, contentSize: CGSize(width: viewport.width, height: height), columns: cols)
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

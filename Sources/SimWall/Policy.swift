import CoreGraphics

struct ScreenInfo: Equatable {
    let id: String
    let isBuiltin: Bool
    let area: CGFloat
}

enum ScreenChooser {
    static let automatic = "auto"

    static func external(in screens: [ScreenInfo]) -> ScreenInfo? {
        screens.filter { !$0.isBuiltin }.max { $0.area < $1.area }
    }

    static func target(preference: String, screens: [ScreenInfo], main: ScreenInfo?) -> ScreenInfo? {
        if preference != automatic, let chosen = screens.first(where: { $0.id == preference }) { return chosen }
        return external(in: screens) ?? main ?? screens.first
    }
}

enum WindowAction: Equatable {
    case none
    case show(automatic: Bool)
    case hide
    case moveToTarget
}

enum DisplayPolicy {
    static func onLaunch(byAgent: Bool, hasExternal: Bool, autoOpen: Bool) -> WindowAction {
        if !byAgent { return .show(automatic: false) }
        return hasExternal && autoOpen ? .show(automatic: true) : .none
    }

    static func onScreensChanged(hadExternal: Bool, hasExternal: Bool, autoOpen: Bool,
                                 windowVisible: Bool, shownAutomatically: Bool) -> WindowAction {
        if hasExternal && !hadExternal && autoOpen {
            return .show(automatic: !windowVisible || shownAutomatically)
        }
        if !hasExternal && hadExternal && windowVisible {
            return shownAutomatically ? .hide : .moveToTarget
        }
        return .none
    }
}

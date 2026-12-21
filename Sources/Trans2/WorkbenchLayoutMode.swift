import SwiftUI

/// Window-level layout class for the task workbench.
///
/// The existing `WindowSizeMode` widens the reading column inside whatever
/// workspace is left after the queue. This class is different: it decides
/// whether the queue rail, the top file strip, and the preview sidebar are
/// present at all. Thresholds are measured on the window's content width so
/// the layout is stable regardless of which child currently owns the width.
enum WorkbenchLayoutMode: Equatable {
    case compact
    case regular
    case wide

    /// Enter compact below this width. Leave compact at or above
    /// `compactExitThreshold` so a resize in the band does not oscillate.
    static let compactEnterThreshold: CGFloat = 980
    static let compactExitThreshold: CGFloat = 1000
    static let wideEnterThreshold: CGFloat = 1320
    static let wideExitThreshold: CGFloat = 1300

    static func next(
        current: WorkbenchLayoutMode?,
        windowWidth: CGFloat
    ) -> WorkbenchLayoutMode {
        guard windowWidth.isFinite, windowWidth > 0 else {
            return current ?? .regular
        }

        switch current {
        case .compact:
            guard windowWidth >= compactExitThreshold else { return .compact }
            return windowWidth >= wideEnterThreshold ? .wide : .regular
        case .wide:
            guard windowWidth < wideExitThreshold else { return .wide }
            return windowWidth < compactEnterThreshold ? .compact : .regular
        case .regular, .none:
            if windowWidth < compactEnterThreshold { return .compact }
            if windowWidth >= wideEnterThreshold { return .wide }
            return .regular
        }
    }

    var showsQueueRail: Bool {
        self != .compact
    }

    var showsPreviewSidebar: Bool {
        self == .wide
    }

    var queueWidth: CGFloat {
        self == .wide ? 264 : 248
    }
}

private struct WorkbenchLayoutModeKey: EnvironmentKey {
    static let defaultValue: WorkbenchLayoutMode = .regular
}

extension EnvironmentValues {
    var workbenchLayoutMode: WorkbenchLayoutMode {
        get { self[WorkbenchLayoutModeKey.self] }
        set { self[WorkbenchLayoutModeKey.self] = newValue }
    }
}

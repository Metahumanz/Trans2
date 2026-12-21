import Foundation
import Testing
@testable import Trans2

/// Window-level layout classes: the queue rail becomes a top file strip below
/// 980 pt and a preview sidebar appears at 1320 pt. The bands between the
/// enter/exit thresholds carry hysteresis so a live resize cannot oscillate.
struct WorkbenchLayoutModeTests {

    @Test
    func initialMeasurementPicksTheExpectedClass() {
        #expect(WorkbenchLayoutMode.next(current: nil, windowWidth: 820) == .compact)
        #expect(WorkbenchLayoutMode.next(current: nil, windowWidth: 1160) == .regular)
        #expect(WorkbenchLayoutMode.next(current: nil, windowWidth: 1440) == .wide)
    }

    @Test
    func invalidMeasurementsKeepTheCurrentClass() {
        #expect(WorkbenchLayoutMode.next(current: nil, windowWidth: 0) == .regular)
        #expect(WorkbenchLayoutMode.next(current: .compact, windowWidth: .nan) == .compact)
        #expect(WorkbenchLayoutMode.next(current: .wide, windowWidth: -1) == .wide)
    }

    @Test
    func wideEntersAt1320AndLeavesBelow1300() {
        #expect(WorkbenchLayoutMode.next(current: .regular, windowWidth: 1319) == .regular)
        #expect(WorkbenchLayoutMode.next(current: .regular, windowWidth: 1320) == .wide)
        #expect(WorkbenchLayoutMode.next(current: .wide, windowWidth: 1300) == .wide)
        #expect(WorkbenchLayoutMode.next(current: .wide, windowWidth: 1299) == .regular)
    }

    @Test
    func compactEntersBelow980AndLeavesAt1000() {
        #expect(WorkbenchLayoutMode.next(current: .regular, windowWidth: 980) == .regular)
        #expect(WorkbenchLayoutMode.next(current: .regular, windowWidth: 979) == .compact)
        #expect(WorkbenchLayoutMode.next(current: .compact, windowWidth: 999) == .compact)
        #expect(WorkbenchLayoutMode.next(current: .compact, windowWidth: 1000) == .regular)
    }

    @Test
    func jumpAcrossClassesResolvesToTheNewestClass() {
        #expect(WorkbenchLayoutMode.next(current: .compact, windowWidth: 1440) == .wide)
        #expect(WorkbenchLayoutMode.next(current: .wide, windowWidth: 820) == .compact)
    }

    @Test
    func classCapabilitiesMatchTheLayoutContract() {
        #expect(!WorkbenchLayoutMode.compact.showsQueueRail)
        #expect(!WorkbenchLayoutMode.compact.showsPreviewSidebar)
        #expect(WorkbenchLayoutMode.regular.showsQueueRail)
        #expect(!WorkbenchLayoutMode.regular.showsPreviewSidebar)
        #expect(WorkbenchLayoutMode.wide.showsQueueRail)
        #expect(WorkbenchLayoutMode.wide.showsPreviewSidebar)
        #expect(WorkbenchLayoutMode.wide.queueWidth > WorkbenchLayoutMode.regular.queueWidth)
    }
}

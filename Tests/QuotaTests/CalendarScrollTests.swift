import Foundation
import QuotaDesign
import Testing
@testable import Quota

@Suite("Scrollable calendar")
struct CalendarScrollTests {
    @Test func phoneDensityAndMouseTravel() {
        let pitch = UsageCalendarMetrics.cell + UsageCalendarMetrics.gap
        #expect(7 * pitch - UsageCalendarMetrics.gap == 82)
        #expect(floor(308 / pitch) == 25)
        let width = 53 * pitch - UsageCalendarMetrics.gap
        #expect(CalendarViewport.drag(from: width - 308, translation: 120, viewportWidth: 308, contentWidth: width) == 206)
        #expect(CalendarViewport.drag(from: 64, translation: -500, viewportWidth: 308, contentWidth: width) == 326)
        #expect(CalendarViewport.drag(from: 20, translation: 21, viewportWidth: 308, contentWidth: width) == 0)
        #expect(CalendarViewport.drag(from: 0, translation: -30, viewportWidth: 308, contentWidth: 160) == 0)
    }

    @Test func hidesClippedMonthNamesAtBothEdges() {
        func opacity(_ x: CGFloat) -> Double {
            CalendarViewport.monthOpacity(width: 20, bounds: CGRect(x: -x, y: 0, width: 308, height: 82))
        }
        #expect(opacity(-3) == 0)
        #expect(opacity(0) == 1)
        #expect(opacity(126) == 1)
        #expect(opacity(288) == 1)
        #expect(opacity(296) == 0)
    }

    @Test func keyboardRevealsOnlyOffscreenWeeks() {
        let viewport = CGRect(x: 120, y: 0, width: 308, height: 100)
        func offset(_ column: Int) -> CGFloat? {
            CalendarViewport.reveal(column: column, pitch: 12, viewport: viewport, contentWidth: 634)
        }
        #expect(offset(0) == 0)
        #expect(offset(9) == 96)
        #expect(offset(10) == nil)
        #expect(offset(35) == nil)
        #expect(offset(36) == 148)
        #expect(offset(52) == 326)
    }
}

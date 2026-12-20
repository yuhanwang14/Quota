import QuotaCore
import SwiftUI
import Testing
@testable import Quota

@Suite("Cursor detail")
struct CursorDetailTests {
    @MainActor
    @Test("Only period-aware reports provide a date picker, even when All Time is selected")
    func cumulativeReportsOmitRangePicker() {
        #expect(UsageReportRangePicker(selection: nil) == nil)
        for range in [UsageRange.all, .thirtyDays, .sevenDays] {
            #expect(UsageReportRangePicker(selection: .constant(range)) != nil)
        }
    }

    @Test("Both local record cards identify their all-time scope in each language")
    func cumulativeLabels() {
        for key in ["detail.cursor.card.composer_records", "detail.cursor.card.ai_tracking"] {
            #expect(QuotaL10n.string(key, table: "Detail", languageCode: "en").contains("All Time"))
            #expect(QuotaL10n.string(key, table: "Detail", languageCode: "zh-Hans").contains("累计"))
        }
    }
}

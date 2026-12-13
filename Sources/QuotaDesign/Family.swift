import QuotaShared
import SwiftUI

public extension CompanionModelFamily {
    static let ringFamilies: [CompanionModelFamily] = [.claude, .gpt, .gemini]

    var displayName: String {
        switch self {
        case .claude: "Claude"
        case .gpt: "GPT"
        case .gemini: "Gemini"
        case .other: "其他"
        }
    }

    var color: Color {
        switch self {
        case .claude: .orange
        case .gpt: .blue
        case .gemini: .purple
        case .other: .secondary
        }
    }
}

public extension CompanionAlertLevel {
    var color: Color? {
        switch self {
        case .none: nil
        case .amber: .orange
        case .red: .red
        }
    }

    var symbolName: String? {
        switch self {
        case .none: nil
        case .amber: "exclamationmark.triangle.fill"
        case .red: "exclamationmark.octagon.fill"
        }
    }
}

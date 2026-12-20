import QuotaShared
import SwiftUI

public extension CompanionModelFamily {
    var color: Color {
        switch self {
        case .claude: .orange
        case .gpt: .blue
        case .gemini: .purple
        case .qwen, .glm, .kimi, .minimax, .grok: Color("usage-\(rawValue)", bundle: .module)
        case .other: .secondary
        }
    }
}

public struct ModelBrandMark: View {
    private let family: CompanionModelFamily
    private let size: CGFloat
    #if os(watchOS)
    private let colorScheme = ColorScheme.dark
    #else
    @Environment(\.colorScheme) private var colorScheme
    #endif

    public init(_ family: CompanionModelFamily, size: CGFloat = 16) {
        self.family = family
        self.size = size
    }

    public var body: some View {
        Group {
            if family == .other {
                Image(systemName: "square.stack.3d.up")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
                    .padding(size * 0.08)
            } else {
                let brighten = colorScheme == .dark && (family == .qwen || family == .glm)
                Image(decorative: "model-\(family.rawValue)", bundle: .module)
                    .renderingMode(brighten ? .template : .original)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(family.color)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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

import QuotaShared
import SwiftUI

public extension QuotaService {
    var color: Color {
        switch mark {
        case .model(let family): family.color
        case .asset("cursor"), .asset("opencode"), .asset("githubcopilot"): .primary
        case .asset("antigravity"), .asset("vertexai"): .blue
        case .asset("alibabacloud"), .asset("claudecode"): .orange
        case .asset("kiro"), .asset("qoder"): .purple
        default: .accentColor
        }
    }
}

public struct QuotaServiceMark: View {
    private let service: QuotaService
    private let size: CGFloat

    public init(_ service: QuotaService, size: CGFloat = 16) {
        self.service = service
        self.size = size
    }

    public var body: some View {
        Group {
            switch service.mark {
            case .model(let family):
                ModelBrandMark(family, size: size)
            case .asset(let key):
                Image(decorative: "service-\(key)", bundle: .module)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
            case .initials(let text):
                Text(verbatim: text)
                    .font(.system(size: size * 0.49, weight: .semibold, design: .rounded))
                    .foregroundStyle(service.color)
                    .frame(width: size, height: size)
                    .background(service.color.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.25))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

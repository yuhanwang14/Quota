import AppKit
import QuotaCore
import SwiftUI

enum SourceLogo: Hashable {
    case ocx
    case codex
    case claude
    case antigravity
    case grokBuild

    static func from(logoKey: String?) -> SourceLogo? {
        guard let logoKey else { return nil }
        switch logoKey {
        case "ocx": return .ocx
        case "codex": return .codex
        case "claude": return .claude
        case "antigravity": return .antigravity
        case "grokBuild": return .grokBuild
        default: return nil
        }
    }

    static func forSource(_ kind: DataSourceKind) -> SourceLogo {
        switch kind {
        case .ocx: return .ocx
        case .agy: return .antigravity
        case .codex: return .codex
        case .claude: return .claude
        case .cursor: return .grokBuild
        }
    }

    private var bundleIdentifier: String? {
        switch self {
        case .ocx: return nil
        case .codex: return "com.openai.codex"
        case .claude: return "com.anthropic.claudefordesktop"
        case .antigravity: return "com.google.antigravity"
        case .grokBuild: return "com.todesktop.230313mzl4w4u92"
        }
    }

    var fallbackSymbol: String {
        switch self {
        case .ocx: return "network"
        case .codex: return "terminal"
        case .claude: return "sparkles"
        case .antigravity: return "waveform.path.ecg"
        case .grokBuild: return "cube"
        }
    }

    private struct CacheKey: Hashable {
        let logo: SourceLogo
        let isDark: Bool
    }

    @MainActor private static var loadedImages: [CacheKey: NSImage?] = [:]

    @MainActor func image(isDark: Bool) -> NSImage? {
        let key = CacheKey(logo: self, isDark: self == .ocx && isDark)
        if let cached = Self.loadedImages[key] {
            return cached
        }
        let loaded = loadImage(isDark: key.isDark)
        Self.loadedImages[key] = loaded
        return loaded
    }

    private func loadImage(isDark: Bool) -> NSImage? {
        if let bundleIdentifier {
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
                return nil
            }
            return NSWorkspace.shared.icon(forFile: appURL.path)
        }
        let resource = isDark ? "ocx-logo-dark" : "ocx-logo-light"
        guard let url = Bundle.main.url(forResource: resource, withExtension: "svg") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }
}

struct SourceLogoView: View {
    let logo: SourceLogo
    var size: CGFloat = 16

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let image = logo.image(isDark: colorScheme == .dark) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: logo.fallbackSymbol)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension VisualProviderGroup {
    var logo: SourceLogo? {
        switch self {
        case .codex: return .codex
        case .claude: return .claude
        case .antigravity: return .antigravity
        case .other: return nil
        }
    }
}

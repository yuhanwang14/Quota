import Foundation

public struct ModelPrice: Equatable, Sendable {
    public let modelID: String
    public let providerScope: String?
    public let displayName: String?
    public let inputPerMTok: Double
    public let cachedInputPerMTok: Double?
    public let cacheWritePerMTok: Double?
    public let outputPerMTok: Double
    public let longContextThresholdTokens: Int?
    public let longContextInclusive: Bool
    public let longContextInputPerMTok: Double?
    public let longContextCachedInputPerMTok: Double?
    public let longContextCacheWritePerMTok: Double?
    public let longContextOutputPerMTok: Double?
    public let effectiveFrom: String?
    public let effectiveTo: String?
    public let sourceURL: String?
    public let confidence: String?

    func applies(onDay day: String) -> Bool {
        if let effectiveFrom, day < effectiveFrom {
            return false
        }
        if let effectiveTo, day > effectiveTo {
            return false
        }
        return true
    }

    func applies(toProvider provider: String?) -> Bool {
        providerScope == nil || providerScope == provider
    }
}

public struct PricedTokenCounts: Equatable, Sendable {
    public var uncachedInput: Int64
    public var cacheRead: Int64
    public var cacheWrite: Int64
    public var output: Int64

    public init(uncachedInput: Int64, cacheRead: Int64, cacheWrite: Int64 = 0, output: Int64) {
        self.uncachedInput = uncachedInput
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
        self.output = output
    }

    public var promptTokens: Int64 {
        SaturatingMath.add(SaturatingMath.add(max(0, uncachedInput), max(0, cacheRead)), max(0, cacheWrite))
    }
}

public enum ModelPriceCatalog {
    static let managedLocalModel = "local/Qwen4-35B-A3B-Unbound"

    public static func price(for model: String, provider: String? = nil, onDay day: String) -> ModelPrice? {
        let canonical = ModelCanonicalizer.canonicalID(model)
        return entries.first { $0.modelID == canonical && $0.applies(onDay: day) && $0.applies(toProvider: provider) }
    }

    public static func cost(of tokens: PricedTokenCounts, at price: ModelPrice, longContextAware: Bool = true) -> Double {
        var usesLongContext = false
        if longContextAware, let threshold = price.longContextThresholdTokens {
            let limit = Int64(threshold)
            usesLongContext = price.longContextInclusive ? tokens.promptTokens >= limit : tokens.promptTokens > limit
        }
        let inputRate = usesLongContext ? (price.longContextInputPerMTok ?? price.inputPerMTok) : price.inputPerMTok
        let baseCachedRate = price.cachedInputPerMTok ?? price.inputPerMTok
        let cachedRate = usesLongContext ? (price.longContextCachedInputPerMTok ?? baseCachedRate) : baseCachedRate
        let baseWriteRate = price.cacheWritePerMTok ?? price.inputPerMTok
        let inputScale = price.inputPerMTok > 0 ? inputRate / price.inputPerMTok : 1
        let writeRate = usesLongContext ? (price.longContextCacheWritePerMTok ?? baseWriteRate * inputScale) : baseWriteRate
        let outputRate = usesLongContext ? (price.longContextOutputPerMTok ?? price.outputPerMTok) : price.outputPerMTok

        let dollarsPerMillion = Double(max(0, tokens.uncachedInput)) * inputRate
            + Double(max(0, tokens.cacheRead)) * cachedRate
            + Double(max(0, tokens.cacheWrite)) * writeRate
            + Double(max(0, tokens.output)) * outputRate
        return dollarsPerMillion / 1_000_000
    }

    public static func isManagedLocalModel(provider: ProviderID, model: String) -> Bool {
        provider.rawValue == "splash-local" && model == managedLocalModel
    }

    public static func isFreeOcxUsage(provider: ProviderID, model: String) -> Bool {
        if provider == .opencodeFree {
            return true
        }
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasSuffix("-free") {
            return true
        }
        return ModelCanonicalizer.canonicalID(trimmed).hasSuffix("-free")
    }
}

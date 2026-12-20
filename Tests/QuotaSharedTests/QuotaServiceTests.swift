import Foundation
import Testing
@testable import QuotaShared

@Suite("Quota service identities and standalone amounts")
struct QuotaServiceTests {
    @Test("Every additional OpenCodex 2.100.23 provider retains its own stable identity")
    func serviceRegistry() throws {
        let supplemental = [
            "abliteratedllm", "aimlapi", "aistupidlevel", "alibaba", "alibaba-token-plan",
            "alibaba-token-plan-intl", "anthropic-apikey", "antigravity-acp", "azure-openai", "baseten",
            "bizrouter", "cerebras", "cheapaimodel", "chutes", "claude-cli", "cline", "cline-pass",
            "cloudflare-ai-gateway", "cloudflare-workers-ai", "codebuddy", "codebuddy-cn", "command-code",
            "commandcode", "crusoe", "cursor", "deepinfra", "deepseek", "devin", "digitalocean", "dsh-account",
            "featherless", "firepass", "fireworks", "github-copilot", "gitlab-duo", "google", "google-antigravity",
            "google-vertex", "groq", "huggingface", "hyperbolic", "jev", "kilo", "kimi", "kimi-code",
            "kimi-responses", "kiro", "litellm", "lm-studio", "m365-copilot", "meta-model", "meta-muse", "mimo",
            "mimo-free", "minimax", "minimax-cn", "mistral", "modelflare", "moonshot", "morph", "nanogpt", "nebius",
            "neuralwatt", "nous", "novita", "nscale", "nvidia", "ollama", "ollama-cloud", "openai-apikey",
            "opencode-go", "opencode-zen", "opendesign-go", "opengateway", "openrouter", "opper", "orcarouter",
            "orcarouter-oauth", "packycode", "parallel", "qianfan", "qoder", "qoder-cn", "qwen-cloud", "runapi",
            "sambanova", "scaleway", "siliconflow", "step-cli", "stepfun", "synthetic", "tencent-coding-plan",
            "together", "tokenlab", "umans", "venice", "vercel-ai-gateway", "vllm", "volcengine",
            "volcengine-agent-plan", "volcengine-coding-plan", "vultr", "workbuddy-ai", "xai", "xiaomi",
            "xiaomi-mimo", "zai", "zed", "zenmux", "zhipu-bigmodel", "zhipu-bigmodel-coding",
            "zhipu-bigmodel-responses"
        ]
        #expect(Set(supplemental).count == 112)
        for id in supplemental {
            let service = try #require(QuotaService.resolve(id))
            #expect(service.id == id)
            #expect(!service.title.isEmpty)
            let payload = try JSONEncoder().encode(service)
            #expect(String(decoding: payload, as: UTF8.self) == "\"\(id)\"")
            #expect(try JSONDecoder().decode(QuotaService.self, from: payload) == service)
        }
        for id in ["openai", "anthropic", "anthropic2", "antigravity", "splash-local", "local-qwen", "unknown"] {
            #expect(QuotaService.resolve(id) == nil)
        }
        #expect(QuotaService.resolve(" glm ") == QuotaService.resolve("zai"))
        #expect(QuotaService.resolve("GLM-CN") == QuotaService.resolve("zhipu-bigmodel-coding"))
        #expect(QuotaService.resolve("glm-cn") != QuotaService.resolve("zhipu-bigmodel"))
    }

    @Test("No service name can be injected through a future wire ID")
    func unknown() throws {
        let foreign = Data(#""my-private-name@example.com""#.utf8)
        let result = try JSONDecoder().decode(QuotaService.self, from: foreign)
        #expect(result == .other)
        #expect(String(decoding: try JSONEncoder().encode(result), as: UTF8.self) == #""other""#)
        #expect(QuotaService.resolve("cursor-clone") == nil)
        #expect(QuotaService.resolve("openrouter:my-private-key") == nil)
    }

    @Test("Earlier snapshots identify a brand without inventing a service or subscription")
    func legacy() throws {
        func legacy(_ brand: CompanionModelFamily, name: String) -> CompanionAccount {
            CompanionAccount(id: "old", name: name, providerBrand: brand, poolLabel: nil, slotTag: nil,
                             planTitle: nil, planLevel: nil, isStarred: false, status: .normal, windows: [])
        }
        let old = [legacy(.grok, name: "Grok Build (Cursor)"), legacy(.glm, name: "x***e"), legacy(.qwen, name: "q***n")]
        let accounts = try JSONDecoder().decode([CompanionAccount].self, from: JSONEncoder().encode(old))
        #expect(accounts.allSatisfy { $0.quotaService == nil })
        let sections = QuotaService.sections(for: accounts, service: \.displayedService)
        #expect(sections.count == 3)
        #expect(sections.first?.service.id == "cursor")
        #expect(sections.dropFirst().allSatisfy { $0.service.id.hasPrefix("legacy-") })
        #expect(sections.dropFirst().allSatisfy { !$0.service.title.contains("Plan") })
    }

    @Test("Non-percentage amounts round-trip as values and retain their units in both languages")
    func standalone() throws {
        let now = Date(timeIntervalSince1970: 1_704_110_400)
        let snapshot = CompanionSnapshot.demo(now: now, includesBrands: true)
        let restored = try CompanionSnapshotCodec.decode(CompanionSnapshotCodec.encode(snapshot))
        #expect(restored.groups == snapshot.groups)
        let accounts = restored.groups.flatMap(\.accounts)
        let wallet = try #require(accounts.first { $0.quotaService?.id == "deepseek" }?.windows.first)
        let credits = try #require(accounts.first { $0.quotaService?.id == "kiro" }?.windows.last)
        let en = Locale(identifier: "en_US")
        let zh = Locale(identifier: "zh-Hans")
        #expect(wallet.remainingFraction == nil)
        #expect(wallet.value?.displayText(locale: zh, label: wallet.label) == "¥42.50")
        #expect(wallet.localizedLabel(locale: zh) == "API 余额")
        #expect(wallet.localizedLabel(locale: en) == "API balance")
        #expect(credits.remainingFraction == nil)
        #expect(credits.value?.displayText(locale: zh, label: credits.label) == "245.5 积分")
        #expect(credits.value?.displayText(locale: en, label: credits.label) == "245.5 credits")
        #expect(CompanionWindowValue.unlimited.displayText(locale: en, label: "") == "Unlimited")
        #expect(CompanionWindowValue.credits(0).displayText(locale: zh, label: "") == "0 积分")
    }

    @Test("Only finite credit counts and bounded, numeric currency strings can be projected")
    func valueSafety() {
        for label in ["$1.25", "¥-0.10", "€0.00", "USD 42.5"] {
            #expect(CompanionWindowValue.money(label).isValid)
        }
        for label in ["", "mail@example.com", "private-token", "USD NaN", "USD 1 plan", "¥" + String(repeating: "0", count: 90)] {
            #expect(!CompanionWindowValue.money(label).isValid)
        }
        #expect(!CompanionWindowValue.credits(.infinity).isValid)
    }
}

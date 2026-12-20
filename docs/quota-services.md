# Quota by service

**Usage** tells you which model did the work. **Quota** tells you which account supplied the allowance. A subscription can fund several models and a model can run through several subscriptions.

| Request | Usage | Quota |
| --- | --- | --- |
| Claude through Cursor | Claude | Cursor monthly allowance and any first-party or API sublimits |
| DeepSeek through OpenCode Go | DeepSeek | OpenCode Go five-hour, weekly and monthly windows |
| Gemini through Antigravity | Gemini | The Gemini pool of that Antigravity account |
| DeepSeek through its own API | DeepSeek | DeepSeek wallet in each reported currency |
| Qwen through Splash | Qwen | No remote allowance |

Every request contributes to usage once. If the same model runs through several providers, open the model breakdown on Mac for the source rows. The provider tab groups traffic by route. An API-equivalent cost estimate never changes a balance or a quota percentage. See [usage sources](data-sources.md) and [cost estimates](cost-estimates.md).

## Connect a service

1. Connect the account or API provider in [OpenCodex](https://opencodex.me/guides/providers/). Keep its standard provider ID where possible. Quota uses the existing login and never asks for a second API key.
2. Refresh Quota on the Mac. To ask OpenCodex for a fresh upstream reading, choose **Deep Probe Upstream** in the menu. Check the source diagnostics for a failed read.
3. Open **Quota** on the Mac or sync the summary to your iPhone. Additional services appear when the provider reports a usable reading or an account needs attention. Opening **Usage** shows only model families with tokens in the selected period.

The three main rings stay on Claude, GPT and Gemini. They use eligible starred accounts and plan weights. A shared Claude and GPT pool in Antigravity cannot change the Gemini ring. A Cursor allowance cannot change any of the three rings. Apple Watch keeps the three rings and compact model totals.

## What OpenCodex can report

The OpenCodex **2.100.23** [provider registry](https://github.com/lidge-jun/opencodex/blob/dev/src/providers/registry.ts) contains 115 presets. It has 18 OAuth, 93 key, one forwarded and three local entries. The [service catalogue test](../Tests/QuotaSharedTests/QuotaServiceTests.swift) covers the 112 entries outside the existing OpenAI and two Anthropic slots. Routes, models and account quotas have different availability. Your plan, endpoint, access permissions and OpenCodex version determine the readings.

| Service | Readings to look for |
| --- | --- |
| Codex, Claude and Antigravity | Time windows, sublimits, reset times and plan information when reported. Native Antigravity and the OpenCodex Google Antigravity integration are separate sources. |
| Cursor | Monthly total plus first-party models and API usage when available. The two sublimits are separate views into the plan. Do not add them to the total. |
| [OpenCode Go](https://opencode.ai/docs/console/go/) | Five-hour, weekly and monthly windows. [OpenCode Zen](https://opencode.ai/docs/console/zen/) has its own identity. A Go allowance never carries over to Zen. |
| DeepSeek, Moonshot, OpenRouter, DeepInfra | Wallet or credit data. Each reported amount keeps its currency. A reported zero stays visible. |
| Kiro, WorkBuddy and Command Code | Plan limits, credits and available breakdowns. An expiry date is labelled separately from a reset. |
| xAI, Kimi, Kimi Code, Z.AI, BigModel Coding Plan, MiniMax and Volcengine Ark plans | Account or plan windows according to the integration. API editions and coding plans can have different limits. |
| Mistral, ClinePass, Ollama Cloud, Venice, Synthetic and NeuralWatt | Provider-specific windows or credit readings where supported. |
| Gemini API, Vertex AI, GitHub Copilot and OpenCode Zen | This OpenCodex version has routes for them but no dedicated account quota reader in the paths checked. Their models still count toward usage. A future supported reading can populate their own sections. |

See the OpenCodex [account capability checks](https://github.com/lidge-jun/opencodex/blob/dev/src/providers/quota/account-cache.ts), [OAuth readers](https://github.com/lidge-jun/opencodex/blob/dev/src/providers/quota/vendor-probes-oauth.ts), [API key readers](https://github.com/lidge-jun/opencodex/blob/dev/src/providers/quota/vendor-probes-key.ts) and [quota fields](https://github.com/lidge-jun/opencodex/blob/dev/src/providers/quota-types.ts). The upstream development branch may change after the version inspected. The CLI can also handle specific custom destinations and passive reports. Quota reads the resulting account data and makes no direct vendor requests.

## Reading the values

- Bars show the remaining share of each window. A missing reading has no percentage. A disabled window can show a locked state.
- Money, credits and unlimited access have their own labels. Balances from different currencies remain separate.
- Reference rows and failed reads do not supply an active ring reading. A previous value can still help diagnose an account.
- Unknown services with usable data use a generic group. Quota bundles service artwork and uses initials for services without a dedicated image.
- The [private iPhone summary](privacy.md) can carry up to 64 visible accounts and six windows per account. Primary windows come first. The Mac keeps the full breakdown. Older clients can continue to display the fields they understand.

For implementation details see [ADR 0033](adr/0033-service-quotas.md).

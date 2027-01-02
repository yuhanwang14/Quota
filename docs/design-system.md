# Quota design system

The three apps share [QuotaDesign](../Sources/QuotaDesign) and the metric formatters in QuotaShared. The layout adapts to the device. Keep native navigation, selection and accessibility behaviour.

## Visual language

| Role | SwiftUI source | Application |
| --- | --- | --- |
| Family | CompanionModelFamily | Claude orange, GPT blue, Gemini purple. Pair hue with a name. Keep this order across devices. |
| Availability | CompanionAlertLevel | Use the source alert level, a symbol and a visible number. A missing reading is an em dash. |
| Instrument | QuotaDial, QuotaInstrument | A 270° arc echoes the app icon. Use 32 ticks at 76 pt or above, 20 ticks at 50–75 pt, and a continuous arc below 50 pt. |
| Figures | QuotaStyle.number | Rounded monospaced digits. Token totals take priority over request counts, prices and cache hit rates. |
| Spacing | QuotaStyle | 8 pt between related items, 12 pt within groups, 16 pt content inset. Continuous 16 pt compact and 24 pt regular corners. |
| Surfaces | TonalCard, cardSurface | Use tonal surfaces for data. Reserve glass for navigation and controls. Retain the system appearance in both colour schemes. |
| Motion | QuotaStyle.transition | Smooth 240 ms value and disclosure transitions. Honour Reduce Motion. Give selection feedback on explicit changes. |

## Platform behaviour

- Mac opens the panel on a tab with usable data. Keep provider groups, reset times and threshold ticks together. The menu bar average counts only families with readings. Use a direct Settings command and lead diagnostics with actions for affected sources.
- **Usage Details** carries the Mac panel’s range and family into the report. Show the active breakdown in a single menu, skip empty tables and offer search for multiple rows. Preserve the family filter when the layout changes. Secondary columns move into row details on narrow windows.
- The Mac panel and iPhone use 10-point calendar cells with a 2-point gap. Long histories open at the trailing edge with about 25 weeks visible in the panel. Drag or scroll horizontally to look back. Center short histories. The wider Mac detail window can expand cells up to 18 points.
- On Mac, start 7 and 30 days with bars and all time with a calendar. One active day alone needs a date and its totals. Make activity inspectable by date with arrow keys and VoiceOver. On iPhone support selecting a day or week, and clear the selection when its period changes.
- iPhone uses three equal instruments when quota is available. Move to labelled rows for larger type. Put the local provider icon next to its account group, make the whole header tappable and read the name once with VoiceOver.
- Keep the blue iCloud card first in Settings. Pair the status with the last Mac update or the next recovery action. Show Watch status when applicable. Put Live Activities and the system language link under General.
- In Usage, lead with five models per range. Keep the remaining totals on the disclosure row and unclassified usage outside the ranking. Preserve expansion through refreshes and reset it when the range changes.
- Apple Watch uses native vertical pages for Quota, Usage and Models. Show freshness independently. A quota row opens if both windows can be compared. The token total and ranked preview open details. Return to the parent page if a refresh removes the detail. See [ADR 0027](adr/0027-companion-model-ranking.md).
- Select a family to filter Mac models or open iPhone details. On Watch, **Models → By family** shows today’s breakdown. Omit families without measured usage. Splash contributes to usage. The Mac source switch controls accounting only.
- Show a dash for an unavailable figure and preserve measured zero. Use **Known requests** for partial counts. Omit incomplete counts where the qualifier cannot fit. See [ADR 0039](adr/0039-request-completeness.md).

## Mac activity charts

Keep the largest value legible when the window narrows. Show additional totals only where the text clears other labels, bars and the moving average. Every day and week remains available for inspection. See [ADR 0045](adr/0045-mac-bar-labels.md).

## Usage table

Keep the raw model ID and provider together. Align token totals, API price, requests, input and output, output speed and cache hit rate to the trailing edge of each column. Use monospaced digits for comparable values. Keep the share bar and percentage below the token count. The second line under other metrics explains coverage or cache volume. A missing measurement uses a dash.

Preserve sortable headers and keyboard access when the detail window narrows. Move secondary metrics to row details before truncating the figures. A source expansion and a change of sort order keep the same period. See the [current Mac overview](assets/en/mac-overview-light.png).

## Services and plans

Use the service mark and a heading for the account group on Mac and iPhone. Give each account its own masked identity and plan badge when available. Pair a reset time with its own window. Use a bar only when the service reports a percentage. Give a balance or credit amount a right-aligned numeric value, retain the currency and label expiry separately. Move long labels onto their own line before shortening the reading.

Use the fixed [service catalogue](../Sources/QuotaShared/QuotaService.swift) for names and offline marks. Some services use a monogram. Model breakdowns use the model family artwork even when the request passed through a different service. For instance, Cursor can have its own monthly allowance and a Claude model row. Keep the three summary rings independent of the service list. See [Quota by service](quota-services.md).

## Model families

For a single active family, show its name and total. With multiple families, keep **Model families** as the heading on Mac and iPhone. Put the current layout in a trailing menu. Use a separate disclosure row for day or week inspection. Keep the chart and period summary in place while the row expands. See [ADR 0040](adr/0040-usage-inspection.md). All three views use the same period and token counts. Each device remembers its own choice. See [ADR 0038](adr/0038-family-usage-views.md).

<p>
  <img src="assets/family-ranking.png" width="32%" align="top" alt="Nine families ranked by tokens, with Claude first at 29.8% of the sample total">
  <img src="assets/family-share.png" width="32%" align="top" alt="Donut chart with Claude in the centre and every family in the legend">
  <img src="assets/family-cards.png" width="32%" align="top" alt="The same nine sample totals in the original card grid">
</p>

- **Family ranking** is the default. Sort by tokens, descending. Use catalogue order for ties. Each bar represents a fraction of the full period. Put the figures on a second line if necessary.
- **Token share** draws the same ranked values clockwise from noon. List every active family with its mark, name, token count and percentage so small segments can be read and selected. Use a side-by-side layout when space permits. The centre shows the leader or the family being inspected.
- **Family cards** keeps catalogue order. Collapse the grid from three columns to two or one for larger text and narrow windows.

The catalogue starts with Claude in system orange, GPT in system blue and Gemini in system purple. The other families follow in the order below. Show a family only when it has positive usage for the selected period. The model ranking below the breakdown still uses individual model totals.

Each logo has a name and a numeric value in the breakdown. VoiceOver reads the label once. Use the shared [offline artwork](../THIRD_PARTY_NOTICES.md#provider-and-model-marks). The following chart colours adapt the product identities to small marks on light and dark surfaces. Apple Watch uses the dark palette.

| Family | Light | Dark | Reference |
| --- | --- | --- | --- |
| Grok | `#202124` | `#ECEDEF` | [Grok](https://x.ai/grok) |
| DeepSeek | `#4D6BFE` | `#7397FF` | [DeepSeek](https://api-docs.deepseek.com/updates/) |
| Qwen | `#082DFF` | `#7185FF` | [Qwen](https://qwen.ai/) |
| Zhipu GLM | `#5269D9` | `#A2AAFF` | [Z.ai](https://z.ai/) |
| Kimi | `#0088CF` | `#42C7FF` | [Kimi Brand Book](https://www.kimi.com/en/resources/kimi-brand) |
| MiniMax | `#E2167E` | `#FF629F` | [MiniMax](https://www.minimax.io/) |
| Doubao | `#008B91` | `#4EDBDC` | [Doubao](https://console.volcengine.com/ark/region%3Acn-beijing/docs/model-release-announcement) |
| MiMo | `#BC4D24` | `#FF9B73` | [Xiaomi MiMo](https://huggingface.co/XiaomiMiMo/models) |
| StepFun | `#235DCA` | `#74B8FF` | [StepFun](https://platform.stepfun.ai/docs/en/guides/models/step-3.5-flash) |
| Hunyuan | `#197CB1` | `#43BDF9` | [Tencent Hunyuan](https://cloud.tencent.com/document/product/1729/97765) |
| ERNIE | `#6B52D1` | `#BC91FA` | [Baidu ERNIE](https://huggingface.co/baidu/ERNIE-4.5-21B-A3B-PT) |
| LongCat | `#0D9042` | `#36DF6A` | [Meituan LongCat](https://huggingface.co/meituan-longcat/LongCat-Flash-Chat) |
| Mistral | `#DB3C1B` | `#FF603C` | [Mistral AI](https://docs.mistral.ai/models) |
| Llama | `#0064CF` | `#60A3FF` | [Meta Llama](https://huggingface.co/meta-llama/Llama-4-Scout-17B-16E-Instruct) |
| Gemma | `#2794AE` | `#64DCFC` | [Google Gemma](https://ai.google.dev/gemma/docs) |
| Sonar | `#107C8E` | `#4BD9CF` | [Perplexity Sonar](https://docs.perplexity.ai/) |
| Cohere | `#C14667` | `#FF8D99` | [Cohere](https://docs.cohere.com/docs/models) |
| Nova | `#7041B8` | `#B98CEF` | [Amazon Nova](https://docs.aws.amazon.com/nova/latest/userguide/what-is-nova.html) |
| Phi | `#188258` | `#52D59E` | [Microsoft Phi](https://huggingface.co/microsoft/Phi-4-mini-instruct) |
| Nemotron | `#548800` | `#99D247` | [NVIDIA Nemotron](https://build.nvidia.com/spark/nemotron/overview) |
| Granite | `#1155BC` | `#79A3FF` | [IBM Granite](https://www.ibm.com/granite/docs/models/granite4-0) |

Use the same family for local and hosted Qwen. Keep per-model prices in the details. Group provider accounts separately from usage as described in [ADR 0031](adr/0031-model-family-usage.md). See [ADR 0032](adr/0032-extensible-family-totals.md) for the transfer format and behaviour on older devices.

## Verification

Check a small and a large iPhone in light and dark appearance, then check an accessibility text size. Verify unknown, low and stale readings. On upgrade, check that the watch drops old example readings and accepts the next synced summary. Check the Mac panel at 360 pt and both display directions. Use synthetic data for screenshots.

## Widgets and Live Activities

Lead the small usage widget with the period and token total. Keep the chart readable before adding requests or cache hit rate. Use the Mac calendar and distinguish an unobserved day from a measured zero in accessibility descriptions. A stale reading shows a clock and its age. Use a single tone for bars in accented and vibrant modes.

Medium layouts put the seven-day chart beside the total or pair quota windows with the gauges. Give quota and usage separate tap targets on the large dashboard. Keep family order stable and put Other last. Show quota and usage freshness independently.

On the Dynamic Island, show the three families when they fit and the most constrained available quota when space is tight. Without quota readings, link directly to usage. Supply a labelled stop control and clear stale state in expanded and Lock Screen layouts. [ADR 0025](adr/0025-widget-and-live-activity.md) describes refresh and privacy.

## Dual-layer rings

When a model family has both five-hour and weekly quota windows and neither is outranked by a tighter primary window, the instrument splits into two concentric layers using the same family colour, 270° bottom opening and start angle.

- **Outer layer.** The existing ticked ring (or rounded arc below 50 pt) tracks the five-hour window at full family opacity.
- **Inner layer.** A continuous thin arc inside a 0.03 d gap tracks the weekly window at 75% opacity, rising to 100% under increased contrast. In the Mac menu bar `dualRings` mode, both layers use full circles with 1.25 pt strokes separated by a 1 pt gap inside a 20 pt diameter.
- **Centre figure and direction.** The centre percentage and alert level still come from the tightest primary window. Switching to the used direction inverts both layers together.
- **Single-layer fallback.** The ring renders as a single layer showing the bottleneck value when only one window is present, when the five-hour window is disabled, or when another primary window such as monthly or model-scoped quota is tighter than both.
- **Surface scope.** Dual layers appear in the Mac menu bar `dualRings` style, the Mac panel dials, the iPhone quota header (including XXL labelled rows), the medium gauge-only and large widgets, and expanded Live Activities. Small widgets, the medium account-list widget, Lock Screen accessory widgets, compact and minimal Dynamic Island views, and Apple Watch keep a single layer.

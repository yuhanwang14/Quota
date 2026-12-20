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

- Mac uses the menu bar's weighted fractions and selected direction. Keep provider groups, reset times, threshold ticks and hover details in the panel. The wider report uses the same surfaces and numeric hierarchy.
- iPhone shows three equal instruments. At XXL and above use labelled rows. Keep provider accounts expanded on entry. Use native segmented filters for time ranges and keep sync state adjacent to its action.
- In Quota, put the local provider icon next to the account group name. Keep the whole header tappable and read the name once with VoiceOver.
- Keep the blue iCloud card first in Settings. Pair the sync status with the last Mac update or recovery step and the Sync Now button. Show installed watch status and the Connection Guide under Devices. Put Live Activities and Language under General.
- In iPhone Usage, show five ranked models per range. Keep the combined metrics visible on the disclosure row, and unclassified usage outside the ranking. Preserve expansion through refreshes and reset it when the range changes.
- Apple Watch uses native vertical pages for Quota, Usage and Models. Each page shows its own freshness. The model preview and token headline are full-width links to details. A quota row opens only if it has both windows. Return to the parent page if a refresh removes the detail. See [ADR 0027](adr/0027-companion-model-ranking.md).

- Place family totals next to the chart. Select a family to filter the Mac panel ranking or open its model list on iPhone. Use the row of marks on Apple Watch to open the full family breakdown. Omit families without measured usage. Keep the three quota instruments fixed. Splash has no service card or switch.

## Model families

Each logo has a name and a numeric value in the breakdown. VoiceOver reads the label once. Use the shared [offline artwork](../THIRD_PARTY_NOTICES.md#provider-and-model-marks). The following chart colours adapt the product identities to small marks on light and dark surfaces. Apple Watch uses the dark palette.

| Family | Light | Dark | Reference |
| --- | --- | --- | --- |
| Qwen | `#082DFF` | `#7185FF` | [Qwen](https://qwen.ai/) |
| Zhipu GLM | `#5269D9` | `#A2AAFF` | [Z.ai](https://z.ai/) |
| Kimi | `#0088CF` | `#42C7FF` | [Kimi Brand Book](https://www.kimi.com/en/resources/kimi-brand) |
| MiniMax | `#E2167E` | `#FF629F` | [MiniMax](https://www.minimax.io/) |
| Grok | `#202124` | `#ECEDEF` | [Grok](https://x.ai/grok) |

Use the same family for local and hosted Qwen. Keep per-model prices in the details. Group provider accounts separately from usage as described in [ADR 0031](adr/0031-model-family-usage.md).

## Verification

Check a small and a large iPhone in light and dark appearance, then check an accessibility text size. Verify unknown, low and stale readings. On upgrade, check that the watch drops old example readings and accepts the next synced summary. Check the Mac panel at 360 pt and both display directions. Use synthetic data for screenshots.

## Widgets and Live Activities

The compact usage widget stacks four bands. A plain period title, the token figure, a seven-day stacked chart and a two-column row for requests and cache hit rate. Earlier days render at reduced opacity. A 3 pt dot marks today's bar. Bars align to the current day in the Mac time zone, so after midnight the last bar stays an empty track and every figure for the period shows a dash until the next sync. Missing days and zero-usage days both render as empty tracks. A clock and the reading age appear only when data is stale, and the figure and chart dim at the same time. In accented and vibrant rendering, bars show daily totals in a single tone.

Medium layouts place the seven-day chart beside the daily figure, or pair account windows with the gauges. The large dashboard uses two separate tap targets for quota and usage. Use the same family order in every stacked bar, with Other last. Use the Mac calendar for daily labels. A missing reading stays a dash.

The Dynamic Island keeps family order stable around the camera cutout. The expanded and Lock Screen views use the same three compact instruments. The stop control ends the session. Stale content switches from a daily figure to a clock and timestamp. [ADR 0025](adr/0025-widget-and-live-activity.md) covers the data boundary and refresh policy.

## Dual-layer rings

When a model family has both five-hour and weekly quota windows and neither is outranked by a tighter primary window, the instrument splits into two concentric layers using the same family colour, 270° bottom opening and start angle.

- **Outer layer.** The existing ticked ring (or rounded arc below 50 pt) tracks the five-hour window at full family opacity.
- **Inner layer.** A continuous thin arc inside a 0.03 d gap tracks the weekly window at 75% opacity, rising to 100% under increased contrast. In the Mac menu bar `dualRings` mode, both layers use full circles with 1.25 pt strokes separated by a 1 pt gap inside a 20 pt diameter.
- **Centre figure and direction.** The centre percentage and alert level still come from the tightest primary window. Switching to the used direction inverts both layers together.
- **Single-layer fallback.** The ring renders as a single layer showing the bottleneck value when only one window is present, when the five-hour window is disabled, or when another primary window such as monthly or model-scoped quota is tighter than both.
- **Surface scope.** Dual layers appear in the Mac menu bar `dualRings` style, the Mac panel dials, the iPhone quota header (including XXL labelled rows), the medium gauge-only and large widgets, and expanded Live Activities. Small widgets, the medium account-list widget, Lock Screen accessory widgets, compact and minimal Dynamic Island views, and Apple Watch keep a single layer.

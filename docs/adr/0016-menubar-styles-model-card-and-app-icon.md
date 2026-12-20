# ADR-0016: Menu bar styles, hover cards, and the app icon

## Status

Accepted (2026-12-07)

## Context

The old menu bar icon was two tracks and a percentage. It did not show which provider the quota belonged to, and it did not show today's usage. All hover tooltips were the system's plain-text tooltips, and long content was crammed together. The app had no icon.

## Decision

1. The menu bar has four styles. The user picks one of them in Settings, and each option has a preview next to it drawn from current real data.
   - Three-Color Rings. Claude, GPT, and Gemini get one ring each, in the same colors as the model colors in the panel, followed by the average remaining quota of the three.
   - Numbers in Rings. Three rings, each with that provider's remaining percentage written in its center.
   - Dual Rings. The outer ring shows five hours and the inner ring shows the week. A provider with only one reading falls back to a single ring.
   - Logo & Tokens. A segmented ring like the app icon, where the number of lit segments represents the average remaining quota of the three providers. It is followed by the average remaining quota and today's total tokens.
2. The value of each provider is weighted by plan capacity. For one provider, the same kind of quota window (5-hour, weekly, model-specific quota, and so on) across all watched accounts forms one pool. The remaining value of a pool is the sum of each account's remaining ratio times its capacity multiplier, divided by the sum of the multipliers. The provider shows the lowest of its pools, because the window that runs out first decides whether the provider can still be used. Accounts without a given window do not take part in that window's pool. The two Anthropic account pools are combined under Claude. The average across the three providers is taken per provider, with equal weight for each. The alert dot and hover tooltip still judge by the tightest single account, because an alert is about which account is about to run out.
   - `PlanCapacity` derives the capacity multiplier from the plan identifier that ocx reports, with Claude Pro and ChatGPT Plus as 1. The table lists the values as of 2026-12-08. The sources are the help centers of each provider and public statements by the Codex lead.

     | Plan identifier | Plan | Multiplier |
     | --- | --- | --- |
     | `default_claude_ai`, `pro` | Claude Pro | 1 |
     | `max_5x`, `default_claude_max_5x` | Claude Max | 5 |
     | `max_20x`, `default_claude_max_20x`, `ultra` | Claude Ultra (formerly Max 20x), by weekly quota | 10 |
     | `default_raven`, `team` | Claude Team, by standard seat | 1.25 |
     | `team_premium` | Claude Team premium seat | 6.25 |
     | `plus` | ChatGPT Plus | 1 |
     | `prolite` | ChatGPT Pro 100 | 10 |
     | `pro` | ChatGPT Pro 200 | 20 |
     | `team`, `business`, `enterprise` | ChatGPT Business and Enterprise | 1 |

   - `default_raven` is an organization-level Team identifier. It cannot distinguish standard seats from premium seats, so it counts as a standard seat. For the two Team seat types, only the multiplier for the 5-hour quota is published, and the weekly quota uses the same multiplier. Ultra and Pro plans have no 5-hour limit, so they take part only in the weekly quota pool. Unrecognized plans and agy accounts count as 1.
   - In the watched accounts list in Settings, each account has a multiplier menu. It defaults to automatic by plan, and it can be changed manually to 1, 1.25, 5, 6.25, 10, 20, or 50x. The choice is stored in the `capacityMultiplierOverrides` preference.
3. `MenuBarIconRenderer` draws the image and generates the title. The menu bar and the preview in Settings share it. `AppStore.menuBarContent()` aggregates the data. `StatusBarController` tracks this data with `withObservationTracking` and redraws as soon as it changes. It no longer relies on manual notification callbacks. Today's tokens come from the panel's cached today report. As long as that cache exists, every data refresh recomputes them.
4. The colored rings draw their base color and numbers in each provider's own color, independent of the system text color, so they are clear on both dark and light menu bars. The segmented ring is a template image and follows the color of the system menu bar.
5. Every hover tooltip, including the one on the menu bar icon itself, is replaced by the same glass card. Views use `.hoverCard` in place of `.help`, and `HoverCardPresenter` shows the card in one shared small window that takes no focus. The card has a Liquid Glass background and does not receive mouse or keyboard input. It appears after 0.45 seconds of hovering and switches immediately when the pointer moves between adjacent elements. The panel closes when it loses keyboard focus, and a system popover takes focus away, so popovers are not used.
   - The card always appears below and to the right of the cursor. Near a screen edge it flips to the left of or above the cursor, and it can cover the panel. While the card is visible, a 120Hz timer reads the cursor position and moves only the window position, so the card follows the cursor without relayout. The size is recomputed only when the content changes.
   - The card uses the more transparent `.clear` glass, with a layer of 35% window background color on top to keep text readable. The card draws its own darker shadow and a thin translucent border, so it stands apart from the panel when it overlaps it. The system window shadow is replaced by a layer shadow, so the card window leaves 28pt on each side for the shadow.
   - Text tooltips are laid out line by line. The first line is the title. Lines in the form "label：value" are laid out in two columns with right-aligned values. When the width exceeds 340pt, the presenter uses the environment value `hoverCardCompact` to switch the card to a layout with the label above and the value below, and each update lays out at most twice. Lines whose value also contains a colon are shown as plain text.
   - Model rows in the panel use a dedicated card. It shows total tokens, exact tokens, cost, and request count, plus one row per source with counts, tokens, and cost.
   - The tooltip text is also set as the accessibility hint.
6. The app icon is in `Assets/AppIcon.icns`, and its source image is `Assets/AppIcon-1024.png`. `build-app.sh` first assembles and signs the app bundle in the system temporary directory, then copies it to `build/Quota.app`. This prevents iCloud sync from attaching extended attributes to an app bundle in the repository directory, which makes signing fail.

## Consequences

The menu bar shows the remaining quota of each of the three providers at a glance. The old "Icon + Value", "Two Values", and "Icon Only" styles have been removed from Settings. Preferences that saved these values now read as Three-Color Rings. The content and position of the card are fixed when hovering starts. If data refreshes or the panel scrolls during hovering, the card does not change. Moving away and hovering again shows the latest data.

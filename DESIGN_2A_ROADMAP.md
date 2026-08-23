# Cadence 2a Redesign — Status

## ✅ Completed (460c7f6, 4fb1909, f580979)

### Day Screen
- **TimeDialView**: 210×210 ring (multi-arc: moss/slate/gray), now-marker on the ring edge,
  hour ticks (6A/12P/6P/12A) in a 260×260 outer frame so they don't overlap the legend below
- **TimeGutterView**: time-gutter rows across three sections — CARRIED OVER, TODAY, UNSCHEDULED
  - TODAY merges scheduled tasks, calendar events, and free-slot rows in time order
  - Calendar rows: no checkbox, "CALENDAR · Nh" meta
  - Free-slot rows (45+ min gaps): dashed moss border, names the best-fitting untimed task,
    tap to book it into that slot
  - Completed tasks: strikethrough + 40% row opacity
  - Real onToggleComplete/onStartFocus/onOpenDetail/onDelete wired from TodayView (undo-aware)

### Focus Screen
- Planning view: structure picker, proposed plan bar with dynamic start/end times
- Running view: dark background, 288×288 ring timer, phase pips, capsule controls

### Reflect Screen
- Quote section (serif 26), session rows with status dots, derived-insight block
- Weekly completion bars (3 weeks, moss fill, current week bold)
- Stats row: day streak, entry count, estimate drift — all computed on device

### Approval Sheet (ProposalSheet)
- "BEFORE I ADD THIS" header, input echo, updated chip/slot styling, accent approve button

### Navigation
- 3-tab structure: Day (sun.max), Focus (timer), Reflect (moon.stars)

### Cleanup
- Removed PlanView.swift (unreachable since the 3-tab move) and TodayView's pre-2a
  dashboard-module scaffolding, plus the now-inert "Today dashboard" toggles in Settings

## Remaining (lower priority, cosmetic)

- **Floating pill tab bar**: roadmap originally specified a custom 60pt floating capsule
  with a `+` button built in, rather than the native `TabView`. Native tab bar works
  correctly today; this is a visual-only upgrade, not a functional gap.
- **Approval sheet mini-dial**: a 112pt dial visualization of the suggested slot against
  existing commitments. Currently the suggested slot is text-only (time range + reasons).
- **Custom fonts**: `Typography.sourceSerif`/`publicSans`/`jetbrainsMono` in Theme.swift
  fall back to system fonts with the right design trait until the actual font files are
  added to the Xcode project.

## Known tooling note

The Claude Code iOS Simulator MCP tool's tap injection was unreliable against a device
booted via `xcrun simctl launch` in this session even after `open -a Simulator` — screenshots
updated live but taps didn't land. Falls under the CLAUDE.md warning that these tools break
on headlessly-booted devices; worth a fresh boot + reattach if it recurs.

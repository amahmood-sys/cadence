# Cadence

A personal productivity app for iPhone and iPad. Capture a task in plain language, get it
scheduled against your real calendar, run a focus session on it, and reflect on the day
afterward — with an AI layer that assists at each step but never has the final say.

SwiftUI + SwiftData, iOS 18+. No third-party dependencies.

## What it does

- **Capture** — type "gym tomorrow at 6" or "make an app tomorrow" and it becomes a task with
  a title, category, duration estimate, and (if you gave one) a time or deadline.
- **Schedule** — a deterministic engine finds open slots against your actual calendar
  (read-only EventKit access), scoring candidates by requested time, part of day, your own
  historical completion rate by hour, deadline proximity, and importance.
- **Focus** — a multi-phase timer (work/break blocks) tied to a specific task, driven by a
  wall-clock deadline so it keeps counting correctly through app suspension.
- **Reflect** — a short morning/evening check-in that produces a four-part read-back of the
  day: what happened, what went well, what it suggests, and one concrete step for tomorrow.
- **Sync** — tasks and reflections sync across devices through a JSON file in iCloud Drive
  that both devices read and merge, no backend of your own required.
- **Widget** — a Home Screen widget showing what's next, kept in lockstep with the app through
  a shared App Group.

## The rule that shapes the AI integration

**The AI proposes; deterministic code decides; the user approves.** Concretely:

- When you type a task, an on-device parser always runs first, so capture works with no API
  key, no network, and no account. If a DeepSeek API key is configured, the same input is also
  sent to `deepseek-chat` with a JSON-schema contract embedded in the prompt, asking it to
  extract title, date, time, duration, category, importance, and a confidence score. The model
  never picks an actual time slot — every field it returns is re-validated (duration clamped
  to a sane range, dates bounded to a real horizon, invalid enums discarded) before it can
  overwrite what the local parser already produced. Any AI failure surfaces as a message in
  the UI and falls back to the local parse; it never fails silently.
- For reflections, a `DaySummary` (planned/completed/skipped counts, estimate-vs-actual,
  completion rate by time of day) is computed entirely on device from your task history.
  Longitudinal patterns — weekly completion trend, recurring themes like "mentioned tiredness
  on 4 of 9 days," estimation bias per category — are also derived on device and reduced to a
  handful of short sentences. Only today's summary, those derived sentences, and today's
  journal entry are sent to the model; **there is no code path that can send prior journal
  entries** — the function that talks to the API simply has no parameter for them. The model
  replies with four short fields under a hard instruction never to shame or grade the user;
  thin days get stated uncertainty rather than an invented pattern.

## Structure

```
Models/        SwiftData models — TaskItem, Reflection, FocusSessionRecord, Preferences
AI/            DeepSeek client, on-device NL parser, interpreters (all AI output re-validated)
Engine/        Pure logic — scheduling, priority, focus plans, trends, session state
Integrations/  EventKit (read-only), notifications, widget bridge, iCloud file sync
Views/         One folder per tab (Today, Plan, Focus, Reflect) plus Settings
CadenceWidgets/ WidgetKit extension sharing models via an App Group
Shared/        Code synchronised into both the app and widget targets
```

## Building

Open `Cadence.xcodeproj` in Xcode 16+, select the `Cadence` scheme, and run on a simulator or
device running iOS 18+. The widget extension target is `CadenceWidgets`. There are no external
dependencies to fetch.

AI-assisted capture and reflection require a DeepSeek API key, added in Settings → stored in
the Keychain, never in `UserDefaults` or the database. Everything else works with no key at all.

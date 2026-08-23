# Cadence 2a Redesign – Completion Roadmap

## ✅ Completed (Commit: 460c7f6)

### Day Screen Foundation
- **TimeDialView**: 210×210 circular dial with:
  - 24-hour clock (6 AM top → 12 AM left, clockwise)
  - Multi-arc segments: moss (completed), slate (booked), gray (free)
  - "Now" marker (2pt line at current hour)
  - Center text: remaining booked time (serif 38) + "still booked" (12.5)
  - Hour ticks (6A, 12P, 6P, 12A) at radius 125
  - Legend with 6pt dots

- **TimeGutterView**: Time-ordered task list with:
  - 56pt time-gutter column (mono 11, bold for future)
  - Hairline separators (1pt, full-width)
  - Sections: CARRIED OVER (moss 7% tint), TODAY, UNSCHEDULED
  - Row types: carried-over, today-scheduled, next-up (32pt play button), unscheduled
  - Proper color coding: moss tint for derived/completed, slate for next-up

### Design Tokens
- Colors established in Theme.swift: slate (#4B5D73), moss (#4E6152), paper (#F6F3EC)
- Typography helpers for serif/sans/mono (awaiting font assets)
- Spacing constants: 22pt screen gutter, 12pt row padding, 56pt time column

---

## 🔄 Priority 1: Focus Screen Redesign

**File**: `Cadence/Views/Focus/FocusHomeView.swift` + `FocusSessionView.swift`

### FocusHomeView (Task Selection)
```
Header:
  mono 10 "FOCUS"
  serif 31 task title
  14 secondary "1h 30m estimated · Creative"

Structure Picker:
  5 cells: "25/5" "30/5" "45/10" "50/10" "ONE"
  mono 11, selected = filled ink with paper label
  
Moss line:
  "SUGGESTED FOR CREATIVE WORK OF THIS LENGTH"
  (derived recommendation from FocusPlanner)

Proposed Plan Bar:
  44pt tall flex row, phases proportional width
  focus phases = accent color, breaks = 14% ink
  each labeled with minutes in mono 9.5 bottom-left
  "3:30P START · 5:10P END" below in mono 10

OR PICK SOMETHING ELSE:
  ranked candidates list, each with 26pt outlined play button

Primary Button:
  56pt accent capsule "Start 45 minutes"
```

### FocusSessionView (Running)
```
Full-screen dark background (#14161A)

Header:
  38pt circular glass close button (chevron down) left
  mono 10 "BLOCK 2 OF 3 · 45/10" right

Ring Timer:
  288×288, 3pt stroke only
  8% white track, accent #8E9CAD progress, round cap
  Center: mono 64 countdown, 14 secondary phase label

Task Title:
  serif 24 semibold, centered

Phase Pips:
  4pt rounded bars per phase, width proportional
  filled for completed, empty for pending

Control Buttons:
  "Pause" (10% white) · "Finish early" (16% white border)
  54pt capsules
```

---

## 🔄 Priority 2: Reflect Screen Redesign

**File**: `Cadence/Views/Reflect/ReflectView.swift`

```
Header:
  mono "SUN 23 AUG · 9:41 PM" left
  mono "HISTORY" right (button to history)

Quote Section:
  serif 26 regular, line-height 1.34
  author in mono 10 bold tracking 1.4 uppercase
  (replaces QuotesView card structure)

Session Rows:
  Hairline-separated, no cards
  8pt status dot: moss filled (done) or outlined (pending)
  Title 17 semibold, subtitle 13 secondary
  Right side: mono "DONE" label or 20pt play button

Derived Block:
  moss dot + "COUNTED ON THIS DEVICE" (mono 10 bold)
  Below: serif 19 trend statement
  (ReflectionTrends output, deserves serif prominence)

Weekly Completion:
  Three hairline bar rows
  mono date · 8pt track · mono percent
  Current week = full moss + bold
  Prior weeks = 50–72% moss opacity

Stats Row:
  Three items: mono 18 bold value over 11.5 label
  Day streak · entries · estimate drift
```

---

## 🔄 Priority 3: Approval Sheet Redesign

**File**: `Cadence/Views/Today/ProposalSheet.swift`

```
Sheet top inset: 56pt, canvas paper, 20pt top corners
Header:
  "Discard" left, mono 10 "BEFORE I ADD THIS" centered

Input Echo:
  mono 10 "YOU TYPED "MAKE AN APP TOMORROW""

Title Edit:
  serif 29, editable

Chips:
  20pt paper capsules with hairline border + chevron
  duration · importance · category (tappable)

Moss Line:
  "READ BY AI · YOUR CREATIVE WORK RUNS 20% LONG"
  (combines parsed.source + estimateNote)

Suggested Slot:
  Left: 22pt radio button (selected)
  Center: 112pt mini-dial showing tomorrow
    - accent block = proposed time
    - gray blocks = existing commitments
  Right:
    mono "SUGGESTED"
    serif 21 "9:00 – 11:00 AM"
    12 secondary reasons

Candidate Rows:
  "Pick my own time" · "No time" as hairline rows with 18pt radios

Approve Button:
  56pt accent capsule
  44pt bottom padding
```

---

## 🔄 Priority 4: Navigation & Tab Structure

**File**: `Cadence/Views/RootView.swift`

Current: 4 tabs (Today, Plan, Focus, Reflect)
Target: 3 tabs (Day, Focus, Reflect)

### Changes:
1. Enum: `.today` → `.day`, remove `.plan`
2. Tab bar: "Day" (sun.max), "Focus" (timer), "Reflect" (moon.stars)
3. TodayView rename to DayView
4. PlanView content:
   - Week strip → top of Day screen (optional/collapsible)
   - Deadlines section → move into Day gutter
   - Carried-over section → already in TimeGutterView

### Floating Tab Pill:
- 30pt corner radius, 60pt tall, material background, 1pt hairline border
- Inset 22pt, 34pt from bottom
- DAY · FOCUS · REFLECT tabs + 46pt accent `+` circle on right
- Shadow: y:6 blur:20 black 12%

---

## 🔄 Priority 5: TimeGutterView Extensions

### Missing Row Types:
1. **Calendar Event Rows**
   - No checkbox, meta "CALENDAR · 1H" in mono
   - Read from CalendarService.events(on:)

2. **Free-Slot Rows**
   - Dashed moss top border instead of hairline
   - Gutter: start time in moss mono 10
   - Body: mono 10 "45 MIN FREE · FITS \"EMAIL THE LANDLORD\""
   - Tap to book untimed task into that slot (new action)

3. **Completed Rows**
   - 40% opacity, strikethrough title
   - Moss-filled check

### Row Styling:
- Carried-over: gutter time bold, meta "carried over · due tomorrow"
- Next-up: 32pt play button (not checkbox), 14pt row padding
- All others: checkbox or play button, 12pt padding

---

## 📊 Implementation Order (Recommended)

1. **Focus Screen** (1–2 hours) — Structure picker + proposed plan bar are visually distinct
2. **Reflect Screen** (1 hour) — Quote prominence + analytics layout
3. **Approval Sheet** (1–2 hours) — New dial + radio selection UX
4. **Tab Navigation** (30 min) — Rename, remove Plan, integrate content
5. **TimeGutterView Extensions** (1 hour) — Calendar rows, free-slot rows, completed styling
6. **Polish** (1 hour) — Spacing, colors, animations per spec

**Total estimated**: 5–7 hours for a production-ready 2a implementation

---

## 🎨 Design Spec Reference

All measurements, colors, fonts detailed in `/tmp/design_handoff_day_surface/README.md`

Key metrics:
- Screen gutter: 22pt
- Row padding: 12pt (14pt for next-up)
- Time column: 56pt
- Hairline: 1pt
- Dial: 210×210
- Play button: 32pt filled accent circle
- Checkbox: 26pt circle, 1.6pt stroke
- Floating pill: 60pt tall, 30pt corners, 34pt from bottom

---

## ✨ What You're Seeing Now

**Day Screen**: Complete 2a foundation
- ✅ Dial renders correctly with arcs, now marker, legend
- ✅ Gutter rows with time column, hairlines, proper coloring
- ✅ Sections: Carried Over, Today, Unscheduled

**What's Missing**:
- Tasks don't show in the gutter yet (but rows are styled correctly)
- Focus, Reflect, Approval screens still use old design
- Tab bar still shows 4 tabs instead of 3
- Calendar event and free-slot row types not yet implemented

Add tasks via the `+` button to see the dial and gutter populate!

# Shelf Windows — decisions and roadmap

## Direction

Keep Shelf’s Android identity and adapt the Windows companion for mouse, keyboard and resizable windows. Home is the persistent library entry point. PDFs open in browser-like tabs. Chrome inspires tab behavior and recovery, while Edge inspires the PDF toolbar. Shelf retains its own visual language.

This document records the Windows decisions agreed so far. Android’s completed work remains the baseline. See [roadmap.md](roadmap.md) and [phases.md](phases.md) for the existing playbooks. The Windows stages below refine the earlier Windows milestones.

## Agreed behavior

### Home and library

- Home is always the first tab, opens on launch, and cannot be closed or dragged. There is exactly one Home tab.
- Home retains the current room/chapter navigation state when switching tabs. Keep Shelf’s room, subject, chapter and document presentation, adapted to desktop spacing.
- Center library content with comfortable margins. Avoid stretching it across wide windows. Retain the current Windows window sizing behavior.
- Single-click selects an item. Double-click opens it. Right-click shows the existing applicable actions, including rename and delete. Preserve existing confirmation behavior.
- Use subtle hover, focus and selection feedback while retaining Shelf’s palette, typography and components. Do not add arbitrary subject colors or redesign the app.
- No permanent sidebar or Android bottom action bar on Windows. Use a top-right settings entry. Keep breadcrumbs in Home navigation, away from the PDF reader.

### Tabs

- Opening a PDF creates a new tab and switches to it. Duplicates are allowed. Each tab has its own reading position and zoom.
- Middle-clicking a PDF opens a background tab. Middle-clicking a tab does nothing.
- Insert new PDF tabs beside the current tab. Allow drag reordering except for Home, which stays pinned first.
- Keep the tab bar visible even when only Home is open. Shrink tabs to a usable minimum width, then allow horizontal scrolling.
- Closing the active PDF tab selects its left neighbor, continuing toward Home as tabs close.
- Settings opens in a single closable tab. Opening Settings again focuses the existing tab.
- Use document names as PDF tab titles and show the full name on hover.

### Keyboard

| Shortcut | Behavior |
| --- | --- |
| `Ctrl+T` | Focus the existing Home tab. |
| `Ctrl+W` | Close the active closable tab. On Home, ask whether to close Shelf. |
| `Ctrl+Tab` / `Ctrl+Shift+Tab` | Switch forward / backward between tabs. |
| `Ctrl+1–9` | Jump to a tab by position. |
| `Ctrl+Shift+T` | Reopen a previously closed tab. |

Keep shortcuts discoverable and avoid intercepting normal text editing where appropriate.

### PDF reader

- Give the reader most of the window area.
- Use a fixed Edge-inspired toolbar above the document. Essential controls are rotate page, zoom, fit to width, fit to page and print.
- Keep PDF editing out of scope. Preserve existing reader functionality unless an agreed change requires otherwise.

### Session recovery

- If Shelf closes with PDF tabs open, offer to restore them on the next launch, inspired by Chrome’s recovery prompt.
- Let the user accept or decline. Restore tab order and reading positions when accepted. Duplicates remain separate tabs.
- Closed-tab reopening is available during a session through `Ctrl+Shift+T`.

## Windows roadmap

Complete and review one stage at a time. The sequence below is proposed for implementation. Feature decisions above remain the reference.

| Stage | Scope | Acceptance evidence |
| --- | --- | --- |
| W1 · Baseline | Inspect current Windows navigation, reader, shortcuts and shared components. Record existing behavior and tests. | Source map and cleanly documented baseline. |
| W2 · Desktop Home | Adapt library spacing, selection, double-click, context menus and hover/focus states. Move Windows settings entry to the top right. | Mouse and keyboard navigation, narrow/wide window checks, Android unchanged. |
| W3 · Tab foundation | Add pinned Home, independent PDF tabs, one Settings tab, insertion, reorder, overflow and tab closing. | Widget tests for tab lifecycle, duplicates and retained Home state. |
| W4 · Shortcuts | Implement agreed shortcuts, background opening and closed-tab reopening. | Keyboard tests and real Windows shortcut checks. |
| W5 · Reader toolbar | Add the fixed reader toolbar and independent page, zoom and rotation state. | Verify controls, printing and duplicate-tab independence on Windows. |
| W6 · Session recovery | Persist recovery information and offer restore or decline on launch. | Test normal restart, declined restore, missing documents and duplicate tabs. |
| W7 · Advanced windows | Explore tab tear-out and dual-pane reading separately after the core experience is stable. | Prototype and review each feature before committing to its design. |
| W8 · Acceptance | Review the full Windows workflow and shared Android regressions. | Windows build, automated tests and manual acceptance report. |

## Implementation guardrails

- Inspect the actual checkout before editing. Preserve pre-existing changes and report the branch and commit.
- Prefer existing Flutter and Shelf components. Evaluate new dependencies separately when genuinely needed.
- Keep Windows behavior platform-specific where appropriate. Preserve Android navigation, haptics and refresh behavior.
- Do not introduce PDF editing, sound effects, new subject colors, detached windows or dual panes into the first tab implementation.
- Test each stage with `flutter analyze` and `flutter test`. On a Windows development machine, run `flutter build windows` for acceptance and relevant integration changes.
- Manually test mouse interactions, keyboard shortcuts, resizing, tab state and recovery on Windows. Run Android checks when shared UI or behavior changes.
- Report changed files, actual command results, manual checks and unresolved issues. Do not commit, push or deploy without the user’s instruction.

## Details to validate during implementation

- Inspect the existing reader API for reliable page, zoom and rotation capture and restoration.
- Confirm how existing document identifiers and local cached files can reopen tabs after restart. Handle unavailable documents without crashing.
- Check native Windows shortcut conflicts and window-close handling.
- Determine usable minimum tab width and spacing through visual review.
- Session recovery behavior for Settings and any additional non-PDF tabs remains unspecified. Confirm before extending restoration beyond PDFs.

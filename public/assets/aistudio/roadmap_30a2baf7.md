# Shelf product roadmap

## Direction

Deliver the Android experience first, then develop Windows as its own desktop companion. Preserve Shelf’s notebook identity, current navigation and familiar layouts during Android refinement. Keep shared data and design foundations where useful. Isolate platform-specific interactions and check shared changes on both platforms.

This is a working roadmap. Adjust priorities when device testing or user feedback reveals a better path. Record deviations and their reasons in the phase report.

## Android milestones

| Phase | Outcome | Exit evidence |
| --- | --- | --- |
| 0 · Baseline | Confirm SDK, dependency resolution, existing tests and platform boundaries. | Baseline report with failures and environment details. |
| 1 · Visual refinement | Readable light/dark themes, consistent buttons and restrained accents. | Contrast tests and Android light/dark review. |
| 2 · Refresh reliability | Lists update after successful changes and support pull-to-refresh. | Mutation, empty-list, failure and stale-response checks. |
| 3 · Motion and touch | Consistent, subtle transitions and touch feedback, with reduced motion. | Widget tests and device review of navigation and scrolling. |
| 4 · Haptics and optional sound | Useful Android haptics and opt-in sound with persisted settings. | Physical-device feedback checks and settings tests. |
| 5 · Android acceptance | Validate the complete study workflow and performance. | Android release smoke test and documented issues. |

## Windows milestones

| Phase | Outcome | Exit evidence |
| --- | --- | --- |
| 6 · Desktop refinement | Adapt navigation and reading presentation to available width. | Windows window-size and keyboard checks. |
| 7 · Keyboard productivity | Discoverable shortcuts, focus, hover and refresh controls. | Keyboard-only workflow and shortcut conflict checks. |
| 8 · Reader tabs | Multiple PDFs in one window with independent state and restoration. | Tab lifecycle and memory checks on Windows. |
| 9 · Advanced reading | Optional dual-pane reading and, if justified, detached windows. | Separate acceptance checks for each feature. |
| 10 · Release acceptance | Validate both platforms, packaging and existing workflows. | Release checklist, test results and known issues. |

## Decisions and boundaries

- Use Flutter’s built-in Material widgets, animations, haptics and refresh controls first. Evaluate `animations` only for transitions that benefit from it. Consider `audioplayers` only if custom sounds are approved.
- Keep dependency upgrades separate from feature work. Prefer compatible updates with a reason and test evidence. Major upgrades require their own evaluation.
- Preserve existing data models, service contracts and platform behavior unless a phase explicitly needs a change.
- Avoid live synchronization infrastructure in the initial refresh phase. Refresh after local success and provide manual refresh for changes from other members.
- Desktop tab detachment depends on a feasible Windows multi-window approach. Decide after a small prototype and user review.
- Use [phases.md](phases.md) for the Gemini prompts and verification checklists. Complete and review one stage at a time.

## Working agreement

Gemini implements the selected stage and reports the diff and actual test results. The advisor reviews evidence and identifies corrections. The user approves product decisions and release actions. Pause for unexpected scope changes or unresolved regressions. Track unrelated issues separately and continue independent work where possible.

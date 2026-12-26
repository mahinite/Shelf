# Shelf implementation playbook

## How to use this file

Read roadmap.md first. Give Gemini only the selected phase prompt and the shared rules below. Each stage is a review checkpoint. Complete the current stage, review its evidence, then continue. Adapt the plan when new evidence warrants it.

## Shared rules for every Gemini prompt

- Work in the actual Shelf checkout. Read applicable repository instructions and inspect the current code before editing. Record branch, HEAD and git status. Preserve all pre-existing changes.
- Stay within the selected phase and stage. Do not redesign the app, change unrelated features, introduce dependencies or upgrade packages without a documented need and approval. Do not commit, push, deploy or publish unless explicitly instructed.
- Reuse Flutter and existing Shelf components where practical. Keep Android-specific behavior platform-gated. Shared changes must preserve Windows behavior.
- Check mounted state after asynchronous work. Preserve loading, error, empty and offline states. Keep accessibility labels, focus order, text scaling and reduced-motion behavior usable.
- Run the listed commands where the SDK is available. Record exact results and existing failures. If blocked, explain the blocker and provide the commands for the Windows development machine. Never claim an unrun test passed.
- Finish each stage with changed files, behavior changes, test results, remaining risks and manual checks. Inspect the diff and git status. Report unexpected generated changes. Stop before the next stage for review.

Commands below assume PowerShell in the Shelf repository root. Run flutter pub get when dependencies need resolving and record any lockfile changes. Android device IDs come from flutter devices. Replace DEVICE_ID with the actual ID.

## Phase 0 · Baseline and decisions

### Gemini prompt

Audit the current Shelf checkout and establish a reproducible baseline. Do not implement features or update dependencies.

1. Record git status, branch, HEAD, Flutter and Dart versions. Confirm the working tree and lockfile match the project being audited.
2. Inspect theme tokens, AppScaffold, Tactile, list screens, scan flow, PDF reader and platform support. Map Android-only behavior and shared code.
3. Run dependency inspection and baseline analysis/tests. Compare current, upgradable, resolvable and latest direct dependencies. Identify upgrade candidates with reasons, migration costs and platform support. Leave upgrades for a separate approved task.
4. Document known failures and existing UI issues with file references. Separate source observations from device observations. Confirm which tests require a device or Windows build tools.
5. Return the baseline report and suggested first stage. Avoid modifying tracked files. Disclose any generated changes.

### Stages

- 0.1 Collect environment and Git baseline.
- 0.2 Inspect current UI and dependency usage.
- 0.3 Run available tests and summarize blockers.

### Commands

    git status --short --branch
    git rev-parse HEAD
    flutter --version
    dart --version
    flutter devices
    flutter pub outdated --show-all
    flutter analyze
    flutter test

### Physical test

Optional for baseline documentation. If available, record Android device model, OS and light/dark screenshots of home, lists and reader.

## Phase 1 · Android visual refinement

### Gemini prompt

Improve contrast and color consistency while preserving Shelf’s current Android layout and notebook identity.

1. Inspect AppColors, ShelfColors, AppTheme, text styles and hardcoded colors in reachable screens. Check the PDF retry button, dark destructive text, elevated buttons and selected controls. Verify actual foreground/background pairs before changing them.
2. Correct confirmed contrast defects using semantic tokens. Aim for at least 4.5:1 for normal text and 3:1 for large text and essential non-text indicators where applicable. Treat disabled controls and decorative borders separately.
3. Use restrained subject accents and selected-state cues. Keep text readable on tinted surfaces and avoid changing navigation or screen structure. Ensure dark-mode fallback accents work for unknown subjects.
4. Check notebook grid repaint on theme changes. Add focused contrast and theme regression tests. Preserve existing Windows appearance where shared tokens change.
5. Report before/after color pairs and ratios for the fixes, plus screenshots or manual verification still needed.

### Stages

- 1.1 Fix confirmed semantic color and button defects.
- 1.2 Refine selected states and subject accents with a small visual review.
- 1.3 Verify theme switching and add regression tests.

### Commands

    flutter analyze
    flutter test test/theme_regression_test.dart
    flutter test
    flutter build apk --debug

### Physical test

Required on Android. Inspect light/dark buttons, errors, dialogs, subject accents and theme switching. Check large text and bright-screen readability. Capture before/after screenshots where possible.

## Phase 2 · Reliable refresh

### Gemini prompt

Make list data refresh reliably after successful local changes and add Android pull-to-refresh.

1. Inspect the existing _load methods in home, room, subject and chapter screens, the shared scan flow and cache services. Trace successful create, rename, delete, upload and append operations.
2. Reuse loading logic while separating initial cached loading from explicit server refresh. Await the real request for RefreshIndicator. Avoid displaying stale cache over fresh data.
3. Ensure affected lists update after successful mutations and after returning from a successful scan. Cancellation and failed saves must not trigger a success refresh. Invalidate cached PDF content when appended pages change it.
4. Support pull-to-refresh on short and empty lists using scrollable content with suitable physics. Keep existing data visible on network failure and show a non-blocking message. Prevent older overlapping requests from overwriting newer results.
5. Add focused tests for success, failure, empty lists, cancellation and overlapping loads. Avoid duplicate fetches and new realtime infrastructure. Preserve Windows behavior.

### Stages

- 2.1 Fix mutation and scan completion notifications.
- 2.2 Add manual pull-to-refresh and stale-response protection.
- 2.3 Test failure, caching and empty states.

### Commands

    flutter analyze
    flutter test
    flutter build apk --debug

### Physical test

Required on Android with a configured test account. Create a room, subject and chapter, upload a scan, append pages, rename and delete test items. Pull to refresh an empty and populated list. Check offline recovery and cancellation.

## Phase 3 · Android motion and touch

### Gemini prompt

Polish Android motion using existing Flutter primitives and the Tactile widget. Keep Shelf calm and responsive.

1. Inventory current navigation, press feedback and animated widgets. Identify a small set of transitions that clarify hierarchy or state changes.
2. Reuse AnimatedScale, AnimatedContainer, AnimatedSwitcher or route transitions where appropriate. Start with short durations around 120–250 ms and adjust based on device review. Consider the animations package only if built-ins fall short and explain the benefit first.
3. Respect reduced-motion settings. Avoid reanimating entire lists on refresh, animating PDF scrolling, or delaying user actions. Ensure gesture cancellation and rapid taps leave controls in a stable state.
4. Preserve semantics and existing navigation. Keep Android-specific motion isolated and check shared widgets on Windows.
5. Add tests for reduced motion and interaction state where practical. Report the transitions changed and performance observations.

### Stages

- 3.1 Refine press and selection feedback.
- 3.2 Refine a small set of navigation transitions.
- 3.3 Verify reduced motion and rapid interactions.

### Commands

    flutter analyze
    flutter test
    flutter build apk --debug

### Physical test

Required on Android. Navigate repeatedly through the hierarchy, tap quickly and scroll long lists on a representative device. Check for jank and enable reduced motion where supported.

## Phase 4 · Android haptics and optional sound

### Gemini prompt

Add restrained Android feedback for meaningful actions, with user controls.

1. Inspect existing settings persistence and Tactile. Use Flutter HapticFeedback for a small set of meaningful events such as selection or successful save. Avoid firing on every rebuild, repeated scroll event or failed action.
2. Respect platform capabilities and system settings. Provide a persisted haptic preference and ensure Windows does not invoke Android feedback.
3. Evaluate SystemSound for optional sound. Keep sound off by default. If custom assets are needed, report the requirement and seek approval before adding an audio plugin or assets.
4. Make feedback failures non-blocking. Prevent duplicate feedback from nested controls. Preserve existing actions and accessibility.
5. Test preference persistence and feedback gating using test doubles where useful. Report which feedback is actually supported on each platform.

### Stages

- 4.1 Add feedback preferences and a small shared feedback interface.
- 4.2 Connect selected Android actions.
- 4.3 Evaluate optional sound and validate settings.

### Commands

    flutter analyze
    flutter test
    flutter build apk --debug

### Physical test

Required on Android hardware. Check haptic strength, sound on/off, system feedback settings and silent behavior. Emulators cannot establish the physical feel.

## Phase 5 · Android acceptance

### Gemini prompt

Validate the Android baseline end to end. Fix only regressions within the completed Android phases and report unrelated issues separately.

1. Review the combined diff against the roadmap and check for unintended shared behavior changes.
2. Run analysis, tests and Android builds. Record device and SDK details. Exercise light/dark themes, accessibility text scaling, refresh, feedback preferences, scan upload, append and PDF reading using test data.
3. Check loading, offline and cancellation paths. Review scrolling and navigation on a physical device for noticeable frame drops.
4. Run a Windows build or smoke check if available because shared code changed. Document unavailable checks.
5. Return an acceptance checklist, known issues and a recommendation on whether Android is ready for Windows work.

### Stages

- 5.1 Automated checks and build.
- 5.2 Physical-device acceptance.
- 5.3 Review regressions and record Android sign-off.

### Commands

    flutter analyze
    flutter test
    flutter build apk --debug
    flutter build apk --release
    flutter build windows

### Physical test

Required. Test a physical Android device with a release build where feasible. Use a test account and disposable documents. Windows build requires the Windows toolchain.

## Phase 6 · Windows desktop refinement

### Gemini prompt

Adapt Shelf’s desktop presentation while retaining its visual identity. Use the Android baseline as the shared foundation.

1. Inspect AppScaffold, platform support, home and hierarchy screens, and the PDF reader. Identify mobile controls currently shown on Windows.
2. Propose a minimal desktop layout with appropriate navigation and contextual actions. Review reference screenshots with the user before committing to major layout decisions. Keep Android unchanged.
3. Replace the desktop bottom action bar only where a desktop alternative provides the same actions. Handle narrow and wide windows without overflow.
4. Improve PDF presentation with centered pages and clear fit/zoom behavior. Preserve current reading controls and avoid stretching pages to fill wide monitors.
5. Add responsive widget tests where practical. Report changes and remaining visual decisions.

### Stages

- 6.1 Review desktop layout and agree on screenshots.
- 6.2 Adapt the shell and navigation.
- 6.3 Refine reader sizing and verify Android isolation.

### Commands

    flutter analyze
    flutter test
    flutter build windows
    flutter build apk --debug

### Physical test

Required on Windows desktop. Resize the window, inspect high-DPI scaling and test reading on wide and narrow displays. Compare against approved references.

## Phase 7 · Windows keyboard productivity

### Gemini prompt

Improve keyboard and mouse workflows in the Windows companion.

1. Inventory existing shortcuts, including Escape, Alt+Left, Ctrl+S, Ctrl+P and Ctrl+0. Preserve working behavior.
2. Add discoverable refresh and navigation shortcuts where appropriate. Check conflicts with text fields, PDF controls and platform behavior. Avoid intercepting keys while users are typing.
3. Add visible focus and hover states to interactive controls using Flutter focus and action APIs. Ensure logical Tab order and Enter/Space activation.
4. Provide tooltips and accessible labels. Keep Android interactions unchanged.
5. Add shortcut and focus tests and report a keyboard-only walkthrough.

### Stages

- 7.1 Inventory and map shortcuts.
- 7.2 Add focus, hover and activation.
- 7.3 Verify keyboard-only workflows.

### Commands

    flutter analyze
    flutter test
    flutter build windows

### Physical test

Required on Windows. Navigate without a mouse, edit text fields, open PDFs, print or download to a test destination, and verify focus visibility.

## Phase 8 · Multiple PDF tabs

### Gemini prompt

Design and implement multiple PDF tabs within one Windows window.

1. Inspect reader lifecycle, document caching and navigation. Propose a tab state model with stable document IDs and independent reading position and zoom.
2. Implement opening, activating and closing tabs. Decide and document duplicate-document behavior. Keep a path back to the library and support keyboard navigation without stealing text input.
3. Restore tabs and reading positions on relaunch only when documents remain available. Handle missing files and failed downloads gracefully.
4. Dispose inactive resources appropriately and avoid keeping every PDF fully rendered. Preserve Android single-reader behavior.
5. Test tab lifecycle, duplicate opens, restoration and failures. Report memory observations and limits.

### Stages

- 8.1 Establish state model and lifecycle.
- 8.2 Add tab UI and shortcuts.
- 8.3 Add restoration and validate resource use.

### Commands

    flutter analyze
    flutter test
    flutter build windows

### Physical test

Required on Windows. Open several test PDFs, switch and close tabs, restart the app and verify reading positions. Observe memory use with large documents.

## Phase 9 · Advanced desktop reading

### Gemini prompt

Evaluate dual-pane reading and detached windows as separate optional features.

1. First prototype two independent reader panes with clear active-pane indication and safe sizing. Confirm that keyboard commands target the active pane.
2. Preserve tab state and reading position when moving between single and dual view. Test small windows and large PDFs.
3. Evaluate tab detachment separately. Inspect the existing window manager and current Flutter Windows support. Report feasibility, lifecycle, resource sharing and package implications before adding a multi-window dependency.
4. Implement detachment only after approval. Define close, reattach and application-exit behavior and test for orphan windows.
5. Keep Android unchanged. Report limitations and prototype results.

### Stages

- 9.1 Prototype and review dual panes.
- 9.2 Validate dual-pane controls and performance.
- 9.3 Evaluate detachment feasibility.
- 9.4 Implement approved detachment and test window lifecycle.

### Commands

    flutter analyze
    flutter test
    flutter build windows

### Physical test

Required on Windows. Use multiple monitors if available. Resize panes, switch focus, close and reattach windows, and check memory and application exit.

## Phase 10 · Release acceptance

### Gemini prompt

Perform final cross-platform acceptance and prepare a release readiness report.

1. Run analysis, tests and available release builds. Record SDK versions and exact results.
2. Verify Android study flows and Windows navigation, shortcuts, reader tabs and any approved advanced features. Check both themes and error recovery.
3. Verify packaging using the existing Windows installer workflow and Android release process. Use test artifacts and do not publish or deploy.
4. Inspect the final diff and dependency changes. Identify known issues, manual checks and rollback boundaries.
5. Return a go/no-go recommendation with evidence. Leave release publication to explicit user approval.

### Stages

- 10.1 Automated and release build checks.
- 10.2 Android and Windows acceptance.
- 10.3 Packaging review and release decision.

### Commands

    flutter analyze
    flutter test
    flutter build apk --release
    flutter build windows --release
    git status --short --branch
    git diff --stat

### Physical test

Required on Android and Windows. Install and launch test builds, verify upgrades using the established test process, and exercise scanning, uploads, PDF reading and platform-specific interactions.

## Handling unexpected issues

Record the symptom, reproduction steps, affected platform and evidence. If the issue blocks the current stage, narrow it to a small corrective task and review the proposed scope. Continue independent checks where possible. Update the roadmap when a decision changes.


# Shelf --- Windows W5 Decisions

## PDF toolbar, navigation, rotation and zoom

**Status:** Product decisions agreed; implementation audit still
pending\
**Project:** Shelf (Flutter, Windows + Android)\
**Stage:** Windows roadmap W5\
**Purpose:** Record the agreed user-facing behavior before the read-only
implementation audit and any code changes.

------------------------------------------------------------------------

## 1. Scope and implementation approach

W5 covers the PDF reader toolbar and its related viewing interactions:

-   Unified PDF toolbar and responsive overflow.
-   Page navigation and page indicator synchronization.
-   Fit modes, rotation and zoom behavior.
-   PDF-specific keyboard shortcuts.
-   Per-tab reading-state behavior during the current app session.
-   Print and download access.

**Process:** Perform a read-only audit first. Do not implement until the
audit has been reviewed and the implementation scope has been agreed.
Preserve the existing architecture and styling; avoid unnecessary
dependencies, broad rewrites, or changes to Android behavior unless the
audit identifies a necessary shared-code consideration.

W5 does **not** include full application session restoration. That
belongs to W6.

## 2. Toolbar layout

### Unified single-row toolbar

Use one Edge-like PDF toolbar row. Do not split controls across multiple
rows or move Print/Download into separate AppBar actions.

The toolbar remains fixed at the top of the PDF viewing area while the
document scrolls underneath it.

### Main controls and priority

The toolbar contains:

1.  Editable current-page number and total page count (for example,
    `3 / 120`).
2.  Zoom out (`−`).
3.  Read-only current zoom percentage.
4.  Zoom in (`+`).
5.  Fit toggle.
6.  Rotate.
7.  Print.
8.  Download.
9.  Three-dot overflow menu for secondary actions.

There are **no previous/next page buttons**. Keyboard navigation handles
page movement.

### Responsive behavior

-   Keep the toolbar to one row: no wrapping and no horizontal
    scrolling.
-   Never allow controls to overlap.
-   Preserve the page number, zoom controls/percentage, fit control and
    Rotate as the highest-priority controls.
-   Rotate is always visible, including at minimum window width.
-   Print and Download may move into the overflow menu as the window
    narrows.
-   Lower-priority actions go into the overflow menu as needed.
-   Do not let responsive behavior make controls disappear
    unpredictably.

The exact width thresholds and responsive breakpoints should be
determined during the audit/implementation design, not guessed in
advance.

### Overflow menu

The three-dot button opens an anchored dropdown below the button.

-   Close on outside click or Escape.
-   Use Shelf's existing popup/menu styling.
-   Contain actions that do not fit in the main toolbar.
-   Never become a second toolbar or another row.
-   Do not duplicate controls that are already visible in the main
    toolbar merely to fill the menu.

The exact list of secondary actions should be confirmed against existing
functionality during the audit.

## 3. Page navigation and indicator

-   The page number is editable and supports direct page jumps.
-   The total page count remains visible.
-   The indicator automatically tracks the page currently being viewed
    while scrolling through the PDF.
-   Editing the page number and confirming the entry navigates directly
    to that page.
-   No previous/next page toolbar buttons.
-   Left/Right arrow keys change PDF pages.
-   Up/Down arrow keys scroll within the document.
-   Page Up/Page Down perform larger, page-like scrolling.
-   Keyboard shortcuts must not hijack typing while an editable control
    (such as the page-number field) has focus.

The audit must verify how the existing PDF viewer reports the currently
visible page, especially for continuous scrolling and pages of different
sizes.

## 4. Fit modes

There are two automatic fit modes:

-   **Fit to page**
-   **Fit to width**

The Fit control is a one-click toggle between these modes.

-   Remember the last selected fit mode.
-   Newly opened PDF tabs default to Fit to page.
-   `Ctrl + 0` reapplies the remembered fit mode.
-   Manual zoom temporarily takes over from automatic fitting, but does
    not erase the remembered fit mode.
-   Clicking the Fit control again restores automatic fitting.
-   Automatic fit calculations are not constrained by the manual zoom
    limits; they may produce a zoom below 25% when necessary.

When rotating, recalculate the active automatic fit mode using the new
orientation.

## 5. Rotation

-   Rotate the entire document view clockwise by 90 degrees per click.
-   Rotation applies to all pages in that PDF tab, not just one page.
-   The original PDF file must remain unchanged.
-   Rotation is a view preference.
-   Preserve the currently viewed page when rotating.
-   Reset the scroll position to the top of that current page after
    rotation.
-   Recalculate Fit to page / Fit to width after rotation.
-   If manual zoom is active, preserve the manual zoom percentage.
-   Rotation is independent per tab, even when two tabs display the same
    underlying PDF.

### Rotation persistence

Rotation is **tab-specific**, not document-specific.

-   Each tab has its own rotation state.
-   Restore the rotation when switching back to a tab.
-   Restore it when reopening a closed tab with `Ctrl + Shift + T`.
-   Do not let rotating one tab rotate another tab that happens to show
    the same PDF.

Rotate must remain visible in the main toolbar at all supported window
widths.

## 6. Manual zoom

### Limits

Manual zoom is limited to:

-   **Minimum:** 25%
-   **Maximum:** 500%

These limits apply to manual zoom from keyboard shortcuts, toolbar
buttons and Ctrl + mouse wheel.

Automatic Fit to page / Fit to width calculations may go below 25%.

### Stepped zoom: keyboard and toolbar

The toolbar `+` / `−` buttons and keyboard shortcuts use the same
predefined stepped zoom ladder.

Agreed levels:

  -----------------------------------------------------------------------
  Range                               Levels
  ----------------------------------- -----------------------------------
  25% through 110%                    25%, then 30%, 40%, 50%, 60%, 70%,
                                      80%, 90%, 100%, 110%

  125% through 200%                   125%, 150%, 175%, 200%

  250% through 300%                   250%, 300%

  400% through 500%                   400%, 500%
  -----------------------------------------------------------------------

The sequence is navigated by moving to the next or previous predefined
level. For example, from an arbitrary continuous zoom of 137%, Ctrl +
Plus moves to 150%, and Ctrl + Minus moves to 125%.

At the minimum or maximum, further zoom-out or zoom-in actions stop at
the limit.

### Continuous zoom: Ctrl + mouse wheel

Ctrl + mouse wheel provides continuous zoom independently of the stepped
ladder.

-   Zoom around the mouse cursor.
-   Keep the point under the cursor anchored as closely as the viewer
    permits.
-   Do not restrict wheel zoom to the predefined stepped levels.
-   Update the toolbar's zoom percentage.
-   Switch to manual zoom mode.
-   Respect the 25%--500% manual limits.
-   Do **not** show the temporary floating zoom popup for Ctrl + mouse
    wheel.

### Zoom anchor

-   Ctrl + mouse wheel: anchor around the mouse cursor.
-   Keyboard zoom and toolbar `+` / `−`: anchor around the center of the
    visible PDF viewport, not the whole application window.

### Display precision

-   Keep the actual internal zoom value at its available precision.
-   Display a whole-number percentage in the toolbar.
-   Round to the nearest whole percentage (do not always round upward).

## 7. Zoom popup

Keyboard zoom and toolbar `+` / `−` show a temporary zoom popup. Ctrl +
mouse wheel does not.

The popup:

-   Appears near the bottom-center of the PDF viewport.
-   Shows the current zoom percentage.
-   Includes a **Reset** action.
-   Disappears after approximately 1.5--2 seconds without further zoom
    input.
-   Restarts its dismissal delay whenever another keyboard or toolbar
    zoom action occurs.

### Reset action

-   Reset immediately applies 100% manual zoom.
-   Anchor the reset around the center of the visible PDF viewport.
-   Close the popup after Reset is activated.
-   Do not change or erase the remembered fit mode.
-   `Ctrl + 0` continues to restore the remembered fit mode.

There is no permanent 100% toolbar button, editable zoom field, or zoom
dropdown.

## 8. Keyboard shortcuts

PDF viewer shortcuts:

  Shortcut                  Behavior
  ------------------------- ---------------------------------------------------------
  `Left` / `Right`          Change PDF page
  `Up` / `Down`             Scroll within the document
  `Page Up` / `Page Down`   Larger, page-like scrolling
  `Ctrl + +`                Zoom in one stepped level
  `Ctrl + =`                Zoom in one stepped level (keyboard-layout convenience)
  `Ctrl + -`                Zoom out one stepped level
  `Ctrl + 0`                Restore the remembered fit mode

Shortcuts must respect focus:

-   Do not intercept normal typing in editable fields, including the
    page-number input.
-   Avoid conflicts with existing Shelf tab shortcuts and other
    application-level shortcuts.
-   The audit must inspect the current shortcut routing and determine
    the correct integration point.

## 9. Per-tab reading state

Each PDF tab maintains an independent reading state, including:

-   Current page.
-   Scroll position.
-   Zoom percentage and whether zoom is manual or automatic.
-   Remembered fit mode.
-   Rotation.

This remains true if two tabs display the same PDF.

Expected behavior:

-   Switching tabs restores that tab's state.
-   Reordering tabs does not change state ownership.
-   Closing and reopening a tab through `Ctrl + Shift + T` restores its
    state.
-   One tab's rotation, zoom or page position must not affect another
    tab.

The existing tab/controller architecture has previously been observed to
model reading state per tab, with tests covering independent state for
two tabs displaying the same PDF. However, W5's audit must verify that
the actual PDF viewer and toolbar are fully connected to that state;
controller-level coverage alone is not sufficient.

### Persistence boundary

-   Preserve reading state during the current app session, including
    closed-tab restoration.
-   W5 does not require restoring individual PDF tabs' reading state
    after completely closing and relaunching Shelf.
-   Full application session restoration is a separate W6 concern.

## 10. Print and Download

-   Keep existing Print and Download functionality available.
-   Show both in the main toolbar when there is sufficient width.
-   Move either or both into the three-dot overflow menu when the window
    becomes narrow.
-   Do not sacrifice the page, zoom, fit or always-visible Rotate
    controls to keep Print/Download visible.
-   The audit must identify the existing action paths and confirm
    whether they are platform-specific or shared.

## 11. Audit checklist --- before implementation

The W5 audit should be read-only and report exact source locations. It
should inspect:

1.  Current PDF viewer package/component and its actual capabilities.
2.  Existing PDF toolbar structure and styling.
3.  Current page state and page tracking during scrolling.
4.  Direct page-jump behavior and validation.
5.  Existing zoom state, limits, fit modes and resize behavior.
6.  Whether cursor-anchored continuous zoom is supported; if not,
    identify the limitation and viable approach.
7.  Rotation support, whether it affects the entire document view, and
    whether the source PDF remains unchanged.
8.  Existing Print and Download paths.
9.  Existing keyboard shortcut registration, focus handling and
    conflicts.
10. Per-tab state flow from tab controller to the actual viewer and
    toolbar.
11. Closed-tab restoration of all required reading state.
12. Windows/Android differences and any shared-code risks.
13. Existing tests and the additional tests needed for the agreed
    behavior.
14. Responsive toolbar feasibility at narrow window sizes.
15. Any package or framework limitations, with evidence rather than
    assumptions.

**Audit restrictions:** No code changes, dependency additions,
formatting-only changes, or implementation during this stage. Clearly
distinguish verified behavior, test coverage, inferred behavior and
unsupported behavior.

## 12. Explicitly out of scope for W5

-   PDF text search. The user primarily reads handwritten/scanned notes;
    text search would not reliably cover those documents without OCR. Do
    not add search as part of W5.
-   OCR or handwriting recognition.
-   Full application session restoration after relaunch (W6).
-   Detached windows or dual-pane reading (W7).
-   Broad PDF viewer rewrites or unrelated Android changes.

------------------------------------------------------------------------

## Decision summary

  -----------------------------------------------------------------------
  Area                                Agreed decision
  ----------------------------------- -----------------------------------
  Toolbar                             One unified, single-row PDF toolbar

  Toolbar position                    Fixed while PDF content scrolls

  Responsive layout                   No wrapping or horizontal scrolling

  Always-visible controls             Page, zoom, fit and Rotate

  Narrow-width actions                Print/Download may move to overflow

  Overflow                            Anchored dropdown; outside
                                      click/Escape closes

  Page navigation                     Editable page number; no
                                      previous/next toolbar buttons

  Page indicator                      Tracks currently viewed page while
                                      scrolling

  Keyboard navigation                 Left/Right pages; Up/Down scroll;
                                      Page Up/Down larger scroll

  Fit control                         Toggle Fit to page / Fit to width

  Default fit                         Fit to page for each newly opened
                                      PDF tab

  Fit memory                          Remember last selected fit mode;
                                      Ctrl + 0 restores it

  Rotation                            Whole document view, clockwise 90°
                                      per click

  Rotation after action               Preserve current page; scroll to
                                      its top

  Rotation state                      Per-tab, including closed-tab
                                      restoration

  Manual zoom limits                  25%--500%

  Stepped zoom                        Agreed percentage ladder; toolbar
                                      and keyboard share it

  Continuous zoom                     Ctrl + mouse wheel, cursor-anchored

  Zoom display                        Whole-number percentage, nearest
                                      integer

  Keyboard zoom anchor                Center of visible PDF viewport

  Toolbar zoom                        `− percentage +`; percentage is
                                      read-only

  Zoom popup                          Bottom-center; keyboard/toolbar
                                      only; Reset to 100%

  Popup dismissal                     Approximately 1.5--2 seconds after
                                      last keyboard/toolbar zoom

  Wheel popup                         None

  Tab state                           Independent per PDF tab

  Closed tabs                         Restore reading state with Ctrl +
                                      Shift + T

  Relaunch persistence                Not part of W5; W6 handles session
                                      restoration

  PDF search                          Deferred / out of scope

  Process                             Read-only audit first; review
                                      before implementation
  -----------------------------------------------------------------------

**Important implementation note:** The percentage ladder and interaction
behavior above are product decisions. The audit must verify what the
current viewer can support and identify any necessary technical
trade-offs before implementation begins.

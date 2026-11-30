# 07 - Downloads Tab & Save-Time Metadata Review UI

- **Status**: Done
- **Phase**: Phase 1 - UI
- **Depends On**: 02

## Goal

Build the Downloads tab (direct URL input and multi-status download list) and the Review & Save metadata editing bottom sheet using mock download items so the complete download UX can be reviewed in Phase 1.

## Scope / Tasks

- [x] Build the **Downloads** tab with a custom direct-audio URL input field, paste convenience button, inline validation error state, and Download trigger button.
- [x] Build download list rows covering all 5 statuses from `product.md`:
  - `Downloading`: progress bar, percentage, bytes downloaded/total, and Cancel button.
  - `Ready to Save`: highlighted "Review & Save" action button.
  - `Saved`: subtle completed state + Dismiss action.
  - `Cancelled`: muted state + Retry / Dismiss actions.
  - `Failed`: clear error summary (e.g., non-audio URL, network failure) + Retry / Dismiss actions.
- [x] Build the **Review & Save** bottom sheet displaying artwork preview and editable custom text fields for **Title**, **Artist**, **Album**, and **Filename** (with file extension badge/preservation), plus Save and Cancel buttons.
- [x] Allow submitting a mock URL in Phase 1 to simulate a brief downloading progress state transitioning into `Ready to Save` -> `Review & Save` -> `Saved`.
- [x] Build the empty downloads state when the list is cleared.

## Acceptance Criteria

- All 5 download statuses render clearly with readable typography and responsive actions.
- Opening Review & Save allows editing Title, Artist, Album, and Filename and saving back to a `Saved` state in mock memory.
- Invalid URL feedback and empty state render cleanly.

## Out of Scope

- No real HTTP downloads, staging file writes, ID3 tag parsing, or MediaStore commits.

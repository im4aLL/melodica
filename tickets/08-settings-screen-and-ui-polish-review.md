# 08 - Settings Screen & Phase 1 Visual Polish

- **Status**: Todo
- **Phase**: Phase 1 - UI
- **Depends On**: 03, 04, 05, 06, 07

## Goal

Build the minimal Settings screen, wire live Dark/Light/System theme switching across the entire UI, and perform a full visual and interaction polish pass on the Pixel 7 Pro to sign off on Phase 1 before starting Phase 2 functional wiring.

## Scope / Tasks

- [ ] Build the **Settings** screen (reachable from Library header) containing:
  - **Appearance**: Theme selector (`Dark` default, `Light`, `System`) that updates the app theme immediately.
  - **Library**: Display watched folder path (`Music/Melodica/`), mock track count, and **Rescan Library** action row.
  - **About**: App version and a concise note explaining Android Auto Developer Settings "Unknown sources" setup for sideloaded APKs.
- [ ] Audit every screen and bottom sheet from Tickets 01-07 in both **Dark** and **Light** modes on the Pixel 7 Pro (safe areas, status bar / navigation bar icon contrast, keyboard avoidance on Search, Downloads, and Review & Save sheets).
- [ ] Verify zero stock Material ripples, zero FABs, consistent spacing/radii, and smooth 60/120fps scrolling across all mock lists.

## Acceptance Criteria

- Every screen, modal, bottom sheet, and empty/error state in `product.md` is clickable and visually verified on Pixel 7 Pro in both Dark and Light themes.
- Theme switching updates all surfaces, text, and system bars cleanly without restart.
- Phase 1 UI sign-off is complete and ready for Phase 2 functional implementation.

## Out of Scope

- No persistent theme storage across restarts yet (wired in Ticket 18).

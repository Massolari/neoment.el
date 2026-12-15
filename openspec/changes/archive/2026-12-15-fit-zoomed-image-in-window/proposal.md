# Proposal

## Why

A zoomed inline image (`z`, issue #217) cannot be fully seen with the keyboard. It is sized from the whole window height, including the mode line and header line, so it is taller than the space for text. It is also a single display character, so line motion (`next-line`, `evil-next-line`) cannot scroll partway through it. No cursor position shows its bottom, so keyboard-only users cannot see a zoomed image at all.

## What Changes

- Inline image heights (default, resized with `+`/`-`, zoomed with `z`) become a fraction of the **usable height**: the window body height minus reserved lines (the header line above the image, the line after it, a spare line, and the effective `scroll-margin` at the top and bottom), and at least one line. At 100% (zoom, and the upper limit of `+`) the image always fits in the window together with its header line.
- After `z`, `+` or `-`, when the image is not fully visible in the selected window, the window scrolls so the message header line is at the top (below any scroll margin). The whole image is then visible at once, and point does not move.
- The default 20% size becomes 20% of the usable height rather than of the full window height, so default images get slightly smaller.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `media-attachments`: the default height in "Inline images" and the zoomed height in "Image zoom" are measured against the usable height. A new requirement makes an image fully visible after `z`/`+`/`-` by scrolling the window.

## Impact

- `neoment-media.el`: `neoment-media-image-size` (height base), the reserved-lines constant shared with `neoment-media-avatar-size`, `neoment-room-toggle-image-zoom` and `neoment-media--resize` (scroll after the refresh).
- `test/neoment-media-test.el`: size tests that stub `window-pixel-height` switch to `window-body-height`; new tests cover the fit and the scroll.
- `README.md`: the `z` and `+`/`-` rows say "window height"; the wording changes.
- Room and thread buffers alike (same code path). No change to avatars, terminal frames or the stored per-message fractions.

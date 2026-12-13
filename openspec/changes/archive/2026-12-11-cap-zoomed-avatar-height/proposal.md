# Proposal

## Why

When the avatar is zoomed with `z` in the room info buffer or in a space buffer, its max size is the full window body width and height. The image sits on the line under the title, so an image as tall as the window body is taller than the space left for it: the title and the line after the image can never be seen together with it, and `C-n`/`C-p` across the image line make redisplay jump (issue #153). Keyboard-only users cannot scroll part of an image into view, so the whole image must fit with the lines around it.

## What Changes

- The zoomed avatar's max height becomes the window body height minus a few lines (3 lines of the frame's character height), never less than one line, so the title above the image and the line below it stay visible in the same window.
- The zoomed max width stays the window body width; the unzoomed 16×8 size is unchanged.
- The room info buffer and the space buffer compute the avatar size through one shared helper in `neoment-media.el` instead of two copies.
- Out of scope (decided by the repo owner in the issue): no recompute on `window-size-change-functions`. After a resize, pressing `z` again (twice) re-sizes the image for the new window.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-info`: adds a "Zoomed avatar size" requirement: the zoomed avatar is capped below the window body height so the title and the next line stay visible ("Avatar actions" is unchanged).
- `spaces`: adds a "Space avatar zoom" requirement (the `z` toggle in the space buffer is not yet in the main spec) with the same cap.

## Impact

- `neoment-media.el`: new avatar size helper and a constant for the reserved lines.
- `neoment-room-info.el`: `neoment-room-info--show-avatar` uses the helper.
- `neoment-space.el`: `neoment-space--avatar-image` uses the helper.
- `test/neoment-media-test.el`, `test/neoment-space-info-test.el`: new helper test; the space zoom test's expected zoomed size changes.
- No new dependencies, no API or data changes.

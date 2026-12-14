# Proposal

## Why

Issue #161: `neoment-space--fetch-avatar` only downloads the space avatar when the space buffer is shown in a graphical window at the moment the hierarchy finishes rendering. If the user switches away while the hierarchy is loading, or a reload (`g`, or the reload after `a`, `d` or `s`) finishes while the buffer is hidden, the render skips the avatar. Nothing fetches it when the buffer is shown again, so the avatar stays missing until the next reload.

## What Changes

- When a space buffer becomes shown in a window and it has an `mxc://` avatar but no avatar line, the avatar is fetched and shown then. The graphical-frame rule is the same as at render time.
- The "shown in a graphical window" check looks at windows on any frame and prefers a graphical one, the same way inline room images do. Today it only looks at the selected frame.
- Nothing else changes for terminal frames, non-`mxc://` avatars, failed downloads or the one-avatar rule. The avatar is still downloaded only when it can be displayed.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `spaces`: a new requirement, "Space avatar fetched when shown": an avatar skipped because the buffer was not shown is fetched once the buffer is shown in a graphical window. The existing "Space avatar" requirement is unchanged.

## Impact

- `neoment-space.el`: `neoment-space-mode` (adds a buffer-local `window-buffer-change-functions` hook), a new `neoment-space--window-shown`, and the window lookup in `neoment-space--fetch-avatar` and `neoment-space--avatar-image`.
- `test/neoment-space-info-test.el`: new tests for the hidden-at-render case.
- No new dependencies. The fix reuses `neoment-media--image-window`, and `neoment-media-download` already caches and merges downloads.

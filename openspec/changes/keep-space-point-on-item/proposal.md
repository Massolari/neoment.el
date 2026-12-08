# Proposal

## Why

When the space buffer is drawn again (`g`, or the reload after `a`, `d` or `s`), `neoment-space--insert` puts point back on the same line number, not on the same room. If a room is added above point, or the tree changes in some other way, point ends up on a different room. The next `d` or `s` then acts on that room (issue #160). This is a real risk for a keyboard-only user, who acts on whatever line point is on.

## What Changes

- Before the buffer is erased, `neoment-space--insert` saves the `:room-id` and `:parent` of the `neoment-space-item` on the line of point.
- After the new text is inserted, point moves to the start of the line whose item has the same `:room-id` and `:parent`.
- If point was not on an item, or that item is no longer in the tree, point goes to the saved line number, as it does today. The avatar-line adjustment stays. So removing a room still leaves point on the next item, and point on the title or the avatar line stays where it is now.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `spaces`: adds a requirement that a re-render keeps point on the same tree item, and falls back to the same line when that item is gone.

## Impact

- `neoment-space.el`: `neoment-space--insert` only.
- `test/neoment-space-info-test.el`: new ERT tests. The current tests for point on reload and after removal must keep passing.
- No API, keymap or dependency changes.

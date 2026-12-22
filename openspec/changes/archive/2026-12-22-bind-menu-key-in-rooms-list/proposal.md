# Proposal

## Why

`neoment-menu`, the transient menu of Neoment commands in `neoment.el`, has no key binding anywhere. From the room list you can only open it with `M-x neoment-menu`. Several commands can only be reached through the menu or `M-x`: log in / log out, sessions, start / stop sync, join, knock, preview a room, reload configuration and clear cache. The user works only from the keyboard, so the main navigation buffer should open the menu with a single key (issue #295).

## What Changes

- Bind `M` in `neoment-rooms-mode-map` (`neoment-rooms.el`) to `neoment-menu`. `M` is currently unbound in that map and in its parent `special-mode-map`. It works on any line and does not depend on the room at point.
- Add `M` / `neoment-menu` to the README's room list key table (`### Room list (neoment-rooms-mode-map)`).
- Add an ERT test that `M` in `neoment-rooms-mode-map` runs `neoment-menu`.

No existing binding changes. Nothing breaks.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `rooms-list`: a new requirement, "Rooms list command menu key", binds `M` to open `neoment-menu` from any line of the room list. The existing key requirements are unchanged.

## Impact

- `neoment-rooms.el`: one keymap entry, plus a `declare-function` for `neoment-menu`. `neoment.el` requires `neoment-rooms`, so `neoment-rooms` cannot require `neoment` back.
- `README.md`: one row in the room list key table.
- `test/neoment-finishing-test.el`: one new test.
- No new dependencies and no API changes.

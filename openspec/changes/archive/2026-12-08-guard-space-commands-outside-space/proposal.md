# Proposal

## Why

`neoment-space-reload` is an interactive command with no check that it runs in a space buffer. From any other buffer, `M-x neoment-space-reload` reads a nil `neoment-space--id` and sends `GET /_matrix/client/v1/rooms//hierarchy` (issue #162). `neoment-space-add-room` has the same gap: outside a space buffer the permission check passes (no room means unknown power levels, which allows the action), and picking a room sends `PUT /rooms//state/m.space.child/...`. `neoment-space-quit` outside a space buffer kills whatever buffer is current.

The user works from the keyboard only, so `M-x` is a normal way to reach these commands. They should stay commands and refuse cleanly when there is no space.

## What Changes

- Space commands that act on the space of the current buffer signal `user-error` with `Not in a space buffer` when the current buffer is not a space buffer, and send no request. This covers:
  - `neoment-space-reload` (the issue)
  - `neoment-space-add-room` (same nil-id request bug)
  - `neoment-space-quit` (kills an unrelated buffer)
  - `neoment-space-remove-room` and `neoment-space-toggle-suggested`. They take their target from the `neoment-space-item` text property of the current line, and that property survives killing and yanking. A space line yanked into `*scratch*` lets them pass the item check, send a real `m.space.child` state event, and then reload a buffer that is not a space buffer.
- `neoment-space-reload` stays interactive. `g` in the space buffer is bound to `revert-buffer`, which calls `neoment-space-reload` through `revert-buffer-function`. Removing `interactive` would therefore not break `g`, but it would take away the `M-x` path for no gain.
- No change inside a space buffer: `g`, `a`, `d`, `s`, `q` and the reload after add/remove/toggle work as before.

Other interactive space commands already fail safely outside a space buffer and are not changed:
- `neoment-space-enter` needs the `neoment-space-item` text property on the current line, so it shows `No room or space under the cursor` when there is none. On a yanked line it only opens that room or space, which sends no state event and changes nothing in the current buffer.
- `neoment-space-open-avatar` and `neoment-space-toggle-avatar-zoom` find no avatar and show `No avatar image to open` / `No avatar image to zoom`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `spaces`: adds a requirement that buffer-bound space commands refuse to run outside a space buffer.

## Impact

- Code: `neoment-space.el` (`neoment-space-reload`, `neoment-space-add-room`, `neoment-space-quit`, `neoment-space-remove-room`, `neoment-space-toggle-suggested`, plus a small shared guard helper).
- Tests: `test/neoment-space-info-test.el` gets new ERT tests.
- No API, dependency or keymap changes.

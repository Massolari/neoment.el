# Proposal

## Why

Neoment follows room upgrades but cannot start one, so a user with the power level for `m.room.tombstone` has to switch client to move a room off a version the server marks unstable (issue #303). Room info does not show the room version either, although the client already parses it from `m.room.create`, so the user cannot tell that an upgrade is due.

## What Changes

- New command `neoment-moderation-upgrade-room`, reachable as `^` "Upgrade room" in the *Room settings* group of `neoment-room-menu` (command `neoment-room-upgrade`) and as `^` in the room info buffer (command `neoment-room-info-upgrade`). It works from any line, keyboard only.
- The command reads `GET /_matrix/client/v3/capabilities`, then asks for the new version with `completing-read` among `m.room_versions.available`, the server's `default` being the default and unstable versions marked.
- It asks for confirmation (`yes-or-no-p`), explaining that the old room will be closed and that members have to join the new one.
- It sends `POST /_matrix/client/v3/rooms/{roomId}/upgrade` with `{"new_version": V}`, opens the `replacement_room` on success (without interrupting a busy minibuffer) and reports errors as the other room settings do.
- It is offered only when the user may send `m.room.tombstone` (greyed out in the menu, refused with the needed level otherwise) and not for a room that is already upgraded.
- Room info of a joined room gains a `Room version: <v>` line after `Room Type:`, marked `(unstable)` when the server lists that version as unstable, with the hint `[^] upgrade` only when the upgrade is offered (the user may send `m.room.tombstone` and the room is not tombstoned). `^` stays bound and refuses with the command's message otherwise. An unknown version is fetched on open.
- README: document the command, keys and room version line, and drop "upgrading a room" from *Not supported*.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-upgrades`: adds upgrading a room (version choice, confirmation, request, result, permission gate, entry points), next to the existing following of upgrades.
- `room-info`: adds the room version line, its unstable mark and the `^` key, and the fetch of an unknown room version on open; the layout requirement lists the new line.

## Impact

- `neoment-http.el`: new `neoment-api-upgrade-room`.
- `neoment-client.el`: shared room version helpers (version list from capabilities, numeric version), used by `neoment-create.el` too.
- `neoment-moderation.el`: the upgrade command, the shared predicate `neoment-moderation--may-upgrade-p` and a session cache of the server's room versions.
- `neoment-room.el`: `neoment-room-upgrade`, `neoment-room--may-upgrade-p`, menu entry.
- `neoment-room-info.el`: version line (hint gated by `neoment-moderation--may-upgrade-p`), `^` key, fetches on open.
- `neoment-create.el`: uses the shared helper; behaviour unchanged.
- `README.md`, tests in `test/neoment-moderation-test.el` and `test/neoment-create-test.el`.

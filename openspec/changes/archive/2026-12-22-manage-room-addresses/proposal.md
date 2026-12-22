# Proposal

## Why

A room's addresses can't be managed in neoment. The room info buffer lists the aliases of `m.room.canonical_alias` as one flat list (the main address and the alternatives mixed), and there is no way to add or remove a local address, choose the main address or the alternatives, or publish the room in the server's room directory, which neoment can already browse (#213/#215). #255 added the "Room settings" entry points (the room info buffer and the room menu `M`) and their permission checks; addresses and directory visibility are the next settings to add there (issue #261).

## What Changes

- Keep the structure of `m.room.canonical_alias` in a new room slot, `canonical-alias` (`(:alias MAIN-OR-NIL :alt (ALT ...))`, nil = unknown), set with the existing `aliases` list by the sync handler and the room-list state refresh. Cache it in `cache.json` as `canonical_alias`; an older cache loads it as unknown.
- Keep, in memory only, the room's local addresses (`GET /rooms/{roomId}/aliases`) and its room directory visibility (`GET /directory/list/room/{roomId}`). Opening the room info buffer of a joined room fetches both, and the canonical alias when it is unknown.
- Room info buffer, Links section of a joined room: `Main address:`, `Alternative addresses:` (list), `Local addresses: [A] add` (list), `Room directory: Published|Not published|Unknown [V] toggle`, and a hint line. Address lines carry the address, so commands act on the address at point. Invites keep today's layout.
- New commands in `neoment-moderation.el`, with `neoment-room-info-*` wrappers (room info) and `neoment-room-*` wrappers (room menu):
  - `add-address`: reads a localpart, `PUT /directory/room/#localpart:server` `{"room_id"}`, then offers to publish the new address (as main when there is none, else as an alternative) when the user may send `m.room.canonical_alias`.
  - `remove-address`: the address at point, else one of the local addresses read with `completing-read`; confirms, `DELETE /directory/room/{alias}`, then drops it from `m.room.canonical_alias` if it is still published there and the user may.
  - `set-main-address`: `completing-read` over the local and published addresses (plus `No main address`), the current main address being the default.
  - `set-alt-addresses`: `completing-read-multiple` over the local and published addresses, starting with the current alternatives.
  - `toggle-directory`: reads the current visibility, confirms, and sends `{"visibility": "public"|"private"}` with the existing `neoment-api-set-room-visibility`.
  - Publishing commands check first that the user may send `m.room.canonical_alias` (`You need power level <n> to change the published addresses in <room>`), and fetch the current `m.room.canonical_alias` before prompting so that a stale value (e.g. after an unhandled redaction, #93) is never resent.
- Keys: room info `A` add, `m` main address, `p` alternatives, `V` directory; `RET` on an address line offers the address actions (make main, publish/unpublish as alternative, remove, copy); `D` on an address line removes it (or unpublishes a published address of another server), elsewhere it still removes the avatar. Room menu: `M #` opens a new *Addresses* menu (`a`, `D`, `m`, `p`, `v`), whose publishing entries are inapt without the power level.
- The join-rule change's "publish in the directory" offer also records the room's directory visibility on success.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: canonical alias handling also keeps the main address and the alternatives apart.
- `session-management`: cached canonical alias.
- `room-moderation`: new requirements for adding, removing and publishing addresses and for the room directory visibility; the publish offer records the visibility.
- `room-info`: the Links section layout; fetches on open; address keys acting at point.
- `message-actions`: the room command menu gains the *Addresses* menu under `#`.

## Impact

- `neoment-client.el` (slots `canonical-alias`, `local-aliases`, `directory-visibility`; `neoment-canonical-alias-from-content`).
- `neoment-events.el` (canonical alias handler sets the new slot).
- `neoment-rooms.el` (state snapshot), `neoment-storage.el` (`canonical_alias`).
- `neoment-http.el` (`neoment-api-room-aliases`, `neoment-api-create-alias`, `neoment-api-delete-alias`, `neoment-api-room-visibility`).
- `neoment-moderation.el` (fetches and commands), `neoment-room-info.el` (Links section, keys, fetch on open), `neoment-room.el` (wrappers, `neoment-room-address-menu`, `#` entry, inapt predicate), `neoment-create.el` (shares the localpart reader).
- `README.md` key tables; tests in `test/neoment-moderation-test.el`, `test/neoment-space-info-test.el`, `test/neoment-events-test.el`, `test/neoment-actions-test.el`, `test/neoment-sync-test.el`.
- Matrix API: `GET /rooms/<r>/aliases`, `PUT`/`DELETE /directory/room/<alias>`, `GET`/`PUT /directory/list/room/<r>`, `GET`/`PUT /rooms/<r>/state/m.room.canonical_alias/`.

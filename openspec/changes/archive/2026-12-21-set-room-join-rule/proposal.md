# Proposal

## Why

Who can join a room (anyone, invite only, knock, members of a space) can't be seen or changed in neoment: `m.room.join_rules` is not kept in the room state, although the room directory already knocks when a room asks for it (issue #258). #255 added the "Room settings" entry points (room info buffer and room menu `M`) and their permission checks; the join rule is the next setting to add there.

## What Changes

- Keep a joined room's join rules (`m.room.join_rules`, state key `""`) from sync state blocks, timelines and the room-list state refresh, like the power levels: the rule and, for `restricted` / `knock_restricted`, the room ids of the `m.room_membership` entries of `allow`. History pages never replace them.
- Keep the room version (`room_version` of `m.room.create`) next to the creators and room type, from sync, the state refresh and the existing create-event fetch.
- Cache both in `cache.json`. A cache without the new keys loads them as unknown; one without `room_version` also gets its create event fetched again (as for `room_type`).
- Room info buffer of a joined room: a new line `Access: <label> [J] change` after `Room Type:`, e.g. `Access: Invite only`, `Access: Members of Dev Space`, `Access: Unknown` while not known. Opening the buffer fetches the join rules when they are unknown.
- New `neoment-moderation-set-join-rule` (wrappers `neoment-room-info-set-join-rule` on `J` in the room info buffer and `neoment-room-set-join-rule` on `M J` in the room menu's *Room settings* group):
  - checks first that the user may send `m.room.join_rules` (`You need power level <n> to change who can join in <room>`), using the existing state check;
  - fetches the current `m.room.join_rules` (and `m.room.create` when the room version is unknown), then, from the command loop, reads the rule with `completing-read` among the rules the room version supports (`public`, `invite`; `knock` from version 7; `restricted` from 8; `knock_restricted` from 10; all of them for a non-numeric version), the current rule being the default;
  - for `restricted` / `knock_restricted`, reads the spaces with `completing-read-multiple` from the spaces the user has joined (plus the spaces already allowed), the currently allowed spaces (else the room's parent space) being the default;
  - sends `{"join_rule": ..., "allow": [{"type": "m.room_membership", "room_id": ...}]}` with `neoment-api-send-state`; an unchanged choice sends nothing; errors go through the existing `M_FORBIDDEN` reporting;
  - on success updates the room's join rules locally and re-renders the room info buffer.
- When a room becomes `public`, offer (`y-or-n-p`) to publish it in the room directory of the user's server with a new `neoment-api-set-room-visibility` (`PUT /directory/list/room/{roomId}`). Showing and toggling the directory status, and unpublishing, stay in #261, which will reuse this API function. The guest access check is left to #260, which introduces the `m.room.guest_access` state.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: new requirements for the join rules state and the room version taken from `m.room.create`.
- `room-permissions`: the room-list state refresh also applies `m.room.join_rules`; the create-event fetch also records the room version.
- `session-management`: cached join rules and room version.
- `room-moderation`: new requirements to change the join rule (supported rules, spaces for restricted rules, request body, permission, offer to publish a public room).
- `room-info`: the layout gains the `Access:` line; new `J` key; join rules fetched on open when unknown.
- `message-actions`: the *Room settings* group of the room command menu gains `J`.

## Impact

- `neoment-client.el` (room slots `join-rules`, `room-version`; `neoment-join-rules-from-content`, `neoment-room-version-from-create-content`, `neoment-join-rule-supported-p`).
- `neoment-events.el` (`m.room.join_rules` and room version handling; a shared `neoment-events-apply-create-event` used by the create-event fetch).
- `neoment-room.el` (`neoment-room--fetch-power-levels` uses the shared create helper; menu entry, wrapper, `:inapt-if-not` predicate).
- `neoment-rooms.el` (refreshed state types and snapshot).
- `neoment-storage.el` (`join_rules`, `room_version`).
- `neoment-moderation.el` (join rule command, join rules fetch), `neoment-room-info.el` (line, key, fetch on open), `neoment-http.el` (`neoment-api-set-room-visibility`).
- `README.md` key tables; tests in `test/neoment-moderation-test.el`, `test/neoment-events-test.el`, `test/neoment-actions-test.el`, `test/neoment-space-info-test.el` / `test/neoment-rooms-test.el`, `test/neoment-sync-test.el` (cache).
- Matrix API: `GET`/`PUT /rooms/<r>/state/m.room.join_rules/`, `GET /rooms/<r>/state/m.room.create/`, `PUT /directory/list/room/<r>`.

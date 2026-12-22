# Proposal

## Why

Whether guest accounts may join a room (`m.room.guest_access`) cannot be seen or changed in neoment, and the client does not keep it in the room state; only the room directory shows `Guest access: yes|no` for other rooms (issue #260). #255 added the "Room settings" entry points (room info buffer and room menu `M`) with their permission checks, and #258 / #259 added the join rule and the history visibility there; guest access is the next setting, and it only matters together with the join rule (`public`), which is now known.

## What Changes

- The room keeps its guest access (`can_join`, `forbidden`, or another string the server sent; unknown until seen). Live `m.room.guest_access` events (sync timeline and state blocks, the room-list state refresh `u`) set it; paginated history does not. A missing, empty or non-string `guest_access` counts as `forbidden`, the Matrix default. It is saved in the room cache, so it survives a restart.
- When the value is unknown, opening the room info buffer fetches `GET /rooms/<r>/state/m.room.guest_access/`; a `404` means `forbidden`.
- The room info buffer of a joined room shows a `Guests:` line after the `History:` line: `Guests: Allowed [G] change`, `Guests: Forbidden [G] change`, or `Guests: Unknown [G] change` while not known.
- New `neoment-moderation-set-guest-access`: checks first that the user may send `m.room.guest_access` (power level vs `events` entry, else `state_default`) and otherwise refuses with `You need power level <n> to change guest access in <room>`; fetches the current value when unknown; reads `Allowed` or `Forbidden` with `completing-read`, the current value as default, the prompt explaining that guests can join without an invite only while the room is public and naming the current join rule when known; sends `PUT /rooms/<r>/state/m.room.guest_access/` with `{guest_access}` via `neoment-api-send-state`. An unchanged choice sends nothing. On success the room's value is updated at once and its room info buffer re-renders.
- Room info buffer: `G` changes it, from any line. Room menu `M`, *Room settings* group: `G` "Set guest access", inapt when the power level does not allow it. Wrappers `neoment-room-toggle-guest-access` (the name the issue gives) and `neoment-room-info-toggle-guest-access`.
- The "one state value from a fixed set of choices" code of the history visibility (fetch of an unknown value, ordered `completing-read`, unchanged/changed messages, local update) is shared with guest access instead of copied; the history visibility behaviour does not change.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: new requirement for keeping the room's guest access from `m.room.guest_access` events.
- `room-moderation`: new requirements for changing the guest access (choices and labels, prompt with the join-rule explanation, permission check, fetch of an unknown value, unchanged answer, local update); the joined-room requirement covers it.
- `room-info`: the layout gains the `Guests:` line; new `G` key; fetch of an unknown value on open.
- `message-actions`: the *Room settings* group of the room command menu gains `G`; the regular member's menu lists it as inapt.
- `session-management`: the compact room cache gains `guest_access` (the field list also gets the `join_rules` and `room_version` keys the cache already writes).
- `rooms-list`: the room state refresh (`u`) also applies `m.room.guest_access` (the list also names `join_rules`, already applied).

## Impact

- `neoment-client.el` (new `guest-access` slot of `neoment-room`), `neoment-events.el` (event handling), `neoment-storage.el` (cache field), `neoment-rooms.el` (state refresh types and snapshot), `neoment-moderation.el` (shared choice helpers, guest access command and labels, history visibility moved onto the helpers), `neoment-room-info.el` (line, key, wrapper, fetch on open), `neoment-room.el` (menu entry, wrapper, `:inapt-if-not` predicate).
- `README.md` key tables and the `M` row.
- Tests in `test/neoment-events-test.el`, `test/neoment-moderation-test.el`, `test/neoment-space-info-test.el`, `test/neoment-actions-test.el`, `test/neoment-rooms-test.el`.
- Matrix API: `GET` and `PUT /rooms/<r>/state/m.room.guest_access/`.

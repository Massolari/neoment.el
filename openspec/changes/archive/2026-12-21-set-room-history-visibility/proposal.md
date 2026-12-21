# Proposal

## Why

Who can read a room's history (`m.room.history_visibility`) cannot be seen or changed in neoment, and the client does not even keep it in the room state. It is a basic room setting, and it also decides whether a room can be previewed without joining (#249). #255 added the "Room settings" entry points (room info buffer and the room menu `M`) with permission checks for the name, topic and avatar; history visibility is the next one (issue #259).

## What Changes

- The room keeps its history visibility (`world_readable`, `shared`, `invited`, `joined`, or another string the server sent; unknown until seen). Live `m.room.history_visibility` events (sync timeline and state blocks, the state refresh from the room list) set it; paginated history does not. It is saved in the room cache, so it survives a restart.
- When the value is unknown, opening the room info buffer fetches `GET /rooms/<r>/state/m.room.history_visibility/`; a `404` means the Matrix default, `shared`.
- The room info buffer of a joined room shows a `History:` line under `Room Type:`, e.g. `History: Members, since they joined [H] change`, or `History: Unknown [H] change` while not known.
- New `neoment-moderation-set-history-visibility`: checks the user may send `m.room.history_visibility` (power level vs `events` entry, else `state_default`) before anything else and refuses with `You need power level <n> to change the history visibility in <room>`; fetches the current value when unknown; reads one of four choices with `completing-read`, current value as default, the prompt saying the change only applies to messages sent from now on; sends `PUT /rooms/<r>/state/m.room.history_visibility/` with `{history_visibility}` via `neoment-api-send-state`. An unchanged choice sends nothing. On success the room's value is updated at once and its room info buffer re-renders.
- Room info buffer: `H` changes it, from any line. Room menu `M`, *Room settings* group: `H` "Set history visibility", inapt when the power level does not allow it. Wrappers `neoment-room-set-history-visibility` and `neoment-room-info-set-history-visibility`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: new requirement for keeping the room's history visibility from `m.room.history_visibility` events.
- `room-moderation`: new requirement for changing the history visibility, with its permission check, prompt, fetch of an unknown value and errors.
- `room-info`: the layout gains the `History:` line; new `H` key and the fetch of an unknown value on open.
- `message-actions`: the *Room settings* group of the room command menu gains `H`.
- `session-management`: the compact room cache gains `history_visibility`.
- `rooms-list`: the room state refresh (`u`) also applies `m.room.history_visibility`.

## Impact

- `neoment-client.el` (new `history-visibility` slot of `neoment-room`), `neoment-events.el` (event handling), `neoment-storage.el` (cache field), `neoment-rooms.el` (state refresh types and snapshot), `neoment-moderation.el` (command, labels, fetch), `neoment-room-info.el` (line, key, wrapper, fetch on open), `neoment-room.el` (menu entry, wrapper, `:inapt-if-not` predicate).
- `README.md` key tables and the `M` row.
- Tests in `test/neoment-events-test.el`, `test/neoment-moderation-test.el`, `test/neoment-space-info-test.el`, `test/neoment-actions-test.el`, `test/neoment-rooms-test.el`.
- Matrix API: `GET` and `PUT /rooms/<r>/state/m.room.history_visibility/`.

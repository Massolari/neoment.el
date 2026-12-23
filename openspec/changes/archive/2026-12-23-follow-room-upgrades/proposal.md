# Proposal

## Why

Neoment handles room upgrades only partly (issue #301). A tombstoned room ends with a notice that names the replacement room and tells the user to run `M-x neoment-join <id>`, so the user has to type or copy the room id. That is awkward for a keyboard-only user, and the join goes out with no `via` servers for the new room, so it can fail over federation. In the new room, nothing links back to the old one: the `predecessor` of `m.room.create` is ignored, so the old room's history can't be reached from the new room.

## What Changes

- The tombstone notice at the end of a tombstoned room becomes actionable: `RET` on any of its lines goes to the replacement room. If the user is already in that room, it opens. If not, Neoment joins it and then opens it. The join goes through `via` servers taken from the tombstone and the old room, and a `M_FORBIDDEN` join offers a knock, as `neoment-join` already does.
- New room buffer command `neoment-room-goto-replacement` (key `]`) does the same from anywhere in the buffer.
- The notice text changes: `Use M-x neoment-join <id> to join the new room.` becomes `Press RET here or ] to go to the new room.`. The key comes from the user's current bindings.
- The tombstone also records its sender, so the sender's server can be used as a `via`. A non-string `replacement_room` counts as missing.
- `m.room.create` is read for `predecessor` (`room_id`, plus `event_id` when present). The result is stored on the room and kept in the cache. The create event is fetched again on open for rooms cached by an older version.
- When a room has a predecessor, the room buffer (not thread buffers or previews) starts with `This room continues an older room. Press RET here or [ to open it.`. `RET` on that line opens the old room, and so does the new command `neoment-room-goto-predecessor` (key `[`) from anywhere in the buffer. If the user is not in the old room, Neoment asks whether to join it, preview it, or cancel.
- `neoment-join`'s room branch is moved into a helper that also takes `via`. Its behavior does not change.
- README: the room buffer key table gets `]` and `[` and the `RET` row is extended, the tombstone notice and predecessor line are described, and the "Not supported" paragraph is reworded (following upgrades is now supported, but creating an upgrade is not).

## Capabilities

### New Capabilities
- `room-upgrades`: following a room upgrade in both directions from the keyboard: going from a tombstoned room to its replacement, going from an upgraded room back to its predecessor, and the `via` servers used for those joins.

### Modified Capabilities
- `room-timeline`: the "Tombstone and typing" requirement changes the tombstone notice text and makes it actionable. A new requirement adds the predecessor line at the top of the room buffer.
- `matrix-events`: `m.room.tombstone` also records its sender and accepts only a string replacement room. A new requirement covers the room predecessor from `m.room.create` (sync and fetched), with history events ignored.
- `session-management`: the cached room gains a `predecessor` field. A cached room without it loads with unknown creators, so its create event is fetched again.

## Impact

- `neoment-client.el`: new `predecessor` slot on `neoment-room` and a helper that reads `predecessor` from the create content.
- `neoment-events.el`: tombstone handling (`:sender`, string check), `m.room.create` in `neoment-events-handle`, and `neoment-events-apply-fetched-create` (adds `:predecessor-changed`).
- `neoment-room.el`: tombstone render block, the new predecessor line, a keymap for the notice lines, the two new commands, `via` server computation, a join-or-open helper taken out of `neoment-join`, a re-render when a fetched create changes the predecessor, `neoment-room-mode-map` and `neoment-room-menu`.
- `neoment-rooms.el`: `neoment-rooms--state-snapshot` includes the predecessor.
- `neoment-storage.el`: saves and restores `predecessor`, and older caches fall back to refetching the create event.
- `README.md`, `test/neoment-events-test.el`, `test/neoment-room-test.el`: tombstone tests that compare the whole plist or the notice text need updating.
- Out of scope: hiding superseded rooms in the room list (#302), upgrading a room (#303), redacting a tombstone (#93), actionable notices in preview buffers, and jumping to the predecessor's `event_id`.

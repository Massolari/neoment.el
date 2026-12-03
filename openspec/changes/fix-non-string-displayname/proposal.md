# Proposal

## Why

`m.room.member` content is set by its sender, so `displayname` can be any JSON value (issue #76). Most read sites already treat a non-string `displayname` as absent (`neoment-events--store-member-name`, the profile fetch, `joined_members`), but two do not:

- `neoment-events-member-message` compares and `concat`s the raw `displayname` and `unsigned.prev_content.displayname`. A join that changes the name to or from a number signals `wrong-type-argument`. Since the sync loop now skips a failing event, the event is dropped half-applied: the room name was already stored, but the membership message is lost.
- `neoment-events-handle-invited` stores `(or displayname id)` for each joined member of an invite. A non-string value is kept, and `neoment-room-display-name` later passes it to `string-join` while deriving the invited room's name. That signals every time the room list or room info renders the invite, and the value is also saved to `cache.json`, so it survives a restart.

This is the same class of bug as #67 (unchecked types in sender-controlled content). The fix follows that change's pattern: check the type where the value is read, and make values already in the saved cache harmless where they are loaded.

## What Changes

- The membership text treats a non-string `displayname` or `prev_content.displayname` as absent. A change from a string name to a number reads `removed their display name`; a change from a number to a string reads `changed display name to <name>`; a number on both sides, or a number and no name, counts as unchanged.
- An invited room's joined member with a non-string `displayname` is stored under its user id, exactly like a member with no `displayname`. A member event whose `state_key` is not a string is ignored (the joined-room handler already does the same), so the members list only holds string ids.
- Loading `cache.json` replaces an invited member's saved name that is not a string with that member's id, so a cache written before this fix cannot make room-name derivation signal.
- No **BREAKING** changes. Well-formed events and caches behave as before.

Out of scope: `avatar_url` in member events is only compared with `equal`, never used as a string, so it is safe and stays as is. Other sender-controlled fields with the same class of bug (for example a non-string room topic) are reported separately.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `matrix-events`: a new requirement that a non-string `displayname` (current or previous) counts as absent when the membership text is chosen and built, and the Unchanged join requirement states that a display name that is absent or not a string counts as absent when the names are compared.
- `matrix-sync`: the invited rooms requirement states that a joined member uses its `displayname` only when it is a string, otherwise its id, and that member events with a non-string `state_key` are ignored.
- `session-management`: a new requirement that loading an invited room from the cache uses the member id for a saved name that is not a string.

## Impact

- `neoment-events.el`: `neoment-events-member-message` and the `m.room.member` branch of `neoment-events-handle-invited`, using the existing `neoment-events--string` helper.
- `neoment-storage.el`: `neoment-storage--invited-room-from-json` sanitizes member names.
- Tests: `test/neoment-events-test.el` (membership text, invited members and room name, cache round trip with a stale non-string name).

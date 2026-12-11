# Proposal

## Why

The "Compact room cache" requirement in `openspec/specs/session-management/spec.md` lists the fields kept in `cache.json`, but the list no longer matches what is saved. The room cache also saves `unread_activity`, `summary`, `power_levels`, `creators`, `creators_known` and `room_type`, and each invited room saves its topic, members and avatar, not only its name and alias (issue #130). A spec that undercounts the saved fields misleads anyone changing the cache format or checking backward compatibility.

## What Changes

- Rewrite the "Compact room cache" requirement so it names exactly what the room cache writes:
  - top level: `sync_token`, `rooms`, `invited_rooms`;
  - each invited room: id, name, alias, topic, members, avatar_url;
  - each joined room keeps only its last message; its `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and `prev_batch` is not saved (it is absent from the file, so a loaded room has none), instead of saying it MUST be empty.
- Add a "Compact joined room fields" requirement that lists every field of a joined room: id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages, last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, events, pending_events, typing, is_tracked. The list is kept in its own requirement because, together with the rest of the "Compact room cache" text, it exceeds the requirement length that `openspec validate --strict` allows.
- Name the unread counts (`unread_notifications`, `unread_highlights`) instead of "unread counts".
- Add scenarios that check the saved field sets.
- No change to the room cache code: the spec is brought in line with its current behavior.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `session-management`: the "Compact room cache" requirement names the top-level and invited-room fields and the values of the cleared joined-room fields, and a new "Compact joined room fields" requirement lists every field of a saved joined room.

## Impact

- `openspec/specs/session-management/spec.md` (via the delta at archive time).
- `test/neoment-events-test.el`: two ERT tests check the saved joined-room and invited-room field sets against the spec.
- No change to `neoment-storage.el` or to the `cache.json` format.

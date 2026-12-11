# Proposal

## Why

The "Compact room cache" requirement in `openspec/specs/session-management/spec.md` lists the fields kept in `cache.json`, but the list no longer matches what is saved. The room cache also saves `unread_activity`, `summary`, `power_levels`, `creators`, `creators_known` and `room_type`, and each invited room saves its topic, members and avatar, not only its name and alias (issue #130). A spec that undercounts the saved fields misleads anyone changing the cache format or checking backward compatibility.

## What Changes

- Rewrite the field list of the "Compact room cache" requirement so it names exactly the fields the room cache writes:
  - top level: `sync_token`, `rooms`, `invited_rooms`;
  - each invited room: id, name, alias, topic, members, avatar_url;
  - each joined room: id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages (last message only), last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, plus the always-empty `events`, `pending_events`, `typing` and `is_tracked` false.
- Name the unread counts (`unread_notifications`, `unread_highlights`) instead of "unread counts".
- State that `prev_batch` is not saved (it is absent from the file, so a loaded room has none), instead of saying it MUST be empty.
- Add scenarios that check the saved field sets.
- No code change: the spec is brought in line with the current behavior of the room cache.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `session-management`: the "Compact room cache" requirement lists every field the room cache actually saves.

## Impact

- `openspec/specs/session-management/spec.md` (via the delta at archive time).
- No change to `neoment-storage.el`, to the `cache.json` format, or to tests.

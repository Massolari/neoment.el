## MODIFIED Requirements

### Requirement: Compact joined room fields
Each room in the `rooms` of `cache.json` SHALL have exactly these fields: id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages, last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, receipts, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, events, pending_events, typing and is_tracked.

#### Scenario: Saved room fields
- **WHEN** a joined room is saved
- **THEN** the cached room has exactly the room fields listed in the requirement, `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and there is no `prev_batch` key

## ADDED Requirements

### Requirement: Cached member receipts
The cached room SHALL hold `receipts`, an object from thread (`main` or a root id) to an object from user id to `{event_id, ts, event_ts}`, `ts` and `event_ts` being null when unknown. The current user's receipts stored locally when sent and not yet echoed by the server SHALL NOT be saved. Loading it SHALL restore every member receipt. A cache without `receipts`, or with entries that are not well formed, SHALL load the room with those receipts missing and SHALL NOT signal an error.

#### Scenario: Receipts survive a restart
- **WHEN** a room where Bob's main receipt is on `$a` with ts 1000 is saved and loaded again
- **THEN** Bob's main receipt is on `$a` with ts 1000, and it is shown under `$a` once the room is opened and `$a` is loaded

#### Scenario: Cache from an older version
- **WHEN** `cache.json` holds a room without `receipts`
- **THEN** the room loads with no member receipts and no error

#### Scenario: Local receipt not saved
- **WHEN** the user's threaded receipt was just sent and is only stored locally, and the room is saved and loaded again
- **THEN** the loaded room has no receipt of the current user for that thread, and other members' receipts are kept

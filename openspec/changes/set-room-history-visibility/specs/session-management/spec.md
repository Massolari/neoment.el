# Spec Delta

## MODIFIED Requirements

### Requirement: Compact joined room fields
Each room in the `rooms` of `cache.json` SHALL have exactly these fields: id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages, last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, receipts, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, history_visibility, events, pending_events, typing and is_tracked.

#### Scenario: Saved room fields
- **WHEN** a joined room is saved
- **THEN** the cached room has exactly the room fields listed in the requirement, `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and there is no `prev_batch` key

## ADDED Requirements

### Requirement: Cached history visibility
Each cached room SHALL hold `history_visibility`, the room's history visibility string or `null` when unknown, and restoring the session SHALL bring it back. A cached room without the key, or with a value that is not a string, SHALL load with an unknown history visibility.

#### Scenario: History visibility survives a restart
- **WHEN** a room with history visibility `invited` is saved and the session is restored
- **THEN** the restored room's history visibility is `invited`

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `history_visibility` key
- **THEN** the restored room's history visibility is unknown

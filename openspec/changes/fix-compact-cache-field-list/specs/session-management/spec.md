# Spec Delta

## MODIFIED Requirements

### Requirement: Compact room cache
`cache.json` SHALL hold `sync_token`, `invited_rooms` and `rooms`. Each room in `invited_rooms` SHALL keep only id, name, alias, topic, members and avatar_url. Each room in `rooms` SHALL keep only the fields listed in "Compact joined room fields", with only its last message; its `events`, `pending_events` and `typing` SHALL be empty, `is_tracked` SHALL be false, and `prev_batch` SHALL NOT be saved.

#### Scenario: Room with many messages saved
- **WHEN** a tracked room with 50 loaded messages is saved
- **THEN** the cached room contains exactly one message and `is_tracked` is false

#### Scenario: Saved invited room fields
- **WHEN** an invited room is saved
- **THEN** the cached invited room has exactly the keys id, name, alias, topic, members and avatar_url

## ADDED Requirements

### Requirement: Compact joined room fields
Each room in the `rooms` of `cache.json` SHALL have exactly these fields: id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages, last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, events, pending_events, typing and is_tracked.

#### Scenario: Saved room fields
- **WHEN** a joined room is saved
- **THEN** the cached room has exactly the room fields listed in the requirement, `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and there is no `prev_batch` key

# Spec Delta

## MODIFIED Requirements

### Requirement: Compact room cache
`cache.json` SHALL hold `sync_token`, `invited_rooms` and `rooms`, each room reduced to: id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages (only the last one), last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, events, pending_events, typing and is_tracked.

#### Scenario: Room with many messages saved
- **WHEN** a tracked room with 50 loaded messages is saved
- **THEN** the cached room contains exactly one message and `is_tracked` is false

#### Scenario: Saved room fields
- **WHEN** a joined room is saved
- **THEN** the cached room has exactly the keys listed above, `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and there is no `prev_batch` key

#### Scenario: Saved invited room fields
- **WHEN** an invited room is saved
- **THEN** the cached invited room has exactly the keys id, name, alias, topic, members and avatar_url

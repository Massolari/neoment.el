# Spec Delta

## MODIFIED Requirements

### Requirement: Compact joined room fields
Each room in the `rooms` of `cache.json` SHALL have exactly the fields listed in the Saved room fields scenario: the room's identity, display, unread, receipt, summary and room state fields, and the per-session `events`, `pending_events`, `typing` and `is_tracked`.

#### Scenario: Saved room fields
- **WHEN** a joined room is saved
- **THEN** the cached room has exactly the fields id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages, last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, receipts, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, join_rules, room_version, history_visibility, guest_access, events, pending_events, typing and is_tracked; `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and there is no `prev_batch` key

## ADDED Requirements

### Requirement: Cached guest access
Each cached room SHALL hold `guest_access`, the room's guest access string or `null` when unknown, and restoring the session SHALL bring it back. A cached room without the key, or with a value that is not a string, SHALL load with an unknown guest access.

#### Scenario: Guest access survives a restart
- **WHEN** a room with guest access `can_join` is saved and the session is restored
- **THEN** the restored room's guest access is `can_join`

#### Scenario: Cache without guest access
- **WHEN** a cached room has no `guest_access` key
- **THEN** the restored room's guest access is unknown

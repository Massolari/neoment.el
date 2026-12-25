# Spec Delta

## MODIFIED Requirements

### Requirement: Compact joined room fields
Each room in the `rooms` of `cache.json` SHALL have exactly the fields listed in the Saved room fields scenario: the room's identity, display, unread, receipt, summary and room state fields, and the per-session `events`, `pending_events`, `typing` and `is_tracked`.

#### Scenario: Saved room fields
- **WHEN** a joined room is saved
- **THEN** the cached room has exactly the fields id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages, last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, receipts, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, join_rules, room_version, history_visibility, guest_access, canonical_alias, predecessor, pinned_events, encrypted, image_packs, call_members, events, pending_events, typing and is_tracked; `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and there is no `prev_batch` key

## ADDED Requirements

### Requirement: Cached call members
Each cached joined room SHALL hold `call_members`, an object from call member state key to expiry time in ms (`{}` when there are none). Restoring the session SHALL bring back the entries that have not expired. A cached room without the key, or with a value that is not an object, SHALL load with no call members. Entries whose value is not a number SHALL be dropped.

#### Scenario: Running call survives a restart
- **WHEN** a room with a call member expiring in one hour is saved and the session is restored
- **THEN** the restored room has an active call

#### Scenario: Expired entry on restore
- **WHEN** a cached room's only call member expired before the session is restored
- **THEN** the restored room has no active call

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `call_members` key
- **THEN** the restored room has no active call

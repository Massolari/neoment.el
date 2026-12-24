# Spec Delta

## MODIFIED Requirements

### Requirement: Compact joined room fields
Each room in the `rooms` of `cache.json` SHALL have exactly the fields listed in the Saved room fields scenario: the room's identity, display, unread, receipt, summary and room state fields, and the per-session `events`, `pending_events`, `typing` and `is_tracked`.

#### Scenario: Saved room fields
- **WHEN** a joined room is saved
- **THEN** the cached room has exactly the fields id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages, last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, receipts, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, join_rules, room_version, history_visibility, guest_access, canonical_alias, predecessor, pinned_events, encrypted, events, pending_events, typing and is_tracked; `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and there is no `prev_batch` key

## ADDED Requirements

### Requirement: Cached room encryption
Each cached joined room SHALL hold `encrypted`: `true` when the room is encrypted, `false` when it is known to be unencrypted, and `null` when unknown. Restoring the session SHALL bring the value back. A cached room without an `encrypted` key, or with a value that is not a boolean, SHALL load with unknown encryption.

#### Scenario: Encrypted room survives a restart
- **WHEN** an encrypted room is saved and the session is restored
- **THEN** the restored room is encrypted

#### Scenario: Unencrypted room survives a restart
- **WHEN** a room known to be unencrypted is saved and the session is restored
- **THEN** the restored room is unencrypted and previewing a link in it sends no encryption request

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `encrypted` key
- **THEN** the restored room's encryption is unknown

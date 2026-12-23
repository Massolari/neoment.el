# Spec Delta

## MODIFIED Requirements

### Requirement: Compact joined room fields
Each room in the `rooms` of `cache.json` SHALL have exactly the fields listed in the Saved room fields scenario: the room's identity, display, unread, receipt, summary and room state fields, and the per-session `events`, `pending_events`, `typing` and `is_tracked`.

#### Scenario: Saved room fields
- **WHEN** a joined room is saved
- **THEN** the cached room has exactly the fields id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages, last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, receipts, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, join_rules, room_version, history_visibility, guest_access, canonical_alias, predecessor, events, pending_events, typing and is_tracked; `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and there is no `prev_batch` key

## ADDED Requirements

### Requirement: Cached room predecessor
Each cached room SHALL hold `predecessor`: the predecessor's `room_id`, plus its `event_id` and `sender` when known, or `null` when the room has none. Restoring the session SHALL bring it back. A cached tombstone SHALL keep its sender. A cached room without a `predecessor` key SHALL load with unknown creators, so its create event is fetched again on open.

#### Scenario: Predecessor survives a restart
- **WHEN** a room with predecessor `!old:s`, event `$tomb`, sender `@admin:s` is saved and the session is restored
- **THEN** the restored room has predecessor `!old:s`, event `$tomb`, sender `@admin:s`

#### Scenario: Tombstone sender survives a restart
- **WHEN** a room tombstoned by `@admin:s` with replacement `!new:s` is saved and the session is restored
- **THEN** the restored tombstone has replacement `!new:s` and sender `@admin:s`

#### Scenario: Cache from an older version
- **WHEN** a cached room has `creators_known` true, `room_type` and `room_version`, but no `predecessor` key
- **THEN** the restored room's creators are unknown, so opening it fetches `m.room.create`

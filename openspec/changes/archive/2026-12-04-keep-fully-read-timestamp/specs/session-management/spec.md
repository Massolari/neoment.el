## MODIFIED Requirements

### Requirement: Compact room cache
`cache.json` SHALL hold `sync_token`, `invited_rooms` (each with its name and alias), and a reduced form of each room: id, name, explicit_name, aliases, tombstone, avatar_url, topic, last_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread counts, joined_member_count, unread, read_receipt, fully_read, fully_read_ts, and only the last message. `events`, `pending_events`, `typing` and `prev_batch` MUST be empty, and `is_tracked` false.

#### Scenario: Room with many messages saved
- **WHEN** a tracked room with 50 loaded messages is saved
- **THEN** the cached room contains exactly one message and `is_tracked` is false

## ADDED Requirements

### Requirement: Cached fully-read marker
The cached room SHALL hold `fully_read` and, when the timestamp of that event is known (from its loaded, pending or remembered event, else the kept timestamp), `fully_read_ts`. Loading it SHALL restore both, with the timestamp tied to the loaded `fully_read`. A cache without `fully_read_ts`, or with a null or non-numeric value, SHALL load with no kept timestamp and SHALL NOT signal an error. `fully_read_ts` without `fully_read` SHALL be ignored.

#### Scenario: Fully-read timestamp survives a restart
- **WHEN** a room whose `fully_read` is the reaction `$r` with kept timestamp 09:05 is saved and loaded again
- **THEN** the loaded room has `fully_read` `$r` and keeps 09:05 as its timestamp, so the room counts as read when its unread activity is at or before 09:05

#### Scenario: Timestamp known only from the loaded event
- **WHEN** a room whose `fully_read` is the loaded reaction `$r` sent at 09:05, with no kept timestamp, is saved and loaded again
- **THEN** the cached room has `fully_read_ts` 09:05 and the loaded room keeps it for `$r`

#### Scenario: No kept timestamp
- **WHEN** a room whose `fully_read` event's timestamp is not known is saved
- **THEN** the cached room has `fully_read` and a null `fully_read_ts`

#### Scenario: Older cache without the field
- **WHEN** a `cache.json` written before this change holds `fully_read` `$r` and no `fully_read_ts`
- **THEN** the room loads with `fully_read` `$r` and no kept timestamp

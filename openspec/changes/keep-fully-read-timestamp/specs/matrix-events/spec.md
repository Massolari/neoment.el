## MODIFIED Requirements

### Requirement: Unread rule
A room SHALL be unread when `unread` is set manually, or when it has unread activity and neither the read receipt nor `fully_read` is at or after it. A marker is at or after the unread activity when it points at the same event, or when its event is loaded with a timestamp greater than or equal to the unread activity's. An event held as pending counts as loaded. A loaded event's timestamp SHALL be taken from its own event, including for edit events. When the receipt's event is not loaded, the event timestamp recorded with the receipt SHALL be compared, else the receipt's `ts`. When the `fully_read` event is not loaded, the kept fully-read timestamp SHALL be compared. A `fully_read` event that is not loaded and has no kept timestamp SHALL NOT count.

#### Scenario: Unread with zero counts
- **WHEN** notification counts are 0 and neither the receipt nor fully_read is at or after the unread activity
- **THEN** the room is unread

#### Scenario: Marker on the same event
- **WHEN** the read receipt or fully_read points at the unread activity event
- **THEN** the room is read

#### Scenario: Receipt on a later event
- **WHEN** another client moved the user's receipt to a loaded state event newer than the unread activity
- **THEN** the room is read

#### Scenario: Receipt event not loaded
- **WHEN** the receipt points at an event that is not loaded and its `ts` is later than the unread activity's timestamp
- **THEN** the room is read

#### Scenario: Receipt on an edit event
- **WHEN** the receipt or fully_read points at a loaded edit event newer than the unread activity, whose edited message is older
- **THEN** the room is read

#### Scenario: Marker moved back, then unloaded
- **WHEN** the user moved the receipt back to a loaded event older than the unread activity, the server echoed it with a later `ts`, and the event is no longer loaded
- **THEN** the room is unread

#### Scenario: Older receipt
- **WHEN** the receipt points at a loaded event older than the unread activity and fully_read is not at or after it
- **THEN** the room is unread

#### Scenario: Fully read event not loaded
- **WHEN** fully_read points at an event that is not loaded and has no kept timestamp, and the receipt is not at or after the unread activity
- **THEN** the room is unread

#### Scenario: Fully read event is pending
- **WHEN** fully_read points at a reaction held as pending whose `origin_server_ts` is later than the unread activity's timestamp, and the receipt is not at or after the unread activity
- **THEN** the room is read

#### Scenario: Fully read event no longer loaded but its timestamp was kept
- **WHEN** fully_read points at a reaction that is no longer loaded, its kept timestamp is later than the unread activity's timestamp, and the receipt is not at or after the unread activity
- **THEN** the room is read

#### Scenario: No unread activity
- **WHEN** the room has no unread activity and `unread` is not set
- **THEN** the room is read

#### Scenario: Manually marked unread
- **WHEN** `unread` is set and the receipt is on the unread activity
- **THEN** the room is unread

## ADDED Requirements

### Requirement: Kept fully-read timestamp
A room SHALL keep the `origin_server_ts` of its `fully_read` event, tied to that event id, once the event is known. It SHALL be recorded when `fully_read` is set and the event is loaded or pending, and when the event arrives later in any timeline, history page, state block or released pending event. Setting `fully_read` to another id SHALL drop the kept timestamp. It SHALL survive closing the room buffer. A non-numeric `origin_server_ts` SHALL NOT be kept.

#### Scenario: Recorded when the marker moves to a loaded event
- **WHEN** `fully_read` is set to `$r`, a loaded reaction sent at 09:05
- **THEN** the room keeps 09:05 as the timestamp of `$r`

#### Scenario: Recorded when the marker moves to a pending event
- **WHEN** a reaction `$r` sent at 09:05 is held as pending and `fully_read` is then set to `$r`
- **THEN** the room keeps 09:05 as the timestamp of `$r`

#### Scenario: Recorded when the event arrives after the marker
- **WHEN** a sync sets `fully_read` to `$r` in its account data and `$r`, sent at 09:05, arrives in the same sync's timeline
- **THEN** the room keeps 09:05 as the timestamp of `$r`, also when the room is not tracked

#### Scenario: Marker moves to an unknown event
- **WHEN** the room keeps a timestamp for `$r` and `fully_read` is set to `$x`, which is neither loaded nor pending
- **THEN** the room keeps no fully-read timestamp

#### Scenario: Marker set from the read receipt
- **WHEN** `fully_read` is unset and is taken from a receipt on `$e` that records the event timestamp 09:05
- **THEN** the room keeps 09:05 as the timestamp of `$e`

#### Scenario: Survives closing the buffer
- **WHEN** the room keeps a timestamp for `$r` and its last buffer is closed
- **THEN** the room still keeps that timestamp for `$r`

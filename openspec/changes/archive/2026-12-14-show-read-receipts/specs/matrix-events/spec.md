## MODIFIED Requirements

### Requirement: Read receipts
The room's read receipt, used for the current user's unread state, SHALL only take receipts from the current user on the main thread (`thread_id` missing or `"main"`), keeping the one with the highest `ts`. A local receipt SHALL always be replaced by one from the server. A receipt without `ts` SHALL move to its event and keep the previous ts. If `fully_read` is unset, it SHALL be set to the receipt's event. Member receipts (see Member read receipts) SHALL NOT change it.

#### Scenario: Thread receipt ignored
- **WHEN** a receipt has `thread_id` `$root`
- **THEN** the room's read receipt does not change

#### Scenario: Server replaces local receipt
- **WHEN** a local receipt with ts 2000 exists and a server receipt with ts 1000 arrives
- **THEN** the server receipt is kept

#### Scenario: Another member's receipt
- **WHEN** a receipt from `@bob:s` on the main thread arrives
- **THEN** the room's read receipt and unread state do not change

## ADDED Requirements

### Requirement: Member read receipts
`m.receipt` SHALL keep, for each room, the latest receipt of every user (the current user included) per thread: `main` for a missing `thread_id` or `"main"`, else the `thread_id`. Both `m.read` and `m.read.private` SHALL count; other receipt types SHALL be ignored. Each receipt SHALL hold its event id, its `ts`, and the event's timestamp when known. Receipts SHALL be merged into the ones kept, never replace the whole set.

#### Scenario: Merge
- **WHEN** a room keeps receipts for `@bob:s` and `@carol:s` and a sync carries only a receipt for `@bob:s`
- **THEN** `@carol:s`'s receipt is still kept and `@bob:s`'s is updated

#### Scenario: Thread receipt kept apart
- **WHEN** `@bob:s` has a main receipt on `$a` and a receipt with `thread_id` `$root` on `$r1` arrives
- **THEN** `@bob:s` has a main receipt on `$a` and a `$root` receipt on `$r1`

#### Scenario: Private receipt accepted
- **WHEN** the current user's `m.read.private` receipt with `thread_id` `$root` arrives
- **THEN** the current user's `$root` receipt is kept

#### Scenario: Receipt on an event not loaded
- **WHEN** `@bob:s`'s receipt points at an event the room has not loaded
- **THEN** the receipt is kept with no event timestamp

### Requirement: Member receipts move forward only
A member receipt SHALL replace the kept receipt of the same user and thread only when its `ts` is greater, or when either has no `ts`. An older or equal `ts` SHALL be ignored. Within one `m.receipt` event, the receipt with the greatest `ts` for a user and thread SHALL win.

#### Scenario: Newer receipt
- **WHEN** `@bob:s`'s main receipt has ts 1000 and one with ts 2000 on a later event arrives
- **THEN** `@bob:s`'s main receipt moves to the later event

#### Scenario: Older receipt ignored
- **WHEN** `@bob:s`'s main receipt has ts 2000 and one with ts 1000 arrives
- **THEN** `@bob:s`'s main receipt does not change

## ADDED Requirements

### Requirement: Read receipt type
Automatic read marking (see Automatic read marking) SHALL send, in place of `m.read`, the receipt chosen by `neoment-read-receipt-type`: `m.read` for `public` (the default) and `m.read.private` for `private`. `m.fully_read` SHALL be sent as before.

#### Scenario: Public by default
- **WHEN** `neoment-read-receipt-type` is not customised and the user switches to the buffer of an unread room
- **THEN** the read markers request holds `m.read` and `m.fully_read`

#### Scenario: Private receipts
- **WHEN** `neoment-read-receipt-type` is `private` and the user switches to the buffer of an unread room
- **THEN** the read markers request holds `m.read.private` and `m.fully_read`, and no `m.read`

### Requirement: Read receipt line
When `neoment-show-read-receipts` is non-nil, a message SHALL be followed, after its reaction and thread lines, by one right-aligned line `Read by <names>` in the comment face, naming the members whose receipt is placed on it (see Read receipt placement), newest receipt first. The current user SHALL never be named. Past 3 names the line SHALL show the first 3 and end with ` +<n>`. The line is decoration and belongs to its message.

#### Scenario: Two readers
- **WHEN** Bob's main receipt (ts 2000) and Carol's (ts 1000) are on Alice's `hi`
- **THEN** a line `Read by Bob, Carol` follows `hi`

#### Scenario: Truncated
- **WHEN** five other members' receipts are on the same message
- **THEN** the line names three of them and ends with `+2`

#### Scenario: Own receipt left out
- **WHEN** only the current user's receipt is on a message
- **THEN** no receipt line follows it

#### Scenario: Reader moves on
- **WHEN** Bob's receipt is on `hi` and a sync moves it to the later `bye`
- **THEN** after the re-render, Bob is named under `bye` and no longer under `hi`

#### Scenario: Display turned off
- **WHEN** `neoment-show-read-receipts` is nil
- **THEN** no receipt line is shown, and receipts are still tracked

### Requirement: Read receipt placement
A receipt SHALL be placed on the shown message whose effective (original) id is its event. Otherwise, when the timestamp of its event is known (recorded with the receipt, loaded or pending), it SHALL be placed on the last shown message at or before that timestamp; for an edit event that is the edit's own timestamp, not that of the edited message. Otherwise, or when no shown message is that old, it SHALL not be shown, and SHALL be shown once its event is loaded.

#### Scenario: Receipt on a reaction
- **WHEN** Bob's receipt is on a loaded reaction sent after `hi` and before `bye`
- **THEN** Bob is named under `hi`

#### Scenario: Receipt on an edit
- **WHEN** `hi` (ts 1000) and `bye` (ts 2000) are shown, `hi` was edited by `$edit` sent at ts 3000, and Bob's receipt is on `$edit`
- **THEN** Bob is named under `bye`, not under `hi`

#### Scenario: Receipt on an event loaded later
- **WHEN** Bob's receipt is on an event not loaded yet, and older history holding that event is then loaded
- **THEN** Bob is named under that message, or under the nearest earlier shown message

### Requirement: Thread receipts in buffers
The room buffer SHALL only show main receipts. A thread buffer SHALL only show receipts whose thread is its root; an unthreaded receipt (no `thread_id`) SHALL be shown in the room buffer only, even when its event is a thread reply.

#### Scenario: Thread receipt not in the room buffer
- **WHEN** Bob's only receipt has `thread_id` `$root` on a thread reply
- **THEN** the room buffer shows no receipt line for Bob, and the `$root` thread buffer names Bob under that reply

### Requirement: Threaded receipts from thread buffers
When a thread buffer is entered, and after each update while it is visible and selected, the client SHALL send the receipt chosen by `neoment-read-receipt-type` for the newest reply of the thread with `POST /rooms/<r>/receipt/<type>/<event>` and body `{"thread_id": "<root>"}`, unless the current user's receipt for that thread is already on it. The room's read receipt, `fully_read` and unread state SHALL NOT change.

#### Scenario: Read a thread
- **WHEN** the user opens the thread `$root` whose newest reply is `$r2`, and their thread receipt is on `$r1`
- **THEN** `POST /rooms/<r>/receipt/m.read/$r2` is sent with `{"thread_id":"$root"}`

#### Scenario: Already read
- **WHEN** the thread buffer re-renders and the user's `$root` receipt is already on the newest reply
- **THEN** no receipt is sent

#### Scenario: Thread without replies
- **WHEN** the thread buffer shows only the root
- **THEN** no receipt is sent

### Requirement: Automatic thread receipts respect the user's marker
The automatic thread receipt SHALL NOT be sent when the current user's receipt for the thread was set after the newest reply was sent, so a receipt moved back with `m` stays until a newer reply arrives. The newest reply SHALL be found with the thread root excluded by its id, whether or not the root is loaded.

#### Scenario: Receipt moved back with m
- **WHEN** the user pressed `m` on `$r1` in the `$root` thread buffer whose newest reply is `$r2`, and the server's echo of that receipt or another member's receipt re-renders the buffer
- **THEN** no receipt is sent, and once a reply `$r3` sent after that arrives, a receipt for `$r3` is sent

#### Scenario: Thread root not loaded
- **WHEN** the `$root` thread buffer shows only the reply `$r1`, its root not being loaded
- **THEN** a receipt for `$r1` is sent

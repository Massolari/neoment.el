# Spec Delta

## ADDED Requirements

### Requirement: Automatic read marking respects the user's marker
Pressing `m` in a room buffer SHALL record an in-memory, unpersisted hold at the timestamp of the room's newest unread activity. Automatic read marking of the room buffer SHALL NOT send read markers while that activity's timestamp is at or before the hold; once it is later, the hold SHALL be cleared and read markers sent as usual. Only `m` SHALL create a hold. Clearing the marked unread flag SHALL still happen while held.

#### Scenario: Marker moved back with m
- **WHEN** the room buffer showing `$1` and `$2` (from another user) is selected, the user presses `m` on `$1`, and the server's echo of that receipt or another member's receipt re-renders the buffer
- **THEN** no read markers request is sent after the one for `$1`, and the "New messages" marker stays after `$1`

#### Scenario: Newer message arrives
- **WHEN** the user pressed `m` on `$1` and then a message `$3` from another user, sent after `$2`, arrives while the buffer is selected
- **THEN** read markers are sent with `m.fully_read` and the configured receipt on the last activity, and the hold is cleared

#### Scenario: Re-entering the buffer
- **WHEN** the user pressed `m` on `$1`, switched to another buffer, and switches back with no newer message from another user
- **THEN** no read markers request is sent

#### Scenario: Message racing an automatic receipt
- **WHEN** the selected room buffer was automatically marked read up to `$2`, and a message `$3` from another user, whose timestamp is earlier than that receipt's `ts`, arrives in a later sync
- **THEN** read markers are sent for `$3`

#### Scenario: No hold
- **WHEN** the room is unread and the user has not pressed `m` in it during this session
- **THEN** read markers are sent for the last activity as before

#### Scenario: Marked unread flag while held
- **WHEN** the user pressed `m` on `$1`, the room is then flagged as marked unread, and the user enters the room buffer with no newer message
- **THEN** the marked unread flag is cleared and no read markers request is sent

### Requirement: Explicit reads clear the room's marker hold
Marking the room as read with `r` in the room list, and sending a message in it, SHALL clear the room's hold set by `m`.

#### Scenario: Explicit read clears the hold
- **WHEN** the user pressed `m` on `$1`, then marks the room read with `r` in the room list or sends a message in it
- **THEN** the hold is cleared

## MODIFIED Requirements

### Requirement: Automatic thread receipts respect the user's marker
Pressing `m` on a reply in a thread buffer SHALL record an in-memory, unpersisted hold for that thread at the timestamp of its newest reply. The automatic thread receipt SHALL NOT be sent while the newest reply's timestamp is at or before the hold; once it is later, the hold SHALL be cleared and the receipt sent as usual. Only `m` SHALL create a hold. The newest reply SHALL be found with the thread root excluded by its id, whether or not the root is loaded.

#### Scenario: Receipt moved back with m
- **WHEN** the user pressed `m` on `$r1` in the `$root` thread buffer whose newest reply is `$r2`, and the server's echo of that receipt or another member's receipt re-renders the buffer
- **THEN** no receipt is sent, and once a reply `$r3` sent after `$r2` arrives, a receipt for `$r3` is sent

#### Scenario: Reply racing an automatic receipt
- **WHEN** the selected `$root` thread buffer automatically sent a receipt for `$r2`, and a reply `$r3`, whose timestamp is earlier than that receipt's `ts`, arrives in a later sync
- **THEN** a receipt for `$r3` is sent

#### Scenario: Thread root not loaded
- **WHEN** the `$root` thread buffer shows only the reply `$r1`, its root not being loaded
- **THEN** a receipt for `$r1` is sent

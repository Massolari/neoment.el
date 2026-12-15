# Spec Delta

## ADDED Requirements

### Requirement: Set read marker failure
When the request sent by `m` fails, in a room or a thread buffer, the client SHALL show `Failed to set the read marker: <e>` and remove the read marker hold `m` recorded.

#### Scenario: Setting the read marker fails
- **WHEN** the user presses `m` on `$1` in a room buffer and the read markers request fails with `M_FORBIDDEN`
- **THEN** `Failed to set the read marker: M_FORBIDDEN` is shown and no hold is kept, so the next automatic read marking sends read markers

#### Scenario: Setting a thread read marker fails
- **WHEN** the user presses `m` on `$r1` in the `$root` thread buffer and the receipt request fails with `M_FORBIDDEN`
- **THEN** `Failed to set the read marker: M_FORBIDDEN` is shown and no hold is kept for `$root`

## MODIFIED Requirements

### Requirement: Set read marker
In a room buffer, `m` SHALL send `fully_read` and the receipt chosen by `neoment-read-receipt-type` (`m.read` or `m.read.private`) for the message under the cursor and re-render, moving the "New messages" marker. In a thread buffer, `m` SHALL instead send that receipt type as a threaded receipt (`thread_id` = root) for the reply under the cursor and re-render, leaving the room's read receipt, `fully_read` and unread state unchanged. `m` SHALL also record a read marker hold (see room-timeline).

#### Scenario: Move marker back
- **WHEN** the user presses `m` on an older message
- **THEN** the "New messages" marker appears after that message, and stays there on later re-renders until a newer message arrives

#### Scenario: Private receipt
- **WHEN** `neoment-read-receipt-type` is `private` and the user presses `m` on a message
- **THEN** `m.read.private` and `m.fully_read` are sent for it, and no `m.read`

#### Scenario: Read marker in a thread buffer
- **WHEN** the user presses `m` on the reply `$r1` in the `$root` thread buffer
- **THEN** `POST /rooms/<r>/receipt/m.read/$r1` is sent with `{"thread_id":"$root"}`, no read markers request is sent, and the room's read receipt, `fully_read` and unread state are unchanged

#### Scenario: Read marker on the thread root
- **WHEN** the user presses `m` on the root message in the `$root` thread buffer
- **THEN** no request is sent and `The thread root belongs to the room timeline` is shown

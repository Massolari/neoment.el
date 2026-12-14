## MODIFIED Requirements

### Requirement: Room mode message keys
`neoment-room-mode` SHALL bind:
- `RET` compose, `r` reply, `e` edit, `t` thread
- `n`/`p` next/previous message
- `a`/`A` react (emoji/text), `d` redact, `w` forward
- `R` go to replied message, `m` set read marker, `V` show event
- `W` show who read the message

Each of these keys SHALL call a named interactive command.

#### Scenario: Remap
- **WHEN** the user binds another key to `neoment-room-reply` in `neoment-room-mode-map`
- **THEN** that key starts a reply

### Requirement: Set read marker
In a room buffer, `m` SHALL send `fully_read` and the receipt chosen by `neoment-read-receipt-type` (`m.read` or `m.read.private`) for the message under the cursor and re-render, moving the "New messages" marker. In a thread buffer, `m` SHALL instead send that receipt type as a threaded receipt (`thread_id` = root) for the reply under the cursor and re-render, leaving the room's read receipt, `fully_read` and unread state unchanged.

#### Scenario: Move marker back
- **WHEN** the user presses `m` on an older message
- **THEN** the "New messages" marker appears after that message

#### Scenario: Private receipt
- **WHEN** `neoment-read-receipt-type` is `private` and the user presses `m` on a message
- **THEN** `m.read.private` and `m.fully_read` are sent for it, and no `m.read`

#### Scenario: Read marker in a thread buffer
- **WHEN** the user presses `m` on the reply `$r1` in the `$root` thread buffer
- **THEN** `POST /rooms/<r>/receipt/m.read/$r1` is sent with `{"thread_id":"$root"}`, no read markers request is sent, and the room's read receipt, `fully_read` and unread state are unchanged

#### Scenario: Read marker on the thread root
- **WHEN** the user presses `m` on the root message in the `$root` thread buffer
- **THEN** no request is sent and `The thread root belongs to the room timeline` is shown

## ADDED Requirements

### Requirement: Show who read a message
`W` SHALL list, for the message under the cursor, the other members whose receipt in the buffer's thread is at or after it (see Read receipt placement), newest receipt first, each with their name, user id and the local date and time of their receipt, in a read-only `*neoment-read-receipts*` buffer that `q` closes. It SHALL work whether or not receipt lines are shown. With no such member it SHALL show `Nobody else has read this message yet`.

#### Scenario: Readers listed
- **WHEN** the cursor is on `hi`, Bob's receipt is on `hi` (read at 10:32) and Carol's on the later `bye`
- **THEN** a buffer lists Carol and Bob, Bob with the time 10:32

#### Scenario: Nobody has read it
- **WHEN** the cursor is on the newest message and no other member's receipt is on it
- **THEN** `Nobody else has read this message yet` is shown

#### Scenario: From the menu
- **WHEN** the user presses `M W` on a message
- **THEN** the same command as `W` runs

#### Scenario: No message
- **WHEN** the user presses `W` on a date separator line
- **THEN** `No message under the cursor` is shown

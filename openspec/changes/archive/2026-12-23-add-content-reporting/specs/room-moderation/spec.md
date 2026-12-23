## ADDED Requirements

### Requirement: Report requests
Reporting SHALL send `POST /rooms/<r>/report/<event>` for a message, `POST /rooms/<r>/report` for a room and `POST /users/<user>/report` for a user, each path segment percent-encoded. The body SHALL be `{"reason": <reason>}`, the reason sent as typed, without markdown conversion. An event report with an empty reason SHALL be sent as `{}`. The deprecated `score` field SHALL never be sent.

#### Scenario: Event report with a reason
- **WHEN** the user reports the event `$e:s` in `!r:s` with the reason `spam`
- **THEN** `POST /rooms/%21r%3As/report/%24e%3As` is sent with `{"reason": "spam"}`

#### Scenario: Event report without a reason
- **WHEN** the user reports the event `$e:s` in `!r:s` and leaves the reason empty
- **THEN** the body is `{}`, with no `reason` key

#### Scenario: User report path
- **WHEN** the user reports `@b:s` with the reason `harassment`
- **THEN** `POST /users/%40b%3As/report` is sent with `{"reason": "harassment"}`

#### Scenario: Reason with markup
- **WHEN** the user reports a room with the reason `**spam** links`
- **THEN** the reason sent is `**spam** links`

### Requirement: Report a room
Reporting a room SHALL ask `Report <room> to your homeserver admins? ` with `y-or-n-p`, then read `Reason for reporting <room>: `, then send the room report. Answering no or quitting a prompt SHALL send nothing. It is reached from the room command menu's report menu.

#### Scenario: Report a room
- **WHEN** the user reports `Dev`, answers `y` and enters `spam room`
- **THEN** `POST /rooms/<r>/report` is sent with `{"reason": "spam room"}`

#### Scenario: Decline
- **WHEN** the user reports `Dev` and answers `n`
- **THEN** no reason is asked and no request is sent

### Requirement: Report a user
Reporting a user SHALL ask `Report <member> to your homeserver admins? ` with `y-or-n-p`, then read `Reason for reporting <member>: `, then send the user report. From the room buffer the target SHALL be the sender of the message under the cursor; with a prefix argument, or without a message there, a member of the room is read with `completing-read` (`Report member: `), other than the user.

#### Scenario: Report the sender at point
- **WHEN** the user runs the user report on a message from `@b:s`, whose name in `Dev` is `Bob`, and answers `y` and enters `abuse`
- **THEN** the question was `Report Bob (@b:s) to your homeserver admins? ` and a user report for `@b:s` is sent with `{"reason": "abuse"}`

#### Scenario: Prefix argument
- **WHEN** the user runs the user report with `C-u` on a message from `@b:s`
- **THEN** a member is read with `completing-read` instead of using `@b:s`

#### Scenario: No message under the cursor
- **WHEN** the user runs the user report on a date separator line
- **THEN** a member is read with `completing-read` and the report targets the chosen member

### Requirement: Own account is not reported
Reporting a user SHALL refuse the user's own id with `You cannot report yourself`, before any question, and send nothing.

#### Scenario: Report own message's sender
- **WHEN** the user runs the user report on their own message
- **THEN** `You cannot report yourself` is shown and nothing is asked

### Requirement: Room and user reports need a reason
Reporting a room or a user SHALL keep reading the reason until it is not blank, prompting `A reason is required. Reason for reporting <target>: ` after a blank answer. `C-g` SHALL cancel and send nothing.

#### Scenario: Blank reason
- **WHEN** the user reports `Dev`, answers `y`, enters spaces only, then `spam`
- **THEN** the reason was asked twice, the second time with `A reason is required. `, and the report is sent with `spam`

#### Scenario: Quit after a blank reason
- **WHEN** the user reports `@b:s`, answers `y`, enters an empty reason, then presses `C-g`
- **THEN** no request is sent

### Requirement: Report result
On success a report SHALL show `Reported <what> to your homeserver admins`, where `<what>` is `the message`, the room name or the member, and claim nothing more, since a server may accept a report it ignores. Other errors SHALL show `Failed to report <what>: <error>`.

#### Scenario: Message report sent
- **WHEN** an event report succeeds
- **THEN** `Reported the message to your homeserver admins` is shown

#### Scenario: User report sent
- **WHEN** the report of `Bob (@b:s)` succeeds
- **THEN** `Reported Bob (@b:s) to your homeserver admins` is shown

#### Scenario: Rate limited
- **WHEN** the report of `Dev` fails with `M_LIMIT_EXCEEDED` and `Too many requests`
- **THEN** `Failed to report Dev: Too many requests` is shown as an error

### Requirement: Unsupported report endpoints
When a room or user report fails with `M_UNRECOGNIZED`, or with a 404 or 405 status without an error code, it SHALL show `Your homeserver does not support reporting rooms` or `Your homeserver does not support reporting users`. The supported endpoints are not checked ahead of time.

#### Scenario: Old homeserver
- **WHEN** the report of `Dev` fails with status 404 and `M_UNRECOGNIZED`
- **THEN** `Your homeserver does not support reporting rooms` is shown as an error

#### Scenario: Bare 405
- **WHEN** the report of `@b:s` fails with status 405 and no error code
- **THEN** `Your homeserver does not support reporting users` is shown as an error

#### Scenario: Unknown user
- **WHEN** the report of `@b:s` fails with status 404 and `M_NOT_FOUND`
- **THEN** `Failed to report @b:s: <server message>` is shown, not the unsupported message

### Requirement: Message not found on report
When an event report fails with `M_NOT_FOUND`, it SHALL show `The server could not find this message`.

#### Scenario: Event the server cannot see
- **WHEN** an event report fails with status 404 and `M_NOT_FOUND`
- **THEN** `The server could not find this message` is shown as an error

### Requirement: Reporting needs no power level
Reporting a message, a room or a user SHALL not check any power level, but reporting a room or a user SHALL refuse with `Only available in joined rooms` when the room is not a joined room.

#### Scenario: Regular member reports
- **WHEN** the user at level 0 in a room where kick and ban need 50 reports `@b:s`
- **THEN** the report question is asked

#### Scenario: Room info of an invite
- **WHEN** the user picks `Report` for a member in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

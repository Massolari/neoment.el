# room-membership Specification

## Purpose

Lets the user change which rooms they belong to: join a room by id or alias, start or reuse a direct message, accept or reject invites, and leave rooms. Leaving and removal are handled consistently.

## Requirements

### Requirement: Join command requires login
`neoment-join` SHALL show `Not logged in` and do nothing when there is no active session.

#### Scenario: Join while logged out
- **WHEN** the user runs `neoment-join` without a session
- **THEN** `Not logged in` is shown

### Requirement: Join a direct message
When the target starts with `@`, `neoment-join` SHALL open an existing DM if one exists: a room with exactly 2 members, the user and the target. It shows `Opening existing DM with <u>`. Otherwise it SHALL show `Creating DM with <u>...` and `POST /createRoom` with `{invite:[user], is_direct:true, preset:"trusted_private_chat"}`, then show `Created DM with <u>` and open the room.

#### Scenario: Existing DM
- **WHEN** the user joins `@bob:s` and a 2-member room with the user and Bob exists
- **THEN** that room opens and no room is created

### Requirement: Join a room or alias
For a `!id` the user is already in, or an alias already known locally, the client SHALL show `Room <x> already joined. Opening...` and open it. Otherwise it SHALL `POST /join/<url-encoded id or alias>?via=<hs>&via=matrix.org[&via=...]`, show `Successfully joined room <x>` or `Failed to join room <x>: <e>`, and open the room on success.

#### Scenario: Join new alias
- **WHEN** the user joins `#emacs:matrix.org`, which is not known locally
- **THEN** a join request is sent with `via` parameters, and on success the room opens

### Requirement: Invite response
Activating an invited room in the room list SHALL ask `You have been invited to join the room: <name>` with Join/Reject/Cancel. Join SHALL join and open the room. Reject SHALL leave the room and show `Left room: <name>`.

#### Scenario: Reject invite
- **WHEN** the user picks Reject
- **THEN** `POST /rooms/<r>/leave` is sent and `Left room: <name>` is shown

### Requirement: Leave room
`neoment-room-leave` SHALL ask `Are you sure you want to leave the room <name>?` (default No). On success it SHALL show `Left room <name>`, kill every live room and thread buffer of the room (not only the buffer the command was run from) and refresh the room list. A "Not a known room" error SHALL remove the room locally, show `Removed room <name> from list` and kill every live room and thread buffer of the room. `M_FORBIDDEN` SHALL count as success.

#### Scenario: Server already removed user
- **WHEN** the leave request fails with `M_FORBIDDEN`
- **THEN** it is treated as a successful leave

#### Scenario: Leaving from the main buffer closes its threads
- **WHEN** the room buffer and one of its thread buffers are open and the user leaves the room from the room buffer
- **THEN** both the room buffer and the thread buffer are killed

#### Scenario: Leaving from a thread buffer closes the main buffer
- **WHEN** the room buffer and one of its thread buffers are open and the user leaves the room from the thread buffer
- **THEN** both the thread buffer and the room buffer are killed

#### Scenario: Unknown room closes all its buffers
- **WHEN** the leave request fails with "Not a known room" while the room buffer and a thread buffer are open
- **THEN** the room is removed locally and both buffers are killed

#### Scenario: Other rooms are untouched
- **WHEN** the user leaves a room while a buffer of a different room is open
- **THEN** the other room's buffer stays live

### Requirement: History never removes rooms
The user's own leave events that arrive through history pagination MUST NOT remove the room or open a dialog. They only appear as membership lines in the timeline.

#### Scenario: Old self-leave in history
- **WHEN** paginating history returns the user's own leave from last year
- **THEN** the room stays in the list and a membership line is shown

### Requirement: Knock command
`neoment-knock` SHALL ask `Room id or alias: ` and then `Reason (optional): `. Without an active session it SHALL show `Not logged in` and send nothing. When the user is already a member of the room, found as `neoment-join` finds it, it SHALL show `Room <x> already joined. Opening...` and open the room without knocking. Otherwise, unless a knock target check rejects the target, it SHALL send the knock request.

#### Scenario: Knock while logged out
- **WHEN** the user runs `neoment-knock` without a session
- **THEN** `Not logged in` is shown and no request is sent

#### Scenario: Knock on a joined room
- **WHEN** the user knocks on `#dev:s`, an alias of a room the user is a member of
- **THEN** `Room #dev:s already joined. Opening...` is shown, the room opens and no knock request is sent

### Requirement: Knock target checks
`neoment-knock` SHALL send nothing and show: the error `Enter a room id or alias to knock on` for an empty target; the error `Cannot knock on the user <x>; enter a room id or alias` for a target starting with `@`; and `You are already invited to <x>; accept the invite instead of knocking` for the id of a room the user is invited to.

#### Scenario: Knock without a target
- **WHEN** the user runs `neoment-knock` with an empty room id or alias
- **THEN** the error `Enter a room id or alias to knock on` is shown and no request is sent

#### Scenario: Knock on a user id
- **WHEN** the user knocks on `@bob:s`
- **THEN** the error `Cannot knock on the user @bob:s; enter a room id or alias` is shown and no request is sent

#### Scenario: Knock on an invited room
- **WHEN** the user knocks on `!inv:s`, a room the user is invited to
- **THEN** `You are already invited to !inv:s; accept the invite instead of knocking` is shown and no request is sent

### Requirement: Knock request
A knock SHALL `POST /_matrix/client/v3/knock/<url-encoded id or alias>` with the same `via` parameters as a join (`via=<hs>&via=matrix.org[&via=...]`). The body SHALL be `{"reason": <reason>}` when the reason is not empty, and `{}` when it is empty.

#### Scenario: Knock with a reason
- **WHEN** the user knocks on `#club:example.org` with reason `Hi, I'm Ann`
- **THEN** `POST /_matrix/client/v3/knock/%23club%3Aexample.org` is sent with `via` `<hs>` and `matrix.org` and body `{"reason": "Hi, I'm Ann"}`

#### Scenario: Knock without a reason
- **WHEN** the user knocks on `!r:example.org` and leaves the reason empty
- **THEN** the knock request is sent with an empty JSON object as body

### Requirement: Knock result
On success the client SHALL add the returned room id to the knocked rooms, keeping the name of an entry already recorded (for example by sync), and show `Knocked on <x>; you'll be invited once a member accepts`. On failure it SHALL show the error `Failed to knock on room <x>: <e>`, where `<e>` is the server's error text, and the knocked rooms SHALL not change.

#### Scenario: Knock accepted by the server
- **WHEN** the knock on `#club:s` succeeds with room id `!club:s`
- **THEN** `!club:s` is a knocked room and `Knocked on #club:s; you'll be invited once a member accepts` is shown

#### Scenario: Sync recorded the knock first
- **WHEN** sync already recorded `!club:s` as knocked with name `Club` and the knock on `#club:s` then succeeds
- **THEN** `!club:s` stays knocked with name `Club`

#### Scenario: Knock refused
- **WHEN** the knock on `#club:s` fails with `M_FORBIDDEN` and error `You are banned from the room`
- **THEN** the error `Failed to knock on room #club:s: You are banned from the room` is shown and `#club:s` is not a knocked room

### Requirement: Join reads the join rule after a forbidden join
When a join of a room id or alias fails with `M_FORBIDDEN`, `neoment-join` SHALL request the room summary (`GET /_matrix/client/v1/room_summary/<url-encoded id or alias>` with the join's `via`) to read its `join_rule`. A join that fails with any other error SHALL NOT request the summary.

#### Scenario: Summary requested
- **WHEN** the join of `#club:s` fails with `M_FORBIDDEN`
- **THEN** a summary request for `#club:s` is sent with the join's `via` parameters

### Requirement: Join offers a knock
Unless the summary's membership decides otherwise, when the summary's `join_rule` is `knock` or `knock_restricted`, `neoment-join` SHALL ask `This room requires knocking. Knock? ` and, on yes, ask `Reason (optional): ` and knock as `neoment-knock` does. On no, a failed summary, another join rule, or another join error, it SHALL show `Failed to join room <x>: <e>` with the join's error.

#### Scenario: Join a knock room and knock
- **WHEN** the user joins `#club:s`, the join fails with `M_FORBIDDEN`, the summary has `join_rule` `knock`, and the user answers yes with an empty reason
- **THEN** a knock request for `#club:s` is sent and no join failure is shown

#### Scenario: Decline the knock
- **WHEN** the join of a knock room fails with `M_FORBIDDEN` and the user answers no
- **THEN** no knock is sent and `Failed to join room <x>: <e>` is shown

#### Scenario: Forbidden join of an invite-only room
- **WHEN** the join fails with `M_FORBIDDEN` and the summary has `join_rule` `invite`
- **THEN** no question is asked and `Failed to join room <x>: <e>` is shown

#### Scenario: Summary unavailable
- **WHEN** the join fails with `M_FORBIDDEN` and the summary request fails
- **THEN** no question is asked and `Failed to join room <x>: <e>` is shown with the join's error

#### Scenario: Other join errors do not ask for the summary
- **WHEN** the join fails with an error other than `M_FORBIDDEN`
- **THEN** no summary request is sent and `Failed to join room <x>: <e>` is shown

### Requirement: Knock question from the command loop
`neoment-join` SHALL ask the knock question from the command loop, deferred, not from the HTTP callback. When the question cannot be asked (for example, a minibuffer is already active) or the user quits it, it SHALL show `Failed to join room <x>: <e> (run M-x neoment-knock to knock)` with the join's error.

#### Scenario: Question deferred
- **WHEN** the join of a knock room fails with `M_FORBIDDEN`
- **THEN** nothing is asked from the HTTP callback, and the question is asked when the deferred function runs

#### Scenario: The question cannot be asked
- **WHEN** the join of a knock room fails with `M_FORBIDDEN` and asking the question signals an error or the user quits
- **THEN** no knock is sent and `Failed to join room <x>: <e> (run M-x neoment-knock to knock)` is shown

### Requirement: Join reads the membership in the summary
After a forbidden join, when the summary's `membership` is `ban`, `neoment-join` SHALL show `Failed to join room <x>: <e>` with the join's error and ask nothing. When the summary's `membership` is `knock`, or its `room_id` is already a knocked room, it SHALL show `You already knocked on <x>; waiting for a member to accept` and ask nothing.

#### Scenario: Banned from a knock room
- **WHEN** the join fails with `M_FORBIDDEN` and the summary has `join_rule` `knock` and `membership` `ban`
- **THEN** no question is asked and `Failed to join room <x>: <e>` is shown

#### Scenario: Already knocked
- **WHEN** the join of `#club:s` fails with `M_FORBIDDEN` and the summary has `membership` `knock`
- **THEN** no question is asked and `You already knocked on #club:s; waiting for a member to accept` is shown

### Requirement: Restricted knock rooms are joined first
For a `knock_restricted` room, `neoment-join` SHALL try a normal join first, so a user who belongs to one of the allowed rooms joins directly. The knock SHALL be offered only when that join fails with `M_FORBIDDEN`. `neoment-knock` SHALL always knock, without trying a join.

#### Scenario: Member of an allowed room
- **WHEN** the user joins a `knock_restricted` room and the join succeeds
- **THEN** `Successfully joined room <x>` is shown, the room opens and no knock is offered

#### Scenario: Not a member of an allowed room
- **WHEN** the user joins a `knock_restricted` room, the join fails with `M_FORBIDDEN` and the summary has `join_rule` `knock_restricted`
- **THEN** `This room requires knocking. Knock? ` is asked

### Requirement: Knock entry points
`neoment-knock` SHALL be reachable from the `neoment-command` subcommand `knock` and from the key `k`, labelled `Knock on a room`, in the Rooms column of the Neoment menu.

#### Scenario: Subcommand
- **WHEN** the user picks `knock` in `neoment-command`
- **THEN** `neoment-knock` runs

#### Scenario: Menu key
- **WHEN** the user opens the Neoment menu and presses `k`
- **THEN** `neoment-knock` runs

### Requirement: Direct message creation shares the create room request
Creating a direct message SHALL go through the shared create room request (see room-creation), with the same body as before. An answer without a room id SHALL show `Failed to create DM: No room id in the answer` and open nothing.

#### Scenario: New DM
- **WHEN** the user joins `@bob:s`, no DM with Bob exists, and the server answers `{"room_id": "!dm:s"}`
- **THEN** `POST /_matrix/client/v3/createRoom` is sent with `{"invite":["@bob:s"],"is_direct":true,"preset":"trusted_private_chat"}`, `Created DM with @bob:s` is shown and `!dm:s` opens

#### Scenario: DM answer without a room id
- **WHEN** the user joins `@bob:s`, no DM with Bob exists, and the server answers `200` with `{}`
- **THEN** `Failed to create DM: No room id in the answer` is shown and no room opens

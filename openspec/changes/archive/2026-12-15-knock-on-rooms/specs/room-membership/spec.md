# Spec Delta

## ADDED Requirements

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

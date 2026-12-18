# Spec Delta

## ADDED Requirements

### Requirement: Redact permission check
Before prompting for a reason, `d` SHALL check the Redaction permission rule (see `room-permissions`). On someone else's message without the `redact` level it SHALL show `You need power level <n> to redact other people's messages`; without the level to send `m.room.redaction` it SHALL show `You need power level <n> to redact messages`. In both cases it SHALL prompt nothing and send nothing.

#### Scenario: Someone else's message without the level
- **WHEN** the user has level 0, `redact` is 50, and the user presses `d` on a message from `@b:s`
- **THEN** `You need power level 50 to redact other people's messages` is shown, no reason is asked and no request is sent

#### Scenario: Own message without the redact level
- **WHEN** the user has level 0, `redact` is 50, and the user presses `d` on their own message
- **THEN** the reason is asked and the redaction is sent

### Requirement: Room mode moderation keys
`neoment-room-mode` SHALL bind `I` to invite a user to the room, `K` to kick, `B` to ban and `+` to set a member's power level. Each SHALL call a named interactive command. `K`, `B` and `+` SHALL act on the sender of the message under the cursor; with a prefix argument, or when there is no message under the cursor, they SHALL read the member with `completing-read` over the room's members (other than the user, except for `+`), each candidate showing the user id and the display name.

#### Scenario: Kick the sender at point
- **WHEN** the user presses `K` on a message from `@b:s`
- **THEN** the kick confirmation names `@b:s`

#### Scenario: No message under the cursor
- **WHEN** the user presses `B` on a date separator line
- **THEN** a member is read with `completing-read` and the ban targets the chosen member

#### Scenario: Prefix argument
- **WHEN** the user presses `C-u K` on a message from `@b:s`
- **THEN** a member is read with `completing-read` instead of using `@b:s`

### Requirement: Moderation groups in the room command menu
The room command menu SHALL have a *Moderation* group with `I` invite, `K` kick, `B` ban, `+` set power level and `X` unban, and a *Room settings* group with `E` set the room name and `T` set the room topic. An entry the user's power level does not allow (see `room-permissions`, ignoring the target) SHALL be shown as inapt and cannot be picked; with unknown power levels every entry is available.

#### Scenario: Unban from the menu
- **WHEN** the user presses `M X` in a room where they may ban and kick
- **THEN** the unban prompt opens

#### Scenario: Regular member's menu
- **WHEN** the user has level 0 in a room with default power levels and presses `M`
- **THEN** the kick, ban, unban, set power level, room name and room topic entries are inapt and the invite entry is available

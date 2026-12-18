# Spec Delta

## MODIFIED Requirements

### Requirement: Members list
The members header SHALL read `── Members (<n>) ── [Tab to expand]` when collapsed and `── Members (<n>) ──` when expanded, `<n>` counting the joined members. Expanded, it lists `  - <Name> (<id>)`, with the id in the comment face, or `  - <id>` when there is no display name, followed by the member's role label when it has one. Members are sorted case-insensitively by display name. TAB SHALL toggle the list.

#### Scenario: Expand members
- **WHEN** the user presses TAB on a collapsed members header
- **THEN** sorted member lines appear

#### Scenario: Admin label
- **WHEN** `@a:s`, named `Alice`, has level 100 and the list is expanded
- **THEN** her line reads `  - Alice (@a:s) [Admin]`

## ADDED Requirements

### Requirement: Member role labels
A member line SHALL end with ` [<label>]` in the role face, the label being `Creator` for a recorded creator of the room, `Admin` for level 100 or more, `Mod` for level 50 to 99, and `Level <n>` for any other level that differs from `users_default` (or 0). A member at the default level has no label. Unknown power levels give no labels.

#### Scenario: Creator label
- **WHEN** `@a:s` is a recorded creator of a version 12 room
- **THEN** the line of `@a:s` ends with `[Creator]`

#### Scenario: Custom level
- **WHEN** `users_default` is 0 and `@b:s` has level 10
- **THEN** the line of `@b:s` ends with `[Level 10]`

#### Scenario: Default member
- **WHEN** `@c:s` has no entry in `users`
- **THEN** the line of `@c:s` has no label

### Requirement: Invited and banned sections
Expanded, the member list SHALL be followed by `── Invited (<n>) ──` and `── Banned (<n>) ──`, each listing those users with the member line format and sorting, and each shown only when it has users. A hint line in the comment face, `[RET] actions [k] kick [b] ban [u] unban [P] power level [I] invite`, SHALL follow the expanded members header.

#### Scenario: Banned user listed
- **WHEN** `@b:s` is banned from the room and the list is expanded
- **THEN** a `── Banned (1) ──` section lists `@b:s`

#### Scenario: No invites
- **WHEN** nobody is invited to the room
- **THEN** no `Invited` section is shown

### Requirement: Member line actions
On a member, invited or banned line, `k` SHALL kick that user (revoking an invite on an invited line), `b` ban them, `u` unban them and `P` set their power level, following `room-moderation`. Off such a line, `k`, `b` and `P` SHALL read the member with `completing-read`, and `u` SHALL read a banned user. `I` SHALL invite a user, `E` set the room name and `T` set the room topic.

#### Scenario: Kick from the member line
- **WHEN** point is on the line of `@b:s` and the user presses `k`
- **THEN** the kick confirmation names `@b:s`

#### Scenario: Ban off a member line
- **WHEN** point is on the `Room ID:` line and the user presses `b`
- **THEN** a member is read with `completing-read`

#### Scenario: Unban from the banned section
- **WHEN** point is on the line of `@b:s` in the Banned section and the user presses `u`
- **THEN** `@b:s` is unbanned without a prompt for the user

#### Scenario: Kick on the banned section
- **WHEN** point is on the line of `@b:s` in the Banned section and the user presses `k` or `b`
- **THEN** `@b:s is already banned from Dev; use unban` is shown and nothing is sent

### Requirement: Member actions with RET
`RET` on a member, invited or banned line SHALL read an action with `completing-read` (`Action for <member>: `), offering only the actions that apply to that user's membership, and run the chosen one on that user. Off such a line `RET` SHALL show `No member on this line`.

#### Scenario: Actions of a joined member
- **WHEN** the user presses `RET` on the line of another joined member
- **THEN** the actions are `Open direct message`, `Kick`, `Ban`, `Set power level` and `Copy user id`

#### Scenario: Actions of an invited user
- **WHEN** the user presses `RET` on a line of the Invited section
- **THEN** the actions are `Open direct message`, `Revoke invitation`, `Ban`, `Set power level` and `Copy user id`

#### Scenario: Actions of a banned user
- **WHEN** the user presses `RET` on a line of the Banned section
- **THEN** the actions are `Unban` and `Copy user id`

#### Scenario: Own line
- **WHEN** the user presses `RET` on their own member line
- **THEN** the actions are `Set power level` and `Copy user id`

#### Scenario: Not a member line
- **WHEN** the user presses `RET` on the `Room ID:` line
- **THEN** `No member on this line` is shown

#### Scenario: Open a direct message
- **WHEN** the user presses `RET` on the line of `@b:s` and picks `Open direct message`
- **THEN** the existing direct message with `@b:s` opens, or one is created, as with joining a user id

#### Scenario: Copy the user id
- **WHEN** the user picks `Copy user id` on the line of `@b:s`
- **THEN** `@b:s` is added to the kill ring and `Copied @b:s` is shown

### Requirement: Room info members fetch and refresh
Opening the room info of a joined room SHALL fetch its members (see `room-moderation` Members fetch) and re-render when they arrive. The room info buffer SHALL also re-render after each sync that changed its room, keeping point on the same line: on the line of the same member when point was on a member line, and otherwise on the same line counted without the avatar image line, so that repeated re-renders never move point.

#### Scenario: Kicked member disappears
- **WHEN** the room info of `Dev` is open with `@b:s` listed and a sync delivers the kick of `@b:s`
- **THEN** the buffer re-renders without `@b:s` among the members

#### Scenario: Refreshes keep point with an avatar
- **WHEN** the room has an avatar image shown, point is on the `Room ID:` line and the buffer re-renders several times
- **THEN** point is still on the `Room ID:` line

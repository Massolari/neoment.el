# Spec Delta

## MODIFIED Requirements

### Requirement: Members list
The members header SHALL read `── Members (<n>) ── [Tab to expand]` when collapsed and `── Members (<n>) ──` when expanded, `<n>` counting the joined members. Expanded, it lists `  - <Name> (<id>)`, with the id in the comment face, or `  - <id>` when there is no display name, followed by the member's role label when it has one, then ` (ignored)` in the comment face when the member is ignored. Members are sorted case-insensitively by display name. TAB SHALL toggle the list.

#### Scenario: Expand members
- **WHEN** the user presses TAB on a collapsed members header
- **THEN** sorted member lines appear

#### Scenario: Admin label
- **WHEN** `@a:s`, named `Alice`, has level 100 and the list is expanded
- **THEN** her line reads `  - Alice (@a:s) [Admin]`

#### Scenario: Ignored member marked
- **WHEN** `@b:s`, named `Bob`, is ignored and the list is expanded
- **THEN** his line reads `  - Bob (@b:s) (ignored)`

### Requirement: Invited and banned sections
Expanded, the member list SHALL be followed by `── Invited (<n>) ──` and `── Banned (<n>) ──`, each listing those users with the member line format and sorting, and each shown only when it has users. A hint line in the comment face, `[RET] actions [k] kick [b] ban [u] unban [P] power level [h] ignore [I] invite`, SHALL follow the expanded members header.

#### Scenario: Banned user listed
- **WHEN** `@b:s` is banned from the room and the list is expanded
- **THEN** a `── Banned (1) ──` section lists `@b:s`

#### Scenario: No invites
- **WHEN** nobody is invited to the room
- **THEN** no `Invited` section is shown

#### Scenario: Hint names the ignore key
- **WHEN** the member list is expanded
- **THEN** the line after the members header reads `[RET] actions [k] kick [b] ban [u] unban [P] power level [h] ignore [I] invite`

### Requirement: Member actions with RET
`RET` on a member, invited or banned line SHALL read an action with `completing-read` (`Action for <member>: `), offering only the actions that apply to that user's membership, and run the chosen one on that user. On an address line `RET` SHALL offer the address actions (see Address actions with RET). On a permission line `RET` SHALL change that permission (see Permission lines). Off such lines `RET` SHALL show `No member on this line`.

#### Scenario: Actions of a joined member
- **WHEN** the user presses `RET` on the line of another joined member who is not ignored
- **THEN** the actions are `Open direct message`, `Kick`, `Ban`, `Set power level`, `Ignore`, `Report` and `Copy user id`

#### Scenario: Actions of an ignored member
- **WHEN** the user presses `RET` on the line of another joined member who is ignored
- **THEN** the actions are `Open direct message`, `Kick`, `Ban`, `Set power level`, `Unignore`, `Report` and `Copy user id`

#### Scenario: Actions of an invited user
- **WHEN** the user presses `RET` on a line of the Invited section, of a user who is not ignored
- **THEN** the actions are `Open direct message`, `Revoke invitation`, `Ban`, `Set power level`, `Ignore`, `Report` and `Copy user id`

#### Scenario: Actions of a banned user
- **WHEN** the user presses `RET` on a line of the Banned section, of a user who is not ignored
- **THEN** the actions are `Unban`, `Ignore`, `Report` and `Copy user id`

#### Scenario: Own line
- **WHEN** the user presses `RET` on their own member line
- **THEN** the actions are `Set power level` and `Copy user id`, without `Report`, `Ignore` or `Unignore`

#### Scenario: Not a member line
- **WHEN** the user presses `RET` on the `Room ID:` line
- **THEN** `No member on this line` is shown

#### Scenario: Open a direct message
- **WHEN** the user presses `RET` on the line of `@b:s` and picks `Open direct message`
- **THEN** the existing direct message with `@b:s` opens, or one is created, as with joining a user id

#### Scenario: Copy the user id
- **WHEN** the user picks `Copy user id` on the line of `@b:s`
- **THEN** `@b:s` is added to the kill ring and `Copied @b:s` is shown

#### Scenario: Report from the member line
- **WHEN** the user presses `RET` on the line of `@b:s` and picks `Report`
- **THEN** `Report @b:s to your homeserver admins? ` is asked, followed by the reason prompt of a user report (see `room-moderation`)

## ADDED Requirements

### Requirement: Ignore key on member lines
On a member, invited or banned line, `h` SHALL ignore that user, or unignore them when already ignored, following `ignored-users`. Off such a line, `h` SHALL read a user to ignore.

#### Scenario: Ignore from the member line
- **WHEN** point is on the line of `@b:s`, who is not ignored, and the user presses `h`
- **THEN** the ignore confirmation names `@b:s`

#### Scenario: Unignore from the member line
- **WHEN** point is on the line of `@b:s`, who is ignored, and the user presses `h`
- **THEN** `@b:s` is unignored without a prompt

#### Scenario: Ignore on the own line
- **WHEN** point is on the user's own line and the user presses `h`
- **THEN** `You cannot ignore yourself` is shown and nothing is sent

#### Scenario: Ignore off a member line
- **WHEN** point is on the `Room ID:` line and the user presses `h`
- **THEN** a user to ignore is read with `completing-read`

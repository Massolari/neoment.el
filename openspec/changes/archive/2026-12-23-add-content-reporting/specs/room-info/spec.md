## MODIFIED Requirements

### Requirement: Member actions with RET
`RET` on a member, invited or banned line SHALL read an action with `completing-read` (`Action for <member>: `), offering only the actions that apply to that user's membership, and run the chosen one on that user. On an address line `RET` SHALL offer the address actions (see Address actions with RET). On a permission line `RET` SHALL change that permission (see Permission lines). Off such lines `RET` SHALL show `No member on this line`.

#### Scenario: Actions of a joined member
- **WHEN** the user presses `RET` on the line of another joined member
- **THEN** the actions are `Open direct message`, `Kick`, `Ban`, `Set power level`, `Report` and `Copy user id`

#### Scenario: Actions of an invited user
- **WHEN** the user presses `RET` on a line of the Invited section
- **THEN** the actions are `Open direct message`, `Revoke invitation`, `Ban`, `Set power level`, `Report` and `Copy user id`

#### Scenario: Actions of a banned user
- **WHEN** the user presses `RET` on a line of the Banned section
- **THEN** the actions are `Unban`, `Report` and `Copy user id`

#### Scenario: Own line
- **WHEN** the user presses `RET` on their own member line
- **THEN** the actions are `Set power level` and `Copy user id`, without `Report`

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

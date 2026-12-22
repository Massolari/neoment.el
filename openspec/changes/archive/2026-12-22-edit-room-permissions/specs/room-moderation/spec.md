# Spec Delta

## ADDED Requirements

### Requirement: Room permissions list
The client SHALL offer these permissions, in this order, each editing one power-levels key: `Default level for members`, `Send messages`, `Invite users`, `Kick users`, `Ban users`, `Remove others' messages`, `Notify everyone (@room)`, `Change the name`, `Change the topic`, `Change the avatar`, `Change who can join`, `Change history visibility`, `Change guest access`, `Change addresses`, `Change other settings` and `Change permissions`.

#### Scenario: Keys of the moderation permissions
- **WHEN** the permissions are listed
- **THEN** `Default level for members` edits `users_default`, `Invite users` `invite`, `Kick users` `kick`, `Ban users` `ban`, `Remove others' messages` `redact`, `Notify everyone (@room)` `notifications.room` and `Change other settings` `state_default`

#### Scenario: Keys of the state permissions
- **WHEN** the permissions are listed
- **THEN** `Change the name`, `Change the topic`, `Change the avatar`, `Change who can join`, `Change history visibility`, `Change guest access`, `Change addresses` and `Change permissions` edit the `events` entry of `m.room.name`, `m.room.topic`, `m.room.avatar`, `m.room.join_rules`, `m.room.history_visibility`, `m.room.guest_access`, `m.room.canonical_alias` and `m.room.power_levels`

### Requirement: Send messages permission key
`Send messages` SHALL edit the `events` entry of `m.room.message` when the power-levels content has one, and `events_default` otherwise. Its current level SHALL be the level needed to send `m.room.message` (see Send permission rule).

#### Scenario: Without a message entry
- **WHEN** the content is `{"events_default": 0}` and the user sets `Send messages` to 50
- **THEN** the content sent has `events_default` 50 and no `events` entry for `m.room.message`

#### Scenario: With a message entry
- **WHEN** the content is `{"events_default": 0, "events": {"m.room.message": 10}}` and the user sets `Send messages` to 50
- **THEN** the content sent has `events["m.room.message"]` 50 and `events_default` 0

### Requirement: Current level of a permission
The current level of a permission SHALL be its key's value, else the Matrix default: `users_default` 0, `events_default` 0, `invite` 0, `kick`, `ban`, `redact`, `notifications.room` and `state_default` 50. A permission on an `events` entry the content lacks SHALL have the `state_default` level.

#### Scenario: State permission without an entry
- **WHEN** the content is `{"state_default": 75}`
- **THEN** the current level of `Change the topic` is 75

#### Scenario: Empty content
- **WHEN** the content is `{}`
- **THEN** the current level of `Kick users` is 50 and of `Invite users` 0

### Requirement: Required level labels
A required level SHALL be shown as `Admin (100)` for 100, `Moderator (50)` for 50, `Default (<n>)` when it equals `users_default` (or 0 when absent), and `Custom (<n>)` otherwise.

#### Scenario: Default level
- **WHEN** `users_default` is 0 and `Send messages` requires 0
- **THEN** its level is shown as `Default (0)`

#### Scenario: Custom level
- **WHEN** `Kick users` requires 75
- **THEN** its level is shown as `Custom (75)`

### Requirement: Change a required level
Changing a permission SHALL read the new level with `completing-read` (`Required level for <permission> (default <current label>): `) offering `Admin (100)`, `Moderator (50)`, `Default (<d>)` and `Custom...`, `<d>` being `users_default` or 0. The default SHALL be the choice whose level is the current one, else `Custom...`. `Custom...` SHALL read an integer with `Level: `, the current level as default.

#### Scenario: Make kicking an admin action
- **WHEN** the user changes `Kick users` and picks `Admin (100)`
- **THEN** the power levels are sent with `kick` 100

#### Scenario: Current value as default
- **WHEN** the user changes `Ban users`, which requires 50, and presses `RET` at once
- **THEN** `Moderator (50)` is chosen and nothing is sent

#### Scenario: Custom level
- **WHEN** the user picks `Custom...` and enters 25 for `Remove others' messages`
- **THEN** the power levels are sent with `redact` 25

### Requirement: Choose the permission to change
Changing a permission without a permission given SHALL read it with `completing-read` (`Change permission: `), the candidates being the permissions in list order, each annotated with its current level label.

#### Scenario: Pick a permission
- **WHEN** the user runs the permission command from the room menu and picks `Invite users`
- **THEN** the level prompt for `Invite users` opens

### Requirement: Required level refused before prompting
Before any prompt or request, changing a permission or toggling read-only SHALL check that the user may send `m.room.power_levels`, and otherwise show `You need power level <n> to change permissions in <room>` and send nothing.

#### Scenario: Regular member
- **WHEN** the user at level 0 in `Dev`, where `m.room.power_levels` requires 100, presses `!`
- **THEN** `You need power level 100 to change permissions in Dev` is shown and no request is sent

### Requirement: Required level request keeps the other content
Changing a permission SHALL first `GET /rooms/<r>/state/m.room.power_levels/`, check the Required level change rule against that content, set only the permission's key and `PUT` the content back with every other key unchanged. A `404` SHALL show `<room> has no power levels to change` and send nothing.

#### Scenario: Other keys are kept
- **WHEN** the fetched content is `{"ban": 75, "users": {"@me:s": 100}, "events": {"m.room.name": 50}}` and the user sets `Notify everyone (@room)` to 100
- **THEN** the content sent is `{"ban": 75, "users": {"@me:s": 100}, "events": {"m.room.name": 50}, "notifications": {"room": 100}}`

#### Scenario: New events entry
- **WHEN** the fetched content has no `events` entry for `m.room.avatar` and the user sets `Change the avatar` to 100
- **THEN** the content sent has `events["m.room.avatar"]` 100 and its other `events` entries unchanged

### Requirement: Required level result
On success the room's power levels SHALL be updated at once, its room info buffer re-rendered, and `<permission> now needs <label> in <room>` shown. Errors SHALL be shown as Forbidden responses with the action `change permissions`.

#### Scenario: Success
- **WHEN** setting `Invite users` to 50 in `Dev` succeeds
- **THEN** `Invite users now needs Moderator (50) in Dev` is shown and the room info buffer shows `Invite users: Moderator (50)`

#### Scenario: Server refuses
- **WHEN** the request fails with `M_FORBIDDEN` and `Not allowed`
- **THEN** `Not allowed to change permissions in Dev: Not allowed` is shown as an error

### Requirement: Unchanged required level
A level equal to the current one SHALL show `<permission> already needs <label>` and send nothing.

#### Scenario: Same level
- **WHEN** `Kick users` requires 50 and the user picks `Moderator (50)`
- **THEN** `Kick users already needs Moderator (50)` is shown and nothing is sent

### Requirement: Required level limits
A level the Required level change rule refuses SHALL show its refusal message and send nothing. A permission whose current level is above the user's own SHALL be refused before the level prompt.

#### Scenario: Choice above own level
- **WHEN** the user at level 50 picks `Admin (100)` for `Invite users`
- **THEN** `You cannot set a level above your own (50)` is shown and nothing is sent

#### Scenario: Current level above own
- **WHEN** the user at level 50 changes `Change permissions`, which requires 100
- **THEN** `You cannot change a level above your own (50)` is shown and no level is asked

### Requirement: Lowering the permissions level warning
Before a change that lowers the effective level of `Change permissions` (its `events` entry, else `state_default`), the client SHALL ask with `yes-or-no-p` `Let members at level <n> change every permission in <room>? `; before one that makes `users_default` (or 0) newly reach that level, it SHALL ask `Let every member change every permission in <room>? ` instead. Answering no SHALL send nothing. Other changes SHALL not ask.

#### Scenario: Answer no
- **WHEN** the user lowers `Change permissions` from 100 to 50 in `Dev` and answers `no`
- **THEN** nothing is sent

#### Scenario: Raising
- **WHEN** the user at level 100 raises `Change permissions` from 50 to 100
- **THEN** no question is asked and the power levels are sent

#### Scenario: Lowering state_default without a permissions entry
- **WHEN** the content has `state_default` 100 and no `events` entry for `m.room.power_levels`, and the user lowers `Change other settings` to 50 in `Dev`
- **THEN** `Let members at level 50 change every permission in Dev? ` is asked

#### Scenario: Lowering state_default with a permissions entry
- **WHEN** the content has `state_default` 100 and `events["m.room.power_levels"]` 100, and the user lowers `Change other settings` to 50
- **THEN** no question is asked and the power levels are sent

#### Scenario: Default level reaches the permissions level
- **WHEN** `Change permissions` requires 50, `users_default` is 0, and the user sets `Default level for members` to 50 in `Dev`
- **THEN** `Let every member change every permission in Dev? ` is asked

### Requirement: Toggle read-only
Toggling read-only SHALL set `Send messages` to 50 when its level is at most `users_default` (or 0), and back to `users_default` (or 0) otherwise. The toggle uses the request, limits and result of changing a required level, and no level prompt. On success it SHALL show `<room> is now read-only: only moderators can send messages` or `Everyone can send messages in <room> again`.

#### Scenario: Make a room read-only
- **WHEN** `Send messages` requires 0, `users_default` is 0, and the user at level 100 toggles read-only in `News`
- **THEN** the content sent has `events_default` 50 and `News is now read-only: only moderators can send messages` is shown

#### Scenario: Leave read-only
- **WHEN** `Send messages` requires 50 and `users_default` is 0
- **THEN** toggling read-only sends `Send messages` 0 and shows `Everyone can send messages in News again`

#### Scenario: Moderator below the read-only level
- **WHEN** `Send messages` requires 100 and the user has level 50
- **THEN** toggling read-only shows `You cannot change a level above your own (50)` and sends nothing

### Requirement: Read-only with moderator members
When `Send messages` requires at most `users_default` and `users_default` is 50 or more, toggling read-only SHALL show `Members already have moderator level in <room>` and send nothing, since setting 50 would restrict nobody.

#### Scenario: Members already moderators
- **WHEN** `Send messages` requires 0 and `users_default` is 50 in `News`
- **THEN** toggling read-only shows `Members already have moderator level in News` and sends nothing

### Requirement: New power level shown at once
After the server accepts a member's new power level, the client SHALL update the room's power levels and re-render its open room info buffer, without waiting for the sync.

#### Scenario: Room info shows the new role
- **WHEN** the room info buffer of `Dev` is open, its members expanded, and setting `@b:s` (`Bob`) from 0 to 50 succeeds
- **THEN** the room info buffer shows `  - Bob (@b:s) [Mod]`

## MODIFIED Requirements

### Requirement: Moderation needs a joined room
The moderation and room settings commands, set history visibility, set guest access, change a permission and toggle read-only included, SHALL refuse with `Only available in joined rooms` when the room is not a joined room (an invite, a preview).

#### Scenario: Room info of an invite
- **WHEN** the user presses `k` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown

#### Scenario: History visibility of an invite
- **WHEN** the user presses `H` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

#### Scenario: Guest access of an invite
- **WHEN** the user presses `G` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

#### Scenario: Read-only of an invite
- **WHEN** the user presses `!` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

### Requirement: Power level choice
Set power level SHALL read the new level with `completing-read` (`Power level for <member> (now <n>): `) offering `Admin (100)`, `Moderator (50)`, `Default (<d>)` and `Custom...`, `<d>` being `users_default` or 0. The default SHALL be the choice whose level is the member's current one, else `Custom...`. `Custom...` SHALL read an integer with `Power level: `, the current level as default. A level equal to the current one SHALL show `<member> already has power level <n>` and send nothing.

#### Scenario: Promote to moderator
- **WHEN** the user picks `Moderator (50)` for `@b:s`, whose level is 0
- **THEN** the power levels are sent with `users["@b:s"]` 50

#### Scenario: Custom level
- **WHEN** the user picks `Custom...` and enters 25
- **THEN** the level sent for the member is 25

#### Scenario: Current level as default
- **WHEN** `@b:s` has level 50 and the user presses `RET` at the prompt at once
- **THEN** `Moderator (50)` is chosen and `@b:s already has power level 50` is shown

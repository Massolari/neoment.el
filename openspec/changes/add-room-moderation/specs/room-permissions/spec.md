# Spec Delta

## ADDED Requirements

### Requirement: Moderation levels
The room's power levels SHALL also hold the `invite`, `kick`, `ban` and `redact` levels of the `m.room.power_levels` content. Values that are not power levels (see Send permission rule) count as absent, and absent ones SHALL take the Matrix defaults: `invite` 0, `kick` 50, `ban` 50, `redact` 50. Empty power levels SHALL have these defaults.

#### Scenario: Levels from content
- **WHEN** the power levels content is `{"invite": 50, "kick": "75", "ban": 100}`
- **THEN** the levels are `invite` 50, `kick` 75, `ban` 100 and `redact` 50

#### Scenario: Malformed level
- **WHEN** the power levels content is `{"kick": "high"}`
- **THEN** the `kick` level is 50

### Requirement: Member power level
A member's power level SHALL be `users[<id>]`, else `users_default`, else 0. In a room whose creators are recorded (room version 12 or later), a creator's power level SHALL be unlimited: higher than any number and equal only to another creator's.

#### Scenario: Users default
- **WHEN** the power levels are `{users_default: 10}` and `@b:s` has no entry in `users`
- **THEN** the power level of `@b:s` is 10

#### Scenario: Creator
- **WHEN** `@a:s` is a recorded creator and `users` gives `@a:s` level 0
- **THEN** the power level of `@a:s` is higher than 100

### Requirement: Moderation permission rule
When the power levels are unknown, every moderation action SHALL be allowed (the server decides). Otherwise, with U the user's level and T the target's: invite needs U ≥ `invite`; kick needs U ≥ `kick` and T < U; ban needs U ≥ `ban` and T < U; unban needs U ≥ `ban`, U ≥ `kick` and T < U. The user's own id is never a kick or ban target, nor is a user whose known membership is `ban` (unban applies instead).

#### Scenario: Moderator kicks a regular member
- **WHEN** the user has level 50, `kick` is 50 and `@b:s` has level 0
- **THEN** the user may kick `@b:s`

#### Scenario: Moderator cannot kick another moderator
- **WHEN** the user and `@b:s` both have level 50
- **THEN** the user may not kick or ban `@b:s`

#### Scenario: Creator bans an admin
- **WHEN** the user is a recorded creator and `@b:s` has level 100
- **THEN** the user may ban `@b:s`

#### Scenario: Banned user cannot be kicked
- **WHEN** `@b:s` is banned from the room and the user has level 100
- **THEN** the user may not kick or ban `@b:s`, and may unban them

#### Scenario: Invite at default level
- **WHEN** the power levels content is `{}` and the user has no entry in `users`
- **THEN** the user may invite and may not kick

### Requirement: Redaction permission rule
The user SHALL be allowed to redact their own message when they may send `m.room.redaction` (Send permission rule), and someone else's message when, in addition, their level is at least `redact`. Unknown power levels allow both.

#### Scenario: Redact another member's message without the level
- **WHEN** the user has level 0, `redact` is 50 and the message's sender is `@b:s`
- **THEN** the user may not redact the message

#### Scenario: Redact own message
- **WHEN** the user has level 0, `redact` is 50 and the message is the user's own
- **THEN** the user may redact the message

### Requirement: Power level change rule
The user SHALL be allowed to set a member's level to N when they may send the `m.room.power_levels` state event and N is at most their own level, and, for another member, that member's level is lower than theirs. A creator target's level SHALL never be changed. A creator user may set any non-creator to any level.

#### Scenario: Demote a lower member
- **WHEN** the user has level 100 and `@b:s` has level 50
- **THEN** the user may set `@b:s` to 0

#### Scenario: Promote above own level
- **WHEN** the user has level 50 and may send `m.room.power_levels`
- **THEN** the user may not set any member to 100

#### Scenario: Lower own level
- **WHEN** the user has level 100
- **THEN** the user may set their own level to 50

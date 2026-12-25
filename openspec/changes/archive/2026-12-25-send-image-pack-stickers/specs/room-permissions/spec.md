# Spec Delta

## MODIFIED Requirements

### Requirement: Send permission rule
The client SHALL treat the user as allowed to send event type T in a room exactly when: the power levels are unknown, the user is a creator, or the user's level is at least T's required level. The user's level is `users[<user>]`, else `users_default`, else 0. T's required level is `events[T]`, else `events_default`, else 0. Integers and strings holding an integer (surrounding whitespace aside) count as levels; other values count as absent.

#### Scenario: Below events_default
- **WHEN** the power levels are `{events_default: 50, users: {"@me:s": 0}}` and the user is `@me:s`
- **THEN** the user may not send `m.room.message`

#### Scenario: Event-specific level wins
- **WHEN** the power levels are `{events_default: 50, events: {"m.reaction": 0}}` and the user has no entry in `users`
- **THEN** the user may send `m.reaction` but not `m.room.message`

#### Scenario: Sticker level is separate from messages
- **WHEN** the power levels are `{events_default: 0, events: {"m.sticker": 50}}` and the user has no entry in `users`
- **THEN** the user may send `m.room.message` but not `m.sticker`

#### Scenario: Users default
- **WHEN** the power levels are `{events_default: 10, users_default: 10}` and the user has no entry in `users`
- **THEN** the user may send `m.room.message`

#### Scenario: Unknown power levels
- **WHEN** no power levels are known for the room
- **THEN** the user may send `m.room.message`

#### Scenario: Empty power levels
- **WHEN** the room's power levels content is empty
- **THEN** the user may send `m.room.message`

#### Scenario: String level
- **WHEN** the power levels are `{events_default: "50", users: {"@me:s": "50"}}` and the user is `@me:s`
- **THEN** the user may send `m.room.message`

#### Scenario: String level with whitespace
- **WHEN** the power levels are `{events_default: " 50 ", users: {"@me:s": 0}}` and the user is `@me:s`
- **THEN** the user may not send `m.room.message`

#### Scenario: Creator of a version 12 room
- **WHEN** the user is a recorded creator of the room and the power levels are `{events_default: 100}`
- **THEN** the user may send `m.room.message`

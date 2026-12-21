# Spec Delta

## ADDED Requirements

### Requirement: Room guest access
Each joined room SHALL keep its guest access: unknown until seen, else the `guest_access` string of the room's `m.room.guest_access` event with state key `""`. A missing, empty or non-string value SHALL count as `forbidden`, the Matrix default. Events from sync timelines and state blocks and from a state refresh SHALL set it; events from paginated history SHALL NOT. The event SHALL add no timeline message.

#### Scenario: Guest access from a sync
- **WHEN** a sync delivers an `m.room.guest_access` with `guest_access` `can_join` for `!r:s`
- **THEN** the guest access of `!r:s` is `can_join` and no timeline message is added

#### Scenario: Guest access in a history page
- **WHEN** the room's guest access is `can_join` and a history page `chunk` delivers an older `m.room.guest_access` with `forbidden`
- **THEN** the guest access is still `can_join`

#### Scenario: Missing guest access value
- **WHEN** a sync delivers an `m.room.guest_access` with empty content
- **THEN** the guest access is `forbidden`

#### Scenario: Guest access value unknown to the client
- **WHEN** a sync delivers an `m.room.guest_access` with `guest_access` `org.example.custom`
- **THEN** the guest access is `org.example.custom`

#### Scenario: Guest access unknown until seen
- **WHEN** a room was joined and no `m.room.guest_access` event was seen
- **THEN** its guest access is unknown

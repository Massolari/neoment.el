## MODIFIED Requirements

### Requirement: Timeline state wins over the state block
A joined room's `state.events` describes the room before its `timeline.events`. When both carry the same state (same type and state key), the value from `timeline.events` SHALL be the room's current state. State only present in `state.events` SHALL still apply. Events in `state.events` MUST NOT add timeline state messages; only `timeline.events` does.

#### Scenario: Room renamed inside a limited timeline
- **WHEN** a limited sync for a joined room has `m.room.name` `Old` (ts 100) in `state.events` and `m.room.name` `New` (ts 2000) in `timeline.events`
- **THEN** the room's name is `New`

#### Scenario: Member who joined in the timeline stays a member
- **WHEN** a limited sync has `@bob:s` with membership `leave` in `state.events` and `@bob:s` with membership `join` in `timeline.events`
- **THEN** `@bob:s` is a member of the room

#### Scenario: State block alone still applies
- **WHEN** a sync has `m.room.topic` `Hello` in `state.events` and no topic event in `timeline.events`
- **THEN** the room's topic is `Hello`

#### Scenario: Only the timeline adds state messages
- **WHEN** a limited sync for a tracked room has `m.room.name` `Old` (ts 100) in `state.events` and `m.room.name` `New` (ts 2000) from Alice in `timeline.events`
- **THEN** the timeline has `Alice set the room name to New` and no message for `Old`

# Spec Delta

## MODIFIED Requirements

### Requirement: Processing order
A sync response SHALL be processed in this order: clear notification candidates, `rooms.knock`, `rooms.invite`, `rooms.join`, `rooms.leave`, global `account_data`, `presence`, clear notification candidates again. Afterwards the room list (if open) SHALL refresh, and so SHALL every open room buffer whose room changed.

#### Scenario: Open room changed
- **WHEN** a sync brings a new message for a room whose buffer is open
- **THEN** that room buffer is re-rendered and buffers of unchanged rooms are not

#### Scenario: Knock processed before the other sections
- **WHEN** a sync response has rooms in `rooms.knock` and `rooms.join`
- **THEN** the knocked rooms are recorded before the joined rooms are processed

## ADDED Requirements

### Requirement: Knocked rooms
For each room in `rooms.knock`, the client SHALL record the room as knocked, with a display name read from `knock_state.events`: the non-empty `m.room.name`, else the canonical alias (or first `alt_aliases` entry), else the room id. A knocked room SHALL NOT become a joined or invited room and SHALL NOT appear in the room list. Whether a room id is knocked, and the list of knocked room ids, SHALL be queryable by other features.

#### Scenario: Knock arrives in sync
- **WHEN** a sync has `!club:s` in `rooms.knock` with an `m.room.name` of `Club`
- **THEN** `!club:s` is knocked with name `Club`, and no joined or invited room `!club:s` exists

#### Scenario: Knock without name or alias
- **WHEN** a sync has `!club:s` in `rooms.knock` with empty `knock_state.events`
- **THEN** `!club:s` is knocked with name `!club:s`

### Requirement: Knocked state cleared
A knocked room SHALL stop being knocked when it arrives in `rooms.invite` (the knock was accepted), `rooms.join` or `rooms.leave`. Invited and joined rooms SHALL then be processed as usual. A knocked room in `rooms.leave` that is not otherwise known SHALL NOT be created and SHALL NOT open the removal dialog.

#### Scenario: Knock accepted
- **WHEN** knocked room `!club:s` arrives in `rooms.invite`
- **THEN** `!club:s` is no longer knocked and appears as an invited room

#### Scenario: Joined after a knock
- **WHEN** knocked room `!club:s` arrives in `rooms.join`
- **THEN** `!club:s` is no longer knocked and appears as a joined room

#### Scenario: Knock withdrawn or refused
- **WHEN** knocked room `!club:s` arrives in `rooms.leave`
- **THEN** `!club:s` is no longer knocked, no room `!club:s` is created and no acknowledgement dialog is shown

### Requirement: Refused knock message
Outside the initial sync, when a knocked room arrives in `rooms.leave` and the user's last `leave` or `ban` membership event in it was sent by another user, the client SHALL show the message `Your knock on <name> was declined`, or `Your knock on <name> was declined and you were banned` when that event's membership is `ban`, where `<name>` is the knocked room's name. A leave sent by the user (a withdrawn knock) SHALL show nothing.

#### Scenario: Knock declined by a moderator
- **WHEN** a non-initial sync has knocked room `Club` in `rooms.leave` with a `leave` for the user sent by `@mod:s`
- **THEN** `Your knock on Club was declined` is shown

#### Scenario: Knock declined with a ban
- **WHEN** a non-initial sync has knocked room `Club` in `rooms.leave` with a `ban` for the user sent by `@mod:s`
- **THEN** `Your knock on Club was declined and you were banned` is shown

#### Scenario: Knock withdrawn from another client
- **WHEN** a non-initial sync has a knocked room in `rooms.leave` with a `leave` for the user sent by the user
- **THEN** no message is shown

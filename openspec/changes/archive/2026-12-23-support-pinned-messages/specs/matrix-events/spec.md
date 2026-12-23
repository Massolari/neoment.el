# Spec Delta

## ADDED Requirements

### Requirement: Pinned events state
An `m.room.pinned_events` event with state key `""` from a sync state block, a sync timeline or a fetched state SHALL set the room's pinned events to its `pinned` list: strings only, in order, repeats dropped. A missing or non-list `pinned` SHALL count as empty. An event from paginated history SHALL leave the stored list unchanged.

#### Scenario: Initial sync
- **WHEN** an initial sync's state block holds `m.room.pinned_events` with `pinned` `["$a", "$b"]`
- **THEN** the room's pinned events are `$a`, `$b` and no timeline message is added

#### Scenario: Invalid entries
- **WHEN** `pinned` is `["$a", 3, "$a", "$b"]`
- **THEN** the room's pinned events are `$a`, `$b`

#### Scenario: Not a list
- **WHEN** `pinned` is a string
- **THEN** the room has no pinned events

#### Scenario: History page
- **WHEN** a history page holds an older `m.room.pinned_events` with `pinned` `["$x"]`
- **THEN** the room's pinned events stay as they were

#### Scenario: Other state key
- **WHEN** an `m.room.pinned_events` has state key `"x"`
- **THEN** the room's pinned events stay as they were

### Requirement: Pinned events timeline text
A timeline (live or history) `m.room.pinned_events` event SHALL add a state message comparing the old and new lists. The old list is `unsigned.prev_content.pinned` when `prev_content` is present; otherwise the stored list for a live event, and empty for a history event. One id added and none removed reads `X pinned a message`; one removed and none added `X unpinned a message`; anything else `X changed the pinned messages`.

#### Scenario: Pin
- **WHEN** Bob sends `pinned` `["$a", "$b"]` with `prev_content.pinned` `["$a"]`
- **THEN** the timeline shows `Bob pinned a message`, referring to `$b`

#### Scenario: Unpin
- **WHEN** Bob sends `pinned` `["$a"]` with `prev_content.pinned` `["$a", "$b"]`
- **THEN** the timeline shows `Bob unpinned a message`, referring to `$b`

#### Scenario: Several changes
- **WHEN** Bob sends `pinned` `["$c"]` with `prev_content.pinned` `["$a", "$b"]`
- **THEN** the timeline shows `Bob changed the pinned messages`, referring to no message

#### Scenario: Live event without previous content
- **WHEN** the room's stored list is `$a` and a live event with `pinned` `[]` and no `prev_content` arrives
- **THEN** the timeline shows `Bob unpinned a message`, referring to `$a`

#### Scenario: First pin in history
- **WHEN** a history event with `pinned` `["$a"]` and no `prev_content` is loaded
- **THEN** the timeline shows `Bob pinned a message`

# Spec Delta

## MODIFIED Requirements

### Requirement: Jump to a pinned message
Choosing a pinned message SHALL move point to it in the room buffer (selected or opened when the command ran in a thread buffer), after pushing the mark, and show `Found pinned message`. When the room buffer has to be opened, the search SHALL wait for its first history page, and SHALL NOT start a second history request meanwhile; a room already tracked with a history token shows its kept messages and is searched at once. No failure SHALL be silent.

#### Scenario: Loaded message
- **WHEN** the user chooses a pinned message shown in the room buffer
- **THEN** point moves to it and `C-u C-SPC` returns to where it was

#### Scenario: From a thread buffer
- **WHEN** the user runs the command in a thread buffer and chooses a main-timeline message
- **THEN** the room buffer is selected and point moves to the message

#### Scenario: Room buffer opened from a thread buffer
- **WHEN** a thread buffer was opened while the room had no room buffer and no history loaded, and the user chooses a main-timeline message from it
- **THEN** the room buffer opens, and the message is searched only after its first history page arrives, with no second history request

#### Scenario: Room buffer reopened next to its thread buffer
- **WHEN** the room buffer was killed after loading history while a thread buffer stayed open, and the user chooses a main-timeline message from that thread buffer
- **THEN** the room buffer opens showing its kept messages, no history page is requested, and the message is searched at once

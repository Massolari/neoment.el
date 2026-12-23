# Spec Delta

## MODIFIED Requirements

### Requirement: Tombstone and typing
A tombstoned room SHALL end with an empty line and then, in the tombstone face, `<body>`, `New room: <replacement>` and `Press RET here or <key> to go to the new room.`, where `<key>` is the current key of `neoment-room-goto-replacement` (`]` by default). When users other than the current user are typing, a final line `Typing: A, B` naming them in the comment face SHALL appear. These lines SHALL start at column 0 of the text area, with an empty margin.

#### Scenario: Typing users
- **WHEN** Alice and Dave are typing
- **THEN** the last line is exactly `Typing: Alice, Dave`

#### Scenario: Current user and another user typing
- **WHEN** the current user and Alice are typing
- **THEN** the last line is exactly `Typing: Alice`

#### Scenario: Only the current user typing
- **WHEN** the current user is the only one typing, in Neoment or another client
- **THEN** no typing line is shown

#### Scenario: Tombstone lines
- **WHEN** the room is tombstoned with replacement `!new:s`
- **THEN** the buffer ends with an empty line, the tombstone body, `New room: !new:s` and `Press RET here or ] to go to the new room.`, each starting at column 0 of the text area

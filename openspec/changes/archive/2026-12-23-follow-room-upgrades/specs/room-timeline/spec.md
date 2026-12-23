# Spec Delta

## MODIFIED Requirements

### Requirement: Tombstone and typing
A tombstoned room SHALL end with an empty line and then, in the tombstone face, `<body>`, `New room: <replacement>` and `Press RET here or <key> to go to the new room.`, where `<key>` is the current key of `neoment-room-goto-replacement` (`]` by default). When users are typing, a final line `Typing: A, B` in the comment face SHALL appear. These lines SHALL start at column 0 of the text area, with an empty margin.

#### Scenario: Typing users
- **WHEN** Alice and Dave are typing
- **THEN** the last line is exactly `Typing: Alice, Dave`

#### Scenario: Tombstone lines
- **WHEN** the room is tombstoned with replacement `!new:s`
- **THEN** the buffer ends with an empty line, the tombstone body, `New room: !new:s` and `Press RET here or ] to go to the new room.`, each starting at column 0 of the text area

## ADDED Requirements

### Requirement: Tombstone notice without replacement
A tombstone without a replacement room SHALL show only its body after the empty line, with no key binding on it.

#### Scenario: Tombstone without replacement
- **WHEN** the room is tombstoned with no replacement room
- **THEN** the buffer ends with an empty line and the tombstone body, and `RET` on the body runs `neoment-room-compose`

### Requirement: Tombstone notice key text follows the bindings
The key named in the tombstone notice SHALL be the current binding of `neoment-room-goto-replacement` in `neoment-room-mode-map`.

#### Scenario: Rebound key
- **GIVEN** the user bound `neoment-room-goto-replacement` to `C-c n` and unbound `]`
- **WHEN** a tombstoned room with a replacement renders
- **THEN** the last notice line reads `Press RET here or C-c n to go to the new room.`

### Requirement: Actionable tombstone notice
In a room or thread buffer, `RET` on any line of a tombstone notice that names a replacement room SHALL go to that room. In a preview, the notice lines SHALL have no key binding.

#### Scenario: RET on the notice
- **WHEN** the user presses `RET` on the `New room: !new:s` line of a room buffer
- **THEN** Neoment goes to `!new:s`

#### Scenario: RET at the end of the tombstone notice
- **GIVEN** a tombstoned room with replacement `!new:s` and no typing users, with the cursor at the end of the buffer
- **WHEN** the user presses `RET`
- **THEN** Neoment goes to `!new:s` and no compose buffer opens

#### Scenario: Notice in a preview
- **WHEN** a previewed room is tombstoned with replacement `!new:s`
- **THEN** the notice lines are shown, and `RET` on them does not join `!new:s`

### Requirement: Predecessor line
A room buffer of a room with a known predecessor SHALL start with `This room continues an older room. Press RET here or <key> to open it.` in the comment face, followed by an empty line, before the first date separator. `<key>` is the current key of `neoment-room-goto-predecessor` (`[` by default). `RET` on that line SHALL go to the predecessor room. The line SHALL be a decoration. Thread buffers and previews SHALL NOT show it.

#### Scenario: Room with a predecessor
- **GIVEN** `!new:s` has predecessor `!old:s` and one message
- **WHEN** its room buffer renders
- **THEN** line 1 is `This room continues an older room. Press RET here or [ to open it.`, line 2 is empty, and line 3 is the date separator of the message

#### Scenario: Room without a predecessor
- **WHEN** a room whose create event has no `predecessor` renders
- **THEN** line 1 is the date separator of its first message, as before

#### Scenario: Empty timeline
- **GIVEN** a room with a predecessor and no loaded messages
- **WHEN** its room buffer renders
- **THEN** the buffer starts with the predecessor line

#### Scenario: Thread buffer
- **WHEN** a thread buffer of a room with a predecessor renders
- **THEN** no predecessor line is shown

#### Scenario: Copy leaves the line out
- **WHEN** the user copies a region that includes the predecessor line
- **THEN** the copied text does not include it

### Requirement: No double empty line after the predecessor line
The empty line after the predecessor line SHALL be left out when the line after it would also be empty (an empty timeline followed by a tombstone or the read-only notice), or when nothing follows the predecessor line.

#### Scenario: Empty timeline of a tombstoned room
- **GIVEN** a room with a predecessor, a tombstone and no loaded messages
- **WHEN** its room buffer renders
- **THEN** the predecessor line is followed by a single empty line and then the tombstone body

#### Scenario: Nothing after the predecessor line
- **GIVEN** a room with a predecessor, no loaded messages, no tombstone and no typing users, where the user can post
- **WHEN** its room buffer renders
- **THEN** the buffer holds only the predecessor line

### Requirement: Re-render around the predecessor line
When a re-render adds or removes the predecessor line, a cursor or window start that is not on a message SHALL stay on the same line of the rest of the buffer, at the same column when the line is long enough.

#### Scenario: Predecessor learned after the first render
- **GIVEN** a tombstoned room buffer with no known predecessor and the cursor at the end of the buffer, on the tombstone notice
- **WHEN** the fetched `m.room.create` event names a predecessor and the buffer re-renders
- **THEN** the cursor is still at the end of the buffer, on the tombstone notice

# Spec Delta

## ADDED Requirements

### Requirement: Room command menu key
`neoment-room-mode` SHALL bind `M` to a named interactive command that opens the room command menu. The menu SHALL be a keyboard menu that stays open until the user picks an entry or quits it, and it SHALL not move point or change the buffer.

#### Scenario: Open the menu
- **WHEN** the user presses `M` in a room or thread buffer
- **THEN** the room command menu opens and point stays where it was

#### Scenario: Quit the menu
- **WHEN** the user presses `M` and then `C-g`
- **THEN** the menu closes and no room command runs

### Requirement: Room command menu entries
The room command menu SHALL have one entry for each command bound directly in `neoment-room-mode-map`, except the menu itself, under the same key as that binding. Keys inherited from the parent keymap SHALL not be listed. Picking an entry SHALL run its command in the room buffer, at point, exactly as pressing the key directly does.

#### Scenario: Edit from the menu
- **WHEN** the user presses `M e` on their own message
- **THEN** a compose buffer opens to edit that message, as with `e`

#### Scenario: Forward from the menu
- **WHEN** the user presses `M w` on a message
- **THEN** the message is forwarded, as with `w`

#### Scenario: Compose from the menu
- **WHEN** the user presses `M RET` in a room buffer
- **THEN** the same command as `RET` runs

#### Scenario: Key without a message
- **WHEN** the user presses `M r` on a date separator line
- **THEN** `No message under the cursor` is shown, as with `r`

#### Scenario: Every room key is listed
- **WHEN** a command is bound to a key directly in `neoment-room-mode-map`
- **THEN** the room command menu has an entry for that command under that key

### Requirement: Player menu from the room command menu
The room command menu SHALL bind `M` to the audio player menu.

#### Scenario: M M opens the player menu
- **WHEN** the user presses `M M` in a room buffer
- **THEN** the audio player menu opens

# Spec Delta

## ADDED Requirements

### Requirement: Thread list entry in the room command menu
`neoment-room-menu` SHALL list `M-t` "List threads" in its *Navigate* group, running the same command as the room key `M-t`, prefix argument included.

#### Scenario: List threads from the menu
- **WHEN** the user presses `M M-t` in a room buffer
- **THEN** the room's threads are offered, as with `M-t`

## MODIFIED Requirements

### Requirement: Room mode room keys
`neoment-room-mode` SHALL bind:
- `P` load previous, `L` leave
- `o`/`s` open/save attachment, `u`/`U` upload/upload clipboard, `z` zoom
- `O` open the attachment at point with a chosen program
- `S` send a sticker from the user's image packs
- `i` info, `N` notification settings
- `f`/`F` pickers, `l` toggle the room list
- `q` quit, `g` revert
- `M-t` list the room's threads

Each of these keys SHALL call a named interactive command.

#### Scenario: Open with key
- **WHEN** the user presses `O` on an attachment in a room buffer
- **THEN** they are asked which program to open it with

#### Scenario: Player menu key
- **WHEN** the user presses `O` in a room buffer
- **THEN** the audio player menu does not open; it is reached with `M M` or `M-x neoment-player-menu`

#### Scenario: Sticker key
- **WHEN** the user presses `S` in a room or thread buffer
- **THEN** `neoment-room-send-sticker` runs and reads a sticker with `completing-read`

#### Scenario: Thread list key
- **WHEN** the user presses `M-t` in a room or thread buffer
- **THEN** `neoment-room-list-threads` runs and reads a thread with `completing-read`

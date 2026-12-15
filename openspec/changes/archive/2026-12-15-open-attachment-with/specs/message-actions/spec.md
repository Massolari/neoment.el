# Spec Delta

## MODIFIED Requirements

### Requirement: Room mode room keys
`neoment-room-mode` SHALL bind:
- `P` load previous, `L` leave
- `o`/`s` open/save attachment, `u`/`U` upload/upload clipboard, `z` zoom
- `O` open the attachment at point with a chosen program
- `i` info, `N` notification settings
- `f`/`F` pickers, `l` toggle the room list
- `q` quit, `g` revert

Each of these keys SHALL call a named interactive command.

#### Scenario: Open with key
- **WHEN** the user presses `O` on an attachment in a room buffer
- **THEN** they are asked which program to open it with

#### Scenario: Player menu key
- **WHEN** the user presses `O` in a room buffer
- **THEN** the audio player menu does not open; it is reached with `M M` or `M-x neoment-player-menu`

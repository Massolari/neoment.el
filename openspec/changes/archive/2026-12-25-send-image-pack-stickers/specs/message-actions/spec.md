# Spec Delta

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

#### Scenario: Send sticker in the Attachments group
- **WHEN** the user presses `M` in a room buffer
- **THEN** the *Attachments* group has `S` "Send sticker", which runs `neoment-room-send-sticker` as the room key `S` does

### Requirement: Moderation groups in the room command menu
The room command menu SHALL have a *Moderation* group with `I` invite, `K` kick, `B` ban, `+` set power level, `X` unban and `&` open the report menu, and a *Room settings* group with `E` set the room name, `T` set the room topic, `c` set the room avatar from a file, `C` set it from the clipboard image, `D` remove it, `J` change who can join, `H` set the history visibility, `G` set the guest access, `=` change a permission, `%` toggle read-only and `#` open the addresses menu.

#### Scenario: Unban from the menu
- **WHEN** the user presses `M X` in a room where they may ban and kick
- **THEN** the unban prompt opens

#### Scenario: Set the avatar from the menu
- **WHEN** the user presses `M c` in a room where they may send `m.room.avatar`
- **THEN** `Avatar image: ` is read with file name completion

#### Scenario: Change the join rule from the menu
- **WHEN** the user presses `M J` in a room where they may send `m.room.join_rules`
- **THEN** `Who can join <room>: ` is read with `completing-read`

#### Scenario: Set the history visibility from the menu
- **WHEN** the user presses `M H` in a room where they may send `m.room.history_visibility`
- **THEN** the history visibility prompt opens

#### Scenario: Set the guest access from the menu
- **WHEN** the user presses `M G` in a room where they may send `m.room.guest_access`
- **THEN** the guest access prompt opens

#### Scenario: Change a permission from the menu
- **WHEN** the user presses `M =` in a room where they may send `m.room.power_levels`
- **THEN** `Change permission: ` is read with `completing-read`

#### Scenario: Toggle read-only from the menu
- **WHEN** the user presses `M %` in a room where they may send `m.room.power_levels`
- **THEN** the read-only toggle runs on the room of the room buffer

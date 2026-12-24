## ADDED Requirements

### Requirement: Report a message
`!` SHALL report the message under the cursor to the user's homeserver admins. It SHALL ask `Report the message "<preview>" from <member> to your homeserver admins? ` with `y-or-n-p`, then read `Reason for reporting this message (optional): `, then send the event report for the message's original event id, never the id of an edit. Answering no or quitting a prompt SHALL send nothing. `!` SHALL be bound in room and thread buffers.

#### Scenario: Report key
- **WHEN** the user presses `!` on a message in a room or thread buffer
- **THEN** the report question for that message is asked

#### Scenario: Report a message with a reason
- **WHEN** the user presses `!` on the message `buy cheap pills` from `@b:s` in `Dev`, answers `y` and enters `spam`
- **THEN** an event report for that message's event id is sent with the reason `spam`

#### Scenario: Edited message
- **WHEN** the user presses `!` on a message that was edited, and confirms
- **THEN** the report names the event id of the original message, not the id of the edit

#### Scenario: Decline the confirmation
- **WHEN** the user presses `!` on a message and answers `n`
- **THEN** no reason is asked and no request is sent

#### Scenario: Quit the reason prompt
- **WHEN** the user presses `!`, answers `y` and then `C-g` at the reason prompt
- **THEN** no request is sent

#### Scenario: No message under the cursor
- **WHEN** the user presses `!` on a date separator line
- **THEN** `No message under the cursor` is shown and nothing is asked

#### Scenario: Thread buffer
- **WHEN** the user presses `!` on a reply in a thread buffer and confirms
- **THEN** the event report is sent for that reply in the thread's room

### Requirement: Report confirmation preview
The preview in the report question SHALL be the first non-blank line of the message body, trimmed and cut to 40 columns with an ellipsis when longer. For a message whose body is empty it SHALL be the attachment label; when there is neither, the question SHALL be `Report the message from <member> to your homeserver admins? `.

#### Scenario: Long message
- **WHEN** the user presses `!` on a message whose first line is 100 characters long
- **THEN** the question shows its first 39 columns followed by `…`

#### Scenario: Attachment without a caption
- **WHEN** the user presses `!` on an image `cat.png` sent without a caption
- **THEN** the question shows `cat.png` as the preview

#### Scenario: Redacted message
- **WHEN** the user presses `!` on a redacted message from `@b:s`
- **THEN** the question is `Report the message from @b:s to your homeserver admins? ` and, once confirmed, the report is sent for its event id

### Requirement: Own message is not reported
`!` SHALL refuse a message the user sent with `You cannot report your own message`, before any prompt, and send nothing.

#### Scenario: Report own message
- **WHEN** the user presses `!` on their own message
- **THEN** `You cannot report your own message` is shown, nothing is asked and no request is sent

### Requirement: Report menu from the room command menu
The *Moderation* group of the room command menu SHALL have `&` `Report`, opening a menu titled for reporting to the homeserver admins with `m` report the message under the cursor, `r` report the room and `u` report a user, each acting as the matching command does in the room buffer (see `room-moderation`). The report entries need no power level and are never inapt.

#### Scenario: Report the room from the menu
- **WHEN** the user presses `M & r` in the room buffer of the joined room `Dev`
- **THEN** `Report Dev to your homeserver admins? ` is asked

#### Scenario: Report the sender from the menu
- **WHEN** the user presses `M & u` on a message from `@b:s`
- **THEN** the user report question names `@b:s`

#### Scenario: Report a message from the menu
- **WHEN** the user presses `M & m` on a message from `@b:s`
- **THEN** the same command as `!` runs on that message

### Requirement: Report entry in the Message group of the room command menu
The *Message* group of the room command menu SHALL have `!` report the message, as the room buffer key.

#### Scenario: Report a message from the menu
- **WHEN** the user presses `M !` on a message
- **THEN** the message is reported, as with `!`, and the read-only toggle does not run

## MODIFIED Requirements

### Requirement: Room mode message keys
`neoment-room-mode` SHALL bind:
- `RET` compose, `r` reply, `e` edit, `t` thread
- `n`/`p` next/previous message
- `a`/`A` react (emoji/text), `d` redact, `w` forward
- `R` go to replied message, `m` set read marker, `V` show event
- `W` show who read the message
- `TAB` expand or cut the reply quote
- `x` pin or unpin the message, `v` list the pinned messages
- `y` send the failed message again, `k` discard it

Each of these keys SHALL call a named interactive command.

#### Scenario: Remap
- **WHEN** the user binds another key to `neoment-room-reply` in `neoment-room-mode-map`
- **THEN** that key starts a reply

#### Scenario: Pin keys
- **WHEN** the user presses `x` on a message, or `v`, in a room or thread buffer
- **THEN** `x` toggles the pin of that message and `v` lists the room's pinned messages

### Requirement: Moderation groups in the room command menu
The room command menu SHALL have a *Moderation* group with `I` invite, `K` kick, `B` ban, `+` set power level, `X` unban and `&` open the report menu, and a *Room settings* group with `E` set the room name, `T` set the room topic, `c` set the room avatar from a file, `C` set it from the clipboard image, `D` remove it, `J` change who can join, `H` set the history visibility, `G` set the guest access, `S` change a permission, `%` toggle read-only and `#` open the addresses menu.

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
- **WHEN** the user presses `M S` in a room where they may send `m.room.power_levels`
- **THEN** `Change permission: ` is read with `completing-read`

#### Scenario: Toggle read-only from the menu
- **WHEN** the user presses `M %` in a room where they may send `m.room.power_levels`
- **THEN** the read-only toggle runs on the room of the room buffer

### Requirement: Inapt entries in the room command menu
An entry of the *Moderation* or *Room settings* group of the room command menu that the user's power level does not allow (see `room-permissions`, ignoring the target) SHALL be shown as inapt and cannot be picked; with unknown power levels every entry is available. The report entries need no power level and SHALL never be inapt.

#### Scenario: Regular member's menu
- **WHEN** the user has level 0 in a room with default power levels and presses `M`
- **THEN** the kick, ban, unban, set power level, room name, room topic, the three avatar entries, the join rule entry, the history visibility entry, the guest access entry, the permission entry and the read-only entry are inapt, and the invite entry, the report entry `&` and the message report entry `!` are available

### Requirement: Message commands on a local echo
On a line of a local echo, the commands that act on the message under the cursor SHALL show `This message is not in the room yet` and send nothing. Moderation commands SHALL ask for the member, as they do off a message. `n` and `p` SHALL stop on echoes, and copying their text SHALL work as for any message.

#### Scenario: Reply to an echo
- **WHEN** the user presses `r`, `e`, `t`, `a`, `d`, `w`, `m`, `x`, `V`, `W`, `o` or `!` on a message being sent
- **THEN** `This message is not in the room yet` is shown, no request is sent and no buffer opens

#### Scenario: Compose after a failure
- **WHEN** the cursor is on a failed message and the user presses `RET`
- **THEN** an empty compose buffer opens and the failed message is not sent again

#### Scenario: Copy
- **WHEN** the user copies the text of a failed message `**hello**`
- **THEN** the kill ring receives `**hello**`, without the mark or the reason

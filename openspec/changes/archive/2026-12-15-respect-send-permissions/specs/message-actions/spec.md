# Spec Delta

## ADDED Requirements

### Requirement: Composing refused without send permission
When the user cannot send `m.room.message` in the room, `RET`, `r`, `e`, `u`, `U`, and `t` on a message outside a thread SHALL show the error `You do not have permission to post to this room` and SHALL NOT open a compose buffer. `u` and `U` SHALL refuse before prompting or uploading. `t` on a thread message still opens the thread buffer.

#### Scenario: New message in a read-only room
- **WHEN** the user presses `RET` in a room where they cannot send `m.room.message`
- **THEN** `You do not have permission to post to this room` is shown and no compose buffer opens

#### Scenario: Upload in a read-only room
- **WHEN** the user presses `u` in a room where they cannot send `m.room.message`
- **THEN** the error is shown, no file name is asked for and nothing is uploaded

#### Scenario: New message in a thread buffer of a read-only room
- **WHEN** the user presses `RET` in a thread buffer of a room where they cannot send `m.room.message`
- **THEN** the error is shown and no compose buffer opens

#### Scenario: Reading a thread in a read-only room
- **WHEN** the user presses `t` on a thread root in a room where they cannot send `m.room.message`
- **THEN** the thread buffer opens

#### Scenario: Starting a thread in a read-only room
- **WHEN** the user presses `t` on a message with no thread in a room where they cannot send `m.room.message`
- **THEN** the error is shown and no compose buffer opens

#### Scenario: Room that allows posting
- **WHEN** the user presses `RET` in a room where they can send `m.room.message`
- **THEN** the compose buffer opens as before

### Requirement: Reacting refused without permission
When the user cannot send `m.reaction` in the room and the message at point has no reaction of the user, `a` and `A` SHALL show the error `You do not have permission to react in this room` without asking for a reaction. When the message has a reaction of the user, they SHALL still ask; picking a key they have not already reacted with SHALL show that error and send nothing. Picking a key they already reacted with SHALL remove that reaction as described in "Removing own reaction".

#### Scenario: React in a room that forbids reactions
- **WHEN** the user presses `a` on a message they have not reacted to, in a room where they cannot send `m.reaction`
- **THEN** `You do not have permission to react in this room` is shown, no reaction is asked for and no event is sent

#### Scenario: Remove own reaction in a room that forbids reactions
- **WHEN** the user picks 👍 with `a` on a message they already reacted 👍 to, in a room where they cannot send `m.reaction` but can send `m.room.redaction`
- **THEN** their reaction event is redacted

#### Scenario: Join a reaction from its bubble in a room that forbids reactions
- **WHEN** the user presses `RET` on the bubble of a reaction they have not added, in a room where they cannot send `m.reaction`
- **THEN** `You do not have permission to react in this room` is shown and no event is sent

### Requirement: Removing own reaction
Picking, with `a` or `A`, a key the user already reacted with, or pressing `RET` on a bubble of their own reaction, SHALL redact that reaction when the user can send `m.room.redaction` in the room. Otherwise the client SHALL show `You do not have permission to remove reactions in this room` and send nothing.

#### Scenario: Remove own reaction without redaction permission
- **WHEN** the user picks 👍 with `a` on a message they already reacted 👍 to, in a room where they cannot send `m.room.redaction`
- **THEN** `You do not have permission to remove reactions in this room` is shown and nothing is sent

#### Scenario: Remove own reaction from its bubble without redaction permission
- **WHEN** the user presses `RET` on the bubble of their own reaction, in a room where they cannot send `m.room.redaction`
- **THEN** `You do not have permission to remove reactions in this room` is shown and nothing is sent

## MODIFIED Requirements

### Requirement: Forward
`w` SHALL prompt `Forward to room: `, offering only rooms where the user can send `m.room.message`, and send the message's content (markdown, from HTML when present) and its attachment (same `mxc_url`, no re-upload) there, then show `Message forwarded to <room>` and open that room. The attachment keeps its type, so `msgtype` matches the original kind. `filename` follows "Forwarded attachment filename"; `info` follows "Attachment info sent again". The caption follows "Forward without a caption".

#### Scenario: Forward image
- **WHEN** an image message is forwarded
- **THEN** the new event reuses the original `mxc://` URL

#### Scenario: Forward image without mimetype
- **WHEN** the user forwards an image message, or a sticker, whose event had no `info.mimetype`
- **THEN** the forwarded message has msgtype `m.image`

#### Scenario: Forward attachment without filename
- **WHEN** the user forwards an attachment message whose event had no `filename` and whose body does not look like a file name
- **THEN** the forwarded content has no `filename` key, and the sent JSON does not contain `"filename":{}`

#### Scenario: Forward image keeps its dimensions
- **WHEN** the user forwards an image message whose event had `info` `{mimetype:"image/png", size:10, w:640, h:480}`
- **THEN** the forwarded content's `info` has `w` 640 and `h` 480

#### Scenario: Forward image keeps its size
- **WHEN** the user forwards an image message whose event had `info` `{mimetype:"image/png", size:2048}`
- **THEN** the forwarded content's `info` has `size` 2048, and the sent JSON does not contain `"size":null`

#### Scenario: Forward image without a size
- **WHEN** the user forwards an image message whose event had `info` `{mimetype:"image/png"}` with no `size`
- **THEN** the forwarded content's `info` is `{mimetype:"image/png"}`, with no `size` key

#### Scenario: Forward image keeps its thumbnail
- **WHEN** the user forwards an image message whose event had `info.thumbnail_url` `mxc://s/t` and `thumbnail_info` `{w:64, h:48, mimetype:"image/png"}`
- **THEN** the forwarded content's `info` has that `thumbnail_url` and `thumbnail_info`

#### Scenario: Read-only rooms not offered
- **WHEN** the user presses `w` and is a member of rooms `dev` and `announcements`, and cannot send `m.room.message` in `announcements`
- **THEN** the prompt offers `dev` and not `announcements`

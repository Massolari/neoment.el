# message-compose Specification

## Purpose

Gives the user a markdown compose buffer for writing new messages, replies, thread messages, edits and attachment captions, with mention completion. It also defines the exact Matrix events sent for each case.

## Requirements

### Requirement: Compose window
The compose buffer SHALL be temporary and open in a fixed window 10 lines high below the room window, with word wrap, no line numbers and a highlighted current line. Closing it SHALL give the height back to the room window and return focus to it.

#### Scenario: Cancel compose
- **WHEN** the user presses `C-c C-k`
- **THEN** the compose buffer is killed and the room window gets focus and its original height back

### Requirement: Compose buffer naming
The buffer name SHALL be one of:
- `*neoment-compose: Sending to <room>*`
- `*neoment-compose: Sending to thread in <room>*`
- `*neoment-compose: Replying to <sender>*`
- `*neoment-compose: Editing message on <room>*`

Each gets the suffix ` with the attachment <filename>` inside the closing `*` when an attachment is attached.

#### Scenario: Reply with attachment
- **WHEN** the user uploads `a.png` while replying to Alice
- **THEN** the buffer is named `*neoment-compose: Replying to Alice with the attachment a.png*`

#### Scenario: Plain message
- **WHEN** the user starts a new message in room `dev`
- **THEN** the buffer is named `*neoment-compose: Sending to dev*`

### Requirement: Initial content
Edit mode SHALL prefill the message `content` (non-empty lines) with point at the end. Other modes start empty and focused. The buffer SHALL have markdown highlighting.

#### Scenario: Edit prefill
- **WHEN** the user edits a message with content `hello\nworld`
- **THEN** the compose buffer contains those two lines and point is at the end

### Requirement: Mention completion
After `@`, `completion-at-point` SHALL offer the room's members except the user, matched case-insensitively against user id or display name. It inserts the user id, annotated with the display name. The display name SHALL be the member's display name in the compose buffer's room.

#### Scenario: Complete by display name
- **WHEN** the user types `@ali` and Alice is `@alice:s`
- **THEN** `@alice:s` is offered with annotation `Alice`

#### Scenario: Complete by the room's name
- **WHEN** `@alice:s` is `Ally` in the compose buffer's room and `Alice` in another room with a newer member event, and the user types `@all`
- **THEN** `@alice:s` is offered with annotation `Ally`

### Requirement: Send and cancel keys
`C-c C-c` SHALL send and `C-c C-k` SHALL cancel. Sending joins lines with `\n`, does nothing if the text is empty and there is no attachment, and otherwise sends and closes. Errors show `Error sending message: <e>`.

#### Scenario: Empty send
- **WHEN** the buffer is empty and there is no attachment
- **THEN** nothing is sent and the buffer stays open

### Requirement: Text message event
A message SHALL be sent as `PUT /rooms/<r>/send/m.room.message/<txn>` with a unique per-client txn prefix. The content is `{msgtype:"m.text", body:<raw markdown>, format:"org.matrix.custom.html", formatted_body:<html>, "m.mentions":{user_ids}}`. In the HTML, `@user:server` (regex `@[a-zA-Z0-9_-]+:[^\s]+`) SHALL become a `matrix.to` link with the display name, and be listed in `m.mentions`, only when the display name is known (differs from the id). The display name in the link SHALL be HTML-escaped. The display name is the mentioned user's display name in the room the message is sent to.

#### Scenario: Known mention
- **WHEN** the body is `hi @alice:s` and Alice's display name is known
- **THEN** `formatted_body` links `https://matrix.to/#/@alice:s` with text `Alice`, and `m.mentions.user_ids` contains `@alice:s`

#### Scenario: Unknown mention
- **WHEN** the mentioned user's display name is unknown
- **THEN** the id stays plain text and is not in `m.mentions`

#### Scenario: Mention uses the room's name
- **WHEN** the body is `hi @alice:s`, sent to `!r:s` where `@alice:s` is `Ally`, and `@alice:s` is `Alice` in another room
- **THEN** `formatted_body` links `https://matrix.to/#/@alice:s` with text `Ally`

#### Scenario: Mention name is escaped
- **WHEN** the body is `hi @alice:s` and Alice's display name is `A</a><img src=x>`
- **THEN** the link text in `formatted_body` is `A&lt;/a&gt;&lt;img src=x&gt;`, and no `<img>` element is produced

### Requirement: Reply and thread relations
A reply SHALL add `m.relates_to.m.in_reply_to.event_id = <effective id>`. A thread message SHALL set `m.relates_to = {rel_type:"m.thread", event_id:<root>, is_falling_back:true}`. When it is a reply it SHALL instead set `m.in_reply_to` and omit `is_falling_back`. A reply SHALL add the replied message's sender to `m.mentions.user_ids` (after any body mentions, without duplicates), unless that sender is the current user. An edit of a reply SHALL keep that sender in `m.new_content.m.mentions` when the replied message is loaded, and SHALL NOT add it to the top-level `m.mentions`.

#### Scenario: Reply to edited message
- **WHEN** replying to a message that was edited
- **THEN** `in_reply_to.event_id` is the original event id

#### Scenario: Reply mentions the replied-to sender
- **WHEN** the user replies `ok` to a message from `@bob:s`
- **THEN** `m.mentions.user_ids` is `["@bob:s"]`

#### Scenario: Reply sender merged with body mentions
- **WHEN** the user replies `hi @alice:s` (known display name) to a message from `@bob:s`
- **THEN** `m.mentions.user_ids` is `["@alice:s", "@bob:s"]`

#### Scenario: Replied-to sender already mentioned
- **WHEN** the user replies `hi @bob:s` (known display name) to a message from `@bob:s`
- **THEN** `m.mentions.user_ids` is `["@bob:s"]`

#### Scenario: Reply to own message
- **WHEN** the user replies `ok` to their own message
- **THEN** the content has no `m.mentions`

#### Scenario: Thread message without reply
- **WHEN** the user sends `ok` in a thread without replying to a message
- **THEN** the content has no `m.mentions`

#### Scenario: Reply inside a thread
- **WHEN** the user replies `ok` to a message from `@bob:s` inside a thread
- **THEN** `m.relates_to` has `m.in_reply_to` and no `is_falling_back`, and `m.mentions.user_ids` is `["@bob:s"]`

#### Scenario: Edit of a reply
- **WHEN** the user edits their reply to a loaded message from `@bob:s`
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level content has no `m.mentions`

### Requirement: Edit event
An edit SHALL send `{msgtype:"m.text", body:"* "+body, "m.new_content":<the text message content>, "m.relates_to":{rel_type:"m.replace", event_id:<edit_data.id or id>}}`.

#### Scenario: Edit body
- **WHEN** the user edits a message to `fixed`
- **THEN** the event body is `* fixed` and `m.new_content.body` is `fixed`

### Requirement: Attachment message
With an attachment, `msgtype` SHALL come from the mimetype (`image/*` → `m.image`, `video/*` → `m.video`, `audio/*` → `m.audio`, otherwise `m.file`). It includes `filename`, `url` (mxc) and `info {mimetype, size}`. The typed text is the body (caption).

#### Scenario: PDF upload
- **WHEN** the attachment mimetype is `application/pdf`
- **THEN** `msgtype` is `m.file`

### Requirement: Own message not new
After a successful send, the room's `fully_read` SHALL be set to the returned event id, so the user's own message never shows as new.

#### Scenario: Send then render
- **WHEN** the user sends a message
- **THEN** no "New messages" marker appears above it

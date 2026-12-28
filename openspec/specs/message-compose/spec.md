# message-compose Specification

## Purpose

Gives the user a markdown compose buffer for writing new messages, replies, thread messages, edits and attachment captions, with mention completion. It also defines the exact Matrix events sent for each case.

## Requirements

### Requirement: Compose window
The compose buffer SHALL be temporary and open in a fixed window 10 lines high below the room window, with word wrap, no line numbers and a highlighted current line. Closing it SHALL give the height back to the room window and, when the compose window is selected, return focus to the room window. Closing it while another window is selected SHALL NOT move focus.

#### Scenario: Cancel compose
- **WHEN** the user presses `C-c C-k`
- **THEN** the compose buffer is killed and the room window gets focus and its original height back

#### Scenario: Closed while the user is elsewhere
- **WHEN** the user sends an edit, moves to another window, or starts a command that reads from the minibuffer, and the send then succeeds
- **THEN** the compose buffer and its window are gone and the selected window does not change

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
Edit mode SHALL prefill the message's edit text (see "Edit text") with all its lines, empty lines included, removing only the newlines at its start and end, with point at the end. When the edit carries an attachment whose filename equals the message's plain `content`, the content is not a caption and the buffer SHALL start empty. Other modes start empty and focused. The buffer SHALL have markdown highlighting.

#### Scenario: Edit prefill
- **WHEN** the user edits a message with content `hello\nworld`
- **THEN** the compose buffer contains those two lines and point is at the end

#### Scenario: Edit prefill keeps empty lines
- **WHEN** the user edits a message with content `Hello!\n\nHow are you?`
- **THEN** the compose buffer contains `Hello!\n\nHow are you?`
- **AND** sending it unchanged sends `body` `Hello!\n\nHow are you?` in `m.new_content`

#### Scenario: Empty lines inside a code block
- **WHEN** the user edits a message with content ```` ```\na\n\nb\n``` ````
- **THEN** the compose buffer contains ```` ```\na\n\nb\n``` ````

#### Scenario: Newlines at the edges are removed
- **WHEN** the user edits their message whose `formatted_body` is `<pre><code class="language-r">x</code></pre>`, from another client
- **THEN** the compose buffer contains ```` ```r\nx\n``` ````, with no empty line before or after it

#### Scenario: Paragraphs from another client
- **WHEN** the user edits their message with body `Hello!\n\nHow are you?` and `formatted_body` `<p>Hello!</p><p>How <b>are</b> you?</p>`
- **THEN** the compose buffer contains `Hello!\n\nHow **are** you?`

#### Scenario: Edit of an attachment with a caption
- **WHEN** the user edits an attachment message with filename `a.png` and content `nice view`
- **THEN** the compose buffer contains `nice view`

#### Scenario: Edit of an attachment without a caption
- **WHEN** the user edits an attachment message with filename `a.png` and content `a.png`
- **THEN** the compose buffer is empty

### Requirement: Mention completion
After `@`, `completion-at-point` SHALL offer the room's members except the user, matched case-insensitively against user id or display name. Each candidate SHALL show the user id with the display name beside it. Choosing one SHALL insert the user id. The display name SHALL be the member's display name in the compose buffer's room. Completion SHALL keep the typed text when several members match, and the offered list SHALL narrow as the typed text grows.

#### Scenario: Complete by display name
- **WHEN** the user types `@ali` and Alice is `@alice:s`
- **THEN** `@alice:s` is offered, shown with `Alice`

#### Scenario: Complete by the room's name
- **WHEN** `@alice:s` is `Ally` in the compose buffer's room and `Alice` in another room with a newer member event, and the user types `@all`
- **THEN** `@alice:s` is offered, shown with `Ally`

#### Scenario: Several members match by display name
- **WHEN** the room has `@jane:s` "Jane Smith" and `@john:s` "John Smith", the user types `hi @smith` and asks for completion
- **THEN** the buffer text stays `hi @smith` and both members are offered

#### Scenario: Insert the user id
- **WHEN** the user types `hi @jane` and chooses `@jane:s` "Jane Smith"
- **THEN** the buffer text is `hi @jane:s`

#### Scenario: Sole match completes
- **WHEN** only `@jane:s` matches the typed `@ja` and the user asks for completion
- **THEN** the buffer text becomes `@jane:s`

#### Scenario: Narrowing while typing
- **WHEN** a completion UI that keeps the completion table queries it with `@smith` and then with `@jo`
- **THEN** the second query offers only `@john:s`

#### Scenario: Member without a known display name
- **WHEN** `@bob:s` has no display name and the user types `@bo`
- **THEN** `@bob:s` is offered without a name beside it, and choosing it inserts `@bob:s`

### Requirement: Mention completion start
Mention completion SHALL start only when the `@` is at the start of a line or follows whitespace or one of `(`, `[`, `{`, `"`, `'`. After any other character, mention completion SHALL NOT start, the buffer text SHALL stay unchanged, and the other completion functions SHALL run.

#### Scenario: At sign inside a word
- **WHEN** the room has `@jane:s` "Jane Smith" and the user types `foo@ja` (or `mail jo.doe@ja`) and asks for completion
- **THEN** no member is offered and the buffer text is unchanged

#### Scenario: At sign after a slash
- **WHEN** the room has `@jane:s` "Jane Smith" and the user types `https://example.org/@ja` and asks for completion
- **THEN** no member is offered and the buffer text is unchanged

#### Scenario: At sign after an opening parenthesis
- **WHEN** the room has `@jane:s` "Jane Smith", the user types `ask (@ja` and asks for completion
- **THEN** the buffer text becomes `ask (@jane:s`

#### Scenario: At sign at line start or after whitespace
- **WHEN** the room has `@jane:s` "Jane Smith" and the user types `@ja` at the start of a line, or `hi @ja`, and asks for completion
- **THEN** `@jane:s` is completed

### Requirement: Send and cancel keys
`C-c C-c` SHALL send and `C-c C-k` SHALL cancel. Sending joins lines with `\n`, does nothing if the text is empty and there is no attachment, and otherwise sends. The buffer of a new message closes at once; that of an edit closes once it is sent. When the user cannot send `m.room.message` in the compose buffer's room, `C-c C-c` SHALL show `You do not have permission to post to this room`, send nothing, and keep the buffer open with its text.

#### Scenario: Empty send
- **WHEN** the buffer is empty and there is no attachment
- **THEN** nothing is sent and the buffer stays open

#### Scenario: Permission lost while composing
- **WHEN** the user wrote `hello` in a compose buffer, the room's power levels then changed so they cannot send `m.room.message`, and they press `C-c C-c`
- **THEN** `You do not have permission to post to this room` is shown, nothing is sent, and the compose buffer stays open containing `hello`

### Requirement: Text message request
A message SHALL be sent as `PUT /rooms/<r>/send/m.room.message/<txn>` with a unique per-client txn prefix. The content SHALL be `{msgtype:"m.text", body:<raw markdown>, format:"org.matrix.custom.html", formatted_body:<html>, "m.mentions":{user_ids}}`.

#### Scenario: Plain text message request
- **WHEN** the user sends `hello` in room `!r:s`
- **THEN** a `PUT /rooms/!r:s/send/m.room.message/<txn>` request is sent whose content has `msgtype` `m.text`, `body` `hello` and `format` `org.matrix.custom.html`

### Requirement: Mention links in sent messages
In the HTML of a sent message, `@user:server` SHALL become a `matrix.to` link with the display name, and be listed in `m.mentions`, only when the display name is known (differs from the id). Which text is a `@user:server` mention is defined in "Mention extent". The display name in the link SHALL be HTML-escaped. The display name is the mentioned user's display name in the room the message is sent to.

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

### Requirement: Mention extent
A mention in the body SHALL be `@`, a localpart of `a-z`, `A-Z`, `0-9`, `.`, `_`, `=`, `-`, `/` and `+`, `:`, and a server name: dot-separated labels of `[a-zA-Z0-9-]` or a bracketed IPv6 literal, with an optional `:` and digits port. It SHALL end where that grammar ends, so punctuation after it is not part of the user id. A user id inside inline code, a fenced code block, or a markdown link's text or URL SHALL NOT be a mention.

#### Scenario: Mention followed by punctuation
- **WHEN** the body is `hi @bob:s, there` and Bob's display name is known
- **THEN** `formatted_body` is `hi <a href="https://matrix.to/#/@bob:s">Bob</a>, there` and `m.mentions.user_ids` is `["@bob:s"]`
- **AND** the same holds when the `,` is `.`, `!`, `?`, `)`, `:` or `;`

#### Scenario: Server name with dots and a port
- **WHEN** the body is `ask @bob:matrix.org. or @carol:host:8448!` and both display names are known
- **THEN** `m.mentions.user_ids` is `["@bob:matrix.org", "@carol:host:8448"]`, and the `.` and `!` stay plain text after the links

#### Scenario: Localpart with dots
- **WHEN** the body is `hi @first.last:s, there` and the display name of `@first.last:s` is `First`
- **THEN** `formatted_body` is `hi <a href="https://matrix.to/#/@first.last:s">First</a>, there` and `m.mentions.user_ids` is `["@first.last:s"]`

#### Scenario: Mention at the end of a line
- **WHEN** the body is `hi @bob:s\nthere` and Bob's display name is known
- **THEN** `formatted_body` is `hi <a href="https://matrix.to/#/@bob:s">Bob</a><br />there`

#### Scenario: Mention inside code
- **WHEN** the body is `` run `@bob:s` `` and Bob's display name is known
- **THEN** `formatted_body` is `run <code>@bob:s</code>` and the content has no `m.mentions`

#### Scenario: User id inside a markdown link
- **WHEN** the body is `[profile](https://matrix.to/#/@bob:s)` and Bob's display name is known
- **THEN** `formatted_body` is `<a href="https://matrix.to/#/@bob:s">profile</a>` and the content has no `m.mentions`

### Requirement: Reply relation
A reply SHALL add `m.relates_to.m.in_reply_to.event_id = <effective id>`.

#### Scenario: Reply to edited message
- **WHEN** replying to a message that was edited
- **THEN** `in_reply_to.event_id` is the original event id

### Requirement: Thread relation
A thread message SHALL set `m.relates_to = {rel_type:"m.thread", event_id:<root>, is_falling_back:true}`. When it is a reply it SHALL instead set `m.in_reply_to` and omit `is_falling_back`.

#### Scenario: Reply inside a thread
- **WHEN** the user replies `ok` to a message from `@bob:s` inside a thread
- **THEN** `m.relates_to` has `m.in_reply_to` and no `is_falling_back`, and `m.mentions.user_ids` is `["@bob:s"]`

### Requirement: Reply mentions the replied-to sender
A reply SHALL add the replied message's sender to `m.mentions.user_ids` (after any body mentions, without duplicates), unless that sender is the current user.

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

### Requirement: Edit of a reply mentions the replied-to sender
An edit of a reply SHALL keep the replied message's sender in `m.new_content.m.mentions` when the replied message is loaded. It SHALL be in the top-level `m.mentions` only when the edited version did not mention it (see Edit event).

#### Scenario: Edit of a reply
- **WHEN** the user edits their reply, whose mentions are `["@bob:s"]`, to a loaded message from `@bob:s`
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `[]`

#### Scenario: Edit of a reply that did not mention its sender
- **WHEN** the user edits their reply, whose mentions are empty, to a loaded message from `@bob:s`
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `["@bob:s"]`

### Requirement: Edit event
An edit SHALL send `{msgtype:<see Edit msgtype>, body:"* "+body, "m.new_content":<the text content>, "m.mentions":{user_ids:<new>}, "m.relates_to":{rel_type:"m.replace", event_id:<edit_data.id or id>}}`. `m.new_content` SHALL have no `m.relates_to`, even from a thread, and always the full `m.mentions` of the new text, `[]` when none. The top-level `m.mentions` SHALL always be present; `<new>` lists, in order, those users absent from the edited message's mentions (none unless a list).

#### Scenario: Edit body
- **WHEN** the user edits a message to `fixed`
- **THEN** the event body is `* fixed` and `m.new_content.body` is `fixed`

#### Scenario: Edit adds a mention
- **WHEN** the user edits a message with no mentions from `hi` to `hi @alice:s` (known display name)
- **THEN** the top-level `m.mentions.user_ids` is `["@alice:s"]` and `m.new_content.m.mentions.user_ids` is `["@alice:s"]`

#### Scenario: Edit keeps existing mentions
- **WHEN** the user edits a message whose mentions are `["@alice:s"]` to `hello @alice:s`
- **THEN** the top-level `m.mentions.user_ids` is `[]` and `m.new_content.m.mentions.user_ids` is `["@alice:s"]`

#### Scenario: Edit without mentions
- **WHEN** the user edits a message with no mentions to `fixed`
- **THEN** the top-level `m.mentions.user_ids` is `[]` and `m.new_content.m.mentions.user_ids` is `[]`, both serialized as JSON arrays

#### Scenario: Malformed edited-message mentions
- **WHEN** the edited message's mentions are not a list (for example a string) and the user edits it to `hi @alice:s`
- **THEN** the edit is sent with the top-level `m.mentions.user_ids` `["@alice:s"]`

#### Scenario: Edit from a thread
- **WHEN** the user edits a message from a thread buffer with root `$root`
- **THEN** `m.new_content` has no `m.relates_to`, and the top-level `m.relates_to` is `{rel_type:"m.replace", event_id:<edited id>}`

### Requirement: Stored mentions after a sent edit
When the server accepts an edit, the edited message's stored mentions SHALL become those of its `m.new_content`, so a further edit sent before the first comes back through sync does not mention the same users again. A failed edit SHALL leave them unchanged.

#### Scenario: Two quick edits
- **WHEN** the user edits a message with no mentions to `hi @alice:s` (known display name), the server accepts it, and the user edits it again to `hey @alice:s` before the first edit comes back through sync
- **THEN** the first edit's top-level `m.mentions.user_ids` is `["@alice:s"]` and the second's is `[]`

#### Scenario: Failed edit
- **WHEN** the server rejects an edit that adds `@alice:s` to a message whose mentions are `["@bob:s"]`
- **THEN** the message's stored mentions stay `["@bob:s"]`

### Requirement: Edit of a reply whose replied message is not loaded
When the replied-to message of the reply being edited is not loaded yet, the edit SHALL keep in `m.new_content.m.mentions` the edited version's mentions whose user ids do not appear in the edited version's body text. They go after the new body mentions, without duplicates and never the current user. Being already mentioned, they SHALL NOT be in the top-level `m.mentions`.

#### Scenario: Edit of a reply whose replied message is not loaded
- **WHEN** the user edits their reply `ok`, whose mentions are `["@bob:s"]`, to `fixed` while the replied message is not loaded yet
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `[]`

#### Scenario: Unloaded reply edit keeps the sender after body mentions
- **WHEN** the user edits their reply `ok`, whose mentions are `["@bob:s"]`, to `hi @alice:s` (known display name) while the replied message is not loaded yet
- **THEN** `m.new_content.m.mentions.user_ids` is `["@alice:s", "@bob:s"]` and the top-level `m.mentions.user_ids` is `["@alice:s"]`

#### Scenario: Unloaded reply edit drops a removed body mention
- **WHEN** the user edits their reply `hi @alice:s`, whose mentions are `["@alice:s", "@bob:s"]`, to `hi` while the replied message is not loaded yet
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `[]`

#### Scenario: Unloaded reply edit with no mentions
- **WHEN** the user edits their reply, whose mentions are empty, to `fixed` while the replied message is not loaded yet
- **THEN** `m.new_content.m.mentions.user_ids` is `[]` and the top-level `m.mentions.user_ids` is `[]`

#### Scenario: Later edit after the replied message loads
- **WHEN** the user edits their reply, whose mentions are `["@bob:s"]`, while the replied message from `@bob:s` is not loaded, the server accepts it, the replied message then loads, and the user edits the reply again
- **THEN** the second edit's top-level `m.mentions.user_ids` is `[]` and its `m.new_content.m.mentions.user_ids` is `["@bob:s"]`

### Requirement: Attachment message
With an attachment, `msgtype` SHALL come from the attachment type when it is `image`, `video`, `audio` or `file`, else from the mimetype (`image/*`, `video/*`, `audio/*`, else `m.file`). The content has `filename` (see Attachment filename), the mxc `url`, or for an encrypted attachment the `file` object with that URL, never both, and `info` (see Attachment info). The typed text is the caption; when blank, `body` SHALL be the filename (or `attachment`), with no `format` or `formatted_body`.

#### Scenario: PDF upload
- **WHEN** the attachment mimetype is `application/pdf`
- **THEN** `msgtype` is `m.file`

#### Scenario: Type wins over a missing mimetype
- **WHEN** the attachment has type `image` and no mimetype
- **THEN** `msgtype` is `m.image`

#### Scenario: Type wins over a conflicting mimetype
- **WHEN** the attachment has type `file` and mimetype `image/png`
- **THEN** `msgtype` is `m.file`

#### Scenario: Unknown type falls back to the mimetype
- **WHEN** the attachment has no type, or a type outside `image`, `video`, `audio` and `file`, and mimetype `video/mp4`
- **THEN** `msgtype` is `m.video`

#### Scenario: Attachment sent without a caption
- **WHEN** the user sends the attachment `a.png` (`image/png`) from an empty compose buffer
- **THEN** the content has `msgtype` `m.image`, `body` `a.png`, `filename` `a.png`, and no `format` or `formatted_body`

#### Scenario: Whitespace-only caption counts as blank
- **WHEN** the user sends the attachment `r.pdf` with a caption made only of spaces and newlines
- **THEN** the content has `body` `r.pdf` and no `format` or `formatted_body`

#### Scenario: Attachment with a caption
- **WHEN** the user sends the attachment `a.png` with the caption `look **here**`
- **THEN** the content has `body` `look **here**`, `format` `org.matrix.custom.html` and a `formatted_body` with the HTML of the caption

#### Scenario: Attachment without a filename
- **WHEN** a message with an attachment that has no filename and a blank body is forwarded
- **THEN** the content has `body` `attachment` and no `format` or `formatted_body`

#### Scenario: Encrypted attachment
- **WHEN** the user sends the encrypted upload of `a.png` (`mxc://s/enc`)
- **THEN** the content has no `url`, and its `file` has `url` `mxc://s/enc`, `v` `v2`, and the `key`, `iv` and `hashes` that decrypt the uploaded file

### Requirement: Attachment info
The `info` of an attachment message SHALL have `mimetype` only when it is a string and `size` only when it is a non-negative integer, never `null`, plus `w`, `h`, `duration`, `thumbnail_url` and `thumbnail_info` only when present. An encrypted thumbnail SHALL be sent as `thumbnail_file` instead of `thumbnail_url`. For an encrypted attachment, `mimetype` and `size` SHALL be those of the original file. When `info` would have no keys, the content SHALL have no `info` key.

#### Scenario: Uploaded file has only mimetype and size
- **WHEN** the user sends a freshly uploaded attachment
- **THEN** `info` has exactly the keys `mimetype` and `size`

#### Scenario: Attachment with dimensions and a thumbnail
- **WHEN** the attachment has width 640, height 480, duration 5000 and a thumbnail `mxc://s/t` of 320x240 `image/jpeg`
- **THEN** `info` has `w` 640, `h` 480, `duration` 5000, `thumbnail_url` `mxc://s/t` and `thumbnail_info` `{w:320, h:240, mimetype:"image/jpeg"}`

#### Scenario: Unknown size is left out
- **WHEN** the attachment has mimetype `application/pdf` and no size, or a size that is not a non-negative integer
- **THEN** `info` is `{mimetype:"application/pdf"}` and the sent JSON does not contain `"size"`

#### Scenario: Unknown mimetype is left out
- **WHEN** the attachment has size 10 and no mimetype, or a mimetype that is not a string
- **THEN** `info` is `{size:10}` and the sent JSON does not contain `"mimetype"`

#### Scenario: Attachment with no known info
- **WHEN** the attachment has only an mxc url, with no mimetype, size, dimensions, duration or thumbnail
- **THEN** the content has no `info` key and the sent JSON does not contain `null`

#### Scenario: Encrypted upload
- **WHEN** the user sends the encrypted upload of a 2048-byte PNG
- **THEN** `info` is `{mimetype:"image/png", size:2048}`

#### Scenario: Encrypted thumbnail
- **WHEN** an encrypted video with an encrypted thumbnail is sent again
- **THEN** `info` has `thumbnail_file` with the URL and key of the thumbnail, `thumbnail_info`, and no `thumbnail_url`

### Requirement: Edit with an attachment
An edit that carries an attachment SHALL put in `m.new_content` the caption content with the attachment's `msgtype` (as for an attachment message), `filename` (only when present), `url` or `file`, and `info` built as in "Attachment info". The outer content SHALL stay the text fallback of an edit: `msgtype` `m.text`, `body` `"* "`+caption, the top-level `m.mentions` and the `m.replace` relation, without `filename`, `url`, `file` or `info`.

#### Scenario: Edit replaces the attachment
- **WHEN** a message is edited to the caption `new caption` with the attachment `r.pdf` (`mxc://s/f`, `application/pdf`, size 10)
- **THEN** `m.new_content` has `msgtype` `m.file`, `body` `new caption`, `filename` `r.pdf`, `url` `mxc://s/f` and `info` `{mimetype:"application/pdf", size:10}`

#### Scenario: Outer content is a text fallback
- **WHEN** a message is edited to the caption `new caption` with an `image/png` attachment
- **THEN** the outer content has `msgtype` `m.text`, `body` `* new caption`, `m.relates_to` `{rel_type:"m.replace", event_id:<edited id>}`, and no `filename`, `url` or `info`

#### Scenario: Received by neoment
- **WHEN** neoment receives such an edit of a message it shows
- **THEN** the message shows the new caption and the new attachment

#### Scenario: Attachment without mimetype or size
- **WHEN** a message is edited with an attachment that has no type, mimetype or size
- **THEN** `m.new_content` has `msgtype` `m.file` and no `info` key, and the content serializes to JSON without `null`

#### Scenario: Edit keeps the optional info
- **WHEN** a message is edited with a video attachment that has width 1280, height 720, duration 5000 and a thumbnail `mxc://s/t`
- **THEN** `m.new_content.info` has `w` 1280, `h` 720, `duration` 5000 and `thumbnail_url` `mxc://s/t`, plus `mimetype` and `size` when the attachment has them

#### Scenario: Edit with an encrypted attachment
- **WHEN** a message is edited to the caption `new caption` with an encrypted attachment
- **THEN** `m.new_content` has its `file` object and no `url`, and the outer content has neither

### Requirement: Edit with an attachment and a blank caption
An edit that carries an attachment and has a blank caption SHALL use the attachment's filename (or `attachment` when it has no non-blank filename) as the caption, both as `m.new_content.body` and in the outer fallback `body` `"* "`+caption, and `m.new_content` SHALL have no `format` or `formatted_body`.

#### Scenario: Edit with a blank caption
- **WHEN** a message is edited to a blank caption with the attachment `r.pdf`
- **THEN** `m.new_content` has `body` `r.pdf` and no `format` or `formatted_body`, and the outer content has `body` `* r.pdf`

### Requirement: Own message not new
After a successful send, the room's `fully_read` SHALL be set to the returned event id, so the user's own message never shows as new.

#### Scenario: Send then render
- **WHEN** the user sends a message
- **THEN** no "New messages" marker appears above it

### Requirement: Attachment filename
An attachment message, or the `m.new_content` of an edit with an attachment, SHALL include `filename` only when the attachment's filename is a non-empty string. Otherwise the `filename` key SHALL be absent, never null or an empty object.

#### Scenario: No filename
- **WHEN** the attachment has no filename (absent, nil, empty, or not a string)
- **THEN** the content has no `filename` key, and its JSON never contains `"filename":{}`

### Requirement: Edit of an attachment with a cleared caption
When the user clears the prefilled caption of an edit that carries an attachment, the edit SHALL keep the attachment and use its filename as the body, as for any blank caption (see "Edit with an attachment and a blank caption").

#### Scenario: Remove a caption
- **WHEN** the user edits their attachment message `a.png` with caption `old`, deletes all the text and sends
- **THEN** `m.new_content` has `msgtype` `m.image`, `body` `a.png`, `filename` `a.png`, the original `url`, and no `format` or `formatted_body`, and the outer content has `body` `* a.png`

### Requirement: Edit text
A message's edit text SHALL be its plain `content` when it has no formatted content, or when its formatted content equals the HTML a message with that `content` would be sent with to the same room (see "Mention links in sent messages"), comparing user mention links by user id only. Otherwise it SHALL be the formatted content as editable markdown (see "Editable markdown"), each link to `https://matrix.to/#/<user id>` replaced by that user id, even when its text holds brackets.

#### Scenario: Formatting from another client
- **WHEN** the user edits their message with body `see docs` and `formatted_body` `see <strong>docs</strong>`
- **THEN** the compose buffer contains `see **docs**`
- **AND** sending it unchanged sends `formatted_body` `see <strong>docs</strong>` in `m.new_content`

#### Scenario: Formatted caption
- **WHEN** the user edits their image message `a.png` with body `nice view` and `formatted_body` `<em>nice</em> view`
- **THEN** the compose buffer contains `*nice* view`

#### Scenario: Message written in neoment
- **WHEN** the user edits their message with body `my_var here` and the `formatted_body` neoment sent for it
- **THEN** the compose buffer contains `my_var here`

#### Scenario: Plain message
- **WHEN** the user edits their message with body `hello` and no `formatted_body`
- **THEN** the compose buffer contains `hello`

#### Scenario: Mention pill becomes the user id
- **WHEN** the user edits their message with body `hi Alice, see this` and `formatted_body` `hi <a href="https://matrix.to/#/@alice:s">Alice</a>, see <em>this</em>`
- **THEN** the compose buffer contains `hi @alice:s, see *this*`
- **AND** when Alice's display name is known, sending it unchanged lists `@alice:s` in `m.new_content.m.mentions.user_ids`

#### Scenario: Mention with a changed display name
- **WHEN** the user edits their neoment message `> quoted\nhi @alice:s`, sent when Alice was `Alice`, and Alice is now `Alicia`
- **THEN** the compose buffer contains `> quoted\nhi @alice:s`, the plain body unchanged

#### Scenario: Pill with brackets in the display name
- **WHEN** the user edits their message with `formatted_body` `<b>hi</b> <a href="https://matrix.to/#/@carol:s">[Discord] Carol</a>`
- **THEN** the compose buffer contains `**hi** @carol:s`

#### Scenario: Other matrix.to links stay links
- **WHEN** the user edits their message whose `formatted_body` is `go <a href="https://matrix.to/#/#room:s">here</a> <b>now</b>`
- **THEN** the compose buffer contains `go [here](https://matrix.to/#/#room:s) **now**`

#### Scenario: Reply fallback is not prefilled
- **WHEN** the user edits their reply written in another client, with body `> <@bob:s> hi\n\nhello` and `formatted_body` `<mx-reply><blockquote>hi</blockquote></mx-reply><b>hello</b>`
- **THEN** the compose buffer contains `**hello**`

### Requirement: Editable markdown
The edit text's markdown SHALL be the conversion forwarding uses, except that blockquotes SHALL become `> ` lines, spoilers `>!text<!` and custom emoticons their title or alt text, so that sending the edit text unchanged keeps quotes and spoilers. What forwarding and the timeline show SHALL be unchanged.

#### Scenario: Blockquote
- **WHEN** the user edits their message with body `> quoted\n\nanswer` and `formatted_body` `<blockquote>quoted</blockquote><b>answer</b>`
- **THEN** the compose buffer contains `> quoted\n**answer**`, which sends a `<blockquote>`

#### Scenario: Spoiler
- **WHEN** the user edits their message with `formatted_body` `see <span data-mx-spoiler="plot">secret</span>`
- **THEN** the compose buffer contains `see >!secret<!`, which sends `see <span data-mx-spoiler>secret</span>`

#### Scenario: Custom emoticon
- **WHEN** the user edits their message with `formatted_body` `<img data-mx-emoticon src="mxc://s/p" alt=":party:" title=":party:"> <b>done</b>`
- **THEN** the compose buffer contains `:party: **done**`

### Requirement: Kept mentions of an edit
When an edit keeps the stored mentions that its text does not name (an edit of a reply whose replied-to message is not loaded), the named users SHALL be those of the message's edit text.

#### Scenario: Pill named in the edit text
- **WHEN** the user edits their reply to an unloaded message, with body `hi Bob`, `formatted_body` `hi <a href="https://matrix.to/#/@bob:s">Bob</a>` and stored mentions `@bob:s`
- **THEN** `@bob:s` is named by the edit text and is not kept as an unnamed mention

### Requirement: Emoji completion with other completion functions
When at least one emoji name contains the typed text, `completion-at-point` SHALL use emoji completion, even when no name starts with that text and other completion functions (such as spell checking) are registered after it. Completion SHALL keep the typed text when several emoji match and SHALL insert the emoji when only one matches. When no emoji matches, the other completion functions SHALL run.

#### Scenario: Word inside the name without a prefix match
- **WHEN** the user types `lol :tears_of`, a spell-checking completion function is registered after emoji completion, and the user asks for completion with the default completion UI
- **THEN** the buffer text stays `lol :tears_of` and `:face_with_tears_of_joy:` and `:cat_with_tears_of_joy:` are offered

#### Scenario: Sole match inside the name
- **WHEN** the user types `hi :exhal` and asks for completion
- **THEN** the buffer text becomes `hi 😮‍💨`

#### Scenario: No emoji matches
- **WHEN** the user types `lol :zzqx` and a completion function registered after emoji completion can complete `zzqx`
- **THEN** that completion function answers

### Requirement: Edit msgtype
An edit without an attachment SHALL use the edited message's msgtype when it is `m.emote` or `m.notice`, both as the `msgtype` of `m.new_content` and of the outer `"* "` fallback. Any other msgtype, or none recorded, SHALL give `m.text`. An edit with an attachment keeps the msgtype rules of "Edit with an attachment".

#### Scenario: Edit of an emote
- **WHEN** the user edits a message of msgtype `m.emote` to `waves`
- **THEN** the outer content and `m.new_content` both have `msgtype` `m.emote`, the event body is `* waves` and `m.new_content.body` is `waves`

#### Scenario: Edit of a notice
- **WHEN** the user edits a message of msgtype `m.notice` to `build passed`
- **THEN** the outer content and `m.new_content` both have `msgtype` `m.notice`

#### Scenario: Edit of a message with another or no msgtype
- **WHEN** the user edits a message whose msgtype is `m.text`, an unknown string such as `org.example.custom`, or not recorded
- **THEN** the outer content and `m.new_content` both have `msgtype` `m.text`

#### Scenario: Attachment msgtype wins
- **WHEN** an edit carries an `image/png` attachment and the edited message's recorded msgtype is `m.notice`
- **THEN** `m.new_content` has `msgtype` `m.image` and the outer content has `msgtype` `m.text`, as in "Edit with an attachment"

### Requirement: Emoji completion
After `:` and a name prefix, `completion-at-point` SHALL offer entries of the emoji table whose name contains the typed text, case-insensitively. Each candidate SHALL be shown as `:<name>:` annotated with the emoji. Choosing one SHALL replace the typed `:` and text with the emoji key itself, not the shortcode.

#### Scenario: Complete by a word inside the name
- **WHEN** the user types `lol :joy` and asks for completion
- **THEN** `:face_with_tears_of_joy:` and `:cat_with_tears_of_joy:` are offered, annotated with 😂 and 😹

#### Scenario: Insert the emoji
- **WHEN** the user types `nice :thumbs` and chooses `:thumbs_up:`
- **THEN** the buffer text is `nice 👍`

#### Scenario: Insert the standard heart
- **WHEN** the user types `:red_he` and chooses `:red_heart:`
- **THEN** the inserted text is ❤️ (U+2764 U+FE0F)

### Requirement: Emoji completion trigger
Emoji completion SHALL start only when the `:` is at the start of a line or follows whitespace, and is followed by at least two characters from `a-z`, `A-Z`, `0-9`, `_`, `+` and `-`. Otherwise it SHALL offer nothing, so other completions such as mentions still apply.

#### Scenario: Times and URLs
- **WHEN** point is after `10:30` or after `https://ex`
- **THEN** no emoji are offered

#### Scenario: Emoticon
- **WHEN** point is after `:D` or `:)`
- **THEN** no emoji are offered

#### Scenario: Start of a line
- **WHEN** the buffer starts with `:smi` and point is after it
- **THEN** emoji whose name contains `smi` are offered

### Requirement: Typing notification while composing
When the user changes the text of a compose buffer and it is not blank, the client SHALL send `PUT /_matrix/client/v3/rooms/{roomId}/typing/{userId}` with `{"typing": true, "timeout": 30000}` for the buffer's room, both ids percent-encoded. While the notice is active in that room, further changes SHALL send it again only when at least 20 seconds passed since it was last sent. Reply, thread and edit buffers SHALL send it for their room like any other. A failed typing request SHALL show no error.

#### Scenario: First change
- **WHEN** the user `@me:s` types `h` in a new compose buffer of room `!r:s`
- **THEN** `PUT /_matrix/client/v3/rooms/%21r%3As/typing/%40me%3As` is sent with `{"typing": true, "timeout": 30000}`

#### Scenario: Further changes within 20 seconds
- **WHEN** the user keeps typing for less than 20 seconds after `typing: true` was sent
- **THEN** no other typing request is sent

#### Scenario: Long message
- **WHEN** the user keeps typing without a pause of 10 seconds, and 20 seconds have passed since `typing: true` was sent
- **THEN** the next change sends `typing: true` again

#### Scenario: Thread message
- **WHEN** the user types in a compose buffer of a thread in `!r:s`
- **THEN** the typing notification is sent for `!r:s`

#### Scenario: Failed request
- **WHEN** the server answers a typing request with an error, such as `M_LIMIT_EXCEEDED`
- **THEN** no message is shown and the user can go on writing

### Requirement: End of the typing notification
While a typing notice is active, the client SHALL send `{"typing": false}` to the same endpoint once 10 seconds pass without a change, when the buffer's text becomes blank, when the user sends the message, or when the buffer is closed by cancelling or killing it. It SHALL send it once per notice, and nothing when no notice is active. The next change to non-blank text SHALL send `typing: true` at once.

#### Scenario: Pause
- **WHEN** the user types and then makes no change for 10 seconds
- **THEN** `{"typing": false}` is sent once

#### Scenario: Typing after a pause
- **WHEN** `typing: false` was sent after a pause and the user types again
- **THEN** `typing: true` is sent at once

#### Scenario: Text cleared
- **WHEN** the user types `hi` and deletes it
- **THEN** `{"typing": false}` is sent

#### Scenario: Buffer closed
- **WHEN** the user types and then presses `C-c C-c` or `C-c C-k`, or kills the buffer
- **THEN** `{"typing": false}` is sent once and nothing more is sent for that notice

#### Scenario: Send still waiting
- **WHEN** the user types, presses `C-c C-c` and the server has not answered the message yet
- **THEN** `{"typing": false}` has already been sent

#### Scenario: Closed without typing
- **WHEN** the user opens a compose buffer and cancels it without changing its text
- **THEN** no typing request is sent

### Requirement: One typing notice at a time
The active typing notice SHALL belong to the compose buffer changed last. Clearing or closing another compose buffer SHALL NOT end it. When the user starts typing in a compose buffer of another room, the client SHALL send `typing: false` for the previous room and `typing: true` for the new one.

#### Scenario: Two compose buffers for one room
- **WHEN** the user types in a reply buffer, then in a thread buffer of the same room, and closes the reply buffer
- **THEN** no `typing: false` is sent until the notice of the thread buffer ends

#### Scenario: Moving to another room
- **WHEN** the user types in a compose buffer of `!a:s` and, within 10 seconds, in one of `!b:s`
- **THEN** `typing: false` is sent for `!a:s` and `typing: true` for `!b:s`

### Requirement: When no typing notification starts
The client SHALL NOT send `typing: true` when the room is not joined, when the user cannot send `m.room.message` in it, or for the text an edit is prefilled with. Quitting Neoment, logging out or losing the session SHALL drop the active notice without sending `typing: false`: the server ends it after its timeout.

#### Scenario: Read-only room
- **WHEN** the user types in a compose buffer after losing the permission to send `m.room.message` in its room
- **THEN** no `typing: true` is sent

#### Scenario: Edit prefill
- **WHEN** the user opens an edit of a message with content `hello` and changes nothing
- **THEN** no typing request is sent

#### Scenario: Quit while typing
- **WHEN** the user runs `neoment-quit` just after typing in a compose buffer
- **THEN** no typing request is sent while or after quitting

#### Scenario: Session ended while typing
- **WHEN** the session ends within 10 seconds of the user typing in a compose buffer that stays open
- **THEN** no `typing: false` is sent for the ended session

### Requirement: Typing notification option
The option `neoment-send-typing-notifications` SHALL turn typing notifications on (`t`, the default) or off (`nil`). When it is `nil`, the client SHALL send no `typing: true`. A notice already active when the option is turned off SHALL still be ended.

#### Scenario: Turned off
- **WHEN** `neoment-send-typing-notifications` is `nil` and the user writes and sends a message
- **THEN** no typing request is sent

#### Scenario: Turned off while typing
- **WHEN** the user turns the option off while a typing notice is active, and closes the compose buffer
- **THEN** `{"typing": false}` is sent

### Requirement: Compose buffer while sending
After `C-c C-c` starts to send an edit, the compose buffer SHALL stay open, read-only and with `Sending...` in its mode line, and focus SHALL go to the room window at once. The buffer SHALL close when the server confirms the edit. This holds for edits only, which have no local echo.

#### Scenario: Waiting for the server
- **WHEN** the user changes a message to `hello`, presses `C-c C-c` and the server has not answered yet
- **THEN** the room window is selected, and the compose buffer still holds `hello`, is read-only and shows `Sending...`

#### Scenario: Send succeeds
- **WHEN** the server answers with the event id
- **THEN** the compose buffer is killed and the room window gets its height back

### Requirement: Failed send keeps the message
When sending an edit fails, the client SHALL show `Error sending message: <e>` and make the compose buffer editable again, with its text, edited message, thread and attachment unchanged. It SHALL NOT move focus. `C-c C-c` SHALL then send again. An error raised while starting the request, or quitting out of it with `C-g`, SHALL count as a failure.

#### Scenario: Network error
- **WHEN** the user sends an edit with the text `hello` and the request fails with `Network error`
- **THEN** `Error sending message: Network error` is shown, and the compose buffer is open and editable with the text `hello` and no `Sending...`

#### Scenario: Send again
- **WHEN** an edit of a thread message with the attachment `a.png` failed and the user presses `C-c C-c` in its buffer again
- **THEN** the edit is sent with the same body, edited message and attachment, and the buffer closes on success

#### Scenario: Failed edit
- **WHEN** an edit of message `$m` fails, and the user changes the text and sends it again
- **THEN** the new text is sent as a replacement of `$m`

#### Scenario: Request cannot start
- **WHEN** the request of an edit signals an error before it is sent, for example because curl is missing
- **THEN** the error is shown as a failed send and the buffer is editable with its text

### Requirement: Buffer closed while sending
Closing the compose buffer while its edit is being sent, with `C-c C-k` or by killing it, SHALL discard its text and SHALL NOT stop the send. If that send then fails, the client SHALL only show `Error sending message: <e>`.

#### Scenario: Closed and then failed
- **WHEN** the user sends an edit, closes the compose buffer before the answer, and the send fails with `Network error`
- **THEN** `Error sending message: Network error` is shown and no compose buffer is opened

#### Scenario: Closed and then sent
- **WHEN** the user closes the compose buffer of an edit before the answer and the send succeeds
- **THEN** no error is shown

### Requirement: No double send
While the edit of a compose buffer is being sent, `C-c C-c` SHALL send nothing and show `This message is already being sent`. When a failed edit is sent again from the same buffer with unchanged content, the request SHALL use the same transaction id, so that a server that had received it does not create a second event. Changed content SHALL use a new transaction id.

#### Scenario: Pressed twice
- **WHEN** the user returns to a compose buffer whose edit is being sent and presses `C-c C-c`
- **THEN** no second request is sent and `This message is already being sent` is shown

#### Scenario: Answer lost
- **WHEN** sending an edit with the text `hello` times out and the user sends it again unchanged
- **THEN** both requests have the same URL, transaction id included

#### Scenario: Changed before sending again
- **WHEN** sending an edit with the text `hello` fails and the user changes the text to `hello all` and sends it
- **THEN** the second request has another transaction id

#### Scenario: Same text in two messages
- **WHEN** the user sends `ok` from one compose buffer and then `ok` from another
- **THEN** the two requests have different transaction ids

### Requirement: Send without an answer
A send SHALL fail with an error when its request gets no complete answer within 60 seconds. When the session ends while an edit is being sent, its compose buffer SHALL become editable again with its text, since the result of that send is discarded.

#### Scenario: Dead connection
- **WHEN** the server never answers a send
- **THEN** after 60 seconds the send counts as failed: a new message is marked as not sent, and the buffer of an edit is editable with its text

#### Scenario: Session ended while sending
- **WHEN** the session expires while an edit with the text `hello` is being sent
- **THEN** the compose buffer stays open and editable with the text `hello`

### Requirement: Local echo of a new message
When the user sends a new message, a reply, a thread message or an attachment, the client SHALL show it in the timeline before the server answers, built from the content sent, and SHALL close the compose buffer and return to the room window at once. An echo SHALL be kept in memory only: it is never saved, and never counts as the room's last message or activity, or as the target of a read receipt or read marker.

#### Scenario: Waiting for the server
- **WHEN** the user writes `hello`, presses `C-c C-c` and the server has not answered yet
- **THEN** the compose buffer is gone, the room window is selected and the room's timeline ends with `hello` marked as being sent

#### Scenario: Echo of a reply
- **WHEN** the user replies `**yes** @bob:s` to a message
- **THEN** the echo shows the reply quote, the bold text and the mention as the final message does

#### Scenario: Echo of an attachment
- **WHEN** the user sends the image `a.png` with the caption `look`
- **THEN** the echo shows the image bubble with `a.png` and the caption

#### Scenario: Nothing else changes
- **WHEN** a room has an echo and the room is marked as read and the session is saved
- **THEN** the read receipt and fully read marker name the last received event, the rooms list shows the last received message, and `cache.json` does not hold the echo

### Requirement: Sending to a room the user is no longer in
When the user is no longer in the compose buffer's room, `C-c C-c` SHALL show `You are not in this room`, send nothing and keep the buffer open with its text.

#### Scenario: Room left while composing
- **WHEN** the user presses `C-c C-c` in a compose buffer after leaving its room, or after the session ended
- **THEN** `You are not in this room` is shown, nothing is sent, and the compose buffer keeps its text

### Requirement: Local echo of a forwarded message
Forwarding a message SHALL show its echo in the target room, with the same states, retry and discard as any other new message.

#### Scenario: Forward fails
- **WHEN** the user forwards a message to `dev` and the request fails
- **THEN** the message is shown in `dev` as not sent and can be sent again from there

### Requirement: Failed new message
When sending a new message fails, the client SHALL keep it in the timeline marked as not sent, with the reason, and show `Message to <room> not sent: <e>`. An error raised while starting the request, or quitting out of it with `C-g`, SHALL count as a failure. A failed message SHALL stay available while the room is joined, also after its buffer is closed and opened again. A failure reported after the message arrived through sync SHALL show nothing.

#### Scenario: Network error
- **WHEN** the user sends `hello` to `dev` and the request fails with `Network error`
- **THEN** `Message to dev not sent: Network error` is shown, `hello` stays in the timeline marked as not sent, and no compose buffer opens

#### Scenario: Request cannot start
- **WHEN** the request signals an error before it is sent, for example because curl is missing
- **THEN** the message is in the timeline marked as not sent

#### Scenario: Room closed meanwhile
- **WHEN** the user closes the room buffer while `hello` is being sent, the send fails, and the user opens the room again
- **THEN** the timeline shows `hello` marked as not sent

#### Scenario: Received although the answer was lost
- **WHEN** the event of a message arrives through sync and its request then times out
- **THEN** the message is shown once, as a normal message, and no error is shown

### Requirement: Failure after confirmation
A failure of one attempt to send a message, reported after the server confirmed another attempt, SHALL show nothing and change nothing.

#### Scenario: Late failure of an earlier attempt
- **WHEN** the user quits the start of a send with `C-g`, sends the message again, the server confirms it, and the first request then times out
- **THEN** the message stays confirmed and no error is shown

### Requirement: Fully read marker after sending
When the server confirms a new message, the client SHALL move the room's fully read marker to it, unless the server had already confirmed a message that was first sent later to the same room; then the marker SHALL stay where it is.

#### Scenario: Old message sent again
- **WHEN** the send of `one` failed although the server received it, `two` was then sent and confirmed as `$2`, and the user sends `one` again and gets `$1`
- **THEN** the fully read marker stays on `$2`

#### Scenario: Answers in reverse order
- **WHEN** the user sends `one` and then `two`, and the server confirms `two` first and then `one`
- **THEN** the fully read marker stays on `two`

### Requirement: Send a failed message again
Sending a failed message again SHALL send the same content, in an encrypted room encrypted again, with the same transaction id, so that a server that had received it does not create a second event, and mark it as being sent again. When the user can no longer send `m.room.message` in the room, it SHALL show `You do not have permission to post to this room` and keep the failed message. In an encrypted room it SHALL be refused as in "Send key in an encrypted room", keeping it.

#### Scenario: Answer lost
- **WHEN** a send of `hello` times out and the user sends it again
- **THEN** both requests have the same URL, transaction id included, and the same content

#### Scenario: Reply with an attachment
- **WHEN** a reply in a thread with the attachment `a.png` failed and the user sends it again
- **THEN** it is sent with the same body, reply target, thread and attachment, without a new upload

#### Scenario: Same text in two messages
- **WHEN** the user sends `ok` twice as two messages
- **THEN** the two requests have different transaction ids

#### Scenario: Room is encrypted
- **WHEN** a message with an unencrypted attachment failed because its room turned out to be encrypted and the user presses `y` on it
- **THEN** the refusal is shown, nothing is sent, and the message stays in the timeline as not sent

#### Scenario: Encrypted attachment
- **WHEN** sending an encrypted attachment failed and the user presses `y` on it with a ready helper
- **THEN** the same `file` object is sent encrypted with the same transaction id, without a new upload

#### Scenario: Answer lost in an encrypted room
- **WHEN** the send of the encrypted `hello` times out and the user presses `y` on it
- **THEN** both requests have the same URL, transaction id included, and neither holds `hello`

#### Scenario: Room encrypted after the failure
- **WHEN** `hello` failed with a network error in an unencrypted room, the room is then encrypted, and the user presses `y` on it with a ready helper
- **THEN** it is sent encrypted

### Requirement: Discard a failed message
Discarding a failed message SHALL remove it from the timeline and put its text, as written, in the kill ring, and show `Message discarded; its text is in the kill ring`.

#### Scenario: Write it again
- **WHEN** the user discards the failed message `**hello** all`, opens a compose buffer and yanks
- **THEN** the compose buffer holds `**hello** all`

### Requirement: Unsent messages when the session or room ends
When the session ends, or a room is left or removed, while new messages of that session or room are being sent or have failed, the client SHALL drop their echoes, append their texts with the room's name to the buffer `*neoment-unsent*`, and display that buffer without selecting it. `neoment-quit` SHALL discard them, as it discards unsent compose text.

#### Scenario: Session expires while sending
- **WHEN** the session expires while `hello` is being sent to `dev`
- **THEN** `*neoment-unsent*` shows `hello` and `dev`, and logging in again shows no echo

#### Scenario: Removed from the room
- **WHEN** the user is kicked from a room that has a failed message
- **THEN** its text is in `*neoment-unsent*`

#### Scenario: Confirmed message
- **WHEN** the session ends after the server confirmed a message that has not come back through sync yet
- **THEN** its text is not added to `*neoment-unsent*`

#### Scenario: Quit
- **WHEN** the user runs `neoment-quit` while a message is being sent and then runs `neoment`
- **THEN** no question is asked and no message is shown as being sent

### Requirement: New message while the encryption is checked
A new message sent to a room of unknown encryption SHALL show its local echo as being sent while the encryption is fetched. When the room turns out to be encrypted, a text message SHALL go on as an encrypted one. When the send is refused, the echo SHALL become a failed message with the refusal as its reason, so its text can be sent again or discarded to the kill ring.

#### Scenario: Room turns out encrypted
- **WHEN** the user sends `hello` to a room of unknown encryption, the fetch answers 200 and the helper is not ready
- **THEN** `hello` was never sent and is shown as not sent, with the reason

#### Scenario: Room turns out encrypted with a helper
- **WHEN** the user sends `hello` to a room of unknown encryption, the fetch answers 200 and the helper is ready
- **THEN** `hello` stays shown as being sent and is sent encrypted

#### Scenario: Check fails, then works
- **WHEN** the check of `hello` fails with a network error, the user presses `y` on it and the new fetch answers `404 M_NOT_FOUND`
- **THEN** `hello` is sent once

#### Scenario: Pressed again during the check
- **WHEN** the user presses `y` on the message while the encryption is being fetched
- **THEN** `This message is already being sent` is shown and the message is sent at most once

### Requirement: Edit while the encryption is checked
An edit sent to a room of unknown encryption SHALL keep its compose buffer, read-only as while it is being sent, during the fetch. When the room turns out to be encrypted, the edit SHALL go on as an encrypted one. When the send is refused the buffer SHALL become editable again with its text, and the reason SHALL be shown.

#### Scenario: Refused edit
- **WHEN** the user sends an edit to a room of unknown encryption, the fetch answers 200 and the helper is not ready
- **THEN** no edit is sent, the reason is shown and the compose buffer is editable with its text

#### Scenario: Room turns out encrypted with a helper
- **WHEN** the user sends an edit to a room of unknown encryption, the fetch answers 200 and the helper is ready
- **THEN** the edit is sent encrypted and the compose buffer closes

### Requirement: Send key in an encrypted room
In a room known to be encrypted, `C-c C-c` SHALL send a message or an edit, also with an encrypted attachment, as in any other room. For an attachment that is not encrypted, or when the helper is not ready, it SHALL show the refusal of matrix-encryption "No plaintext in encrypted rooms" or "Encryption not ready", send nothing, show no local echo, and keep the buffer open and editable with its text, reply or edited message, thread and attachment.

#### Scenario: Room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer for a new message, the room then became encrypted, the helper is ready, and they press `C-c C-c`
- **THEN** the compose buffer closes and `hello` is sent encrypted

#### Scenario: Edit in a room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer for an edit, the room then became encrypted, and they press `C-c C-c`
- **THEN** the edit is sent encrypted, and the compose buffer closes when the server confirmed it

#### Scenario: Failed edit
- **WHEN** encrypting an edit fails
- **THEN** the reason is shown, nothing is sent in plaintext, and the compose buffer is editable with its text, for sending it again

#### Scenario: Attachment in a room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer with an attachment that was uploaded unencrypted, the room then became encrypted, and they press `C-c C-c`
- **THEN** `This room is encrypted, but the file of this message is not` is shown, nothing is sent, no local echo is shown, and the compose buffer stays open and editable containing `hello`

#### Scenario: Helper stopped while composing
- **WHEN** encryption is turned off while the user writes `hello` in an encrypted room, and they press `C-c C-c`
- **THEN** `This room is encrypted and encryption is off` is shown and the buffer stays open with `hello`

#### Scenario: Encrypted attachment
- **WHEN** the user presses `C-c C-c` in a compose buffer with an encrypted attachment and the caption `look`
- **THEN** the buffer closes, the attachment with its caption is shown in the timeline as being sent, and it is sent encrypted

### Requirement: Local echo in an encrypted room
The local echo of a message for an encrypted room SHALL be shown as being sent from the send key until the server confirmed the encrypted event. When any step before that fails, it SHALL become a failed message with the reason, for sending it again or discarding it with the cursor on it.

#### Scenario: Key is being shared
- **WHEN** the room key of a message is being sent to the devices of the members
- **THEN** the message is shown as being sent, with its text

#### Scenario: Failed step
- **WHEN** fetching the members for `hello` fails with 500
- **THEN** `hello` is shown as not sent with a reason, and `k` on it puts `hello` in the kill ring

#### Scenario: Written to disk
- **WHEN** the session is saved while `hello` is being sent to an encrypted room
- **THEN** no file of Neoment holds `hello`

### Requirement: Send key for an edit of an encrypted message
For an edit of a message that has decrypted parts, in a room not known to be encrypted, `C-c C-c` SHALL show `Encrypted messages cannot be edited`, send nothing, and keep the buffer open and editable with its text.

#### Scenario: Room joined again while editing
- **WHEN** the user edits their decrypted message, the room is left and joined again so that its encryption is unknown, the server would answer 404 for its encryption, and they press `C-c C-c`
- **THEN** `Encrypted messages cannot be edited` is shown, nothing is sent, and the compose buffer stays open and editable with its text

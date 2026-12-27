# Spec Delta

## MODIFIED Requirements

### Requirement: Encrypted message placeholder
An `m.room.encrypted` event SHALL add a timeline message with the event's id, sender and timestamp and a placeholder text, whether it comes from sync, a history page, a missing messages page, the events around another event, a thread page or a room preview. The text SHALL be as in "Placeholder text before decryption" and "Reasons for failed decryption". An event received more than once SHALL add one message.

#### Scenario: Live event
- **WHEN** sync delivers the encrypted event `$e` from `@bob:s` in an open room
- **THEN** the timeline shows one message `$e` from `@bob:s` at the event's time with the placeholder text

#### Scenario: History event
- **WHEN** a history page holds an encrypted event
- **THEN** its placeholder is shown at its place in the timeline

#### Scenario: Seen twice
- **WHEN** the same encrypted event arrives from sync and then in a history page
- **THEN** it is shown once

#### Scenario: Helper not installed
- **WHEN** the helper program is not found and an encrypted event arrives
- **THEN** its text is `Unable to decrypt: encryption support is not installed`

#### Scenario: Helper installed
- **WHEN** the helper is ready and an encrypted event arrives
- **THEN** its text is `Decrypting…` until the helper answers

### Requirement: Placeholder in threads and replies
The placeholder SHALL use the relation the encrypted event carries in the clear: a thread reply SHALL belong to its thread, and a reply SHALL show the quote of the message it replies to. The quote of an encrypted message SHALL show its decrypted text, or its placeholder text while it is not decrypted.

#### Scenario: Encrypted thread reply
- **WHEN** an encrypted event has `m.relates_to` `{rel_type:"m.thread", event_id:"$root"}`
- **THEN** its placeholder is shown in the thread buffer of `$root` and not in the room timeline

#### Scenario: Reply to an encrypted message
- **WHEN** a message replies to an encrypted event that is not loaded and cannot be decrypted
- **THEN** its quote shows the sender of that event and the placeholder text

#### Scenario: Reply to a readable encrypted message
- **WHEN** a message replies to an encrypted event that is not loaded and whose key the helper has
- **THEN** its quote shows the sender and the decrypted text of that event

### Requirement: Related encrypted events add no placeholder
An encrypted event whose `rel_type` is `m.replace`, `m.annotation` or `m.reference` SHALL add no message, and SHALL change no other message before it is decrypted. An encrypted event with a `state_key` SHALL add nothing and SHALL NOT be decrypted.

#### Scenario: Encrypted edit
- **WHEN** an encrypted event that cannot be decrypted replaces the encrypted message `$e`
- **THEN** only `$e` is shown, unchanged and not marked as edited

#### Scenario: Encrypted poll vote
- **WHEN** an encrypted event has the `rel_type` `m.reference`
- **THEN** no message is added, whether or not it can be decrypted

### Requirement: Placeholders show no event content
Neoment SHALL NOT show any text, mention or attachment found in the clear part of the content of an encrypted event, in the timeline, a quote, the room list or a notification.

#### Scenario: Stray plaintext body
- **WHEN** an `m.room.encrypted` event has a `body` `secret` next to its ciphertext
- **THEN** `secret` is shown only by the raw event view, before and after the event is decrypted

#### Scenario: Stray replacement in the clear
- **WHEN** an encrypted edit has an `m.new_content` next to its ciphertext and another one inside it
- **THEN** only the one from the ciphertext is shown

### Requirement: Protocol version check
The first request SHALL be `hello`, and the helper SHALL answer it with its protocol version and refuse any earlier command. When the version is not the one the client needs, the client SHALL stop the helper, not start it again by itself, and show `The encryption helper speaks protocol <theirs>, but Neoment needs <ours>`.

#### Scenario: Different version
- **WHEN** the helper answers `hello` with protocol 2 and the client needs 3
- **THEN** the message names 2 and 3, the helper is stopped, no passphrase is sent to it, and Neoment works without encryption

#### Scenario: Command before hello
- **WHEN** the helper receives `init` before `hello`
- **THEN** it replies with the error code `hello_required`

## ADDED Requirements

### Requirement: Decrypt command
The helper SHALL answer `decrypt`, given a room id and an encrypted event, with the type and content of the decrypted event and nothing else from the ciphertext, or with an error code: `missing_key`, `withheld_unverified`, `withheld`, `unknown_index`, `mismatched_sender` or `undecryptable`. A malformed event SHALL be `undecryptable`. No error text SHALL repeat a value of the event.

#### Scenario: Event of another device
- **WHEN** another device shared the key of its session and encrypts the message `hi` with it
- **THEN** the helper answers with the type `m.room.message` and the body `hi`

#### Scenario: Missing key
- **WHEN** the helper has no key of the event's session
- **THEN** the error code is `missing_key`

#### Scenario: Withheld key
- **WHEN** a sync response held an `m.room_key.withheld` with the code `m.unverified` for the event's session
- **THEN** the error code is `withheld_unverified`

#### Scenario: Other sender
- **WHEN** the event's session belongs to a device of `@alice:s` and the event says it is from `@bob:s`
- **THEN** the error code is `mismatched_sender` and the content is not returned

#### Scenario: Other room
- **WHEN** an event encrypted for `!a:s` is given with the room id `!b:s`
- **THEN** the answer is an error

#### Scenario: Extra keys in the ciphertext
- **WHEN** the ciphertext holds a `state_key` and a `sender` next to its type and content
- **THEN** neither is in the answer

### Requirement: Decrypted messages replace their placeholder
When an encrypted message is decrypted, its message SHALL be shown in place of the placeholder, as the same content is shown in an unencrypted room: text, sticker, poll, reply or thread reply. It SHALL keep the event's id, sender, timestamp, position, reactions and quote. This SHALL hold for sync, history, missing messages, the events around another event, threads and room previews.

#### Scenario: Text message
- **WHEN** the helper decrypts `$e` from `@bob:s` to the message `hi`
- **THEN** the timeline shows `hi` with the id, sender and time of `$e`, where the placeholder was

#### Scenario: Out of order
- **WHEN** a history page holds the encrypted messages `$1`, `$2` and `$3` and only `$2` can be decrypted
- **THEN** the timeline shows the placeholder of `$1`, the text of `$2` and the placeholder of `$3`, in that order

#### Scenario: Thread reply
- **WHEN** an encrypted reply in the thread of `$root` is decrypted in the thread buffer
- **THEN** the thread buffer shows its text and the replies count of `$root` does not change

#### Scenario: Messages around an event
- **WHEN** the user goes to an old encrypted event and the messages around it are loaded
- **THEN** they are decrypted, and the window stays apart from the latest messages

#### Scenario: Room opened again
- **WHEN** a room with decrypted messages is closed and opened again
- **THEN** its messages are decrypted again

### Requirement: Decrypted relations
A decrypted edit, reaction, poll vote or poll end SHALL be applied as in an unencrypted room, whether its target is decrypted before or after it, or loaded later. An edit SHALL show the `m.new_content` of the ciphertext.

#### Scenario: Edit before its target
- **WHEN** the encrypted edit of `$e` is decrypted and the key of `$e` arrives afterwards
- **THEN** `$e` shows the edited text and is marked as edited

#### Scenario: Reaction on a placeholder
- **WHEN** Alice reacts 👍 to the placeholder `$e` and `$e` is decrypted afterwards
- **THEN** `$e` shows its text and the 👍 reaction

#### Scenario: Vote before its poll
- **WHEN** an encrypted vote is decrypted in an open room before its encrypted poll
- **THEN** the poll counts the vote once it is decrypted

#### Scenario: Two edits
- **WHEN** two encrypted edits of `$e` are decrypted, the newer one first
- **THEN** `$e` shows the newer one

### Requirement: Relation taken from the clear part
The relation of a decrypted event SHALL be the `m.relates_to` of the encrypted event. One inside the ciphertext SHALL be ignored.

#### Scenario: Relation in the clear only
- **WHEN** an encrypted event with `m.relates_to` `{rel_type:"m.replace", event_id:"$e"}` holds a content without a relation
- **THEN** it edits `$e`

#### Scenario: Relation only in the ciphertext
- **WHEN** the ciphertext holds a message with an `m.replace` relation to `$e` and the encrypted event has no relation
- **THEN** it is shown as a message of its own and `$e` does not change

### Requirement: Accepted decrypted events
A decrypted event SHALL only be applied when it is a message, sticker or poll whose `rel_type` is none of the three below, an edit with `m.replace`, a reaction with `m.annotation`, or a poll vote or end with `m.reference`. State events, redactions, encrypted events and any other type SHALL change nothing. A placeholder of such an event SHALL say `Unsupported encrypted event`.

#### Scenario: State event inside
- **WHEN** the ciphertext holds an `m.room.name` with a `state_key`
- **THEN** the room name does not change and the placeholder says `Unsupported encrypted event`

#### Scenario: Redaction inside
- **WHEN** the ciphertext holds an `m.room.redaction` of `$1`
- **THEN** `$1` does not change

#### Scenario: Encrypted event inside
- **WHEN** the ciphertext holds an `m.room.encrypted` event
- **THEN** it is not decrypted and the placeholder says `Unsupported encrypted event`

#### Scenario: Message without a body
- **WHEN** the ciphertext holds an `m.room.message` whose `body` is a number
- **THEN** the placeholder says `Unsupported encrypted event` and no error is shown

#### Scenario: Unknown relation
- **WHEN** an encrypted message has the `rel_type` `io.element.thread` in the clear
- **THEN** it shows its decrypted text, as in an unencrypted room

### Requirement: Placeholder text before decryption
Until an encrypted message was tried, its text SHALL be `Unable to decrypt: encryption support is not installed` when the helper is not found, `Decrypting…` while the helper is ready, `Unable to decrypt yet: encryption is starting` while it starts, restarts or waits for the user, and `Unable to decrypt: encryption is off` otherwise. The text SHALL follow each change. `Decrypting…` SHALL end when the helper did not answer within 30 seconds.

#### Scenario: Passphrase question open
- **WHEN** a room is opened while the question about the passphrase is open
- **THEN** its encrypted messages say `Unable to decrypt yet: encryption is starting`, and are decrypted after the key store opens

#### Scenario: Encryption turned off
- **WHEN** the user declines that question
- **THEN** the same messages say `Unable to decrypt: encryption is off`

#### Scenario: Helper hangs
- **WHEN** the helper never answers a `decrypt` request
- **THEN** the message stops saying `Decrypting…` after 30 seconds

### Requirement: Reasons for failed decryption
A message that could not be decrypted SHALL say `Unable to decrypt message`, followed by the reason when it is known: `(waiting for keys)`, `(the sender withheld the key)`, `(the sender only sends keys to verified sessions)`, `(this session got the key too late)` or `(the key belongs to another user)`. Text the sender gave as a reason SHALL NOT be shown.

#### Scenario: No key
- **WHEN** the helper answers `missing_key`
- **THEN** the message says `Unable to decrypt message (waiting for keys)`

#### Scenario: Key withheld
- **WHEN** the helper answers `withheld`
- **THEN** the message says `Unable to decrypt message (the sender withheld the key)`

#### Scenario: Malformed event
- **WHEN** an encrypted event has a list as its `ciphertext`
- **THEN** the message says `Unable to decrypt message`, and other events are decrypted

### Requirement: Retry when keys arrive
When a sync response brings the key of a session, every event of the session's room that uses it and could not be decrypted SHALL be tried again, and only buffers of that room SHALL re-render. No event SHALL miss its key, whichever of the two the helper is given first. Keys in the same response as the event SHALL be stored before the event is tried.

#### Scenario: Key after the message
- **WHEN** `$e` of session `S` waits for its key and a later response brings the key of `S`
- **THEN** `$e` shows its text

#### Scenario: Key of another session
- **WHEN** a response brings the key of session `T` for the same room
- **THEN** `$e` is not tried again

#### Scenario: Key in the same response
- **WHEN** one sync response holds the encrypted message `$e` and the to-device event with its key
- **THEN** `$e` shows its text and never says `waiting for keys`

#### Scenario: Key arrives while the event is tried
- **WHEN** the helper is trying `$e` without its key and the response with the key is on its way to the helper
- **THEN** `$e` is tried once more after the key was stored, and shows its text

### Requirement: Retry when the helper gets ready
When the helper gets ready, after a start, a crash or a new start of sync, every event of the joined and previewed rooms that is not decrypted yet SHALL be tried again, unless new keys cannot help.

#### Scenario: Crash while decrypting
- **WHEN** the helper dies with ten `decrypt` requests unanswered
- **THEN** the ten messages show their text after the restart

#### Scenario: Key stored before a crash
- **WHEN** the helper stored a key that `$e` waits for and died before it answered
- **THEN** `$e` shows its text after the restart

#### Scenario: Helper installed later
- **WHEN** a room is open without the helper, and the user installs it and starts sync again
- **THEN** its messages are decrypted

### Requirement: Event that crashes the helper
An event whose decryption made the helper crash or stop answering twice, without an answer in between, SHALL NOT be given to it again in the session, and SHALL say `Unable to decrypt message`. Other events SHALL still be decrypted.

#### Scenario: Hostile event
- **WHEN** the helper dies each time it is given `$bad`
- **THEN** it is started again twice, `$bad` says `Unable to decrypt message`, and the messages after it are decrypted

#### Scenario: Another command fails
- **WHEN** the helper crashes twice at another command while `$e` waits to be decrypted
- **THEN** `$e` is given to the helper again and shows its text

### Requirement: Results that no longer apply
The result of a decryption SHALL change nothing when the event was redacted meanwhile, its room was closed, opened again or left, its window was dropped, or the session ended. An event loaded again SHALL be tried again.

#### Scenario: Redacted meanwhile
- **WHEN** `$e` is redacted while it is being decrypted
- **THEN** it is shown as a redacted message, and its text never appears

#### Scenario: Reaction redacted meanwhile
- **WHEN** an encrypted reaction is redacted while it is being decrypted
- **THEN** it is not shown

#### Scenario: Account changed
- **WHEN** the user logs out and logs in to another account while events are being decrypted
- **THEN** no message, notification or error results from them

### Requirement: Fetched encrypted events
An encrypted event fetched for a quote, the pinned messages list or the thread list SHALL be decrypted before it is shown, together with an encrypted edit the server bundled with it. When that is not possible, it SHALL be shown with its placeholder text. While a list waits for a choice, the helper's answers SHALL still be handled, and quitting it SHALL lose none.

#### Scenario: List left open
- **WHEN** the thread list stays open for a minute while messages arrive
- **THEN** they are decrypted and the helper is not restarted

#### Scenario: Thread list
- **WHEN** the user lists the threads of an encrypted room whose keys the helper has
- **THEN** each entry shows the decrypted first line of its root

#### Scenario: Pinned message without a key
- **WHEN** a pinned encrypted event that is not loaded cannot be decrypted
- **THEN** the pinned messages list shows it with a placeholder text

### Requirement: Decrypted messages are not presented as verified
A decrypted message SHALL look like any other message, without a sign that says that its sender or device was verified.

#### Scenario: Message from an unknown device
- **WHEN** a message from a device that was never verified is decrypted
- **THEN** it is shown as a normal message, with no trust indicator

### Requirement: Decrypted content stays in memory
Decrypted text SHALL NOT be written to a file by Neoment, and SHALL NOT appear in `*Messages*`. An error raised while an event of an encrypted room, or a decrypted event, is processed SHALL be shown with its kind only, without the data of the error.

#### Scenario: Saved session
- **WHEN** the last message of an unopened room was decrypted to `secret` and the session is saved
- **THEN** no file of Neoment holds `secret`

#### Scenario: Error in a decrypted event
- **WHEN** a decrypted event with the text `secret` raises an error while it is applied
- **THEN** a message names the kind of error, and `*Messages*` does not hold `secret`

#### Scenario: Error in a waiting event
- **WHEN** a decrypted edit waits for its target, a history page brings the target, and applying the edit raises an error that quotes it
- **THEN** the report of the skipped event names the room and the kind of error only

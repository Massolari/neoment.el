# Spec Delta

## ADDED Requirements

### Requirement: Encrypted text messages
A new text message, reply or thread message for an encrypted room SHALL be sent as an `m.room.encrypted` event with the message's transaction id. Its content SHALL be exactly what the helper returned for the message. The confirmed message SHALL then be handled as in an unencrypted room.

#### Scenario: Message
- **WHEN** the user sends `hello` to an encrypted room with a ready helper
- **THEN** one request to `/send/m.room.encrypted/<transaction id>` is made, and no request holds the text `hello`

#### Scenario: Received by sync
- **WHEN** the sent event arrives through sync
- **THEN** the message is shown once, with its decrypted text

#### Scenario: Read by another client
- **WHEN** a member with another client had a session in the room before the message was sent
- **THEN** that client shows `hello`

### Requirement: What stays readable of a sent message
The relation of a reply or thread message SHALL be in the clear part of the encrypted event. The text, its formatting and its mentions SHALL NOT be there.

#### Scenario: Reply
- **WHEN** the user replies `yes @bob:s` to `$1` in an encrypted room
- **THEN** the clear part has `m.relates_to` with `m.in_reply_to` `$1`, and neither a `body` nor `m.mentions`

#### Scenario: Thread reply
- **WHEN** the user sends a message in the thread of `$root`
- **THEN** the clear part has the `m.thread` relation to `$root` as in an unencrypted room

### Requirement: Never plaintext instead of ciphertext
When a message for an encrypted room cannot be encrypted, for any reason, the send SHALL fail and no request with its content SHALL be made. This covers a helper that is missing, starting, off, crashing, not answering or answering with an error or with something else than an encrypted content, a failed key request, and missing members or settings. Sending it again SHALL follow the same rules.

#### Scenario: Helper crash
- **WHEN** the helper dies while it encrypts `hello`
- **THEN** no `/send/` request is made and `hello` is shown as not sent

#### Scenario: Helper turned off and retry
- **WHEN** a send failed because encryption was turned off, and the user presses `y` on the message
- **THEN** no `/send/` request is made

#### Scenario: Unusable answer
- **WHEN** the helper answers without a ciphertext
- **THEN** no `/send/` request is made and the message is shown as not sent

#### Scenario: Answer after a restart
- **WHEN** the helper is replaced while `/sendToDevice` of a message is in flight, and that request then succeeds
- **THEN** the message has failed and is not sent

### Requirement: Encryption not ready
When the helper is not ready, the user SHALL be refused to write or send a message in an encrypted room with the reason: `This room is encrypted; sending needs the encryption helper`, with the hint of "Hints to the install command", when it is not found, `This room is encrypted and encryption is still starting` while it starts or restarts, and `This room is encrypted and encryption is off` otherwise.

#### Scenario: Not installed
- **WHEN** the helper is not installed, `neoment-crypto-program` has its default value, and the user presses `RET` in an encrypted room
- **THEN** `This room is encrypted; sending needs the encryption helper (M-x neoment-crypto-install)` is shown and no compose buffer opens

#### Scenario: Passphrase question open
- **WHEN** the question about the passphrase was not answered yet and the user presses `r` in an encrypted room
- **THEN** `This room is encrypted and encryption is still starting` is shown

### Requirement: Encrypt command
The helper SHALL answer `encrypt`, given a room id, the user ids to share with, the encryption settings and history visibility of the room, an event type and a content, either with requests that have to be sent first or with the `m.room.encrypted` content, never with both. It SHALL give the content only when no key of the room waits to be sent. Requests of a kind that the client says it already sent for this event SHALL NOT be asked for again, except room keys.

#### Scenario: Two devices
- **WHEN** a device that knows no other device is asked to encrypt `hi` for a room with `@bob:s`, and each request it asks for is answered
- **THEN** it asks for the device query, the one-time keys and the to-device messages in that order, then gives the content, and Bob's device decrypts it to `hi`

#### Scenario: Second message
- **WHEN** a second event is encrypted for the same room and members
- **THEN** the first answer is the content, encrypted with the same session

#### Scenario: Device without one-time keys
- **WHEN** a device of a member has no one-time key left
- **THEN** its key is asked for once, the device is told that it gets no key, and the event is encrypted for the others

#### Scenario: Malformed arguments
- **WHEN** the content is not an object, or a room or user id cannot be read
- **THEN** the error code is `bad_request` or the user is skipped, the helper goes on, and no error text holds a value of the request

### Requirement: Room key sent before the message
The requests that carry the room key SHALL have been answered successfully by the server and reported to the helper before the event is encrypted and sent. When one of them fails, the send SHALL fail with a reason that names the step and the HTTP status. Sending again SHALL send only the keys that are still missing.

#### Scenario: Order
- **WHEN** the first message to a room needs a device query, one-time keys and two `/sendToDevice` requests
- **THEN** the event is sent after the answer to the last of them

#### Scenario: Failed key request
- **WHEN** the second `/sendToDevice` answers 502
- **THEN** the message is shown as not sent with `502` in the reason, and sending it again makes only that `/sendToDevice` request before the event

#### Scenario: Kind that failed shortly before
- **WHEN** `/keys/query` failed a second ago in the background and the user sends a message that needs it
- **THEN** it is sent at once instead of after the retry delay

### Requirement: Session known to others before the first message
No message SHALL be encrypted before the check of the own device passed and the device keys of the session were uploaded. When the check or the upload fails, the messages waiting for it SHALL fail.

#### Scenario: Message right after the first start
- **WHEN** the user sends a message while the device keys are being uploaded
- **THEN** the message is sent after the upload

#### Scenario: Check fails
- **WHEN** `whoami` fails while a message waits
- **THEN** the message is shown as not sent and no room key is shared

### Requirement: Members the key is shared with
Before the first message to an encrypted room in a session, the joined and invited members SHALL be fetched with `/members`, once for all messages waiting for them. The answer SHALL replace the members known before, except those whose membership a live event changed after the request started. Later membership events SHALL keep the list current. A failed fetch SHALL fail the waiting messages, and the next message SHALL fetch again.

#### Scenario: Two quick messages
- **WHEN** the user sends `one` and `two` to an encrypted room not written to before
- **THEN** the members are fetched once, and `one` and `two` are sent once each, in that order

#### Scenario: Member left while Emacs was closed
- **WHEN** the cache holds `@eve:s` as a member and `/members` answers without her
- **THEN** no key is sent to `@eve:s`

#### Scenario: Joined during the fetch
- **WHEN** a sync brings the join of `@carol:s` while an older member list is on its way
- **THEN** the key is shared with `@carol:s` too

#### Scenario: Member leaves later
- **WHEN** `@bob:s` leaves after a message was sent, and another message is sent
- **THEN** it is encrypted with a new room key that `@bob:s` does not get, without fetching the members

### Requirement: Members after skipped events
After a sync response left out events of an encrypted room, the next message to it SHALL fetch the members again, since a leave may be among them.

#### Scenario: Limited timeline
- **WHEN** a sync response has `limited` true for the room and the user then sends a message
- **THEN** the members are fetched before the room key is shared

#### Scenario: Complete timeline
- **WHEN** the responses since the last message were complete
- **THEN** the members are not fetched

#### Scenario: Skipped while a message waits its turn
- **WHEN** `one` is being encrypted, `two` waits for it, and a sync response then has `limited` true for the room
- **THEN** the members are fetched before `two` is encrypted, and messages sent after `two` go out after it

#### Scenario: Busy room
- **WHEN** another response with `limited` true arrives during that fetch
- **THEN** `two` is encrypted for the members in the answer, without a third list, and the next message fetches them again

### Requirement: Room facts need a recent sync
When no sync response was handled in the last 60 seconds, the members, the encryption settings and the history visibility of an encrypted room SHALL be fetched again before a message to it is encrypted, also when they are known or came from the cache. Messages sent during such a fetch SHALL share it. When it fails, the waiting messages SHALL fail, the history visibility shown for the room SHALL stay, and the next message SHALL fetch again.

#### Scenario: Member left while the computer slept
- **WHEN** a message was sent to a room, the computer slept, `@bob:s` left meanwhile, and the user sends another message before the first sync response
- **THEN** the members are fetched and `@bob:s` does not get the key

#### Scenario: History visibility from the cache
- **WHEN** the cache says `shared`, the history visibility is `joined` by now, and the user sends a message before the first sync response
- **THEN** it is fetched and invited users do not get the key

#### Scenario: Sync does not work
- **WHEN** sync has failed for two minutes and `/members` gets no answer for 60 seconds
- **THEN** the message is shown as not sent, and it can be sent again

### Requirement: Invited members
The room key SHALL be shared with invited members unless the history visibility of the room is `joined`. An unknown history visibility SHALL be fetched first; when the room has none it is `shared`. When that fetch fails, the message SHALL fail.

#### Scenario: Shared history
- **WHEN** the history visibility is `shared` and `@dan:s` is invited
- **THEN** the devices of `@dan:s` get the key

#### Scenario: Members only
- **WHEN** the history visibility is `joined` and `@dan:s` is invited
- **THEN** the devices of `@dan:s` get no key

### Requirement: Encryption settings of the room
Messages SHALL be encrypted with the algorithm and key rotation of the current `m.room.encryption` state, fetched when no live event told it in this session. Missing or invalid rotation values SHALL mean one week and 100 messages. When the state cannot be fetched, or the algorithm is not `m.megolm.v1.aes-sha2`, the message SHALL fail with a reason, and the room SHALL stay encrypted.

#### Scenario: Rotation
- **WHEN** `rotation_period_msgs` is 2 and three messages are sent
- **THEN** the third is encrypted with a new room key, shared before it

#### Scenario: Old setting in the history
- **WHEN** a history page holds an older `m.room.encryption` event
- **THEN** the settings do not change

#### Scenario: Unknown algorithm
- **WHEN** the algorithm is `org.example.none`
- **THEN** the message is shown as not sent, saying that the algorithm of the room is not supported

#### Scenario: State not found
- **WHEN** the room is known to be encrypted and the fetch of the state answers `404 M_NOT_FOUND`
- **THEN** nothing is sent and the room stays encrypted

### Requirement: Keys go to unverified devices
The room key SHALL be shared with all devices of the members, verified or not, and nothing SHALL say that they were verified. A device that cannot be reached, because it has no one-time keys or its server does not answer, SHALL NOT keep the message from the others.

#### Scenario: Unverified device
- **WHEN** `@bob:s` has two devices that were never verified
- **THEN** both get the key

#### Scenario: Server of a member down
- **WHEN** `/keys/query` and `/keys/claim` name the server of `@bob:s` as failed
- **THEN** the message is sent, and the devices of other members can read it

### Requirement: One message prepared at a time
Messages for encrypted rooms SHALL be encrypted one after another, in the order they were sent, and never while other key requests of the client are in flight or a sync response waits to be stored. Every waiting message SHALL end with a sent event or a failure.

#### Scenario: Concurrent sends
- **WHEN** three messages are sent to a room at once and the first shares the room key
- **THEN** one key is shared, and the three events are requested in the order they were written

#### Scenario: Send during a background query
- **WHEN** a message is sent while `/keys/query` of a sync response is in flight
- **THEN** no key request for the message is made before that answer was stored

#### Scenario: Failure in the middle
- **WHEN** the first of two waiting messages fails
- **THEN** the second is still tried

#### Scenario: Quit
- **WHEN** the user presses `C-g` while a message is prepared for the helper
- **THEN** that message is shown as not sent, and the next message is encrypted and sent

### Requirement: Plaintext needs a recent sync
A room SHALL count as unencrypted for sending or uploading only when a sync response was handled in the last 60 seconds. Otherwise its encryption SHALL be unknown until it is fetched again, as in "Unknown encryption is checked before sending". An encrypted room SHALL stay encrypted.

#### Scenario: Encrypted while Emacs was closed
- **WHEN** the cache says that a room is unencrypted, it was encrypted while Emacs was closed, and the user sends `hello` before the first sync response
- **THEN** the encryption is fetched and `hello` is not sent in plaintext

#### Scenario: Computer slept
- **WHEN** the last sync response is two hours old and the user sends a message to an unencrypted room
- **THEN** the message is sent after the fetch answered `404 M_NOT_FOUND`

#### Scenario: Offline
- **WHEN** sync has failed for two minutes and the fetch gets no answer
- **THEN** the message is shown as not sent with `Could not check whether the room is encrypted`

### Requirement: Recent sync checked right before sending
When a request in plaintext is really made, and neither a sync response nor an answer that the room is unencrypted came in the last 60 seconds, it SHALL be refused with `Could not check whether the room is encrypted`. This covers room events and uploads that waited for a new access token or are sent again.

#### Scenario: Sleep during a token refresh
- **WHEN** a message or an upload to an unencrypted room waits for a token refresh, the computer sleeps for two hours, and the refresh then succeeds before a sync response
- **THEN** the request is not made and `Could not check whether the room is encrypted` is shown

#### Scenario: Checked without sync
- **WHEN** sync does not work and the check of the room just answered `404 M_NOT_FOUND`
- **THEN** the message is sent

## MODIFIED Requirements

### Requirement: No plaintext in encrypted rooms
Neoment SHALL NOT send a room event in plaintext to a room that is encrypted. New text messages, replies, thread messages, forwarded text messages and these sent again SHALL be encrypted as in "Encrypted text messages". Edits, attachments, stickers, reactions, poll votes and poll ends SHALL be refused with `This room is encrypted; Neoment can only send text messages and replies in it for now`.

#### Scenario: Each kind of event
- **WHEN** an edit, attachment, sticker, reaction, poll vote or poll end is sent to an encrypted room
- **THEN** no `/send/` request is made and the refusal is shown, also when the helper is ready

#### Scenario: Unencrypted room
- **WHEN** a message is sent to a room known to be unencrypted, with a recent sync
- **THEN** it is sent at once, with no encryption request, and the helper is not asked for anything

### Requirement: Unknown encryption is checked before sending
When a room's encryption is unknown, its `m.room.encryption` state SHALL be fetched before anything is sent. The event SHALL be sent in plaintext only when the answer is `404 M_NOT_FOUND`. Sends waiting for the same room SHALL share one fetch and go out in the order they were made.

#### Scenario: Not encrypted
- **WHEN** the fetch answers `404 M_NOT_FOUND`
- **THEN** the waiting event is sent once and later sends to the room need no fetch while sync is recent

#### Scenario: Encrypted
- **WHEN** the fetch answers 200
- **THEN** a waiting text message is encrypted, or fails with the reason why it cannot be, and any other event is refused

#### Scenario: Two quick messages
- **WHEN** the user sends `one` and `two` before the fetch answers `404 M_NOT_FOUND`
- **THEN** one fetch was made, and `one` and `two` are sent once each, in that order

### Requirement: Checked again right before sending
When a room event or an attachment upload waits for a new access token, or is sent again after its token was refused, the room SHALL be checked again right before the request is made. If the user left it, the request SHALL NOT be made. If it became encrypted, a request in plaintext SHALL NOT be made: a text message SHALL then be encrypted, and anything else refused. A refusal SHALL be reported once, as for any refused send.

#### Scenario: Encrypted during a token refresh
- **WHEN** a message waits for a token refresh, a sync makes its room encrypted, and the refresh then succeeds
- **THEN** no request with its text is made, and the message is sent encrypted when the helper is ready and shown as not sent, with the reason, when it is not

#### Scenario: Encrypted before a resend
- **WHEN** the send of a message is refused with `401 M_UNKNOWN_TOKEN`, its room becomes encrypted, and the token is then refreshed
- **THEN** the message is not sent in plaintext again

#### Scenario: Reaction
- **WHEN** a reaction waits for a token refresh and its room becomes encrypted
- **THEN** no `/send/` request is made and the refusal is shown

### Requirement: Waiting sends end with the room or session
A send waiting for the encryption check, for members, for key requests or for the helper SHALL NOT be sent after the user left the room, logged out, changed account or quit, and no room key SHALL be shared for it afterwards.

#### Scenario: Logout during the check
- **WHEN** the user logs out while a message waits for the check and the answer then arrives
- **THEN** no message is sent and its text is in the `*neoment-unsent*` buffer

#### Scenario: Logout while the key is shared
- **WHEN** the user logs out while `/sendToDevice` of a message is in flight
- **THEN** the message is not sent and its text is in the `*neoment-unsent*` buffer

#### Scenario: Room left meanwhile
- **WHEN** the user leaves the room, or leaves and joins it again, while the members are fetched for a message
- **THEN** no room key is shared for that message and it is not sent

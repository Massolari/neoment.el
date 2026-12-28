# Spec Delta

## MODIFIED Requirements

### Requirement: No plaintext in encrypted rooms
Neoment SHALL NOT send a room event in plaintext to a room that is encrypted. Text messages, replies, thread messages, forwarded text messages, these sent again, edits, stickers, reactions, poll votes, poll ends and messages with an encrypted attachment SHALL be encrypted. A file for a message to an encrypted room SHALL be uploaded only as ciphertext. A message, or an edit, whose file is not encrypted SHALL be refused with `This room is encrypted, but the file of this message is not`.

#### Scenario: Each kind of event
- **WHEN** an edit, sticker, reaction, poll vote or poll end is sent to an encrypted room with a ready helper
- **THEN** the only `/send/` request is one to `/send/m.room.encrypted/`

#### Scenario: Attachment
- **WHEN** a message or an edit with an encrypted attachment is sent to an encrypted room with a ready helper
- **THEN** the only `/send/` request is one to `/send/m.room.encrypted/`

#### Scenario: Attachment that is not encrypted
- **WHEN** a message or an edit with an unencrypted attachment is sent to an encrypted room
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
- **THEN** a waiting event is encrypted, or fails with the reason why it cannot be, and one with an unencrypted attachment is refused

#### Scenario: Two quick messages
- **WHEN** the user sends `one` and `two` before the fetch answers `404 M_NOT_FOUND`
- **THEN** one fetch was made, and `one` and `two` are sent once each, in that order

### Requirement: Checked again right before sending
When a room event or an attachment upload waits for a new access token, or is sent again after its token was refused, the room SHALL be checked again right before the request is made. If the user left it, the request SHALL NOT be made. If it became encrypted, a request in plaintext SHALL NOT be made: the event SHALL then be encrypted, and a file SHALL be encrypted before it is uploaded. A refusal SHALL be reported once, as for any refused send.

#### Scenario: Encrypted during a token refresh
- **WHEN** a message waits for a token refresh, a sync makes its room encrypted, and the refresh then succeeds
- **THEN** no request with its text is made, and the message is sent encrypted when the helper is ready and shown as not sent, with the reason, when it is not

#### Scenario: Encrypted before a resend
- **WHEN** the send of a message is refused with `401 M_UNKNOWN_TOKEN`, its room becomes encrypted, and the token is then refreshed
- **THEN** the message is not sent in plaintext again

#### Scenario: Reaction
- **WHEN** a reaction waits for a token refresh and its room becomes encrypted
- **THEN** no request to `/send/m.reaction/` is made, and the reaction is sent encrypted when the helper is ready and fails with the reason when it is not

### Requirement: Attachments do not hold up messages
The client SHALL give the helper one attachment at a time, to decrypt or to encrypt, and the others SHALL wait. An attachment SHALL NOT wait for a sync response to be stored. When the helper crashes or stops answering, attachments that waited or were at the helper SHALL end with an error.

#### Scenario: Room full of images
- **WHEN** 30 images finish downloading at once and an encrypted message arrives
- **THEN** the helper is given the message after at most one more image

#### Scenario: Crash
- **WHEN** the helper dies while it decrypts one of three attachments
- **THEN** each of the three ends once, with an error

#### Scenario: Helper replaced
- **WHEN** the helper is stopped and started again by the install command while it encrypts a file
- **THEN** the upload ends once, with an error

### Requirement: What stays readable of a sent message
The `m.relates_to` of an event SHALL be in the clear part of the encrypted event, as in an unencrypted room: that of a reply, thread message, edit, reaction, poll vote or poll end. The text, its formatting, its mentions, the new content of an edit, the choice of a vote, the image of a sticker, and the file of an attachment with its name, type, size, dimensions and key SHALL NOT be there.

#### Scenario: Reply
- **WHEN** the user replies `yes @bob:s` to `$1` in an encrypted room
- **THEN** the clear part has `m.relates_to` with `m.in_reply_to` `$1`, and neither a `body` nor `m.mentions`

#### Scenario: Thread reply
- **WHEN** the user sends a message in the thread of `$root`
- **THEN** the clear part has the `m.thread` relation to `$root` as in an unencrypted room

#### Scenario: Edit
- **WHEN** the user edits `$1` in an encrypted room
- **THEN** the clear part has the `m.replace` relation to `$1`, and neither `m.new_content` nor a `body`

#### Scenario: Reaction
- **WHEN** the user reacts 👍 to `$1`
- **THEN** the clear part has the `m.annotation` relation to `$1` with the key `👍`

#### Scenario: Vote
- **WHEN** the user votes in the poll `$p`
- **THEN** the clear part has the `m.reference` relation to `$p` and no `m.selections`

#### Scenario: Attachment in a thread
- **WHEN** the user sends `report.pdf` with the caption `draft` in the thread of `$root` in an encrypted room
- **THEN** the clear part has the `m.thread` relation to `$root`, and none of `report.pdf`, `draft`, `application/pdf` and the `mxc://` URL

### Requirement: Encryption not ready
When the helper is not ready, the user SHALL be refused to upload a file for, write or send a message, edit, sticker, reaction, vote or poll end in an encrypted room with the reason: `This room is encrypted; sending needs the encryption helper`, with the hint of "Hints to the install command", when it is not found, `This room is encrypted and encryption is still starting` while it starts or restarts, and `This room is encrypted and encryption is off` otherwise.

#### Scenario: Not installed
- **WHEN** the helper is not installed, `neoment-crypto-program` has its default value, and the user presses `RET` in an encrypted room
- **THEN** `This room is encrypted; sending needs the encryption helper (M-x neoment-crypto-install)` is shown and no compose buffer opens

#### Scenario: Passphrase question open
- **WHEN** the question about the passphrase was not answered yet and the user presses `r` in an encrypted room
- **THEN** `This room is encrypted and encryption is still starting` is shown

#### Scenario: Reaction with encryption off
- **WHEN** encryption is off and the user presses `a` on a message without own reactions in an encrypted room
- **THEN** `This room is encrypted and encryption is off` is shown and no emoji is asked for

## ADDED Requirements

### Requirement: Encrypt attachment command
The helper SHALL answer `encrypt_attachment`, given the path of a file and the path of a file to create, by writing the encrypted file and returning its `file` object of the Matrix specification without `url`: version `v2`, a new random 256-bit key and IV each time, and the SHA-256 hash of the ciphertext. It SHALL read and write in pieces, SHALL NOT overwrite an existing file, and SHALL leave the original as it is. The command SHALL work without an open key store.

#### Scenario: Round trip
- **WHEN** a file of 1 MB, or an empty one, is encrypted and the result is given to `decrypt_attachment` with the returned `file` object
- **THEN** the created file has the original bytes

#### Scenario: Same file twice
- **WHEN** the same file is encrypted twice
- **THEN** the two results have different keys and different ciphertexts

### Requirement: Failed attachment encryption
When a file is not encrypted, the helper SHALL remove the file it created, answer with the error code `file_error` when a file cannot be read or written, or `bad_request` for malformed arguments, and go on with the next request. No error SHALL hold a key.

#### Scenario: Missing file
- **WHEN** the file to encrypt does not exist
- **THEN** the code is `file_error` and no file is created

#### Scenario: File exists
- **WHEN** there is already a file at the path to create
- **THEN** the code is `file_error` and that file is unchanged

### Requirement: The key of a file is never sent in plaintext
A message or an edit with the `file` object of an encrypted attachment or thumbnail SHALL only be sent encrypted, whatever is known about the room. When the room turns out not to be encrypted, nothing SHALL be sent and the send SHALL fail with a reason.

#### Scenario: Room joined again before a retry
- **WHEN** an encrypted attachment was not sent, its room is of unknown encryption after the user left and joined it, the server answers `404 M_NOT_FOUND` for its encryption, and the message is sent again
- **THEN** no `/send/` request is made and the message fails with a reason

#### Scenario: Messages and errors
- **WHEN** encrypting, uploading or sending a file fails
- **THEN** neither the error shown nor `*Messages*` holds the key of the file

# matrix-encryption Specification

## Purpose

Defines how Neoment treats encrypted rooms: encrypted messages are decrypted and shown, or shown as placeholders that say why they are not, messages, edits, stickers, reactions, poll votes, poll ends and attachments are sent encrypted, a message whose file is not encrypted is refused, and nothing is sent in plaintext to a room that is, or may be, encrypted. Also defines the optional encryption helper, the separate program that holds the device's encryption keys and encrypts and decrypts events and attachments: how it is installed from the releases of the repository, how it is started, spoken to and stopped, how its key store and the passphrase of that store are kept, how it takes part in sync, and how the device's keys are uploaded and the requests it asks for are sent to the server.

## Requirements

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
- **WHEN** the helper program is not found, `neoment-crypto-program` has its default value, and an encrypted event arrives
- **THEN** its text is `Unable to decrypt: encryption support is not installed (M-x neoment-crypto-install)`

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

### Requirement: Raw encrypted event kept
The raw event of a placeholder in an open room SHALL be kept, so that `V` shows its JSON.

#### Scenario: Show the raw event
- **WHEN** the user presses `V` on a placeholder
- **THEN** the event's JSON is shown with its `ciphertext`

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

### Requirement: Failed encryption check refuses the send
When that fetch fails with any other answer, a network error, `C-g` while it starts, or no answer within 60 seconds, the event SHALL NOT be sent and the reason SHALL be `Could not check whether the room is encrypted`. The next send SHALL fetch again.

#### Scenario: Server error
- **WHEN** the fetch answers 500
- **THEN** nothing is sent, the reason is shown and the room's encryption stays unknown

#### Scenario: Interrupted
- **WHEN** the user presses `C-g` while the fetch starts
- **THEN** every message waiting for it is shown as not sent, and sending one again makes a new fetch

#### Scenario: Not found without the error code
- **WHEN** the fetch answers 404 without `M_NOT_FOUND`
- **THEN** nothing is sent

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

### Requirement: Requests that are never encrypted stay allowed
In an encrypted room, redactions, state events, membership changes, receipts, read markers, typing notices, reports and room avatar uploads SHALL be sent as in any other room, with no encryption check.

#### Scenario: Redact in an encrypted room
- **WHEN** the user redacts a placeholder they may redact
- **THEN** the redaction is sent

#### Scenario: Topic of an encrypted room
- **WHEN** the user changes the topic of an encrypted room
- **THEN** the state event is sent

### Requirement: Encryption helper start
When sync starts for a logged-in session, at login, at session restore or by the user's command, and the helper program is found, the client SHALL start one helper for the session's user id and device id, unless one is running. When the program is not found, nothing SHALL start and no error SHALL be shown. A failure to start it SHALL NOT stop sync.

#### Scenario: Session restored
- **WHEN** the helper is installed and the saved session is restored
- **THEN** one helper runs and is given the session's user id and device id

#### Scenario: Not installed
- **WHEN** the helper is not installed and the user logs in
- **THEN** no process is started, no error is shown and sync works as before

#### Scenario: Sync started again
- **WHEN** a helper runs and the user stops and starts sync
- **THEN** the same helper keeps running

### Requirement: Helper messages
The client and the helper SHALL exchange one UTF-8 JSON object per line over the helper's standard input and output. Each request SHALL carry an id, a command and its arguments. Each reply SHALL carry the same id and either a result or an error with a code and a message. Standard output SHALL carry nothing else.

#### Scenario: Unknown command
- **WHEN** the helper receives the command `nope` with id 3
- **THEN** it replies with id 3 and the error code `unknown_command`, and goes on

#### Scenario: Malformed line
- **WHEN** the helper receives a line that is not JSON
- **THEN** it replies with a null id and the error code `bad_request`, and goes on

#### Scenario: Reply in pieces
- **WHEN** a reply arrives in several pieces, one of them ending in the middle of a UTF-8 character
- **THEN** its request gets the complete reply with the right text

#### Scenario: Several replies at once
- **WHEN** two replies arrive together, in the opposite order of their requests
- **THEN** each request gets its own reply

### Requirement: Helper requests
Each request to the helper SHALL end with exactly one result or error: the helper's reply, or an error when no reply comes within 30 seconds, when the helper exits by itself, or at once when no helper is ready. A reply after the timeout SHALL be ignored. Requests pending when the client stops the helper SHALL have no further effect.

#### Scenario: Timeout
- **WHEN** a request gets no reply for 30 seconds and the reply then arrives
- **THEN** the request ends once, with a timeout error

#### Scenario: No helper
- **WHEN** a request is made and no helper is ready
- **THEN** it ends at once with an error

### Requirement: Protocol version check
The first request SHALL be `hello`, and the helper SHALL answer it with its protocol version and refuse any earlier command. When the version is not the one the client needs, the client SHALL stop the helper, not start it again by itself, and show `The encryption helper speaks protocol <theirs>, but Neoment needs <ours>`, followed by what to do as in "Hints to the install command".

#### Scenario: Different version
- **WHEN** the helper answers `hello` with protocol 3 and the client needs 4
- **THEN** the message names 3 and 4, the helper is stopped, no passphrase is sent to it, and Neoment works without encryption

#### Scenario: Command before hello
- **WHEN** the helper receives `init` before `hello`
- **THEN** it replies with the error code `hello_required`

### Requirement: Helper crash
When the helper exits without being asked to, its pending requests SHALL get an error and it SHALL be started again after a delay that doubles from 1 second, at most five times in a row. One message SHALL announce the restart and one that Neoment gave up. The count SHALL start again after a helper was ready for 60 seconds.

#### Scenario: One crash
- **WHEN** a ready helper dies with a request pending
- **THEN** the request gets an error, one message is shown, and a new helper is ready after the restart

#### Scenario: Crash loop
- **WHEN** the helper dies each time it starts
- **THEN** it is started again five times, two messages are shown in all, and no more restarts happen until sync is started

#### Scenario: Logout during the delay
- **WHEN** the helper crashed and the user logs out before it is started again
- **THEN** it is not started again

### Requirement: Old helpers have no effect
Output, exits, timers and questions that belong to a helper that was stopped or replaced SHALL change nothing in the current session.

#### Scenario: Late exit
- **WHEN** the user switched accounts, a new helper runs, and the exit of the old one is noticed
- **THEN** the new helper keeps running and no restart or message follows

#### Scenario: Logout while asked
- **WHEN** a passphrase question is open, the session ends, and the question is then answered with yes
- **THEN** no key store is created or deleted for the ended session

### Requirement: Key store location
The keys SHALL be kept in one directory per user id and device id under `<user-emacs-directory>/neoment/crypto/`. Its name SHALL be derived so that no user or device id can lead outside `crypto/` or share a directory with another. The directories SHALL have mode 0700 and the files in them mode 0600 from their creation. The same keys SHALL be used when the session starts again.

#### Scenario: Modes
- **WHEN** a key store is created with the usual umask 022
- **THEN** its directory has mode 0700 and every file in it, including SQLite's side files, has mode 0600

#### Scenario: Hostile device id
- **WHEN** the server gave the device id `../../x`
- **THEN** the key store is a directory directly inside `crypto/`

#### Scenario: Same device id in two accounts
- **WHEN** `@a:s` and `@b:s` both have the device id `emacs-matrix-client`
- **THEN** each has its own key store

#### Scenario: Restart
- **WHEN** a key store was created, Emacs is restarted and the session is restored
- **THEN** the store is opened with the same device keys

### Requirement: Key store used by one Emacs at a time
A key store SHALL be used by one helper at a time. A second Emacs with the same session SHALL work without encryption and show `Encryption is off: another Emacs is using the encryption keys`.

#### Scenario: Two instances
- **WHEN** two Emacs instances restore the same session
- **THEN** the second shows that message, syncs normally, and the keys are unchanged

#### Scenario: Keys used while asked
- **WHEN** another Emacs opens the key store while the user is asked whether to replace the keys, and the answer is `yes`
- **THEN** the keys are not deleted and the same message is shown

### Requirement: Key store passphrase
The key store SHALL be encrypted with a passphrase read from `auth-source`, host `neoment-crypto`, user the user id. When there is no entry and no key store, a random one of at least 256 bits SHALL be generated and saved there, after the user agreed with a full `yes` (`auth-source-save-behavior` t needs no question, and nil saves nothing), and the key store SHALL be created only after the entry was read back. A customization variable SHALL NOT hold the passphrase.

#### Scenario: First use
- **WHEN** there is no entry, the helper starts and the user answers `yes`
- **THEN** the entry exists and the key store opens with it

#### Scenario: Entry exists
- **WHEN** `auth-source` has an entry for the user
- **THEN** it is used, and nothing is asked or saved

#### Scenario: Not saved
- **WHEN** the user declines, or no configured source can save the entry
- **THEN** no key store is created, `Encryption is off: could not save the passphrase of the encryption keys with auth-source` is shown, and Neoment works without encryption

#### Scenario: Stray key
- **WHEN** the question about saving appears and the user types `N`
- **THEN** nothing is decided and `auth-source-save-behavior` is unchanged

### Requirement: Passphrase of existing keys missing
When a key store exists and its passphrase is missing or wrong, the client SHALL ask whether to delete the keys and start with new ones, needing a full `yes`. Keys that another helper uses SHALL NOT be deleted. Any other answer SHALL keep them and leave encryption off. When `auth-source` fails or is interrupted, the client SHALL ask nothing, keep the keys and leave encryption off.

#### Scenario: Declined
- **WHEN** the entry was removed and the user answers `no`
- **THEN** the key store is unchanged and Neoment works without encryption

#### Scenario: Accepted
- **WHEN** the entry has a wrong passphrase and the user answers `yes`
- **THEN** the old keys are deleted and a new key store opens

#### Scenario: Entry missing and keys in use
- **WHEN** there is no entry and another Emacs uses the key store
- **THEN** nothing is asked, no entry is saved and `Encryption is off: another Emacs is using the encryption keys` is shown

#### Scenario: Damaged keys
- **WHEN** the key store cannot be opened for a reason other than its passphrase
- **THEN** no deletion is offered and the key store is unchanged

#### Scenario: Entry cannot be read
- **WHEN** the user cancels the decryption of `~/.authinfo.gpg`
- **THEN** no deletion is offered and the key store is unchanged

### Requirement: Passphrase questions do not interrupt
Reading or saving the passphrase and asking about the keys SHALL wait until no minibuffer is active, no command is running, no key sequence is unfinished, and nothing was typed for 2 seconds. The questions SHALL NOT be answered by a single key. Sync SHALL go on while a question is open. After a failure, starting sync again SHALL try again.

#### Scenario: Minibuffer in use
- **WHEN** a login completes while the user is answering another question
- **THEN** the passphrase question comes after that one is answered

#### Scenario: Command reading a key
- **WHEN** the helper needs a passphrase question while `query-replace` waits for an answer
- **THEN** the question comes after `query-replace` ended

#### Scenario: Unfinished key sequence
- **WHEN** the helper needs a passphrase question after the user typed `C-x`
- **THEN** the question comes after the key sequence ended

#### Scenario: Crash after a question
- **WHEN** a question was answered, no key is typed afterwards and the helper crashes
- **THEN** the new helper gets ready without waiting for a key

#### Scenario: Sync meanwhile
- **WHEN** a passphrase question is open and a sync response arrives
- **THEN** it is processed and the next sync request is sent

### Requirement: Secrets never shown
The passphrase, keys and message content SHALL NOT appear in the helper's arguments or environment, in its standard error, in an error reply, in `*Messages*` or in the saved session. The helper SHALL make no network connection. Errors of key requests SHALL be shown with their HTTP status and Matrix error code only, never with text or data from the server.

#### Scenario: Malformed init
- **WHEN** `init` has the passphrase in a field of the wrong type
- **THEN** the error reply and standard error do not contain it

#### Scenario: Internal error
- **WHEN** the helper meets an internal error
- **THEN** it exits without a core dump, naming only the place of the error

#### Scenario: Process arguments
- **WHEN** the helper runs
- **THEN** its command line holds only the program

#### Scenario: Server repeats a key
- **WHEN** `/keys/upload` fails with 400 `M_UNKNOWN` and an error text that holds a key
- **THEN** the message shows `400` and `M_UNKNOWN`, and the key is not in `*Messages*`

#### Scenario: Error while handling an answer
- **WHEN** a Lisp error whose data holds a to-device event or a key response is raised while it is handled
- **THEN** the message names the step and the kind of error, without the data

#### Scenario: Response that is not JSON
- **WHEN** a sync response with to-device events is not valid JSON
- **THEN** the sync error is `Invalid JSON`, with no part of the response

### Requirement: Crypto sections of sync
While a helper is used, each sync response's `to_device` events, `device_lists`, `device_one_time_keys_count`, `device_unused_fallback_key_types` and `next_batch` SHALL be given to it once, in the order of the responses. Those received while it starts or restarts SHALL be kept in memory and given to it once it is ready. While encryption is off they SHALL be dropped.

#### Scenario: Room key arrives
- **WHEN** a response has a to-device event that holds the key of session `S` for room `!r:s`
- **THEN** the helper stores the key and its answer names `!r:s` and `S`

#### Scenario: Passphrase question open
- **WHEN** two sync responses arrive while a passphrase question is open, and the key store then opens
- **THEN** the helper is given both, oldest first, before any key request is made

#### Scenario: Empty and missing sections
- **WHEN** a response has `device_lists` with an empty `changed` list, an empty `device_unused_fallback_key_types`, and no `to_device`
- **THEN** the helper accepts it, and treats an empty fallback list differently from a missing one

#### Scenario: Given twice
- **WHEN** the helper stored a response, dies before answering, and is given the same response again
- **THEN** the answer is no error and the keys are unchanged

#### Scenario: Unreadable event
- **WHEN** one to-device event of a response is malformed or cannot be decrypted
- **THEN** the other events of the response are still stored

#### Scenario: Event nested too deeply
- **WHEN** another user sends a to-device event with 100 nested lists, and the same response has a room key
- **THEN** the helper is given the room key without that event, and no warning is shown

### Requirement: Helper that cannot store a response
When the helper does not answer within 30 seconds, or answers with an error other than `bad_request`, it SHALL be ended and handled as in "Helper crash", and the response SHALL be given to the next one. A response refused with `bad_request` SHALL be dropped with one warning, and the next one SHALL be given to the helper. When the client gives up on the helper, the waiting responses SHALL be dropped.

#### Scenario: Helper hangs
- **WHEN** the helper stops answering for good
- **THEN** it is ended and started again five times, `Encryption is off` is shown, and sync goes on

#### Scenario: Refused response
- **WHEN** the helper answers `bad_request` to a response
- **THEN** one warning without its content is shown and the following responses are given to the helper

### Requirement: Requests for the encryption keys
The client SHALL send the requests the helper asks for to `POST /_matrix/client/v3/keys/upload`, `/keys/query`, `/keys/claim`, `/keys/signatures/upload` or `PUT /_matrix/client/v3/sendToDevice/{type}/{txnId}`, and SHALL give each successful response to the helper. Bodies and responses SHALL be passed on unchanged. It SHALL ask the helper for requests once it is ready, after each stored sync response, and after new users were tracked.

#### Scenario: New device
- **WHEN** a key store is created
- **THEN** `/keys/upload` is sent with the device keys and one-time keys, and after the response the helper does not ask to upload the device keys again

#### Scenario: Every kind of request
- **WHEN** the helper asks for one request of each kind
- **THEN** each goes to its endpoint with its body, and each response is given back with its request id and kind

#### Scenario: Query without device ids
- **WHEN** the helper asks for all devices of `@bob:s`
- **THEN** the body of `/keys/query` has `"@bob:s":[]`, not an object

### Requirement: One round of key requests at a time
The client SHALL send the requests of one answer one after another, and SHALL NOT ask the helper for more until all of them ended. When there was a reason to ask meanwhile, or requests succeeded, it SHALL ask again afterwards, at most five times in a row; then the kinds sent in the last round SHALL be left out for a minute, and other kinds SHALL still be sent. After an error of the client itself in a round, the next one SHALL be a minute later.

#### Scenario: Sync during a round
- **WHEN** two sync responses are stored while `/keys/query` is in flight
- **THEN** no second request is sent meanwhile, and the helper is asked once more after the round

#### Scenario: Request that never settles
- **WHEN** the helper asks for a new key query after every successful one
- **THEN** five rounds are made, and the next query is sent a minute later

#### Scenario: Upload while a query never settles
- **WHEN** the helper asks for an upload after those five rounds
- **THEN** the upload is sent without waiting for that minute

### Requirement: Failed key requests are retried
A failed request SHALL NOT be reported to the helper as sent, and the others SHALL still be sent. Requests of the failed kind SHALL be tried again after 5 seconds, doubling up to 60 seconds, for a failure that can pass (no answer, 408, 429, 5xx), and after 5 minutes for any other, or later when the server says so with `retry_after_ms`. A success SHALL reset the delay of its kind. A failure of the second sort SHALL be shown once per kind of request.

#### Scenario: Server error
- **WHEN** `/keys/upload` answers 502, and then 200
- **THEN** it is sent again after 5 seconds, given to the helper once, and no message is shown

#### Scenario: Busy account
- **WHEN** `/keys/upload` fails and ten sync responses arrive within the next 5 seconds
- **THEN** `/keys/upload` is not sent in those seconds, and requests of other kinds are

#### Scenario: Refused request
- **WHEN** `/keys/query` answers 403 each time
- **THEN** it is sent every 5 minutes and one message is shown

#### Scenario: Unusable answer
- **WHEN** a request answers 200 with a body the helper cannot read
- **THEN** it is tried again after 5 minutes and one message is shown

### Requirement: Key requests end with the session
When the helper is stopped or replaced, or the session ends, requests of its round that were not sent yet SHALL NOT be sent, and answers that arrive later SHALL have no effect on another helper or account.

#### Scenario: Logout during a round
- **WHEN** the user logs out while `/keys/query` is in flight and `/sendToDevice` waits behind it
- **THEN** `/sendToDevice` is not sent, the key store is deleted, and the answer changes nothing

#### Scenario: Helper crash during a round
- **WHEN** the helper dies after `/keys/upload` was sent and before its response was given to it
- **THEN** the new helper asks for the upload again and it succeeds with the same keys

#### Scenario: Token refresh
- **WHEN** a key request waits for a token refresh and the helper is replaced meanwhile
- **THEN** that request is not sent

### Requirement: Check of the own device
Once per start of the helper and before its first key request, also when no request is pending, the client SHALL check the device id with `/account/whoami` and the device's keys with `/keys/query`. When the id differs, it SHALL use the server's id with its own key store. A failed check SHALL count as a failed upload: it is made again after the retry delay, no key is uploaded before, and other requests and sync go on.

#### Scenario: Same keys
- **WHEN** Emacs died after the upload and before the helper knew about it
- **THEN** the check passes and the upload is sent again

#### Scenario: Wrong device id in the saved session
- **WHEN** the saved session has the id `emacs-matrix-client` and `whoami` answers `XYZ`
- **THEN** `XYZ` is saved, no key is uploaded for `emacs-matrix-client`, and a key store for `XYZ` is used

#### Scenario: Check fails
- **WHEN** `whoami` or the query gets no answer
- **THEN** no key is uploaded and the check is made again after the retry delay

### Requirement: Keys that do not match the server
When the helper wants to upload device keys and the server has others for the device, nothing SHALL be uploaded, and `Encryption is off: the server has other encryption keys for this session, log out and log in again` SHALL be shown. When the device keys were uploaded before and the server has none for the device, `Encryption is off: the server has no encryption keys for this session, log out and log in again` SHALL be shown.

#### Scenario: Key store lost
- **WHEN** keys were uploaded, the key store was deleted or replaced, and a new one opens
- **THEN** no key is uploaded and the message that the server has other encryption keys is shown

#### Scenario: Session was removed
- **WHEN** a login reuses the id and the key store of a session that was removed from the server, and the helper has nothing to upload
- **THEN** encryption is turned off with the message that the server has no encryption keys for this session

#### Scenario: Keys known to the server
- **WHEN** the key store was used before and the server has keys for the device
- **THEN** no message is shown and nothing is uploaded again

### Requirement: Tracked users
The client SHALL give the helper the joined members it knows of every joined encrypted room: once the helper is ready, when a sync or an opened room teaches it new members, and when a room is found to be encrypted. A user SHALL be given once per helper. It SHALL NOT request members only for this. Members of rooms not known to be encrypted SHALL NOT be given.

#### Scenario: Restored session
- **WHEN** the helper gets ready and the cache has an encrypted room with `@bob:s` and `@me:s`, and an unencrypted one with `@eve:s`
- **THEN** the helper is given `@bob:s` and `@me:s`

#### Scenario: Member learned from sync
- **WHEN** a sync brings a message of the not yet known member `@carol:s` in an encrypted room, with her member event
- **THEN** the helper is given `@carol:s` and her devices are queried

#### Scenario: Room opened
- **WHEN** the user opens an encrypted room and its member list arrives
- **THEN** the members the helper was not given yet are given to it

#### Scenario: Encryption turned on
- **WHEN** a sync brings `m.room.encryption` for a room with known members
- **THEN** they are given to the helper

#### Scenario: Invalid user id
- **WHEN** a member has a user id the helper cannot read
- **THEN** the other members are still tracked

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
Until an encrypted message was tried, its text SHALL be `Unable to decrypt: encryption support is not installed`, with the hint of "Hints to the install command", when the helper is not found, `Decrypting…` while it is ready, `Unable to decrypt yet: encryption is starting` while it starts, restarts or waits for the user, and `Unable to decrypt: encryption is off` otherwise. The text SHALL follow each change. `Decrypting…` SHALL end when the helper did not answer within 30 seconds.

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
Decrypted text SHALL NOT be written to a file by Neoment, except the attachments and thumbnails it stores in the media directory (see media-attachments "Encrypted attachments are decrypted") and saves for the user. It SHALL NOT appear in `*Messages*`. An error raised while an event of an encrypted room, or a decrypted event, is processed SHALL be shown with its kind only, without the data of the error.

#### Scenario: Saved session
- **WHEN** the last message of an unopened room was decrypted to `secret` and the session is saved
- **THEN** no file of Neoment holds `secret`

#### Scenario: Error in a decrypted event
- **WHEN** a decrypted event with the text `secret` raises an error while it is applied
- **THEN** a message names the kind of error, and `*Messages*` does not hold `secret`

#### Scenario: Error in a waiting event
- **WHEN** a decrypted edit waits for its target, a history page brings the target, and applying the edit raises an error that quotes it
- **THEN** the report of the skipped event names the room and the kind of error only

#### Scenario: Attachment
- **WHEN** the last message of an unopened room is an encrypted image `cat.png` whose file was opened, and the session is saved
- **THEN** the decrypted image is in the media directory with mode 0600, and `cache.json` holds neither `cat.png` nor the key of the file

### Requirement: Decrypt attachment command
The helper SHALL answer `decrypt_attachment`, given the `file` object of an event, the path of its ciphertext and the path of a file to create, by writing the decrypted file. It SHALL read and write in pieces, SHALL NOT overwrite an existing file, and SHALL answer with success only when the SHA-256 hash of the ciphertext is the one of the `file` object. It SHALL leave the ciphertext as it is. The command SHALL work without an open key store.

#### Scenario: Round trip
- **WHEN** a file of 1 MB is encrypted as the Matrix specification says and given to the helper with its `file` object
- **THEN** the created file has the original bytes

#### Scenario: Empty file
- **WHEN** the encrypted file is empty and its hash is right
- **THEN** an empty file is created

#### Scenario: File exists
- **WHEN** there is already a file at the path to create
- **THEN** the answer is an error and that file is unchanged

### Requirement: Failed attachment decryption
When an attachment is not decrypted, the helper SHALL remove the file it created and answer with an error code: `wrong_hash` when the hash differs, `file_error` when a file cannot be read or written, or `bad_request` for a malformed `file` object, such as another version, algorithm or key length. The helper SHALL go on with the next request. No error SHALL repeat a value of the `file` object.

#### Scenario: Changed ciphertext
- **WHEN** one byte of the ciphertext was changed, or the file was cut short
- **THEN** the code is `wrong_hash` and there is no file at the path to create

#### Scenario: No hash
- **WHEN** the `file` object has no `sha256` hash
- **THEN** the code is `bad_request` and no file is created

#### Scenario: Missing ciphertext
- **WHEN** the ciphertext file does not exist
- **THEN** the code is `file_error` and no file is created

#### Scenario: Request afterwards
- **WHEN** a decryption failed with any of these codes
- **THEN** the helper is not restarted and answers the next request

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

### Requirement: Hints to the install command
While `neoment-crypto-program` has its default value, the text for a helper that is not found SHALL end with ` (M-x neoment-crypto-install)`, and the message for a helper with an older protocol with `: run M-x neoment-crypto-install`. With another value, neither SHALL name the command. The message for a helper with a newer protocol SHALL end with `: update Neoment`.

#### Scenario: Too old
- **WHEN** a helper found through the default value speaks protocol 3 and the client needs 4
- **THEN** `The encryption helper speaks protocol 3, but Neoment needs 4: run M-x neoment-crypto-install` is shown

#### Scenario: Too new
- **WHEN** the helper speaks protocol 5 and the client needs 4
- **THEN** `The encryption helper speaks protocol 5, but Neoment needs 4: update Neoment` is shown

#### Scenario: Own program
- **WHEN** `neoment-crypto-program` is the file name of a helper the user built, which speaks protocol 3
- **THEN** the message names 3 and 4 and not the command

#### Scenario: Disabled
- **WHEN** `neoment-crypto-program` is nil
- **THEN** encrypted messages say `Unable to decrypt: encryption support is not installed`

### Requirement: Helper versions name the protocol
The version of the helper SHALL be `0.<protocol>.<n>`, where `<protocol>` is the protocol version it answers to `hello`, and `<n>` grows with each release for that protocol. The release tag SHALL be `crypto-v` followed by the version.

#### Scenario: Protocol raised without the version
- **WHEN** a change raises the protocol version of the helper to 5 and leaves the version at 0.4.0
- **THEN** a test of the helper fails

#### Scenario: Package archives
- **WHEN** a package archive that takes versions from tags such as `v1.2.0` or `1.2.0` reads the repository's tags
- **THEN** `crypto-v0.4.0` is not a version of the Emacs package

### Requirement: Install command finds the release
`neoment-crypto-install` SHALL choose, among the published releases of the repository, the highest version for the protocol the client speaks, compared as numbers, and in it the program for the operating system and architecture Emacs was built for. Releases for other protocols, pre-releases and other releases SHALL be ignored. When there is none, or the request fails, an error SHALL say so and nothing SHALL be downloaded.

#### Scenario: Newer protocol released
- **WHEN** the releases are `crypto-v0.5.0`, `crypto-v0.4.10`, `crypto-v0.4.9` and `v2.0.0`, and the client speaks protocol 4
- **THEN** `crypto-v0.4.10` is chosen

#### Scenario: No release yet
- **WHEN** no release has the protocol of the client
- **THEN** the error says that there is no release for that protocol, and nothing is asked

#### Scenario: Emacs for x86_64 on an Apple Silicon Mac
- **WHEN** the running Emacs was built for x86_64 macOS
- **THEN** the program for x86_64 macOS is chosen

#### Scenario: GitHub unreachable
- **WHEN** the request for the releases fails
- **THEN** one error with the reason is shown and nothing changes on disk

### Requirement: Install only after confirmation
Neoment SHALL contact GitHub only when the user runs `neoment-crypto-install`, never by itself. Before the confirmation the command SHALL only request the list of releases. It SHALL then ask, naming the full URL of the program, and accept only a full `yes`. Without it, or when the minibuffer is in use by then, nothing SHALL be downloaded or changed. No request to GitHub SHALL carry data of the Matrix session.

#### Scenario: Declined
- **WHEN** the user answers no or quits the question
- **THEN** neither the program nor its checksums are requested, and no file or directory is created

#### Scenario: Helper missing at login
- **WHEN** the user logs in without a helper and opens an encrypted room
- **THEN** no request goes to GitHub

#### Scenario: Minibuffer in use
- **WHEN** the user opened another minibuffer prompt before the list of releases arrived
- **THEN** that prompt is not disturbed, a message says that the installation was cancelled, and nothing is downloaded

#### Scenario: Request without credentials
- **WHEN** the command runs in a logged-in session
- **THEN** none of its requests has the access token

### Requirement: Installed helper is checked and private
The downloaded program SHALL be installed only when its SHA-256 is the one the release's checksums name for it. It SHALL be installed as `neoment-crypto`, on Windows `neoment-crypto.exe`, in `<user-emacs-directory>/neoment/bin/`, with mode 0700 for the file and the directory. Until it was checked, it SHALL have no place where Neoment would run it. After any failure, the downloaded files SHALL be deleted and an installed helper SHALL be left as it was.

#### Scenario: Wrong checksum
- **WHEN** the SHA-256 of the downloaded program differs from the one in the checksums
- **THEN** an error says so, the download is deleted, and the helper installed before is still used

#### Scenario: No checksum
- **WHEN** the checksums cannot be fetched or do not name the program
- **THEN** nothing is installed

#### Scenario: Installed
- **WHEN** the checksum is right
- **THEN** the program is in `neoment/bin/` with mode 0700, no other file is left there, and a message names its version

#### Scenario: Quit during the download
- **WHEN** the user runs `neoment-quit` during the download
- **THEN** nothing is installed, no partial file is left, and the command can be run again

### Requirement: Install replaces the running helper
Before the new program takes its place, the helper of this Emacs SHALL be stopped. When sync runs, a helper SHALL be started afterwards, also when putting the new program in place failed. When sync does not run, none SHALL be started. The keys SHALL be kept.

#### Scenario: Update while in use
- **WHEN** the helper runs and the user installs a newer one
- **THEN** the old one ends, the new one is started with the same keys, and no crash is reported

#### Scenario: First install with a room open
- **WHEN** sync runs without a helper, an encrypted room is open, and the user installs the helper
- **THEN** it starts without restarting sync or Emacs, and the messages are tried again

#### Scenario: Not logged in
- **WHEN** the user installs the helper before logging in
- **THEN** it is installed, no process is started, and it starts with the sync of the next login

#### Scenario: File in use on Windows
- **WHEN** another Emacs runs the installed helper on Windows, so it cannot be replaced
- **THEN** an error with the reason is shown and the old helper is started again

### Requirement: Install refused
`neoment-crypto-install` SHALL make no request and explain why when it cannot help: when `neoment-crypto-program` does not have its default value, since the installed program would not be used; when there is no program for the platform, naming the platform and pointing to the README; and when an installation is already running.

#### Scenario: Customized program
- **WHEN** `neoment-crypto-program` is `~/bin/my-helper`
- **THEN** the error names the option and its value, the option keeps it, and no request is made

#### Scenario: Unsupported platform
- **WHEN** Emacs was built for FreeBSD, or for 32-bit x86
- **THEN** the error names the platform and says how to get the helper, and no request is made

#### Scenario: Run twice
- **WHEN** the command is run again while the program is downloaded
- **THEN** an error says that it is being installed, and the first installation goes on

### Requirement: Install command is reachable
`neoment-crypto-install` SHALL be autoloaded and reachable as `M-x neoment-crypto-install`, as the subcommand `install_encryption_helper` of `neoment-command`, and as `e`, labelled `Install the encryption helper`, in the Settings column of `neoment-menu`.

#### Scenario: From the menu
- **WHEN** the user opens `neoment-menu` and presses `e`
- **THEN** the install command runs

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

### Requirement: Encrypted reactions, edits, stickers and poll events
A reaction, edit, sticker, poll vote or poll end for an encrypted room SHALL be encrypted and sent like a text message, in the order of the messages, with its real event type and content inside the ciphertext. When that fails, for any reason, nothing SHALL be sent in plaintext and the error SHALL be shown as for a failed send in an unencrypted room.

#### Scenario: Reaction
- **WHEN** the user reacts 👍 to `$1` in an encrypted room with a ready helper
- **THEN** one request to `/send/m.room.encrypted/<transaction id>` is made and none to `/send/m.reaction/`

#### Scenario: Edit
- **WHEN** the user edits their message `$1` to `secret` in an encrypted room
- **THEN** an encrypted event is sent, no request holds `secret`, and `$1` shows `secret` once the event arrives through sync

#### Scenario: Sticker
- **WHEN** the user sends a sticker to an encrypted room
- **THEN** its event is sent encrypted and other members see the sticker

#### Scenario: Vote and end
- **WHEN** the user votes in a poll and then ends it in an encrypted room
- **THEN** an encrypted vote and then an encrypted poll end are sent

#### Scenario: Helper error
- **WHEN** the helper answers with an error, or crashes, while it encrypts a reaction, edit, sticker, vote or poll end
- **THEN** no `/send/` request is made and an error with the reason is shown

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

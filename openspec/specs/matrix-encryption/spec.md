# matrix-encryption Specification

## Purpose

Defines how Neoment treats encrypted rooms while it cannot decrypt or encrypt: encrypted messages are shown as placeholders, and nothing is sent in plaintext to a room that is, or may be, encrypted. Also defines the optional encryption helper, the separate program that holds the device's encryption keys: how it is started, spoken to and stopped, and how its key store and the passphrase of that store are kept.

## Requirements

### Requirement: Encrypted message placeholder
An `m.room.encrypted` event SHALL add a timeline message with the event's id, sender and timestamp and a placeholder text, whether it comes from sync, a history page, a missing messages page, the events around another event, a thread page or a room preview. The text SHALL be `Unable to decrypt: encryption support is not installed` when the encryption helper is not found, else `Unable to decrypt: encryption is not supported yet`. An event received more than once SHALL add one message.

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
- **WHEN** the helper program is found and an encrypted event arrives
- **THEN** its text is `Unable to decrypt: encryption is not supported yet`

### Requirement: Placeholder in threads and replies
The placeholder SHALL use the relation the encrypted event carries in the clear: a thread reply SHALL belong to its thread, and a reply SHALL show the quote of the message it replies to. The quote of an encrypted message SHALL show the placeholder text.

#### Scenario: Encrypted thread reply
- **WHEN** an encrypted event has `m.relates_to` `{rel_type:"m.thread", event_id:"$root"}`
- **THEN** its placeholder is shown in the thread buffer of `$root` and not in the room timeline

#### Scenario: Reply to an encrypted message
- **WHEN** a message replies to an encrypted event that is not loaded
- **THEN** its quote shows the sender of that event and the placeholder text

### Requirement: Related encrypted events add no placeholder
An encrypted event whose `rel_type` is `m.replace`, `m.annotation` or `m.reference` SHALL add no message and change no other message. An encrypted event with a `state_key` SHALL add nothing.

#### Scenario: Encrypted edit
- **WHEN** an encrypted event replaces the encrypted message `$e`
- **THEN** only the placeholder of `$e` is shown, unchanged and not marked as edited

#### Scenario: Encrypted poll vote
- **WHEN** an encrypted event has the `rel_type` `m.reference`
- **THEN** no message is added

### Requirement: Placeholders show no event content
Neoment SHALL NOT show any text, mention or attachment found in the content of an encrypted event, in the timeline, a quote, the room list or a notification.

#### Scenario: Stray plaintext body
- **WHEN** an `m.room.encrypted` event has a `body` `secret` next to its ciphertext
- **THEN** the placeholder text is shown and `secret` is shown only by the raw event view

### Requirement: Raw encrypted event kept
The raw event of a placeholder in an open room SHALL be kept, so that `V` shows its JSON.

#### Scenario: Show the raw event
- **WHEN** the user presses `V` on a placeholder
- **THEN** the event's JSON is shown with its `ciphertext`

### Requirement: No plaintext in encrypted rooms
Neoment SHALL NOT send a room event to a room that is encrypted. This covers messages, replies, thread messages, edits, attachments, stickers, reactions, poll votes, poll ends, forwarded messages and messages sent again. The refusal SHALL say `This room is encrypted; Neoment cannot send encrypted messages yet`.

#### Scenario: Each kind of event
- **WHEN** a message, edit, sticker, reaction, poll vote or poll end is sent to an encrypted room
- **THEN** no `/send/` request is made and the refusal is shown

#### Scenario: Unencrypted room
- **WHEN** a message is sent to a room known to be unencrypted
- **THEN** it is sent at once, with no encryption request

### Requirement: Unknown encryption is checked before sending
When a room's encryption is unknown, its `m.room.encryption` state SHALL be fetched before anything is sent. The event SHALL be sent only when the answer is `404 M_NOT_FOUND`. Sends waiting for the same room SHALL share one fetch and go out in the order they were made.

#### Scenario: Not encrypted
- **WHEN** the fetch answers `404 M_NOT_FOUND`
- **THEN** the waiting event is sent once and later sends to the room need no fetch

#### Scenario: Encrypted
- **WHEN** the fetch answers 200
- **THEN** nothing is sent and the refusal for encrypted rooms is shown

#### Scenario: Two quick messages
- **WHEN** the user sends `one` and `two` before the fetch answers `404 M_NOT_FOUND`
- **THEN** one fetch was made, and `one` and `two` are sent once each, in that order

### Requirement: Checked again right before sending
When a room event or an attachment upload waits for a new access token, or is sent again after its token was refused, the room SHALL be checked again right before the request is made. If it became encrypted, or the user left it, the request SHALL NOT be made, and the refusal SHALL be reported once, as for any refused send.

#### Scenario: Encrypted during a token refresh
- **WHEN** a message waits for a token refresh, a sync makes its room encrypted, and the refresh then succeeds
- **THEN** no `/send/` request is made and the message is shown as not sent, with the refusal as the reason

#### Scenario: Encrypted before a resend
- **WHEN** the send of a message is refused with `401 M_UNKNOWN_TOKEN`, its room becomes encrypted, and the token is then refreshed
- **THEN** the message is not sent again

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
A send waiting for the encryption check SHALL NOT be sent after the user left the room, logged out, changed account or quit.

#### Scenario: Logout during the check
- **WHEN** the user logs out while a message waits for the check and the answer then arrives
- **THEN** no message is sent and its text is in the `*neoment-unsent*` buffer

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
The first request SHALL be `hello`, and the helper SHALL answer it with its protocol version and refuse any earlier command. When the version is not the one the client needs, the client SHALL stop the helper, not start it again by itself, and show `The encryption helper speaks protocol <theirs>, but Neoment needs <ours>`.

#### Scenario: Different version
- **WHEN** the helper answers `hello` with protocol 2 and the client needs 1
- **THEN** the message names 2 and 1, the helper is stopped, no passphrase is sent to it, and Neoment works without encryption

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
The passphrase, keys and message content SHALL NOT appear in the helper's arguments or environment, in its standard error, in an error reply, in `*Messages*` or in the saved session. The helper SHALL make no network connection.

#### Scenario: Malformed init
- **WHEN** `init` has the passphrase in a field of the wrong type
- **THEN** the error reply and standard error do not contain it

#### Scenario: Internal error
- **WHEN** the helper meets an internal error
- **THEN** it exits without a core dump, naming only the place of the error

#### Scenario: Process arguments
- **WHEN** the helper runs
- **THEN** its command line holds only the program

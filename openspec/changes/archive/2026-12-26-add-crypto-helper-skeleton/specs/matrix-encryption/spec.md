# Spec Delta

## MODIFIED Requirements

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

## ADDED Requirements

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

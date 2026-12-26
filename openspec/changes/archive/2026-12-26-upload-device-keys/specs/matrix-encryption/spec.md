# Spec Delta

## MODIFIED Requirements

### Requirement: Protocol version check
The first request SHALL be `hello`, and the helper SHALL answer it with its protocol version and refuse any earlier command. When the version is not the one the client needs, the client SHALL stop the helper, not start it again by itself, and show `The encryption helper speaks protocol <theirs>, but Neoment needs <ours>`.

#### Scenario: Different version
- **WHEN** the helper answers `hello` with protocol 1 and the client needs 2
- **THEN** the message names 1 and 2, the helper is stopped, no passphrase is sent to it, and Neoment works without encryption

#### Scenario: Command before hello
- **WHEN** the helper receives `init` before `hello`
- **THEN** it replies with the error code `hello_required`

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

## ADDED Requirements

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

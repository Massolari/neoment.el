# Design

## Context

See proposal.md for the motivation. The archived designs `2026-12-26-show-and-guard-encrypted-rooms`, `2026-12-26-upload-device-keys` and `2026-12-27-decrypt-encrypted-events` describe what this builds on. Facts read in the code and in the published source of matrix-sdk-crypto 0.21.0:

**Neoment**
- Every room event goes through `neoment-api-send-event`. It sends only to a joined room known to be `unencrypted`, and `neoment-api-send-guard` checks that again whenever the request is really made.
- The encryption of a room is saved in `cache.json` and trusted when the session is restored. Until the first sync response, a room encrypted meanwhile still counts as unencrypted. The same holds after the computer slept.
- A room stores only whether it is encrypted, not its settings.
- The sync filter lazy-loads members and has a timeline limit of 1, so responses are often `limited`. With lazy loading a server need not send the leaves of a skipped part. `neoment-room--fetch-members` adds the joined members when a room is opened, but removes nobody.
- `neoment-crypto--flush` runs one round of key requests at a time. `neoment-crypto--send-request` sends one request, gives its answer to the helper and calls its continuation. A failed kind is left out of later rounds for 5 to 60 seconds, or 5 minutes.
- Callbacks of `neoment-crypto--callback` do nothing once their helper is gone, so a waiting caller must be told through `neoment-crypto-status-functions`, as `neoment-decrypt` does.
- `neoment-events--remove-echo` already runs for `m.room.encrypted` events, by transaction id.

**The library**
- `share_room_key` returns the to-device requests itself. `outgoing_requests` never lists them. They are kept in the store, returned again until marked as sent, and `mark_request_as_sent` finds them by id.
- `share_room_key` replaces an expired session, and one whose recipients or history visibility changed (a user left, a device is gone).
- `encrypt_room_event_raw` **panics** when the room has no session or an expired one, and does not check that the key was shared.
- `get_missing_sessions` and `users_for_key_query` remember only their last request. Calling them while an answer is on its way makes that answer lose its meaning, so nothing may call them during a round.
- A device marked as broken stays in every claim until it has a new session, also when it has no one-time key left. A loop "until there is nothing to claim" may never end.
- A user without devices whose query is still due makes the library wait up to 5 seconds, which stops the helper for that time.
- The library copies `m.relates_to` of the content to the clear part, and nothing else.
- It clamps the rotation to at least one hour and to 1 to 10000 messages.

## Goals / Non-Goals

**Goals:**
- One function can send plaintext and one can send ciphertext, and which is used is decided in one place.
- The other kinds of events stay refused without any change to their code. #363 and #364 opt in one by one.
- The helper cannot be made to encrypt with a key that was not sent.

**Non-Goals:**
- Protection from a homeserver that lies about `m.room.encryption` of a room Neoment has never seen encrypted.
- Closing the time between the server accepting `m.room.encryption` and Neoment hearing of it with a working sync. No client can.
- Encrypting rooms in parallel.

## Decisions

### 1. Refuse by default, opt in to encryption

`neoment-api-send-event` stays the only function that sends a room event in plaintext, with both of its checks. It learns nothing about encryption, so every caller that is not changed keeps refusing.

New `neoment-api-send-encrypted` in `neoment-http.el` (room, room id, body, callback, transaction id) puts to `/send/m.room.encrypted/<txn>`. The event type is fixed. The body is the string the helper returned; Emacs parses it only to check that it is an object with a string `ciphertext`. Its send function checks that the room is still the same joined struct each time.

New `neoment-encrypt-send-event` in `neoment-encrypt.el`, with the arguments of `neoment-api-send-event`, is what `neoment-compose-send-echo` calls:

1. Room known to be encrypted: the encrypted path (decision 4).
2. Else `neoment-api-send-event`. When its result is the refusal `neoment-encrypted-room-message`, nothing was sent and the room is encrypted: go on with the encrypted path. This covers an unknown room that turns out encrypted and one that becomes so during a token wait.
3. Any other result goes to the callback.

There is no way from the encrypted path back to the plaintext one, so a failure in it can only end in an error. The transaction id is the echo's on both paths.

`neoment-encrypt-refusal ROOM &optional UNSUPPORTED` returns why ROOM cannot be written to, or nil: first whether the caller has something that is not supported, then the state of the helper. `neoment-encrypt-text-p` says what is supported: a content with `m.text`, `m.emote` or `m.notice`, without `m.replace` and without a file. The encrypted path asks it with the content before anything else. The commands and `C-c C-c` ask it earlier, so that the text stays in its buffer.

*Alternative:* put the pipeline into `neoment-api-send-event`, as #354 sketches. Every sender would then be encrypted at once, half of them untested (#363), and an attachment would go out with its file unencrypted (#364).

### 2. Unencrypted needs a recent sync

`neoment-client` gets `synced-at`, set when a sync response was processed. In `neoment-api-check-can-send`, an `unencrypted` room becomes unknown when that is missing or older than 60 seconds; the existing fetch and its failure handling do the rest. A long poll ends after 30 seconds, so a working sync never gets there. `encrypted` is never forgotten.

One rule covers a restored cache, sleep, sync that was stopped and a lost connection. The price is one small request before such a send. The uploads use the same check.

The computer can also sleep while the request waits for a new token, after the check. So `neoment-api-send-guard` applies the rule again whenever the request is made: without a recent sync response it refuses with `neoment-encryption-unknown-message`, unless the server said in the last 60 seconds that the room is unencrypted (`encryption-checked-at` of the room). The second part lets a send through right after its own check while sync is down.

*Alternative:* load `false` from the cache as unknown. It misses all cases but the restart, and asks once per room even with a working sync.

### 3. One helper command instead of two

`encrypt` takes `room_id`, `users`, `settings` (`algorithm`, `rotation_period_ms`, `rotation_period_msgs`, `history_visibility`), `event_type`, `content` (JSON text) and `done` (kinds of requests already answered for this event). It answers `{"requests": [...]}` in the form of `outgoing_requests`, or `{"content": "<JSON text>"}`. Its steps, each returning when it has requests:

1. Track `users`. Return the upload of the device keys when they were never uploaded, and the device queries that name one of `users`. Uploads of one-time keys alone are left to the rounds.
2. Return the claim of `get_missing_sessions(users)`.
3. `share_room_key` with `CollectStrategy::AllDevices`. Return its requests, also those left from an earlier attempt.
4. `encrypt_room_event_raw`, and return the content.

Steps 1 and 2 are skipped for kinds in `done`. That ends the loop for a device without one-time keys and for a user the server says nothing about; step 3 then tells the device that it gets no key.

The issue proposes `share_room_key` and `encrypt`. With two commands, Emacs has to know when sharing is complete, and `encrypt` could run after the session expired or the helper restarted, where the library panics, or before the key was sent, which it does not notice. In one command, step 4 always follows a step 3 that had nothing left to send. The content passes the pipe two to four times for the first message, which costs nothing noticeable.

Errors: `bad_request` (also for a content that is no object, checked before the library sees it), `unsupported_algorithm`, `store_error`. No error text holds a value of the request.

The protocol becomes 5 and the crate 0.5.0.

### 4. The path of an encrypted message

`neoment-encrypt.el` keeps a list of the messages that were not encrypted yet, oldest first. For each:

1. **Refusal** (decision 1).
2. **Room facts** (decision 5): fetched when missing. Messages of a room that wait for them share one fetch, as in `neoment-api-with-room-encryption`, also for errors and `C-g`.
3. **The lane** (below): `encrypt`, its requests one after another, `encrypt` again, until there is a content. More than 8 answers with requests are a failure.
4. **Send** with `neoment-api-send-encrypted`. The lane is free from here on.

Arguments are computed anew for every `encrypt`, so a leave that arrives while keys are being sent takes effect before the event is encrypted: the library then makes a new session. The room must still be the same joined struct each time.

**The lane** is the existing round of `neoment-crypto.el`, for the library's sake (see Context). `neoment-crypto-encrypt ARGS-FUNCTION CALLBACK` adds to a queue of the helper's state. When no round runs and no sync response waits, `neoment-crypto--flush` starts the oldest entry before it asks for `outgoing_requests`, also during a pause. An entry stays the first one until it ends, and no round of `outgoing_requests` starts before that; then the flush goes on, so requests of the rounds are not starved. Between two of its steps a sync response that arrived meanwhile is stored first, since it may hold the leave or the device change that the next step needs. Its requests go through `neoment-crypto--send-request`, which also passes the error to its continuation, and which records and clears the retry delays; the delays do not hold them back, since the user is waiting.

The check of the own device comes first: while `checked` is nil, a normal round runs before any entry. When it is still nil after that round, the waiting entries fail.

**`C-g`.** The round is marked as running before its request is made, so a quit in between would block the lane until the helper is replaced. A flush that a command starts therefore inhibits quitting. Only the function for the arguments runs with the `inhibit-quit` of the caller, since it may start HTTP requests, where a name lookup can block; a quit there ends that event and the next one goes on. What stays inhibited does not wait, except for writing to a helper that does not read, which ends when its request times out after 30 seconds.

This serializes all rooms, not only each room. It gives the order the issue asks for with one queue. A slow server can make a message in another room wait, at most for the 60 seconds of each request.

**Every message ends.** A helper that leaves the status `ready`, for any reason, fails all messages of the list through `neoment-crypto-status-functions`. `timeout`, `store_error` and `not_initialized` kill the helper as for other commands. A reset of the client and quitting empty the list without calling anyone, before `neoment-crypto-stop` runs, like `neoment-decrypt--clear`; `neoment-echo--rescue` keeps the texts. Waiting for a helper that starts is not offered: a passphrase question can stay open for hours.

Failure reasons use the step names of `neoment-crypto--request-kinds` and `neoment-crypto--error-text`, so no server text is shown.

### 5. Members, settings and history visibility

New slots of `neoment-room`, all in memory only:

- `members-complete`: non-nil once the full list was fetched. A `limited` timeline clears it.
- `encryption-settings`: the algorithm and the usable rotation values of the current `m.room.encryption`. Set by events that are not history, with an empty state key.

What is missing is fetched: `/members` for `join` and `invite` with `neoment-api-room-members`, the state `m.room.encryption`, and the state `m.room.history_visibility` when it is unknown (404 means `shared`). Any other failure fails the messages that wait. A 404 for the encryption of an encrypted room is a failure and does not change the room. So are an `m.room.encryption` without an algorithm and a member list without the user, which would otherwise encrypt the message for nobody.

The answer replaces the joined and invited members, except those changed live since the request started. `neoment-moderation--apply-members` does this for invited and banned ones; it moves to `neoment-client.el` with the memberships as an argument, and both use it. When a limited response arrives during the fetch, the list is used for the waiting messages, since it was asked for after the user sent them, but `members-complete` stays nil, and messages sent after that response wait for a new list.

**Old facts.** Without a sync response in the last 60 seconds (decision 2), all three facts are fetched again before a message, unless a fetch for the room is in flight, whose answer the message then uses. This also covers a history visibility from `cache.json` before the first sync. `members-complete` is cleared. The settings and the history visibility are only marked, in the slot `stale-facts`, and keep their values until a fetch or a live event brings new ones: the room info and the cache use the history visibility too, and would lose it when the fetch fails, and messages already in the lane still need the settings. The price is three or four small requests for each message while sync does not work.

**Messages in the lane.** `members-complete` can be cleared, or the computer can sleep, while a message waits for its turn or for its keys. Its arguments then start a fetch, or join the one in flight, and return `wait`: the message keeps its turn, so the order stays, and the round ends, so sync responses are stored. After the fetch the lane goes on, and the helper is asked for the requests again. Other rooms and the rounds of key requests wait too, at most for the 60 seconds of a request.

This is done once for each message. In a busy room every sync response can be limited, and a message would otherwise never go out. So a message can still be encrypted for someone whose leave was skipped after the member list was last asked for on its behalf. That list was asked for after the message was sent.

`neoment-room--fetch-members`, which adds the joined members when a room is opened, also skips users whose membership changed live since it started. Else it could bring back someone who left into a complete list.

The users given to the helper are the joined members, and the invited ones unless the history visibility is `joined`, as other clients on this library do.

The refetch after a limited response costs one request for a message in a busy room, and is large in a room with thousands of members. Skipping it could send keys to someone who left. A higher timeline limit would make it rarer, but changes what every sync loads, so it is left alone.

### 6. Commands, echo and texts

- `neoment-room--ensure-can-post` gets an argument telling that the command writes a text message. `RET`, `r` and `t` pass it; `y` passes the content of the echo; `e`, `S`, `u` and `U` do not and stay refused, as do reactions and polls, which have their own checks.
- `neoment-compose-send-and-close` and forwarding ask `neoment-encrypt-refusal` with the attachment and the edit in mind.
- `neoment-encrypted-room-message` gets the new text. The texts for a helper that is not ready follow `neoment-undecryptable-text`.
- The echo keeps the plaintext content in memory, as now. Sending again encrypts it anew; the server drops the second event by its transaction id.
- The own event comes back encrypted and says `Decrypting…` until the helper answers, usually before the next render. The session is in the own store, so it needs no key from others.

## Risks / Trade-offs

- [A new sender calls the plaintext function in an encrypted room] → It is refused by default. A test checks that only the two functions of `neoment-http.el` build a `/send/` path.
- [Encryption is turned on seconds before a message, and sync has not brought it yet] → Not closed, see Non-Goals. The 60 seconds bound the time when sync does not work.
- [The server hides `m.room.encryption` after `cache.json` was deleted] → Not closed. An encrypted room in the cache never goes back.
- [The first message to a large room is slow] → The echo shows it as being sent. Later messages need no request.
- [One failing `/sendToDevice` fails the message although most devices have the key] → Safer than a message some members cannot read, and `y` sends only what is missing.
- [Reading stops for users who update Neoment before the new helper is released] → Tag `crypto-v0.5.0` right after the merge. The message tells them to run the install command.
- [Rust cannot be built on the development machine] → As for the earlier helper changes, GitHub Actions compiles and tests it. The calls above were checked in the published source.

## Migration Plan

Merge, then tag `crypto-v0.5.0`. The key store does not change, so going back to the older Neoment and helper works.

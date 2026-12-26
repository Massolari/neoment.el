# Design

## Context

See proposal.md for the motivation, and `openspec/changes/archive/2026-12-26-add-crypto-helper-skeleton/design.md` for the protocol, the state object, the start sequence and the crash handling this builds on. Facts checked in the code and in the published sources of matrix-sdk-crypto 0.21.0:

**Neoment**
- `neoment-sync--handle` sets `sync-token` while it processes a response, then schedules the next request at once. The same slot is used for `since`, for gap filling and for `cache.json`. The session is saved after every 10th sync, and at any time by a token refresh.
- `neoment-sync-start` sends the first request before the helper starts. That first response holds everything that was sent to the device while Emacs was closed, and the helper needs at least the 2 seconds of idle time before it reads the passphrase.
- `neoment-sync-filter` has only a `room` part. `to_device`, `device_lists` and the key counts are not affected by filters, so the server already sends them.
- With `lazy_load_members` and `limit: 1`, a room's `members` hold the user, senders seen so far and members from the cache. Opening a room adds all of `/joined_members`.
- `neoment-json-decode` turns `[]` and `null` into nil, and `neoment-json-encode` writes nil as `{}`. A round trip turns `{"@bob:s":[]}` into `{"@bob:s":{}}` (checked).
- `neoment-http--safe-call` and `neoment-sync--error` show `error-message-string`, which contains the data of a Lisp error.

**The library**
- `receive_sync_changes` commits everything in one transaction before it returns. Olm messages seen before are refused as replays, one by one, so giving it a response twice is harmless, but the second answer names no room keys.
- A missing count of one-time keys means zero for the classic `/sync`.
- Each `outgoing_requests` call gives new ids to `keys_upload` and `keys_query` and **forgets the key queries in flight**: a response to an older id is stored, but its users stay outdated.
- It never returns key claims. Those come from `get_missing_sessions`, which with no users returns the claims needed to repair broken sessions. Only one may be in flight.
- Responses can only be built from an `http::Response`, not with serde.
- `update_tracked_users` ignores users that are tracked already. The list is persisted and nothing removes a user.
- A server does not have to send to-device events again once a request used a `since` that covers them.

## Goals / Non-Goals

**Goals:**
- One owner for each decision: the queue of responses decides what the helper gets again, the token follows the queue, and the round decides what is sent.
- No state that has to be repaired after a crash: every step can be repeated.

**Non-Goals:**
- Writing waiting to-device events to disk.
- A hook or list of arrived room keys in elisp: the helper returns them, #359 uses them.
- Complete or current member lists. Phase 2 needs them before it encrypts.

## Decisions

### 1. Commands and protocol version 2

| Command | Arguments | Result |
| --- | --- | --- |
| `receive_sync_changes` | `to_device` (list of events), `device_lists` (`changed`, `left`), `one_time_keys_count`, `unused_fallback_key_types` (missing when the server sent none), `next_batch` | `room_keys`: list of `room_id`, `session_id` |
| `outgoing_requests` | none | `requests`: list of `id`, `type`, `body`, and `event_type` for `to_device` |
| `mark_request_as_sent` | `id`, `type`, `response` | empty |
| `update_tracked_users` | `users` | empty |

- **`body` and `response` are strings holding JSON**, not nested JSON. Emacs passes them on without parsing, which avoids the `[]` problem above and keeps signed key objects exactly as the server sent them. `neoment-http-request` gets a `:body` argument (a string sent as `application/json`), and responses are read with `:as 'string`. Teaching the JSON functions about empty arrays was rejected: every caller relies on nil.
- The to-device events were already parsed with the sync response, so they are encoded again. This is safe because the events the helper uses hold strings, numbers and objects. `json-serialize` refuses more than 50 levels, though, and any user can send such an event. When a batch cannot be encoded, each event and each entry of `device_lists` is therefore tried alone, as deep as in the request, and those that fail are left out without a message, like any malformed event. Trying them only then keeps the normal case at one encoding. Counts nested that deeply still lose the batch, but only the homeserver writes them, and it could withhold the events as well. The three lists are passed as vectors, and `assq` tells an empty fallback list from a missing one. Keeping the raw text of the sync response was rejected, since it would be parsed twice for no gain.
- `outgoing_requests` also calls `get_missing_sessions` with no users and appends the claim. The helper orders the list: upload, claim, to-device, signatures, queries last, since queries can be many (250 users each) and slow. Bodies are written by hand from the public fields (`device_keys`, `one_time_keys`, `fallback_keys`; `device_keys`; `one_time_keys`; `messages`; the signed keys), as the SDK's own bindings do. In-room requests of verification cannot occur, as no room event is given to the verification code, and are left out.
- `receive_sync_changes` uses `TrustRequirement::Untrusted`, as nothing can be verified before phase 3. The decrypted to-device events the library returns are dropped in the helper and never reach Emacs.
- The helper parses the arguments of a request apart from its id and command. JSON nested deeper than its parser allows is then only an invalid event. Read as a whole, the line would have no id to answer, and the same response would end every helper. Emacs' own limit is lower, so this only matters for other versions of it.
- Events that are not valid are the library's concern, one by one. `update_tracked_users` skips ids it cannot parse. Anything else that cannot be parsed is `bad_request`. All other failures are `store_error`, with a fixed text. Any of the four before `init` answers the new code `not_initialized`. Emacs treats a request it cannot encode as one refused with `bad_request`: trying again would not help, and killing the helper would neither.
- **Version 2.** Only commands are added, but a helper built from #357 would answer `unknown_command` to every sync. The version check already says what to do, so the version is raised in both files, and the crate becomes 0.2.0.

### 2. A queue of responses, kept by the client

`neoment-client` gets the slot `crypto-batches`: the crypto sections the helper has not stored yet, oldest first, each with the `since` of its request.

- `neoment-sync-process` adds a batch right after clearing the notification candidates when `neoment-crypto--state` is non-nil, meaning that a helper is starting, running or about to be restarted. Otherwise it adds nothing.
- One batch is sent at a time, the head of the queue. It is removed only when the helper answered. Everything else follows from that rule: a crash, a restart, or `neoment-quit` followed by `neoment` sends the head again, and the replay is harmless.
- The slot belongs to the client, not to the helper's state, so it outlives a crashed helper and cannot reach another account.
- When the key store opens, the queue is drained first, then tracked users are sent, then requests are asked for, so an old key count is followed by the newest one before keys are uploaded.

What ends a wait for an answer:

| Event | Helper | Head of the queue |
| --- | --- | --- |
| Answer | goes on | removed, next one sent |
| `bad_request` | goes on | removed, one warning |
| Other error, or no answer for 30 s | killed, which leads to the normal crash handling | sent again after the restart |
| Helper exits | crash handling | sent again after the restart |
| Given up (five restarts, store locked, passphrase declined, wrong version) | none | whole queue dropped |
| `neoment-crypto-stop` by quit | stopped | kept with the client, dropped when the next start finds no helper |
| Client reset | stopped | gone with the client |

A hung helper is killed because it handles one command at a time: whatever is sent later would wait too. The restart limit still ends a loop, since the first batch after a restart fails 30 s later at most, and the restart count is only forgotten after 60 s.

Dropping the queue when encryption is off is the issue's rule: without a helper, sync goes on without crypto. Keys sent to the device in that time are lost, which the README says.

### 3. The next request waits, once per outage, for at most 10 s

`neoment-sync--run` calls `(neoment-crypto-call-when-stored FUNCTION)` before it sends. It calls FUNCTION at once when the queue is empty or no helper is used, else once when the queue becomes empty or is dropped, or after 10 s from a timer. The timer is created before anything else can fail, so FUNCTION is always called. After the timer ended a wait, later calls do not wait until the queue has been empty again.

- The wait is in `neoment-sync--run`, not after processing, so a manual start, a retry and a restored session all pass through it. It counts as part of the request: `neoment-sync--in-flight` is set before it, which prevents a second wait or request, and `neoment-crypto-call-when-stored` returns a function that cancels the wait (nil when FUNCTION was called at once), kept in `neoment-sync--cancel` until the request replaces it. `neoment-sync-stop` so ends either state with the code it has.
- Writing to the helper's pipe can run timers and sentinels, so the client can be replaced in the middle of `neoment-sync-process`. It stops then, and `neoment-sync--handle` changes nothing of the new client.
- FUNCTION only checks the sync generation. `neoment-crypto-stop` does not end a wait, since the helper can be replaced while sync goes on (decision 8). Quit, logout and a client reset stop sync, which does.
- **Client reset.** Today nothing clears `neoment-sync--in-flight` when the client is replaced during a request: `neoment-api-request` drops the answer, and the loop of the new session never sends anything (reproduced by resetting the client directly). `neoment-client-reset-hook` therefore gets a function that calls `(neoment-sync-stop t)`: it bumps the generation, cancels the timer and the request or wait, and clears the marker. The paths that reset the client, checked:

  | Path | Loop before | After the reset |
  | --- | --- | --- |
  | `neoment-login`, restore (`neoment-storage-restore-session`) | normally none | `neoment-sync-start` follows once the tokens are set |
  | `neoment-login`, new login | normally none | `neoment-auth-handle-login-result` starts it after the login |
  | OAuth login whose `whoami` names no user | none | stays stopped, nobody is logged in |
  | Logout, deactivation, expiry (`neoment-auth-end-local-session`) | stopped just before, a second stop changes nothing | stays stopped until a login |

  A reset client has no token, so no loop that should go on is ever stopped, and the hook starts none. A token refresh and a sync paused for a refused deactivation do not reset the client. Clearing only the marker was rejected: `neoment-sync--running` and an old timer would remain, and could start a loop as soon as the new client has a token.
- Rooms, notifications and `neoment-sync-after-functions` do not wait. In the normal case the answer takes milliseconds, less than the round trip of the next request.
- Alternatives: waiting without a limit would stop sync while a passphrase question is open, which an existing requirement forbids. Not waiting while the helper starts would lose the most valuable response, the first one: its events are gone from the server with the second request, and a crash would lose them from memory. Ten seconds cover a normal start (2 s idle, then an unlocked passphrase) and usually the first two restarts.
- When the limit passes, the batch is still in memory and is given to the helper later. It is only lost if Emacs exits before that.

### 4. The saved token follows the queue

`neoment-storage-cache-json` writes the `since` of the oldest waiting batch, or `sync-token` when the queue is empty. No second token is kept, so the two cannot disagree. In memory, `sync-token` advances as today, since processing errors and gap filling depend on it.

- Crash before the answer: the saved token is older, the server sends the response again, and the library drops what it had stored.
- Crash after the answer: the helper has committed. SQLite's transaction is the point of no return, not the save.
- A periodic save that is due is dropped when sync stops during the wait. Quitting and logging out handle the session themselves, and after `neoment-sync-stop` the older file is still correct.
- When the save fails, that is shown as such and the request is sent anyway. FUNCTION runs outside the error handling of the helper's steps.
- The periodic save moves to FUNCTION above, so the rooms and the token in the cache normally belong together. Only a token refresh during a wait can save newer rooms with an older token. The replay then repeats events the cache already has: counts come from the server, so no notification is repeated.
- After a wait ran out, the older token brings nothing back on servers that delete to-device events, but it is never wrong, only slower. The rule stays the same for simplicity.

### 5. One round of requests at a time

The state gets `round` (nil, or t while one runs), `again` and `backoff`, so they die with the helper. `neoment-crypto--flush`:

1. With a round running, set `again` and stop.
2. Ask `outgoing_requests`. Leave out the kinds whose backoff has not ended.
3. Send the first request, and in its callback give the response to `mark_request_as_sent`, then go on with the next one. A failure is recorded and the next one is sent.
4. At the end, start again when `again` is set or at least one request succeeded, up to five rounds in a row. A sixth would mean that something never settles, for example a server that leaves a user out of its answers. The kinds that succeeded in the fifth round are then left out for 60 s, like after a failure, and the others go on: a key upload does not wait for such a query. An empty list ends it.

- Single flight is needed by the library: a second `outgoing_requests` would make the answers in flight useless. One after another, rather than in parallel, limits memory and load for the large key queries.
- Several requests of one kind can be in one answer (queries of 250 users each, to-device messages). All of them are sent, but their failures count as one, and a success does not reset the delay of a kind that failed in the same round. Otherwise one bad request would be sent again at once, or grow the delay three times.
- A Lisp error in a step ends the round, and the next one, of any kind, starts a minute later.
- **Backoff per kind**, not for the whole flush: a refused upload must not stop key queries, and syncs can arrive several times per second, so "retry on the next flush" alone would be a hot loop. 5, 10, 20, 40, then 60 s when `neoment-http-transient-p`, else 300 s; `retry_after_ms` counts when it is longer. One timer runs the flush when the first backoff ends, so a retry needs no sync. The timer is cancelled with the state.
- A response the helper refuses as `bad_request` (a captive portal answering 200) is a failure of the 300 s sort. Any other error of `outgoing_requests` or `mark_request_as_sent`, or no answer, kills the helper as in decision 2.
- Requests use a 60 s timeout, so a round always ends.
- **Repeating is safe**: after a crash the library builds the same upload with the same key ids and signatures, which servers accept, and to-device requests keep their transaction id.

### 6. Accounts, logout and token refresh

- Every callback holds its state and does nothing unless it is the current one. Requests also get a `:send-function` with this check, because one that waited for a token refresh, or is sent again after `M_UNKNOWN_TOKEN`, could otherwise upload keys of a store that was replaced or deleted meanwhile.
- Logout needs no new code here: `neoment-client-reset` stops the helper, which ends the round. The answer in flight is dropped by `neoment-api-request`, since the client changed. The store is deleted after the helper exited.
- `M_UNKNOWN_TOKEN` on a key request is handled as for any request. It can end the session, so each step checks the state again after a callback.
- The round never holds back sync, and sync never holds back the round.

### 7. New device id per session

A device id must not get new keys once some were uploaded: other clients remember the first ones and refuse others. The fixed id did exactly that after each logout.

- `neoment-client-reset` still keeps the id. With no earlier client it makes a new one, and `neoment-auth-end-local-session` sets a new one unless the caller said that the session may still exist. The case "kept because another Emacs uses the keys" is separate: there the session is gone, so the id changes although the keys stay.
- Form: `EMACS` and 10 random letters and digits, which is also valid in the OAuth scope. `random` is enough, as the id is no secret.
- **A saved session refused for its age** may still exist too. Its file is still there when the next login asks for an id, which takes the saved one when the homeserver is the same and the user is known to be the same: from the Matrix ID entered first, or the username of the password login. Any other user gets another id. With SSO or OAuth and only a server name, the account is not known before the login, so the id is new and the old keys stay unused.
- Letting the server choose was rejected, since OAuth needs an id in the scope.
- `initial_device_display_name` is added to password and SSO logins, because the id no longer says "emacs". With OAuth the server uses the registered client name.
- Sessions that are logged in keep `emacs-matrix-client`. Nothing was ever uploaded for them by Neoment. The constant stays only for a saved session without an id.

### 8. Check of the own device

Three ways lead to a new store for a device whose keys are already known: the store directory was deleted, `data.json` was copied to another machine, or the user replaced keys whose passphrase was lost. Also, sessions saved before #357 may hold an id that the server had replaced. An upload would then fail or, worse, break the device for others without a sign.

The opposite also happens. A login after a session that may still exist reuses its id and key store (decision 7). When that session was in fact removed, the server has forgotten its keys, but the store counts them as uploaded and the library never offers them again: the device would silently have no keys.

So the first round of each helper makes a check before it sends anything, also when nothing is to be sent. A `keys_upload` with `device_keys`, which the library asks for until the first upload succeeded, tells which keys are new; without one, they were uploaded before.

1. `GET /account/whoami`. A different `device_id`: store it in the client, save the session, stop the helper, delete the store of the wrong id, unless its keys were uploaded before, and start again. The queue stays with the client. A missing one is accepted.
2. `POST /keys/query` for the own device. New keys, and the server has others: turn encryption off with the message of the spec. Uploaded before, and the server has none: the same with its own message, since a logout gives the next login a new id. Otherwise mark as checked and go on. An answer without `device_keys` says nothing and is a failure.

A failure of either request counts as a failure of `keys_upload`: uploads are left out until the check is made again after the delay, by the same timer, and other kinds and sync go on. The price is two small requests per start of the helper. Whether the server has the *same* keys as a store that uploaded them is not compared, since the helper does not tell its keys. Logging the user out automatically was rejected: it is their decision, and everything but encryption works.

### 9. Tracked users

The state keeps a table of user ids already given. `neoment-crypto-track-rooms` takes room ids, collects the keys of `members` of the joined encrypted ones that are not in the table, adds them to it, sends them in one command, and flushes when it was answered. Adding them before the answer keeps a second call from sending them again; a command that fails ends the helper, and its table with it.

- Called with all rooms when the queue was drained after a start, with the ids in `rooms.join` after each processed response (not only the changed ones, since a member event may change nothing visible), after `/joined_members` of an opened room, and from `neoment-client-room-changed-functions`, which runs when a fetch finds out that a room is encrypted. The table makes repeated calls cheap: one lookup per member.
- **Lazy loading.** The list is incomplete until a room is opened, and that is enough here: receiving a room key does not need the sender to be tracked. #359 needs the devices of senders, and the server includes a sender's member event with the message. Asking for all members of all encrypted rooms at each start was rejected as expensive and without use before phase 2.
- **Leaving.** The library cannot stop tracking a user. The effect is some key queries too many.
- Sync applies device lists before members. A user who joins in the same response is new to the library, which queries new users anyway.

### 10. Nothing secret in messages

| Path | Rule |
| --- | --- |
| HTTP error of a key request | Own text from status and `errcode`; an `errcode` that is not of the form `M_` or dotted name is left out. Never `:error` or `:data`: Synapse repeats both keys when an id is taken |
| Lisp error in a step | All callbacks and the batch builder run in one wrapper that shows the step and the error symbol only. `neoment-http--safe-call` never sees the error |
| Sync processing error | The batch is built inside that wrapper, so its data cannot reach `Error syncing:` or the report of skipped events |
| Invalid JSON | `neoment-http--success` says `Invalid JSON` only. Emacs 29 can quote the text near the error |
| Helper | Fixed error texts, no log subscriber, room and session ids are the only content it returns |
| Disk | Batches are never saved |

`url-debug`, which the user must turn on, logs whole requests including the access token already. That is left alone.

## Risks / Trade-offs

- [Two Emacs instances with one session: the one without the keys also syncs, and its `since` lets the server delete room keys the other one has not received.] → Neoment cannot prevent it, as both use one device. The README advises a login of its own for each Emacs when encryption is used.
- [Emacs exits after a wait ran out and before the helper was ready: those room keys are lost] → Only when the helper is unusable for more than 10 s, usually because a passphrase question was left open. Saving the events to disk would close this, at the price of a second store.
- [Sync can start up to 10 s late once, when the passphrase waits for the user] → The rooms of the first response are shown at once; only the second request waits.
- [With `neoment-save-session` nil every start of Emacs is a new session with a new id, and leaves a key store and a session behind] → The fixed id reused both. The README tells such users to log out before they quit or to save the session.
- [After a soft logout and a restart of Emacs the old id is unknown, so the old keys stay unused] → The store is encrypted and small, as before.
- [Tracking all members of a huge encrypted room causes many key queries] → One at a time, 250 users each, last in the round, once per user.
- [A key count from a sync answered during an upload can make the library create some keys too many] → It limits them, and other clients on this library behave the same.
- [The Rust part is verified in GitHub Actions only: the development machine has no cargo and almost no free disk space (675 MB), so no toolchain or crate may be installed or built there] → `crypto.yml` runs the format check, clippy, the Rust tests and the elisp tests against the real helper. Changes to `Cargo.lock` are made by hand, and `--locked` fails when they are wrong. Expect some rounds of pushes.

## Migration Plan

Users rebuild the helper; until then `The encryption helper speaks protocol 1, but Neoment needs 2` is shown and everything else works. Stores of #357 are opened as they are. Going back to an older Neoment leaves a device with keys that does not answer; logging out removes it.

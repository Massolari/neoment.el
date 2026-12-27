# Design

## Context

See proposal.md for the motivation. The archived designs `2026-12-26-upload-device-keys`, `2026-12-26-add-crypto-helper-skeleton` and `2026-12-26-show-and-guard-encrypted-rooms` describe what this builds on. Facts checked in the code and in the published sources of matrix-sdk-crypto 0.21.0:

**Neoment**
- `neoment-events-handle` drops known ids, records the event (tracked room: raw event in `events`; untracked: only the id) and dispatches on the type. `m.room.encrypted` goes to `neoment-events--handle-message`, which adds a placeholder, or nothing for `m.replace`, `m.annotation` and `m.reference`.
- Messages are ordered by timestamp and age when they are rendered, not by insertion. Gaps, windows and tokens work on event ids and timestamps, taken from the events table and the pages.
- Relations whose target is missing wait in `pending-events` (tracked rooms only) and are released right after their target was handled.
- `neoment-events--handle-redaction` decides by the raw event's type and content, and `neoment-events--remaining-edit` scans raw events of type `m.room.message`.
- An untracked room keeps one message and no raw events. Opening it clears that message and loads history again; closing it drops everything but the last message.
- The sync filter asks for one timeline event per room, so an edit or reaction often arrives alone.
- `neoment-client-mark-room-changed` schedules renders, so many changes in a row cost one render.
- `neoment-crypto-stop` drops pending requests without calling them back. `neoment-crypto--exited` ends them with an error, but callbacks made by `neoment-crypto--callback` ignore it, as the helper is not ready then.
- `neoment-crypto--batch-done` ignores the `room_keys` of the answer.

**The library**
- `decrypt_room_event` returns the whole event: type and content from the ciphertext, plus any other key in it (`state_key`, `redacts`), with `sender`, `event_id`, `origin_server_ts` and `unsigned` replaced by those of the wrapper. It checks that the room id inside is that of the session.
- It copies the wrapper's `m.relates_to` only when the ciphertext has none. The Matrix specification says the opposite: `m.relates_to` is in the clear, and one in the ciphertext is ignored.
- The session of a message is looked up by room id and the `session_id` in the clear part of the event. `receive_sync_changes` names stored keys by the same two values.
- With `TrustRequirement::Untrusted`, an unknown device is not an error. An event whose session belongs to another user than its sender decrypts too, with the verification level `MismatchedSender`.
- An unknown message index with a withheld notice is reported as withheld. Of the withheld codes, `m.no_olm` names no session and is not stored.
- Without the feature `automatic-room-key-forwarding`, which Neoment does not enable, a failed decryption sends no key request.

## Goals / Non-Goals

**Goals:**
- Decrypted events use the code of plaintext events, with one mark that tells them apart.
- Every state has an end: nothing says `Decrypting…` for longer than the 30 seconds of a helper request.

**Non-Goals:**
- A cache of decrypted events: a room opened again is decrypted again.
- Mentions in encrypted messages raising a notification (decision 8), and encrypted call events.
- Telling apart more failures than the user can act on.

## Decisions

### 1. The command `decrypt` and protocol version 3

Arguments: `room_id` and `event`, holding only `type`, `event_id`, `sender`, `origin_server_ts` and, of `content`, `algorithm`, `ciphertext`, `session_id`, `sender_key` and `device_id`. Emacs sends only values that are strings (a number for the timestamp), so no event of another user can make the request unencodable. Without the needed ones the event fails in Emacs as `undecryptable`.

Result: `{"event": "<JSON text of {type, content}>"}`. Everything else the ciphertext holds is dropped in the helper. The text is a string, as `body` and `response` are, so an event Emacs cannot parse fails alone: as part of the reply it would make the reply unreadable, the request would time out and the helper would be killed.

| Code | Library | Text shown | Tried again with a new key |
| --- | --- | --- | --- |
| `missing_key` | missing key, no code | `Unable to decrypt message (waiting for keys)` | yes |
| `withheld_unverified` | withheld, `m.unverified` | `Unable to decrypt message (the sender only sends keys to verified sessions)` | yes |
| `withheld` | withheld, any other code | `Unable to decrypt message (the sender withheld the key)` | yes |
| `unknown_index` | unknown message index | `Unable to decrypt message (this session got the key too late)` | yes |
| `mismatched_sender` | decrypted, level `MismatchedSender` | `Unable to decrypt message (the key belongs to another user)` | no |
| `undecryptable` | anything else, also malformed events | `Unable to decrypt message` | no |
| `bad_request`, `store_error`, `not_initialized` | as for the other commands | see decision 5 | |

- The issue asks for the session id with a missing key, the text of the withheld reason, and the sender's device. None is returned: the session id is in the event Emacs sent and is what the library looked up, the reason is free text of another user, and nothing shows the device before #355. "Unknown device" cannot happen, see Context.
- `mismatched_sender` is refused rather than shown with a warning: the server could otherwise present Alice's message as Bob's, and Neoment has no place for such a warning yet.
- Naming `VerificationState` and `UnableToDecryptReason` needs `matrix-sdk-common` as a direct dependency, pinned to the same version.
- No `unsigned` is sent, so the library's own decryption of bundled events is not used: it would bypass the checks above.

### 2. One module between the helper and the events

New `neoment-decrypt.el`. It requires `neoment-crypto` and is required by `neoment-events`, whose functions it only declares. `neoment-crypto.el` gets:

- `neoment-crypto-status`: `ready` (key store open), `starting` (starting, restarting or a question open), or `off`.
- `neoment-crypto-status-functions`, run without arguments when that changes, and when every waiting sync response was stored (`neoment-crypto--all-stored`).
- `neoment-crypto-crashed-request`, bound while these functions run for a crash: the id of the oldest unanswered request of any command, or nil when Emacs killed the helper.
- `neoment-crypto-room-keys-functions`, run by `neoment-crypto--batch-done` with a list of (ROOM-ID . SESSION-ID).
- `neoment-crypto-decrypt`: sends the command with the existing guarded callback. A timeout, `store_error` or `not_initialized` kills the helper as for the other commands.

`neoment-decrypt.el` has two layers:

1. **Requests**: a first-in first-out list of (client, room id, event, function). At most 20 are at the helper at a time, so a long history neither fills the pipe nor delays sync data. The function gets a decrypted event, a reason, or `lost`.
2. **Jobs**: the timeline events that are not decrypted yet, in the new slot `undecrypted` of `neoment-room`, event id to job (event, whether it was asked for, reason, notification). The job belongs to the room, so it goes with the room or the client.

A result only counts while its job is still in the table of a room that the client still holds (joined or previewed) and, in a tracked room, while the events table still holds the very same event. A preview handles its first page before the client holds its room; those jobs are kept and asked for when the preview is installed (`neoment-decrypt-update-room`). This one test covers a redaction, a closed or opened room, a dropped window, a left room, another account and an event that was replaced.

`neoment-decrypt-events ROOM-ID EVENTS CALLBACK` is for events outside a timeline: the event behind a quote, a pinned event, the roots of the thread list. It calls CALLBACK once with the events, decrypted where possible, together with an encrypted edit bundled in them. After a request to the helper, that happens from the command loop and only if the session is still the same: the pinned and thread lists ask the user, and an open question inside the process filter would let other requests time out, while `C-g` would lose replies. Their callers already wait for a request and already check that the answer still matters. Such events are not tried again when a key arrives: they are read anew each time, except quotes, which follow their message once it is loaded.

### 3. How a decrypted event looks to the rest of the code

It is a copy of the wrapper with `type` and `content` replaced, and `m.relates_to` of the content taken from the wrapper only. So id, sender, timestamp and `unsigned` stay those of the server. The wrapper is kept in the copy under a key that is an uninterned symbol: no JSON from the server can hold it, so the server cannot make a plaintext edit look decrypted. "From an encrypted event" is then a test on the event alone, and it survives waiting in `pending-events`.

Accepted types, by the relation in the clear:

| Relation | Accepted |
| --- | --- |
| none, `m.thread`, a reply, any other `rel_type` | `m.room.message` with a `body`, `m.sticker`, poll start |
| `m.replace` | `m.room.message` |
| `m.annotation` | `m.reaction` |
| `m.reference` | poll response and end |

Everything else is not applied: state events, `m.room.redaction` (the server never checked its permission), a nested `m.room.encrypted`, call events, types Neoment does not know. A placeholder then says `Unsupported encrypted event` and is never tried again. It is not removed: the room was already counted as active and unread because of it, and an unopened room has no older message to show. An event without a placeholder leaves no trace, so a relation never adds a message, and encrypted relations loaded for a poll cannot put messages into the timeline.

### 4. Applying the result

**A message with a placeholder** is filled in place: the same message object gets content, formatted content, type, attachment, mentions, sticker flag and poll. It keeps its id, sender, time, reactions, quote, thread, reply count, `thread-only` and position. Nothing is counted or announced a second time, and quotes and notification candidates that hold the object follow.

**An edit, reaction or poll vote** replaces the wrapper in the events table and goes through the dispatch of `neoment-events-handle`, split off as a function without the duplicate check, as history. A missing target makes it wait in `pending-events` as in plaintext.

Order of decryption, all cases:

| Situation | Result |
| --- | --- |
| Edit decrypted, target not loaded | pending, applied when the target arrives |
| Edit decrypted, target still a placeholder | remembered in the message's `edits`; when the target is decrypted, the newest remembered edit is applied |
| Two edits decrypted in the wrong order | the existing timestamp check |
| Reaction decrypted or in the clear, target a placeholder | shown on the placeholder, kept when it is filled |
| Poll vote decrypted, poll still a placeholder | kept in `pending-events` under the poll, released after it is filled. Votes in the clear do the same instead of being dropped |
| Target decrypted, relation has no key | the target is shown; the relation is applied when its key comes |

In an untracked room nothing can be pending, so a vote on an undecrypted poll is lost there until the room is opened, which loads the poll again.

**Encrypted messages take only encrypted edits.** `neoment-message` gets the slot `encrypted`: t for a message from an encrypted event, `partly` for a plaintext message that shows a decrypted edit, reaction or vote. A plaintext edit of a message with t is refused at all places that take one: the live edit, the bundled one, the quote, and `neoment-events--remaining-edit`, which today would pick it up from the raw events once the applied edit is redacted. `undecryptable` stays the flag of a placeholder and becomes nil when it is filled.

**A redaction wins.** `neoment-events--handle-redaction` removes the job of its target first, so a later result is dropped. The rest works on the stored event, wrapper or decrypted, as today, and also clears the content of the wrapper inside, so that `V` shows no ciphertext of a redacted event. A redaction that arrives before its event is released from `pending-events` right after the event was handled, which is after the job was made. An event that arrives redacted gets no job.

**Gaps, windows and tokens** see the same ids and timestamps as before. Applying happens outside of page handling, so no page is noted twice, and `neoment-room--relation-target` finds the same target, as the relation is always the wrapper's.

`neoment-room--poll-relation-event-p` also lets encrypted events through; the table in decision 3 drops what is no vote.

### 5. When something is asked, and when again

A job is made after its event was applied. It is asked for when the helper is ready and no sync response waits to be stored. The second condition gives keys that came in the same response to the helper first: `neoment-crypto-add-sync` runs before the rooms, and `neoment-crypto--all-stored` starts the waiting requests.

**New keys.** The helper answers one line after the other, in order, and Emacs handles the answers in order, each completely. So there are only two cases for an event and its key:

- key stored first: the decryption succeeds;
- decryption first: its failure was handled, and the job marked with its reason, before the answer that names the key is read. That answer finds the job.

`neoment-crypto-room-keys-functions` looks up the room and asks again for the jobs whose event has that `session_id`. There is no moment between failing and waiting.

**Keys whose answer got lost.** After a crash, the library stores the replayed response without naming its keys. So whenever the helper gets ready, every job without a final reason is asked for again, waiting ones included. The same covers quit and start, sync started again, and a helper installed later.

**A helper that goes away** (crash, given up, stopped): every request ends as `lost`, the jobs become not asked for (before any request is told), and events outside a timeline are passed on undecrypted. Requests are gathered again from the rooms when it is ready, so nothing piles up while encryption is off.

**An event that breaks the helper.** The helper works on one request at a time, so at a crash the oldest unanswered one of all commands is the cause, and when Emacs kills the helper, it is the one whose answer was fatal (timeout, `store_error`). Only when that is a decryption, its event is blamed. An event blamed twice gets `undecryptable` and is not sent again until the client is reset; an answer in between clears its count. Without this, one hostile event could end encryption with five restarts.

**Unopened rooms** keep only jobs whose message, or whose target, is the message they keep. Others are dropped when a new event comes or the room is closed.

### 6. Texts

`neoment-undecryptable-text` gets an optional reason. The text is stored in the message, as now, and set again when the reason or the status changes. In this order:

1. The job has a reason: the text of the table in decision 1. It stays while the event is tried again, so nothing flickers.
2. Helper not found: `Unable to decrypt: encryption support is not installed`, as now.
3. `ready`: `Decrypting…`. It ends with the answer, or after 30 seconds when the helper is killed.
4. `starting`: `Unable to decrypt yet: encryption is starting`. A passphrase question can stay open for hours, so this must not read `Decrypting…`.
5. `off`: `Unable to decrypt: encryption is off`.

A message restored from the cache has no job and gets 2 or `Unable to decrypt message`. Only previews show it, with their own label.

### 7. Nothing decrypted on disk or in messages

**`cache.json` holds no decrypted text.** The keys on disk are encrypted with a passphrase; a readable copy of the last message of every room next to them would undo that, and also survive in backups after the message was redacted or disappeared. The existing requirement "Secrets never shown" already forbids message content in the saved session. The price is that previews say `Encrypted message` after a restart.

A message whose `encrypted` slot is non-nil is saved as a placeholder: original id, sender, time, thread and `is_undecryptable`, and no content, attachment, mentions, reactions, poll or edit. This is one rule in `neoment-storage--message-to-json`, so a new field cannot be forgotten. An option to store the text was left out until someone asks for it. Saving the encrypted event, to decrypt it after a restart, was left out too: it needs its edits as well, or shows outdated text.

**Messages.** Results are handled inside the guard of `neoment-crypto.el`, which shows the step and the kind of error. But a decrypted event can also fail later, released from `pending-events` in a page. So the two reports of skipped events (`neoment-events--report-skip`, `neoment-sync--skip-description`) show the kind of error only when the room is encrypted or the event was. With `debug-on-error` the debugger shows data, as always.

**Desktop notifications** hand the text to the system, as the issue asks and as for any message. The README says so, and that `neoment-desktop-notifications-enabled` turns them off.

**Link previews** ask the homeserver about a URL. The rule for encrypted rooms covers this, except when the server claims that the room is not encrypted. So links of a message with `encrypted` are treated as in an encrypted room. Marking the room as encrypted instead was rejected: any member of a public room could then block sending there for good.

### 8. Notifications and previews

The trigger stays the server's count, as for all rooms: for encrypted rooms servers count every event, by `.m.rule.encrypted`.

- When the message to notify is a placeholder, the helper is ready and its job has no reason yet, the notification is stored in the job. It is sent once, when the job ends: with the decrypted text on success, else with `Encrypted message`. The latter also applies when the helper goes away or the room is closed. It is dropped by a redaction, a logout and quit. Suppression is checked again, as the user may have gone to the room meanwhile.
- `last-notified` is set when the decision is made, so the next sync does not announce the message again.
- In all other cases it is sent at once with `Encrypted message`, for example while the helper starts. A later decryption sends nothing: only the count makes notifications, never a job. The same holds for history and for old messages whose key arrives.
- **Edits, reactions and votes.** The server cannot see them, counts them, and Neoment then says `New notification`. When a complete (not limited) timeline of the room had an encrypted event of these relations and no message, nothing is sent, as for plaintext ones.
- **Mentions.** Servers cannot see them in encrypted messages, so a room set to mentions only notifies nothing, and no highlight is counted. Other clients evaluate the push rules themselves. That is a feature of its own, and needs highlight counts as well, so it is left out and the README says so.

`neoment-notify.el` cannot require the new module, so it calls it through a variable, like `neoment-notify--current-room-function`.

The preview needs no change: it reads the message, and shows the label while `undecryptable` is set.

### 9. Commands on decrypted messages

They work as on any message, with two exceptions: `e` refuses, since only a plaintext edit could be sent, and the check uses `encrypted` instead of `undecryptable`. `w` works: the user picks the room, as in other clients. `V` shows the wrapper as the server sent it, then a line `// Decrypted by Neoment, not part of the event on the server`, then type and content.

## Risks / Trade-offs

- [A withheld notice that arrives after its message changes nothing: the text stays `waiting for keys`] → Senders send it before the message. Opening the room again corrects it.
- [`mismatched_sender` depends on what the library knows of the sender's device, and can turn up only once that is known] → It is final per job, and checked again when the room is opened again.
- [The library does not detect a ciphertext that the server delivers again as another event] → Same as other clients on this library. The time and order of messages are the server's word in any room.
- [Opening a room decrypts its page again each time] → Milliseconds per event, off the main thread of Emacs.
- [Rust is verified in GitHub Actions only: no cargo on the development machine] → As in #358. `Cargo.lock` is edited by hand.

## Migration Plan

Users build the helper again; until then `The encryption helper speaks protocol 2, but Neoment needs 3` is shown and encrypted messages say that encryption is off. Key stores and `cache.json` keep their formats.

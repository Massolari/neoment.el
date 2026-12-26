# Design

## Context

See proposal.md for motivation. Facts that shape the approach, checked in the code:

- `neoment-api-send-event` (`neoment-http.el`) is the only place that builds a `/send/` request. It has six call sites. There are no raw `/send/` requests elsewhere.
- `neoment-room-encryption` is `encrypted`, `unencrypted` or nil (unknown), and never goes back from `encrypted`. `neoment-media--with-room-encryption` fetches it, shares one request between callers and treats `404 M_NOT_FOUND` as unencrypted.
- Sync, history pages, gaps, `/context` and thread pages all reach `neoment-events-handle`. Reply quotes, thread list labels and unloaded pinned messages go through `neoment-events--event-message-fields` instead.
- An encrypted event keeps `m.relates_to` in the clear in its `content`.
- A new message has a local echo and its compose buffer closes at once. An edit has no echo and keeps its buffer until the server answers.
- The `placeholder` slot of `neoment-message` already means "quote not fetched yet", so it cannot be reused.

## Goals / Non-Goals

**Goals:**
- No plaintext room event or attachment leaves Emacs for a room that is encrypted or not known to be unencrypted, including from code added later.
- Placeholders behave like messages everywhere without a special case in each reader.

**Non-Goals:**
- An API to replace or retry placeholders. Later phases only need the raw event, which `neoment-room-events` already keeps for a tracked room.
- Any way to turn the refusal off.

## Decisions

### 1. The guard is inside `neoment-api-send-event`

It calls `neoment-api-check-can-send (room-id callback)`, whose callback gets nil or a refusal string, and sends only on nil. A refusal reaches the caller's callback as `(:error STRING)`, so every existing failure path applies: a failed echo, an edit buffer editable again, a vote rolled back. With a known encryption the check answers synchronously, so an unencrypted room behaves as today.

`neoment-api-request` may still wait for a token refresh, or send the request again after a `401`. Its `:send-function` runs right before each real send, so `neoment-api-send-guard` uses it to ask again, without a fetch, whether the room is still the same joined room and unencrypted. If not, the request is dropped and the refusal goes to the callback once.

*Alternative:* the issue's `neoment-room--check-can-send`, called by each command. Rejected as the only guard because a forgotten caller would leak. The commands still have an early check, for a better experience: nothing is asked, opened or uploaded in vain.

**Every path that sends:**

| Path | Reaches the server through | Guarded |
| --- | --- | --- |
| New message, reply, thread message, attachment message | `neoment-compose-send` → `-send-echo` | yes, plus early check in `RET`/`r`/`t`/`u`/`U` and `C-c C-c` |
| Forward | `neoment-compose-send` → `-send-echo` | yes, plus early check on the picked room |
| Send again (`y`) | `neoment-compose-send-echo` | yes, plus early check |
| Edit | `neoment-compose-send` with `:replace` | yes, plus early check in `e` and `C-c C-c` |
| Sticker | `neoment-compose-send-sticker` | yes, plus early check in `S` |
| Reaction | `neoment-room-react` | yes, plus early check in `a`/`A` and on a bubble |
| Poll vote | `neoment-room--send-poll-response` | yes, plus early check |
| Poll end | `neoment-room-poll-end` | yes, plus early check |
| Upload of an attachment (`u`, `U`) | `neoment-media--upload-and-compose` | yes: `neoment-api-check-can-send` runs before `neoment-media-upload`, the guard before each real upload, and the check again before the compose buffer opens; a refused clipboard image also deletes its temporary file |
| Redaction, removing a reaction, redacting a vote | `neoment-api-redact` | exempt: never encrypted, and the way to clean up an earlier leak |
| State events (name, topic, pins, power levels, ...) and membership | `neoment-api-send-state` and others | exempt: never encrypted |
| Receipts, read markers, typing, account data, reports | their own endpoints | exempt: not room events |
| Room and profile avatar uploads | `neoment-media-upload` | exempt: used by state and profile, always public to the server |
| Token refresh or `401` resend | inside `neoment-api-request` | yes, for sends and attachment uploads: `neoment-api-send-guard` as `:send-function` checks again before each real send |

Matrix clients normally send reactions in the clear in encrypted rooms. The issue asks to refuse them: a reaction key leaks content-related information, and the rule stays simple. Phase 2 can revisit this.

### 2. The encryption fetch moves to `neoment-http.el`

`neoment-media--with-room-encryption` becomes `neoment-api-with-room-encryption`, with its table of requests in flight and `neoment-media--call-all`. `neoment-compose.el` and `neoment-room.el` already load `neoment-http.el`; `neoment-media.el` is loaded lazily. Changes in the move:

- It re-renders with `neoment-client-mark-room-changed` instead of `neoment-room-refresh`, which `neoment-http.el` cannot call. That hook also refreshes the room list.
- The table is cleared from the client reset and HTTP shutdown hooks. An answer is used only if the in-flight entry it was sent for is still in the table (compared with `eq`), which replaces the URL preview generation counter there.
- The request has a 60 second timeout, like a send, so an echo cannot stay "being sent" forever.
- A fetch that cannot be started, or is interrupted by `C-g` while it starts, counts as a failed one, so nobody waits for it forever. After a wait, a send that cannot be started reaches its callback as an error, for the same reason.
- When the room was left and joined again during the fetch, the answer is stored in the new room struct.
- The memory of failed rooms stays in `neoment-media.el` and holds only the failures of preview fetches, since it only stops automatic previews. A send always fetches again after a failure.

Answers: 200 means encrypted, `404 M_NOT_FOUND` means unencrypted, anything else is a failure and refuses with `Could not check whether the room is encrypted`. A 404 without that errcode is a failure too, since a proxy can answer it.

After the wait, the check also refuses with `You are not in this room` when `neoment-has-room` no longer gives the same room struct.

### 3. Typed text and double sends while the encryption is unknown

| Case | New message | Edit |
| --- | --- | --- |
| Known encrypted at `C-c C-c` | refused before the echo; buffer and text stay | same |
| Unknown | buffer closes, echo shows as being sent, fetch, then send with the echo's transaction id | buffer read-only as `Sending...`, fetch, then send |
| Fetch finds encrypted, or fails | echo becomes not sent, with the reason; `y` tries again, `k` puts the text in the kill ring | buffer editable again with its text, and the error shown |

No new state is needed. `y` needs a failed echo and `C-c C-c` refuses while the buffer is sending, so nothing can be sent twice during the fetch. Callbacks run oldest first, so messages typed quickly keep their order. Logout, account change and quitting drop the waiting callbacks; the existing hooks then rescue the echo texts and unlock edit buffers.

*Alternative:* keep the compose buffer open until the fetch answers. Rejected: it adds a second waiting state to new messages, and the echo already holds the text.

`y` on a failed echo in a room now known to be encrypted is refused and keeps the echo.

### 4. Early check in the commands

`neoment-room--ensure-can-post` gains the encryption test after the permission test, which covers `RET`, `r`, `e`, `t` (new thread), `S`, `u`, `U` and `y`. `neoment-room--ensure-can-react` refuses when the message has no reaction of the user; otherwise it still asks, because removing a reaction is a redaction, and `neoment-room-react` refuses an addition. The poll commands, `C-c C-c` and forwarding get the same test. They refuse only when the room is *known* to be encrypted; the unknown case is left to the async check.

Forwarding still lists encrypted rooms and refuses after the choice. Hiding them, as rooms without permission are, would leave the user wondering where the room went.

### 5. A placeholder is a normal message with `undecryptable` set

`neoment-events-event-to-message` builds it: content is the fixed text, and formatted content, mentions, msgtype and attachment are nil. Nothing is read from the event's `content` but `m.relates_to`, so a stray plaintext `body` is never shown. Because the text is the content, quotes, pinned labels, thread labels and copying work with no special case. `neoment-events--handle-message` then gives threads, reply quotes, activity, unread state, thread counts, notification candidates and dedupe.

The flag is needed by: the face, the room list and notification text, edit, forward and report commands, ignored plaintext edits, and the cache.

- **Which events get one:** all except those with a `rel_type` of `m.replace`, `m.annotation` or `m.reference` (edits, reactions, poll votes and ends, verification steps). Those apply to another event, and a line for each would be noise. They return nil but stay in `neoment-room-events`. An event with a `state_key` is ignored.
- **Edits:** a plaintext `m.replace` of a placeholder is ignored, live, bundled, and in a quote. The spec forbids it, and otherwise a server could put text on an encrypted message. An encrypted edit of any message changes nothing shown.
- **Reactions:** plaintext ones attach to the placeholder as usual.
- **Redaction:** `m.room.encrypted` joins the message types in `neoment-events--handle-redaction`, and `neoment-events--apply-redaction` clears the flag. A placeholder that arrives redacted shows the normal redaction text. A redacted event has lost its relation, so a redacted encrypted edit shows as a redacted message, as a plaintext one does today.
- **Quotes:** `neoment-events--fill-message` copies the flag in both directions, and the quote text gets the face.
- **Detached windows:** `neoment-room--relation-target` accepts `m.reference` only for poll types; it now also accepts `m.room.encrypted`, so those events follow their target when a window is dropped.
- **Untracked and cached rooms:** they keep the placeholder as last message but no raw event, as for other messages. Opening the room loads its history again. `is_undecryptable` is saved; an older cache loads as false.
- **Encrypted calls** show as placeholders too, since their type is hidden.

An `m.room.encrypted` event does not mark the room as encrypted. Any member can send one in a plain room, and the mark is permanent, so that would let them block the user from posting.

### 6. Names and indicators

- Face `neoment-undecryptable` (inherits `shadow` and `italic`). The issue wrote `neoment-undecryptable-face`, but no face here has that suffix.
- `Encryption: Encrypted | Not encrypted | Unknown` in the room info buffer, after `Guests:`. Opening the buffer fetches an unknown value, as for the neighbouring lines, and re-renders it. `neoment--room-changed` now also schedules the room info buffer of a single room, so a value learned by a later send or preview shows there too.
- ` [encrypted]` in the header line right after the name, before ` [call in progress]`.
- No room list marker. Most DMs are encrypted, so an icon on most lines would say little in a narrow window, and the preview already says `Encrypted message`.

### 7. Pantalaimon can only be a reading stopgap

Pantalaimon decrypts events on their way to the client. It leaves the `m.room.encryption` state in place, so Neoment still sees the room as encrypted and refuses to send. An option to allow it was considered: a bare "allow plaintext" option would also apply to a normal homeserver. Bypassing the guard was not asked for and weakens it, so it is left out. The README says that sending is refused behind pantalaimon as well.

Tested with pantalaimon 0.10.5 (matrix-nio 0.20.2, python-olm 3.2.15), Synapse 1.167.1 and a matrix-nio client that encrypts, all in throwaway containers:

| Item | Result |
| --- | --- |
| Password login | works |
| Live messages | decrypted |
| History pages (`/messages`) | decrypted |
| Events around a permalink (`/context`) | not decrypted: placeholders |
| Thread | live replies decrypted; root (`/event`) and replies (`/relations`) loaded on opening it not decrypted |
| Quote of a message that is not loaded (`/event`) | not decrypted |
| Media | the attachment is listed; the file downloaded from `/_matrix/client/v1/media/download` is still encrypted |
| Sending | refused, for a known and for an unknown encryption; the server saw no `m.room.message` |

The README lists these, and what was not tested as not tested.

## Risks / Trade-offs

- [The room became encrypted while Emacs was offline and the user sends before the first sync] → Accepted: the saved value says unencrypted, and any client can only know what it last synced. The state arrives with the next sync.
- [Encryption is turned on between the check and the request, for example during a token refresh] → The guard checks again right before each real send. What remains is a request already on its way when the state arrives, which no client can avoid. A file uploaded in that moment stays on the server, but no message refers to it.
- [A room state refresh (`u` in the room list) answers 200 with an empty or partial state, which would now allow plaintext] → It shows that a room is unencrypted only when it contains `m.room.create`, which every room has.
- [Every first send to an unknown room costs one more request] → The answer is saved in the cache, so it happens once per room.
- [A failing encryption endpoint blocks sending to an unencrypted room] → Refusing is the safe side; the text is kept and `y` tries again.
- [Existing tests send in rooms of unknown encryption and answer every request with success, which now reads as "encrypted"] → Their fixtures mark the room unencrypted.
- [Servers count encrypted edits and reactions as notifications, so one may arrive with no new message] → Existing behaviour: the notification says `New notification`.

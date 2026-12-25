# Design

## Context

See proposal.md for the motivation. The code today, checked against issue #313:

- `neoment-events-handle` (`neoment-events.el`) dispatches on `type` with a `pcase`. `m.poll.*` falls into `(_ nil)`. `neoment-events--handle-message` returns nil unless `content.body` is a string or the event arrived redacted. Poll starts have no `body` in stable form.
- `neoment-events-event-to-message` builds every message, live or fetched. Reply quotes are fetched with `/event` and converted by the same function. `neoment-events--event-message-fields` applies a bundled `m.replace`.
- Reactions are the model for relations. The `m.reaction` branch looks the target up with `neoment-room-get-message`, keeps it pending with `neoment-events--add-pending` (tracked rooms only), and dedupes by event id. `neoment-events--handle-redaction` finds the raw target in `neoment-room-events` (tracked rooms) and dispatches on its type. In an untracked room it searches the kept messages, as `neoment-events--remove-reaction` does.
- `neoment-events-handle` records each handled event id in `neoment-room-events` (tracked) or the recent-id ring (untracked), and skips ids it already knows. So a response that comes back from `/relations` and later from sync is handled once per room lifetime. A dedup by event id on the poll itself is still needed for the optimistic local record (see below) and for untracked rooms.
- `neoment-room-set-tracked` clears `events`, `pending-events` and the messages (except the last), and increments `history-generation`. Async loaders use that counter, or the identity of `thread-batches`, to drop stale responses (`neoment-room--thread-request-room`).
- The issue says no code calls `/relations`. In fact `neoment-api-thread-replies` (`neoment-http.el`) already calls `/v1/rooms/{r}/relations/{e}/m.thread`. Polls need a generic form of it.
- `neoment-room--message-lines` (`neoment-room.el`) builds a message as a list of `(TEXT . PROPS)` lines: quote, body, `(edited)`/`(pinned)`, URL previews, reactions, thread bubble, receipts. Reaction bubbles carry a keymap with `front-sticky`/`rear-nonsticky`, and none while `neoment-room--read-only-render` is set (previews, search). URL previews already call a lookup function during rendering that may start a fetch, so a render that starts a deferred network request has a precedent.
- `neoment-room-can-redact-p` checks only the logged-in user, and returns a refusal string (truthy) instead of nil. The end validity rule needs the same check for any member: `neoment--levels-member-level` and `neoment--level<` already provide the parts.
- Keys: `v` is `neoment-room-list-pinned` and `x` is `neoment-room-toggle-pin`, in both the mode map and the room menu. `b` and `h` (where the issue's comment moved #317 and #319) are now `neoment-room-preview-link` and `neoment-room-ignore-user`. The test `neoment-room-menu-covers-room-keys` requires every mode-map key to run the same command in the menu. The only letter free in both is `Q`. Menu-only entries (`@`, `X`, `Y`, `&`) are allowed.
- `neoment-storage` saves only each room's last message, field by field (`neoment-storage--message-to-json`).

## Goals / Non-Goals

**Goals:**
- One pure tally function. Rendering, commands, the end fallback text and tests all use it.
- The poll model can answer every spec rule (out-of-order delivery, redacting the latest vote, end validity under current power levels) without re-reading raw events, so it works the same in untracked rooms and after a cache load.
- Everything works from point with the keyboard.

**Non-Goals:**
- Creating, editing or forwarding polls. Poll history views. Per-answer voter lists.
- Using the end event's `m.poll.results` (the tally is computed locally).
- Re-checking end validity against historical power levels. The current levels are used.
- Retrying a failed relations load on a timer.

## Decisions

### Poll model: raw records, tally computed on demand

The new slot `neoment-message-poll` holds a plist:

```
(:kind disclosed|undisclosed
 :max-selections N
 :answers (("a" . "Pizza") ...)          ; poll order
 :responses ((:event-id ID :sender U :ts TS :selections LIST-or-invalid) ...)
 :ends ((:event-id ID :sender U :ts TS) ...)
 :relations nil|loading|loaded|partial|failed)   ; never saved
```

The question stays in `neoment-message-content`, so previews (`neoment-rooms.el:295`), notifications (`neoment-notify.el:192`), reply quotes and redaction need no poll awareness.

*Alternative (issue):* a `USER -> latest response` map and a single `:end`. That cannot bring back a user's previous vote when the latest is redacted. It also breaks when a newer response is handled before an older one, or when an end's validity changes with power levels. Keeping every response costs a little memory per poll. Polls are rare, and the list is bounded by the number of responses.

Selections are stored raw: the list of strings, or the symbol `invalid` when `m.selections` is not a list. Cutting and filtering need the answers, and they must happen in the tally, not at record time, because the record must stay faithful.

### `neoment-events-poll-tally (poll &optional end-valid-p user-id)`

The function is pure. END-VALID-P is called with an end's sender and says whether it counts (nil means every end counts). USER-ID defaults to `(neoment-user-id)`. It returns `(:closed BOOL :end-ts TS :voters N :counts ((ID . N) ...) :own IDS :winners IDS :visible BOOL)`. `:counts` is present only when `:visible`. Steps:
1. Valid ends sorted by `ts`, then by event id. The first one closes the poll.
2. Drop responses with `ts` > end ts when closed (an equal ts counts).
3. Per sender, take the greatest `(ts, event-id)`.
4. Normalise: `invalid` or a non-list → spoiled. Otherwise take the first `max_selections` entries, drop non-strings, unknown ids and repeats, and treat an empty result as spoiled.
5. Count the non-spoiled votes. Winners are the answers at the maximum count when closed and voters > 0.

The room-aware wrapper `neoment-room--poll-tally (room message)` passes END-VALID-P as: sender equals the poll's sender, or `neoment-room-member-may-redact-p room sender poll-sender`. That is a new function in `neoment-client.el` that mirrors `neoment-room-can-redact-p` for any user. Unknown levels allow it, creators always may, and otherwise the user needs the `m.room.redaction` event level and, for another user's event, `redact`. It returns a plain boolean.

Cutting to `max_selections` happens before unknown ids are dropped. The spec text truncates the array first. The issue lists both rules without an order. This is recorded in the matrix-events delta.

### Poll starts go through the message path

`neoment-events-event-to-message` recognises the two start types. With a parsed poll, it sets content to the question, formatted content to nil and `poll` to the parsed plist. Otherwise it uses the text fallback as `body`. `neoment-events--handle-message` accepts a poll start when the converted message has content or the event arrived redacted. Activity, unread, notification candidates, the thread count, echo removal and reply resolution then come for free. A poll start with `rel_type: m.replace` is dropped before conversion. The edit branch refuses targets with a `poll`. `--event-message-fields` skips the bundled replacement for poll starts. `neoment-events--apply-redaction` sets `poll` to nil.

The parser `neoment-events--poll-from-content (content)` returns the plist or nil. A helper `neoment-events--poll-text (value)` reads either an `m.text` list or an `org.matrix.msc1767.text` string. It also reads the unstable `question` object, which holds `org.matrix.msc1767.text`.

*Alternative:* a separate `m.poll.start` branch that builds the message itself. That would duplicate the 50 lines of the generic message branch, which is what the issue's "follows the existing message rules" needs.

### Responses and ends

A single branch `(or "m.poll.response" "org.matrix.msc3381.poll.response" "m.poll.end" "org.matrix.msc3381.poll.end")` calls `neoment-events--handle-poll-relation`. It does the following:
- It requires `rel_type: m.reference` and a valid `event_id`.
- If the target is unknown, it uses `neoment-events--add-pending`, which already drops the event in untracked rooms.
- It drops the event when the target has no poll (including a redacted poll).
- It appends a record unless that event id is already listed. A record made locally (a vote being sent, or a vote or end the server accepted before its copy synced) carries `:local t` and the local clock's `ts`. A local record is never recorded over a listed id, so it never replaces a server `ts`. A server copy replaces a local record listed under its event id, or under the copy's `unsigned.transaction_id`, which drops the flag. A server record listed already is kept.
- It returns t only when the poll changed.

### Redaction

`neoment-events--handle-redaction` gets the following changes:
- The poll start types join the `("m.room.message" "m.sticker")` member list, so the start is redacted as a message.
- A new branch handles a raw target of a response or end type. It finds the poll by the target's `m.relates_to.event_id` and removes the record by id.
- In the untracked fallback, before the "maybe a reaction" search, it searches kept messages' poll records with `neoment-events--remove-poll-record (message id)`.

### Loading relations

`neoment-api-relations (room-id event-id rel-type from callback)` calls `GET /_matrix/client/v1/rooms/{r}/relations/{e}/{rel-type}` with `limit=50` and `from`. `neoment-api-thread-replies` is left as it is: its `dir=b` and its page size are thread-specific, so sharing the function would add nothing.

`neoment-room--message-lines` calls `neoment-room--ensure-poll-relations (room message)` when all of these hold: the message has a poll, the render is not read-only, the room is tracked, and `:relations` is nil. That function sets `:relations` to `loading` and starts the loop with `neoment--defer`, so no request is sent while the buffer is being built. The loop captures the client, the room's `history-generation` and the message object. For each page it checks that the client is unchanged, the room is still tracked, the generation is unchanged and `(neoment-room-get-message room id)` is still `eq` to the message. If any check fails, it stops silently. Otherwise it filters `chunk` to the four poll relation types, applies them with `neoment-events-handle-multiple room events t`, and follows a non-empty `next_batch` up to `neoment-room--poll-relations-max-pages` (20). At the end it sets `loaded`, `partial` (cap reached) or `failed` (any error, the partial records kept), and calls `neoment-room-refresh`.

Filtering matters. A relations page can hold any event that references the poll, and an `m.room.message` would otherwise be inserted into the timeline outside any loaded segment.

Detached windows tell live events from window events by id (`neoment-room--live-ids`). When the poll belongs to the detached window, the events a relations page handles for the first time are added to the window's ids (`neoment-room--apply-poll-relations`). Otherwise a later window page holding one of them would count it as live and join the window to the live timeline too early. Events already known from sync stay live. `neoment-room--relation-target` returns the poll of a poll response or end (an `m.reference` of one of the four types), as it does for reactions, edits and redactions. So dropping a window removes the window's own responses with its poll and keeps responses from outside the window pending on the poll, and showing the window again records them again.

Thread-only poll messages (from a thread buffer) load the same way. A poll in an untracked room is never rendered in a writable buffer, so it never loads.

### Rendering

The poll block is built by `neoment-room--poll-lines (room message props)`. It returns answer lines and the status line, which are appended after the `(edited)`/`(pinned)` markers. URL previews are computed from the question lines only, before the block is appended, and are inserted after it. Then come reactions, the thread bubble and receipts. The question gets the `poll` icon (`neoment-config.el`: Nerd Font `nf-md-poll` U+F0128, plain `▥`) through the header line's first body line.

Answer lines: `"  " MARKER " " TEXT`. TEXT is padded with `string-pad`/`string-width` to the widest answer, capped at 40 columns with `truncate-string-to-width` and `…` when results are shown. Then, when visible, comes `"  " BAR " " N " (" P "%)"` as a decoration. Faces: `neoment-poll-selected` (bold) on own answers, `neoment-poll-winner` (inherits `success`, bold) on winners, `neoment-poll-bar` (shadow) on the bar, and `neoment-poll-status` (inherits `neoment-comment`) on the status line. The keymap and `neoment-poll-answer` cover the line text, not the newline, exactly as on reaction bubbles.

Rounding: bar cells and percentages use half-up integer arithmetic (`(/ (+ (* 2 k n) d) (* 2 d))`), because `round` rounds half to even. The call-events change used the same approach.

### Commands and keys

- `neoment-room-poll-vote` is bound to `Q` and to `RET` in `neoment-room-poll-answer-map`. It reads `neoment-poll-answer` at point. If the property is present, it toggles that answer. Otherwise it reads the choice with `completing-read` (single choice) or `completing-read-multiple` (multiple choice). Labels are `N. TEXT`, so they stay unique when texts repeat. Before sending, it records the vote at once as a local record under the request's transaction id, with a `ts` later than the user's other responses, and refreshes. So the keyboard user sees the choice at once, and a second toggle before the answer builds on the first. On `:ok ID` the record takes the event id (`neoment-events-confirm-poll-record`), or is dropped when the server copy is listed already. On failure it is removed and the buffers refresh. The server copy replaces the local record, see Responses and ends.
- `neoment-room-poll-end` is a menu-only entry, `M-q` "End poll". It is inapt unless `neoment-room--may-end-poll-p`. It confirms with `y-or-n-p`, then sends. On `:ok ID` it records a local end, which the synced copy replaces. The fallback text comes from the tally's winners.
- **Key deviation:** the issue asked for `v` (vote) and the menu `x` (end). Both are taken by the pinned messages feature, and `b`/`h` from the issue comment are taken too. Moving `v` away from pinned messages would break a documented binding (`message-actions` "Room mode message keys" lists `v`). `Q` is the only letter free in both the mode map and the menu. `M-q` keeps the poll commands on one letter.
- Responses are sent with the stable type `m.poll.response` even for an unstable poll, as the issue asks. Current Element and FluffyChat read both.
- Edit and forward get a `neoment-message-poll` guard next to the existing sticker and location guards.

### Storage

`poll` is written as `{kind, max_selections, answers: [{id, text}], responses: [{event_id, sender, ts, selections}], ends: [{event_id, sender, ts}]}`, with `selections` null for `invalid`, or `:null` for no poll. Reading validates each part and gives nil on anything malformed. `:relations` is not written, so a loaded poll fetches again the first time it is shown. Local records are not written either: their `ts` is the local clock's, and a vote still being sent has only a transaction id. The relations load brings them back from the server.

### Point on answer lines

An answer line changes length when the results change: counts gain digits, and an undisclosed poll that ends gains padding and bars. Point is kept across renders by an offset into its message, so on an answer line `neoment-room--position-anchor` records `(poll-answer ANSWER-ID . COLUMN)` instead, as it does for link preview blocks. `neoment-room--anchor-position` puts point back at that column of the same answer's line, limited to its end.

## Risks / Trade-offs

- [Rendering triggers a request] → It is deferred and guarded by the `loading` state, so each poll message sends one request per load, as URL previews do.
- [Large polls] → 20 pages of 50 cover 1000 responses. Beyond that the notice says results may be incomplete.
- [End validity uses current power levels] → A moderator demoted after ending a poll makes the poll open again in Neoment. This is rare, and it matches how other clients behave without state resolution at the event.
- [Optimistic record uses the local clock] → The server `ts` replaces it when the event syncs. A new vote's local `ts` is later than the user's recorded responses, so a server clock ahead of the local one does not hide it. Until the sync, a very skewed clock could order the user's own votes wrongly against votes from their other devices.
- [Votes of ignored users count] → Reactions hide ignored users, but hiding votes would make the totals wrong. The tally counts everyone. Only the answers' voter lists (out of scope) would hide them.
- [`Q` and `M-q` are not mnemonic for "vote"] → Both are listed in the menu and in the README. Users can rebind them, since both are named commands.

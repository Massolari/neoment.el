# Design

## Context

- `neoment-events--handle-receipt` (`neoment-events.el` ~1257) walks every `m.receipt` content triple (event → type → user) but keeps only the current user's main receipt in the `read-receipt` slot of `neoment-room` (`neoment-client.el` ~84). Unread computation (`neoment-room-unread-p`, `neoment-notify.el`) reads that slot only.
- The handler's return value says whether the room changed. `neoment--after-sync` (`neoment.el` ~59) re-renders the buffers of changed rooms and the rooms list.
- `neoment-room-render` (`neoment-room.el` ~793) builds lines per visible message from `neoment-room--message-lines`; reaction and thread bubbles are extra `(TEXT . PROPS)` lines carrying `neoment-message`, so `neoment-room-message-at-point` works on them. `neoment-room--unread-anchor` already places the fully read marker on "the last shown message at or before a timestamp" — the same rule receipts need.
- `neoment-room-event-timestamp` finds the timestamp of any loaded event (raw events table, which holds edits and reactions; pending events; messages; remembered ids of untracked rooms).
- Reading: `neoment-room-mark-read` sends `:read` via `/read_markers` only for room buffers; thread buffers send nothing. `neoment-rooms.el` `r` sends `:read-private`. `/read_markers` takes no `thread_id`.
- Storage: `cache.json` keeps only the newest message per room but keeps the sync token, so the next sync after a restart is incremental. Incremental syncs only carry *changed* receipts.

## Goals / Non-Goals

**Goals:**
- One small data structure for every member receipt, filled by the existing handler, with the own `read-receipt` path untouched.
- Placement computed at render time from the current messages, so receipts on events loaded later (backfill) appear without extra bookkeeping.
- Everything reachable from point with the keyboard.

**Non-Goals:**
- Per-member avatars or initials, faces per member, or hover popups for receipt lines.
- Making the rooms list `r` thread-aware; `r` stays private.
- Using threaded receipts for the current user's own unread state of threads (there is none today).
- Showing receipts in the rooms list.

## Decisions

### Data: one `receipts` slot, thread → user → plist

Add `(receipts (make-hash-table :test 'equal))` to `neoment-room`: thread key (`"main"` or the root id) → hash of user id → `(:event-id ID :ts TS :event-ts ETS)`. The current user's entries are kept too (filtered out at display) because the thread-receipt sender needs to know whether the user's thread receipt is already on the newest reply.

The per-receipt plist reuses `neoment-events--receipt`, which already records `:event-ts` when the event is loaded (or kept from the stored receipt on the same event). The recorded `:event-ts` lets a receipt be placed even after its event is unloaded (e.g. the room was untracked and re-opened).

Alternative considered: one flat hash keyed by `(user . thread)`. Rejected: rendering needs all receipts of one thread, which the nested table gives directly.

### Handler: extend the existing loop, do not replace it

In the same triple walk of `neoment-events--handle-receipt`, for receipt types `m.read` and `m.read.private` only, also merge into `receipts`: replace the user's entry for that thread when the new `ts` is greater, or when either `ts` is missing (spec "Member receipts move forward only"). The existing own-receipt branch is left byte-for-byte as is, so the "Read receipts" scenarios and unread computation are unchanged.

Return value: the handler returns non-nil when the own receipt changed (as today) **or** when a member receipt changed in a tracked room. Untracked rooms have no buffer to re-render, so they do not report a change just for member receipts (avoids extra rooms-list refreshes on busy rooms).

### Placement at render time

New `neoment-room--receipt-placement (room messages thread-key)` returns a hash message → list of `(USER . PLIST)`, excluding the current user:

1. Index the visible messages by effective id only. After an edit, `neoment-message-id` is the edit event's id (`neoment-events--apply-edit`), so indexing it would put a receipt on the edit under the edited (older) message; an edit id instead falls through to timestamp placement, using the edit's own timestamp.
2. For each receipt of the thread: exact match → that message. Otherwise take the `:event-ts` recorded with the receipt, else the timestamp from one id → timestamp table built lazily, at most once per call, by `neoment-room--event-timestamps` (messages under their effective id, edit ids with the edit-data `:timestamp`, pending events, raw events — raw events win), else the remembered event ids of an untracked room. When known and not older than the first visible message, binary-search a vector of visible message timestamps for the last one `<=` it (same rule as `neoment-room--unread-anchor`). Unknown or older than the first message → not placed. `neoment-room-event-timestamp` is not called per receipt: it scans the pending events and copies the message table on each miss, which costs about 100 ms per render with hundreds of messages and thousands of receipts. For the same reason it returns the edit-data `:timestamp` when it finds a message by its edit id, so the `:event-ts` recorded for a receipt on an edit in a cached or untracked room is the edit's time.

Cost is O(M + E + R log M) per render (E: known events, only when a receipt needs the table); no per-message state is stored, so backfill, edits and redactions need no invalidation. The thread key is `"main"` for the room buffer and the root id for a thread buffer (spec "Thread receipts in buffers"). A thread buffer therefore shows only threaded receipts for its root; an unthreaded receipt (no `thread_id`, e.g. from a client without thread support) is a main receipt and is shown in the room buffer only, even when its event is a thread reply. The room buffer hides thread replies, so a main receipt on a reply event naturally falls back to the nearest earlier main-timeline message by timestamp.

Alternative considered: storing the anchor message on the receipt when it arrives. Rejected: wrong after backfill and needs invalidation on every message change.

### Rendering

`neoment-room--message-lines` gets the placed readers for the message and, when `neoment-show-read-receipts` is non-nil and there are readers, appends one line after the thread bubble: `Read by A, B, C +N` in `neoment-comment`, right-aligned with a leading `(space :align-to (- right W))` display spec, with `neoment-decoration t` and the message's props (so copy skips it, `n`/`p` skip it as it is not a header, and `W` works on it). Names come from `neoment-display-name`, newest receipt first, at most 3 (`defconst neoment-room--receipt-names-max 3`). The placement hash is computed once in `neoment-room-render` and passed down.

### Who-read command

`neoment-room-show-read-receipts` (`W`, and `("W" "Who read" ...)` in the Message column of `neoment-room-menu`): uses the same placement, then collects readers placed on the message at point or on any later visible message (a receipt implies everything before it was read). It lists them, newest first, as `Name (@id)  YYYY-MM-DD HH:MM` (`neoment-room-time-zone`) in `*neoment-read-receipts*` (`special-mode`, shown with `display-buffer-at-bottom`, `q` quits), or says `Nobody else has read this message yet`. A buffer rather than the echo area so long lists stay readable and point can move through them. The receipt time is the time of the member's latest receipt, which is the only time the protocol provides.

### Options (`neoment-config.el`)

- `neoment-show-read-receipts` (boolean, `t`): display only; tracking and `W` are unaffected.
- `neoment-read-receipt-type` (`(choice (const public) (const private))`, `public`): used by `neoment-room-mark-read`, `neoment-room-set-read-marker` and thread receipts through a helper `neoment-room--read-receipt-key` returning `:read` / `:read-private` (and the type string `m.read` / `m.read.private` for the receipt endpoint). Default `public` keeps today's room behaviour. The rooms list `r` stays `:read-private`: it marks a room read without the user having seen it, which is why it is private today.

### Threaded receipts

New `neoment-api-send-receipt (room-id type event-id thread-id &optional callback)` in `neoment-http.el`: `POST /rooms/<r>/receipt/<type>/<event>` with `{"thread_id": thread-id}`. It first stores the own receipt locally in `receipts` (thread key = root) so re-renders do not resend.

`neoment-room-mark-thread-read` sends it for the newest visible reply of the thread (the root is removed by id, not assumed to be first, since it may not be loaded; it belongs to the main timeline) when the user's stored thread receipt is not already on it and the newest reply's timestamp is later than that receipt's `ts` (or either is unknown). The timestamp check keeps a receipt moved back with `m` in place: every reply present then is older than the receipt, so neither the server's echo of it nor a member receipt re-render advances it; a reply that arrives later has a later timestamp and is marked. It is called from `neoment-room-render-buffer` in the branch that today skips thread buffers (selected window, not `neoment-room--skip-mark-read`), and from `neoment-room--on-window-change` for thread buffers. Errors are reported with `neoment-notify--error` and not retried until a newer reply arrives, like `mark-read`. It never touches `read-receipt`, `fully_read` or `unread`.

### Thread-aware `m`

Today `neoment-room-set-read-marker` (`neoment-room.el` ~1712) always calls `neoment-api-set-read-markers` with `:read` and `:fully-read`, so in a thread buffer it moves the user's main receipt and `fully_read` onto a thread reply. With other members' receipts shown this is visibly wrong. In a thread buffer (`neoment--thread-root` non-nil) it instead calls `neoment-api-send-receipt` with the type from `neoment-read-receipt-type` and `thread_id` = the root for the effective id of the reply at point, then re-renders with `neoment-room--skip-mark-read` bound as today. Because `neoment-api-send-receipt` stores the own thread receipt locally first, with the time it was sent as `ts`, and the server's echo carries a `ts` from that time too, the automatic thread marking does not override it until a reply sent after it arrives. On the root (a main-timeline event, which the receipt endpoint rejects with a non-main `thread_id`) it sends nothing and says so. Room buffers keep the existing `/read_markers` path.

### Persistence: persist in `cache.json`

Decision: **persist** member receipts with the room. Rebuilding from the next sync does not work: the sync token is persisted, and an incremental sync only carries receipts that changed, so after a restart members who have not read anything new would never be shown again until a full re-sync (clear cache). `neoment-storage--room-to-json` writes `receipts` as `{thread: {user: {event_id, ts, event_ts}}}` (null for unknown numbers), leaving out the own receipts stored locally when sent (`:is-local`) that the server has not echoed yet, so a restored cache never holds an unconfirmed receipt without its flag; `--room-from-json` loads it, skipping entries without a string `event_id` and accepting a missing key (older caches). JSON object keys come back as symbols and are converted with `symbol-name`, like `members`.

## Risks / Trade-offs

- [Large rooms carry thousands of receipts, growing memory and `cache.json`] → One small plist per user per thread; the initial full sync already delivers them. Acceptable for now; a cap per room can be added later without spec changes to display.
- [More re-renders: every receipt change in an open room re-renders its buffers] → Re-renders are already scheduled/coalesced by `neoment-ui-schedule`; untracked rooms do not trigger them.
- [Lazy-loaded members show as raw user ids in the line] → Opening a room already fetches members; the line updates on the next render.
- [A member's latest receipt time is shown as "when they read" an older message] → Documented in the README: it is the time of their latest receipt at or after the message.
- [Thread receipt sent while the reply is still off-screen in the thread window] → Same simplification as the room buffer's automatic read marking, which marks the whole room read when shown.

## Migration Plan

No migration: caches without `receipts` load with an empty table and fill from the next receipts received. Rollback: an older version reads rooms key by key, so it ignores the extra `receipts` key.

# Design

## Context

See proposal.md for the motivation and specs/ for the required behavior. Relevant existing code:

- Room state lives in slots of `neoment-room` (`neoment-client.el`). Simple state events go through `neoment-events--set-room-state` (skips history and non-`""` state keys, returns non-nil on change); name/topic/avatar/tombstone have their own branch in `neoment-events-handle` that also adds a state message via `neoment-events--add-state-message`, which adds nothing inside a state block (`neoment-events--state-block`).
- State messages are `neoment-message` structs with `:is-state t` and the text as content. `neoment-room--message-lines` builds each message's lines, adds ` (edited)` as a `neoment-decoration` at the end of the last line, and gives the tombstone notice a text-property keymap (`neoment-room-upgrade-map`) so `RET` there differs from `RET` = compose. Read-only renders (previews) bind `neoment-room--read-only-render`.
- Jumping: `neoment-room--goto-message` (push mark, move, says `Found replied message`) and `neoment-room--load-and-find` (one history page per `y-or-n-p`), used by `R`.
- Event fetch: `GET /rooms/{roomId}/event/{eventId}` in `neoment-events--fetch-reply`; `neoment-events--event-message-fields` turns a fetched event into a message; `neoment-events--definite-error-p` tells 403/404 from transient errors.
- State send: `neoment-api-send-state`; state read: `neoment-api-request 'get (neoment-api-room-path room-id "state" TYPE "")` as in `neoment-moderation--fetch-state-choice`. Permission: `neoment-moderation--state-check` + `neoment-moderation--allowed-p`; errors: `neoment-moderation--report-error`; joined check: `neoment-moderation--ensure-joined`. Ordered completion: `neoment-moderation--choice-table`.
- `neoment-json-encode` encodes `nil` as `{}`, so an empty JSON array must be the vector `[]`.
- The cache (`neoment-storage.el`) keeps per-room state fields (power levels, predecessor, ...) and only the last message.

## Goals / Non-Goals

**Goals:**
- Reuse the existing state, notice, keymap, jump, fetch, permission and error helpers; add only small pure helpers for the pin list.
- Keep pin data out of the render hot path beyond a `member` test per message.

**Non-Goals:**
- Showing a message outside the loaded contiguous timeline (Neoment has no timeline gaps).
- A dedicated pinned-messages buffer.

## Decisions

### Data storage
- New slot `pinned-events` on `neoment-room`: a list of event id strings in server order (oldest pin first), `nil` = none. Saved as `pinned_events` (a vector, so empty saves as `[]`); missing or invalid loads as `nil`. No separate "unknown" state: an older cache shows no indicators until the next sync change, list or toggle, which both fetch the state. Alternative considered: an `:unknown` marker fetched on open like power levels. Rejected as extra machinery for a one-time cache upgrade.
- New in-memory slot `pinned-id` on `neoment-message`: the event id a pin notice refers to, set only when the diff is exactly one id. Not cached (only the last message is cached, and opening a room reloads history, whose events carry `prev_content`). Alternative: recompute the diff at render time from the raw event in `neoment-room-events`. Rejected because the live fallback (stored list when `prev_content` is missing) is gone by render time, and untracked rooms keep no raw events.

### Pure helpers (`neoment-events.el`, unit-tested)
- `neoment-events-pinned-from-content (content)`: `pinned` → strings only, order kept, repeats dropped; non-list → `nil`.
- `neoment-events-pinned-diff (old new)`: `(ADDED . REMOVED)` lists.
- `neoment-events-toggle-pinned (pinned id &optional alias)`: when `id` or `alias` (another id of the same message) is present, removes every one present, else appends `id`; returns the new list.
- `neoment-events-pinned-content (pinned)`: `((pinned . ,(vconcat pinned)))`.

### Event handling
A new `"m.room.pinned_events"` branch in `neoment-events-handle`: compute the old list (`prev_content.pinned` if `prev_content` is present; else the stored list when not history; else `nil`), then set the slot via `neoment-events--set-room-state` (which already ignores history and other state keys), then add the notice with `neoment-events--add-state-message` (a no-op in state blocks) and set `pinned-id` on it. Return `t` so the buffer re-renders. The text helper lives next to `neoment-events--room-state-text`.

### Rendering
In `neoment-room--message-lines`, after ` (edited)`, append ` (pinned)` with the same face and `neoment-decoration` property when the message's `id` or effective id is in the room's list. For a state message with a `pinned-id`, when not `neoment-room--read-only-render`, add `neoment-pinned-id` and `keymap neoment-room-pin-notice-map` to its body lines only (`RET` → `neoment-room-goto-pinned-at-point`), mirroring the tombstone notice. They are kept out of the properties `neoment-room--join-lines` applies to the notice's reaction, thread and receipt lines, so its reaction bubbles keep `neoment-room-reaction-map`. Text, not a new icon: matches ` (edited)`, needs no font, and is searchable.

### Keybindings
`x` → `neoment-room-toggle-pin`, `v` → `neoment-room-list-pinned`. Both are free in `neoment-room-mode-map` and in every group of `neoment-room-menu` (the menu-only keys `c`, `E`, `T`, `J`, `H`, `G`, `S`, `!`, `X`, `#`, `@` were avoided). Menu: `x` "Pin or unpin" in Message with `:inapt-if-not neoment-room--may-pin-p` (built on `neoment-room--menu-allows-p` and `neoment-room-can-send-state-p`), `v` "Pinned messages" in Navigate.

### Fetching the pin state
`neoment-room--fetch-pinned (room-id callback)`: `GET .../state/m.room.pinned_events/`; on success or 404 it records the parsed list on the room (marking the room changed when it differs) and calls back with the list; other errors call back with the error. Both commands use it, so they work on the server's current list: the toggle never drops a pin added meanwhile by another client, and the list works with an older cache.

### List and jump
`neoment-room-list-pinned`: ensure joined, fetch the state, then for each pinned id not found by `neoment-room-get-message` fetch `/event/` in parallel (count down, then prompt once). Fetched events become messages with `neoment-events--event-message-fields` but are not added to the room. When any pinned event is not loaded, `Loading pinned messages...` is shown first; the completion prompt replaces it. A 403/404 marks the entry unavailable; a transient error too (labelled the same; the user can run the command again). Candidates are `TIME  SENDER: FIRST-LINE` (TIME from `neoment-room--pinned-time`: `%Y-%m-%d %H:%M` in `neoment-room-time-zone`, also used for the date in the load question; the sender from `neoment-display-name`; the first line of `neoment-room--body-text`, cut to 80 columns with `truncate-string-to-width` and `…`), a ` (N)` suffix when two labels collide, in reverse list order through `neoment-moderation--choice-table`. `RET` on a pin notice shows the same loading message when its message is not loaded; the jump's outcome (found, question, unavailable, not found) replaces it.

`neoment-room--goto-pinned (room-id id message)`, shared by the list and the notice:
1. Unavailable → `The pinned message is not available`.
2. `thread-root-id` set: a reply is newer than its root and the timeline has no gaps, so the reply is loaded once the root is.
   - Root loaded → `neoment-room-open-thread-buffer`, then `neoment-room--goto-message` there (rendering a new thread buffer first); not shown → `The pinned message was not found in its thread`.
   - Root not loaded → fetch the root (`neoment-room--fetch-pinned-event`; unavailable → `The thread of the pinned message is not available`), make the room buffer current as in step 3, then the same single question as step 4 naming the root's date (`The thread of the pinned message (DATE) is older than the loaded messages. Load messages until it is reached?`) and `neoment-room--load-and-find` bounded by the root's timestamp, with a FOUND function that opens the thread on the reply once the root is loaded.
3. Otherwise make the room buffer current, try `neoment-room--goto-message`. `neoment-room--show-room-buffer` takes a callback: it runs at once when the room buffer exists, and after the first history page when the buffer has to be opened (from a thread buffer whose room buffer was killed). `neoment-room-open` and `neoment-room-load-more` gained an optional callback for this, run after the re-render (or when there is no more history; not on a failed load, whose error is shown). So the search never runs on the `Loading...` buffer, and no second history request starts with the same token.
4. Not shown → when the message's timestamp is within the loaded messages, `The pinned message was not found in the room timeline`; otherwise one `y-or-n-p` naming the message date, then `neoment-room--load-and-find` with the target timestamp: it loads pages without asking while the oldest loaded message is newer than the target, and stops with the spec's messages otherwise.

`neoment-room--goto-message` and `neoment-room--load-and-find` gain an optional WHAT argument (default `"replied message"`) used in their messages, and `load-and-find` an optional TARGET-TS that switches from asking per page to the timestamp bound and an optional FOUND function that replaces `neoment-room--goto-message` as the per-page check. `R` behavior and messages do not change. Alternative: `GET /context` and render the event alone in a side buffer. Rejected: a second message renderer outside the room buffer, and the user still could not reply or react there.

### Toggle
`neoment-room-toggle-pin`: ensure room buffer, message at point, refuse state messages (`Only messages can be pinned`) and placeholders (`This message is not loaded yet`), ensure joined, `neoment-moderation--state-check room "m.room.pinned_events" "pin messages"`, fetch the state, toggle with `neoment-events-toggle-pinned pinned EFFECTIVE-ID ID`: the indicator matches both the original id (`neoment-message-effective-id`) and the edit's (`neoment-message-id`), so when either is present every one present is removed, otherwise the original id is appended. Pinning a redacted message is refused after the fetch (`Redacted messages cannot be pinned`); unpinning one is allowed, so a pin on a message redacted later can still be removed. Then `neoment-api-send-state` with `neoment-events-pinned-content`, then `Message pinned` / `Message unpinned` or `neoment-moderation--report-error err "pin messages" nil room-id`. No confirmation: a toggle is undone by pressing `x` again. The local list is not changed optimistically; the sync echo updates it and re-renders.

## Risks / Trade-offs

- [Loading history to an old pin can take many requests] → Bounded by the pinned message's timestamp and stopped when the buffer is killed; progress is shown per page; the user confirmed once with the date in the prompt.
- [N parallel `/event/` requests for a long pin list] → Pin lists are short in practice; only unloaded ids are fetched.
- [Two clients toggling at once can still race between GET and PUT] → Window is one round trip; same as other clients.
- [Older caches show no indicators until the state is fetched or changes] → Accepted; documented in the session-management delta.
- [A pinned event that can't be fetched can't be unpinned from point] → Out of scope; noted in the proposal.

## Migration Plan

No migration: the new cache key is optional and older caches load with no pins.

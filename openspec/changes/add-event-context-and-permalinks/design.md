# Design

## Context

See proposal.md for the motivation. The code has moved on since issue #321 was written. This design follows the current code:

- **Gaps already exist.** `neoment-gap.el` records `limited` sync gaps on the room (`neoment-room-gaps`, `neoment-room-timeline-end`), fills them with `dir=b` pages and shows a "Messages are missing here" line. So the live timeline is not assumed to be contiguous any more. The issue's "Out of scope: recording limited sync gaps" is already done in another way.
- **Go to event already exists in four places, all paging back from the live end:**
  - `R`: `neoment-room-goto-replied` uses `neoment-room--load-and-find`, which asks a question for each page.
  - Pinned messages: `neoment-room--goto-pinned` and `neoment-room--goto-pinned-reply` use `neoment-room--offer-load-to-pinned`, which asks once and then calls `load-and-find` with a target timestamp.
  - Search: `neoment-search-goto` calls `neoment-room--goto-pinned` with `what` = "message".
  - Jump to date: `neoment-room--load-until-event` pages back with `limit=100` and does not ask. The spec says "Until event context loading (#321) is available".

  All four start with `neoment-room--show-room-buffer`, which opens or selects the room buffer and waits for its first page.
- **Thread history is implemented** (change `add-thread-list-and-history`: tasks are done but the change is not archived). A thread buffer fetches its own root and pages its replies with `/relations`. Messages loaded only for a thread are `thread-only`. The room buffer hides them, and they are not counted as room history.
- **History pages already keep the current state.** `neoment-events-handle-history-page` applies `state` as a state block and then the chunk with `is-history` t. With `is-history`, `neoment-events-handle` never changes the name, topic, avatar, tombstone, power levels, join rules, pins and so on. Member names go through `neoment-room-history-may-set-member-name-p`.
- **One room buffer per room.** `neoment-room-open` reuses `neoment-room--find-buffer`. Thread buffers are separate, and preview buffers use their own room struct.
- **Storage does not save the timeline.** `neoment-storage.el` keeps only the last message of each room and never `prev-batch`. Saved sessions have nothing to migrate.
- **Dedup is by the raw events table.** `neoment-events-known-p` checks `neoment-room-events` (tracked rooms). Relation events whose target is missing move to `pending-events` (`neoment-events--add-pending`).
- **Keys.** `>` is not bound in `neoment-room-mode-map`, but its parent `special-mode-map` binds it to `end-of-buffer`. `G` is free in the mode map, but `neoment-room-menu` already uses it for "Set guest access" (spec `message-actions`). Transient keys must be unique, and the menu docstring says the commands are "under their usual keys". Every lowercase letter and every uppercase letter except `Q` is already used by the menu. `.` is free in both the mode map and `special-mode-map`.

## Goals / Non-Goals

**Goals:**
- Reach any event in one request and page from there in both directions, keyboard only.
- One code path, `neoment-room-goto-event` plus an internal variant, for `R`, pins, search, jump to date and permalinks.
- Keep the live timeline, gaps, sync, unread and read state exactly as they are while a window is shown.

**Non-Goals:**
- Several windows at once, or windows in preview buffers.
- Saving windows across sessions.
- Changing how gaps are recorded or filled.

## Decisions

### D1. At most one detached segment per room, on the room struct

The issue proposes a `live-segment` struct plus a list of detached segments, a buffer-local `neoment-room--segment`, and "drop when no buffer shows it". With one room buffer per room, and thread buffers that always show threads, a room never needs more than one window. So:

```elisp
(cl-defstruct (neoment-segment (:constructor neoment-segment--create) (:copier nil))
  (ids (make-hash-table :test 'equal)) ; timeline event ids of the window
  back-token      ; dir=b token, or `end'
  forward-token   ; dir=f token
  anchor          ; event id the window was opened at
  origin          ; message id point was on in the live view (for the mark on return)
  loading)        ; `back', `forward' or nil
```

There is one new `neoment-room` slot, `detached` (nil or a segment). It is in memory only and cleared by `neoment-room--set-tracked`. The room buffer shows the window exactly when `detached` is non-nil. Nothing is buffer-local.

**The live timeline needs no id set.** When there is no window, the live view shows every message, as today. When there is a window, only the window is rendered. So "live" can simply mean "not only in the window". `prev-batch` stays the live back token. `neoment-gap`, `neoment-preview`, `neoment-room-open` and storage keep working unchanged, and no accessor alias is needed. *Alternative:* move `prev-batch` into a live segment struct. That touches several files and gives no observable benefit.

### D2. Membership and merging by event id

There is a dynamic `neoment-events--segment`. It is bound to the room's segment while a window page is applied (context, `P` or `>` in a window), and to `live` for sync timelines, gap pages and live `dir=b` pages. One function, `neoment-room--note-page (room ids source)`, takes the timeline event ids of the page and runs after the page is applied:

- **Source is the window.** Before the page is applied, the function computes which ids are live: known in `neoment-room-events`, not in the window's `ids`, and not held only for a thread: a `thread-only` message, or a reaction, edit or redaction of one (`neoment-room--thread-only-p`, see D7). This has to happen before applying, because applying a known thread-only message clears its flag. After applying, all ids are added to `ids`. If any id was live, or a forward page had no `end`, the window joins live.
- **Source is `live`.** If any id is in the window's `ids`, the window joins live.

Joining live means setting `detached` to nil. Nothing is forgotten, because the window's messages are now part of the live run. The buffer re-renders through the normal anchor machinery (`neoment-room--position-anchor`), so point stays on the same message.

**Gap fix-up on joining.** A window can sit inside a gap. If a gap's `stop-id` is older than the window and its `ts` is newer than the window's oldest message, the gap's `ts` becomes that oldest timestamp, so its line stays above the newly live messages. The gap keeps its `from` token. Re-paging events that are already loaded only adds duplicates, which the events table drops.

*Alternative:* a full per-segment id set for live, as in the issue. It costs memory and bookkeeping on every sync and buys nothing with one window.

### D3. Rendering the window

`neoment-room--visible-messages` gets the room's segment. When there is a window and no thread root, it keeps only the messages whose `neoment-message-id` is in `ids`. That is the original event id, so edits and state notices match too. With a window, the room buffer render:

- leaves out the typing line, echoes (`neoment-room--visible-echoes`) and gap lines (`neoment-room--visible-gaps`);
- shows the predecessor line only when the window's `back-token` is `end`;
- places the unread marker only when the fully read event's id is in `ids`. A missing id must not fall back to "last message at or before the timestamp" (`neoment-room--unread-anchor`);
- places a receipt only when its event id is in `ids`;
- adds the newer messages line, with a `neoment-room-newer-map` keymap (`RET` → `neoment-room-load-newer`), built like the gap line.

The header line appends ` [older messages; KEY for the latest]` using `neoment-room--command-key`.

### D4. Loading the window: `neoment-room--fetch-context`

`neoment-api-room-context (room-id event-id limit callback)` lives in `neoment-http.el`. The callback checks four things: the room's history generation is unchanged, the room is tracked, the room buffer is live, and no newer jump started (a per-room jump counter). The counter also moves when the user moves on without a request: returning to live (`.` or sending a message, D8) and a jump that is placed locally (D6). A late answer then cannot switch the buffer back to a window. Only then does it apply the page:

1. Create the new segment. Do not install it yet.
2. If `event` has an `m.thread` relation, apply nothing and go to the thread instead (D6).
3. Compute the live ids (D2).
4. Apply `state` as a state block and `events_before`, `event` and `events_after` as one history page, with `neoment-events--segment` bound. `neoment-events-handle-multiple` sorts by timestamp, so the reversal of `events_before` comes for free. Keep the event order as given so that ties stay stable.
5. Store `start`/`end` as the back/forward tokens. Drop the old window, if any (D7). Install the new one, unless it already joined live. Re-render and move point to the target with `neoment-room--goto-nearest-message`.

`limit=20` matches the history page size. The issue asked for state filtering ("only feed `m.room.member`"). It is not needed, because the `is-history` path already keeps the current state. The spec still tests that old state is ignored.

### D5. Paging: `neoment-room--paginate (room segment dir callback)`

`neoment-room--fetch-history` stays the live `dir=b` path. It keeps its gap bookkeeping and first-load flags and also reports the page to `neoment-room--note-page` with source `live`. A new `neoment-room--paginate` handles window pages in both directions:

- `b`: from `back-token`. A missing `end` sets `end`.
- `f`: from `forward-token`. A missing `end`, or an empty chunk whose `end` equals the token sent, means the live end. Any other empty chunk retries.

`loading` on the segment refuses a second request with `Already loading`. A late page for a segment that is no longer `detached` (`eq` check) is ignored. Window pages never call `neoment-gap-note-history` or `neoment-gap-fill`, because they do not touch the live run.

`neoment-room-load-previous` (`P`) dispatches as follows: a thread buffer pages its thread (unchanged), a room buffer with a window calls `paginate` `b`, and live calls `neoment-room-load-more`. New `neoment-room-load-newer` (`>`) calls `paginate` `f` when there is a window. In the live view it calls `end-of-buffer`, so the key keeps the behaviour `special-mode` gave it. *Alternative:* show `Already at the latest messages`, as the issue suggested. That would take away a binding keyboard users rely on, for a message only.

### D6. `neoment-room-goto-event` and its internal variant

```elisp
(defun neoment-room-goto-event (room-id event-id &optional via) ...)            ; public
(cl-defun neoment-room--goto-event (room-id event-id &key what message place) ...)
```

- Not a member: the public function offers to join through VIA (the same path as permalinks, D9). Callers that refuse instead (search) check membership before calling.
- `MESSAGE`, when the caller already has it (pins, search): an ignored sender is refused, and a thread reply goes to `neoment-room--goto-thread-reply`. The thread buffer fetches a missing root itself, so the old "load room history until the root" step (`neoment-room--goto-pinned-reply`) goes away. The pinned path still fetches the root first, so that "thread not available" is still reported.
- Otherwise: `neoment-room--show-room-buffer` opens or selects the room buffer and waits for its first page. Then:
  - If the event is shown, place point.
  - If it is loaded but not shown, there are two cases. If it is a thread reply, go to its thread. If it is only in the live run while a window is shown, return to live and place point.
  - Otherwise, call `neoment-room--fetch-context`.
- `PLACE`, when given, is called in the buffer once the event's window is shown. Jump to date passes its own placement (`neoment-room--jump-to-date-place`). The default places point with `neoment-room--goto-nearest-message` and shows `Found <what>`.

What happens to the old helpers:

- `R` calls the internal function. In a thread buffer, a parent outside the thread goes to the room buffer.
- `neoment-room--goto-pinned` becomes a thin wrapper.
- `neoment-room--load-and-find`, `neoment-room--offer-load-to-pinned` and `neoment-room--load-until-event` are removed. `neoment-room--oldest-timestamp` is removed if nothing uses it any more.
- `neoment-room-jump-to-date` keeps its `timestamp_to_event` lookup and its messages, then calls the internal function with `place`.

### D7. Dropping a window

`neoment-room--drop-window (room)` runs:

- when `.` returns to live;
- when a new window replaces the old one;
- from `neoment-room--on-kill` when the room buffer dies;
- from `neoment-room--set-tracked`, where the messages are cleared anyway.

What it does:

1. **Find the messages to drop.** Let D be the messages whose `neoment-message-id` is in `ids`. A message of a thread whose thread buffer is open is not dropped. It is marked `thread-only` instead, so the room buffer hides it and it is not counted as history, which is exactly the `thread-only` meaning.
2. **Release raw events.** Remove the raw events of D from `neoment-room-events`, so they are applied again if loaded again. Then look at every raw event in the table whose relation target (`m.relates_to.event_id` or `redacts`) is in D. If its own id is in `ids`, remove it: it comes back with its window. Otherwise, put it back as pending with `neoment-events--add-pending`, so a live reaction or edit is applied again when its target returns. Window relations to targets that stay are kept, so they are not applied twice. A window message that stays is `thread-only`, so these relations are held only for a thread: D2 does not count them as live, and D6 does not treat them as held by the room. Removing them instead would apply them again when they are loaded again, and an old edit applied after a newer one would show the wrong text.
3. **Remove the messages.** Remove D from `messages` through `neoment-room--removing-messages`. Its hook `neoment-events--keep-reply-versions` keeps the reply quotes of shown messages.
4. Set `detached` to nil.

### D8. Read state, sending, mark

- `neoment-room-mark-read` is called from two places: the window hooks (`neoment-room--on-window-change`) and the render path (`neoment-room-render-buffer`, line ~2197). In the room buffer, both calls are skipped while there is a window. `m` (`neoment-room-set-read-marker`) is unchanged.
- **Sending.** When a main-timeline message (no thread root) is sent and its room has a window, the room buffer returns to live with point at the end. The hook goes where the compose buffer starts the send (`neoment-compose-send-echo` or its caller). Edits have no echo and do not return.
- **Mark.** Opening a window from the live view records the message at point as `origin`. `.` sets the mark on it if it is shown after returning. This replaces "mark where point was" for jumps that change the view, where the old position is not shown any more.

### D9. Permalinks in a new file

`neoment-permalink.el` holds:

- `neoment-permalink-parse`, which returns `(:room :event :via)` or nil;
- `neoment-permalink-open (url)`, which returns non-nil when it handled the URL;
- the autoloaded `neoment-open-permalink`.

`neoment.el` requires it. `neoment-media.el` calls it through `declare-function`, which avoids a require cycle with `neoment-room`. Parsing uses `url-unhex-string` on each path part. matrix.to puts the path and query in the fragment, so the code splits on `?` and then on `&`.

How a permalink opens:

- The room is resolved with `neoment-room--joined-id`, else `neoment-api-resolve-alias`.
- A joined room calls `neoment-room-goto-event`, or `neoment-rooms-open-room` when there is no event.
- An unjoined room asks with `read-multiple-choice`, as `neoment-rooms-join-or-open` does. On `j` it calls `neoment-api-join` with the via servers. Once the room appears in the client (`neoment-has-room`, possibly after the next sync), it goes to the event. If the minibuffer is busy, it shows the "not opened" message of `neoment-rooms-open-room-when-free`.

`neoment-open-permalink` takes its default from the `neoment-link` property at point, else `thing-at-point 'url`, else a `matrix:` URI matched at point (`thing-at-point` does not know the `matrix:` scheme). `neoment-open-permalinks-in-emacs` lives in `neoment-config.el` with the other options. The issue proposed putting the parser in `neoment-room.el` or `neoment-events.el`. A small file keeps the 5000-line `neoment-room.el` from growing and the parsing testable on its own.

### D10. Keys: `>` and `.`

`>` is `neoment-room-load-newer`, as the issue asks. `.` is `neoment-room-goto-live`, instead of the issue's `G`, which the menu already uses for "Set guest access". Both get *Navigate* entries in `neoment-room-menu`, and the `>` entry has `:inapt-if-not` a window. The keys go in new `message-actions` requirements, so this change does not modify "Room mode room keys", which `add-thread-list-and-history` also modifies. Both changes can then be archived in either order without conflict.

## Risks / Trade-offs

- [A window that joins live inside a gap shows the gap line above the window even when the real hole is only partly there] → D2 moves the gap's `ts`, and the gap keeps filling from its token. The line is at worst above a stretch that is already loaded, and `RET` still fills it.
- [Dropping a window forgets raw events that relations point at] → D7 moves outside relations back to pending and removes window relations together with their targets. A test covers a live reaction surviving a drop and a reload.
- [The join may finish before sync creates the room] → wait for `neoment-has-room` (D9). Test with a canned join response followed by a sync.
- [`>` in the live view now means two things] → it does exactly what it did before (`end-of-buffer`). The menu entry is inapt in live view, and `describe-mode` text says so.
- [Behaviour change: no more questions before loading for pins, search and `R`] → a single context request is cheaper than the first page the old question guarded, so the question has no purpose left.
- [Servers that limit `/context`] → it exists on every `v3` server. Errors go through "Event not found" or `Error loading the message: <e>`.

## Migration Plan

There is no data migration, because storage keeps no timeline or tokens. To roll back, revert the change. The old helpers are deleted, not deprecated.

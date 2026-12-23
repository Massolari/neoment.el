# Design

## Context

See proposal.md for the motivation. Facts from the code:

- `neoment-sync--process-joined-room` applies `state`, then `timeline`. The state block of a limited sync already holds the state changes of the skipped events, so the room's current state is right without them.
- `neoment-room--fetch-history` loads pages of 20 from `neoment-room-prev-batch` and applies them with `neoment-events-handle-multiple` and IS-HISTORY: no notification candidates, no state changes, duplicates ignored by id. Pages are applied as they arrive, each older than the last, and `pending-events` holds a relation until its target arrives.
- Messages are a hash table by id. Rendering sorts them by timestamp, then age, and builds dates, headers, unread marker and receipts from the whole list.
- `neoment-room--position-anchor` locates a position by message id and offset. A position without a message, which includes `point-max`, is located by line number, so inserting messages above it moves it.
- `neoment-api-request` drops the callback when the client was replaced or `neoment-http-shutdown` ran.
- A room is tracked while it has a live buffer. `prev-batch` is nil until its first history page arrives.

## Goals / Non-Goals

**Goals:**
- A gap is always filled, being filled, or visible. There is no silent state in an open room.
- One request queue without a list to keep in step with rooms that come and go.

**Non-Goals:**
- A higher filter limit. It makes gaps rarer, costs data for every room, and does not remove them.
- Closed rooms: opening one reloads its history from the current position.
- Making `P`, or the jump to a pinned or searched message, load gaps. The line shows where messages are missing.
- Automatic retries. The line is the retry.

## Decisions

### A gap is a record on the room
New `neoment-gap.el`, required by `neoment-sync.el` and `neoment-room.el`, needs only client, http, events and notify. A `neoment-gap` struct holds:

- `from`: where the next page starts, first the timeline's `prev_batch`;
- `to`: the sync token the response was requested with;
- `stop-id`: the newest timeline event the room had before it;
- `ts`: the timestamp of the oldest event loaded after the gap (the smallest in the timeline, else the current time);
- `state`: `pending`, `loading` or `stopped`; `pages` loaded since the last user action; `manual`.

`neoment-room` gets the slots `gaps` and `timeline-end`, both cleared where `neoment-room-set-tracked` clears `prev-batch`. The cache writer lists its fields, so neither is saved. Marking an already tracked room as tracked again keeps them.

### Where a gap ends: the token, then one specific event
The gap is exactly the range (`to`, `from`]: everything up to `to` was in an earlier response, or in an earlier gap. The Matrix specification allows a `next_batch` token as `to`. So consecutive gaps cannot overlap, and no merging is needed.

Not every server can be trusted to stop there, so the client also stops at `stop-id`. `timeline-end` is the id of the last event of the last non-empty timeline applied while tracked. When it is nil, the first non-empty history page sets it to its newest event, and also fills in the `stop-id` of gaps recorded before that page. A gap copies it before its own timeline is applied. The page holding `stop-id` is applied whole: servers may order `/messages` differently from sync, so events after `stop-id` in the page may be skipped ones, and the others are duplicates or contiguous older history.

Rejected:
- *Stop at any known event*, as the issue suggests. The raw events table holds single events from the middle of a gap: an edit bundled with a message loaded by `P`, or an own message fetched for its local echo. Stopping there would lose the older rest silently.
- *Only `to`.* A server that ignores it would load old history up to the limit and then claim that messages are missing.
- *Only `stop-id`.* An event that arrived late through federation can be far back in `/messages` order.
- *Stop at a short page.* Servers filter events after applying the limit.

A page with a new `end` that reached `to` costs one more, empty, request on some servers. Correctness is worth it.

### Bound: 5 pages of 50, then a visible line
A normal gap takes one or two small requests. At the limit, or after an error, the gap becomes `stopped` with `from` and `ts` moved to the oldest event loaded. The remaining gap is therefore always one range directly above the loaded part, and `RET` continues it with `pages` set to 0 and `manual` set. A gap that ends exactly at the limit can still show the line; `RET` then removes it.

Rejected: *load without a bound* (thousands of events after a holiday, rendered and requested for nothing); *drop everything and reload from the newest page* as if the room were opened again (loses the messages and the place the user is reading).

### One request at a time, chosen by scanning the rooms
`neoment-gap-fill` returns when a gap request is in flight. Otherwise it takes, among the `pending` gaps of joined tracked rooms with a non-nil `prev-batch`, the one that waits for longest, and requests one page. The callback clears the in-flight flag first, applies the page, updates the gap and calls `neoment-gap-fill` again. It is called at the end of `neoment-sync-process`, after the token is stored, when a first history page arrives, and by `RET`. A gap waiting for its next page is `pending`.

There is no queue: a left room is not in `neoment-rooms`, and a closed one has no gaps. A gap takes its place in line, a number from a growing counter, whenever it becomes `pending`: when it is recorded, after each page and on `RET`; the lowest number is next. So the rooms of one sync all get their first page before any gets its second, and new gaps cannot keep an older one waiting forever. Requests have a 60 second timeout, as a stuck one would block the others. For the same reason, an error while sending counts as a failed request, which also keeps it out of `neoment-sync-process`, and a quit clears the flag and stops the gap. An error while a page is applied leaves the gap stopped and the next one is still requested. A late answer to a request that was given up is ignored. The flag is cleared on `neoment-client-reset-hook` and `neoment-http-shutdown-hook`, where callbacks are dropped.

The answer is applied only when `neoment-has-room` returns the same struct and the gap is still in its `gaps` (`memq`). Closing, reopening, leaving and joining again all fail that check.

Rejected: *fewest pages first* (every limited sync of a busy room adds a gap with no page, which can keep one that needs a second page waiting forever); *one request per room in parallel* (30 rooms after sleep); *N at a time* (more state, little gain for a few open rooms).

### The room that is still opening
A room is tracked before its first page arrives, and that page starts at the token of the moment it was requested. A limited sync in between leaves a real gap, so it is recorded and waits: `prev-batch` is nil. When a request that starts from the current sync token (`prev-batch` nil and no FIRST-QUERY) succeeds, the gaps recorded before it was sent are dropped, because that history is contiguous back from that token. This covers `P` after a failed first load. They are not dropped when it is sent: if it then failed while an earlier first request succeeded, they would be lost.

The first sync has a nil token before it, so no gap is recorded. A timeline without `prev_batch` has nothing before it.

### One function applies a history page
The part of `neoment-room--fetch-history` that applies `state` and `chunk` moves to `neoment-events-handle-history-page`, used by both. The chunk is passed newest first, as today: for equal timestamps and ages the rendered order depends on insertion order, and this one gives the right result, also across pages. `prev-batch` stays with `neoment-room--fetch-history`; gap pages never touch it, so `P` and a gap can load at the same time and duplicates fall out by id.

Pages are applied as they arrive, not collected: the existing pending relations cover targets in later pages, and a failure keeps what was loaded.

### Unread state
Nothing new: `neoment-room-set-unread-activity` and `neoment-room-set-last-activity` only move forward, counts come from sync, and history adds no notification candidates. When the buffer is selected, sync already marked the newest event as read before the gap arrives, as today; the skipped messages are then above the marker.

### Showing the gap
`neoment-room-render-room` puts each gap's line above the first shown message whose timestamp is not lower than `ts`, after its date separator if it has one, or after the last message. A thread buffer leaves out gaps older than its root. The line is a `neoment-decoration` in `neoment-comment` face with a `neoment-gap` property, and a keymap with `RET`, like the pin and predecessor lines. After an answer, `neoment-client-mark-room-changed` schedules the usual refresh of all buffers of the room and of the room list.

The loading text is also shown during normal short gaps. With a queue over many rooms the wait can last seconds, and a silent one is the bug being fixed.

### Positions
A position off a message is anchored to the nearest message above it, or, below every message, to the last message or missing messages line: its id, the number of counted lines after that message's last line, and the column. Without a message above, the line number is used as today. `point-max` after a message gets distance 0, so it stays at the end of the last message. Inline image lines and predecessor lines stay uncounted.

A position on the missing messages line is anchored to its gap instead, while the line is shown: the line can move over a date separator when messages are loaded below it, so its distance to the message above can change. So the cursor stays on the line after `RET`; when the gap is filled, it is on what follows the message above.

### Together with local echoes (#333)
Local echoes were merged while this change was in review. How the two work together:

- `neoment-sync--process-joined-room` first notes the timeline, then looks for the events of waiting echoes (`neoment-events-recover-echoes`), so that an error from those requests cannot lose the gap. They are still needed for closed rooms and for gaps that stopped. In a room whose gap is filled it is one redundant request per waiting echo; whichever answer comes second is ignored by id. Skipping it there is an optional later cleanup.
- An own message fetched alone lies inside a gap, which is why stopping at any known event is rejected here. It is handled as a live event, but does not set `timeline-end`: only `neoment-gap-note-timeline` and `neoment-gap-note-history` do. Until the gap is filled, it is shown above the line, although older messages may be missing too.
- Gap pages go through `neoment-events--handle-message`, which removes the echo of an own event.
- Echoes are always last and have the local time, so gap lines are placed by comparing `ts` with received messages only. A gap after the last message goes above the echoes, below their date separator if they have one.
- The end of the buffer after an echo needs no rule of its own: it is the end of the message above, and a message above is also looked up under the id that replaced its echo. An anchor whose message is gone still uses its line and column.
- A line below every message, such as the typing line, is anchored to the last message or missing messages line of the new text, not to the one that was last before. Otherwise a replaced echo, whose message may move up, or a gap line shown after the last message would pull the cursor off that line.

## Risks / Trade-offs

- [Messages sort by timestamp, not server order] → A skipped message from a server with a wrong clock lands elsewhere, as every message today. Within one millisecond, a skipped message can sort before one known earlier, as its age was measured later.
- [`ts` comes from those same clocks] → The line can be some messages off. The range it loads is exact.
- [The server count of a thread root can already include replies that are then loaded as skipped: when `P` loads the root while the gap is open, or when the root was loaded after sleep but before the late sync] → Accepted. The count is too high by those replies until the room is opened again. It is rare, and the second case happens today with a normal sync. Gap pages use the plain history path, and `neoment-events--batch-ids` stays limited to one page: `neoment-gap-fill` never runs inside the application of another batch.
- [Skipped replies whose target is not loaded fetch their quote] → One request each, as for history.
- [A gap recorded while the first page loads keeps its loading text when that page fails] → The user already sees the error of that load; `P` loads from the current position and drops the gap.
- [Every sync of a very busy open room can be limited] → One or two small requests each, one at a time.
- [`P` sends a second first request while the first is still in flight, a limited sync came between them, and the first is answered last] → `prev-batch` then holds the older position, and events between the two pages can stay missing until the room is opened again. Accepted: it needs three rare events at once.
- [A position on a date separator below the gap keeps its distance to the message before the gap] → It can end on another line there once messages are inserted between them.
- [Servers may treat `to` differently from what the specification says] → `stop-id`, the page limit and the check for a repeated `end` always end the loading. Not tested against real servers during planning.
- [The specification does not promise that `/messages` and sync order events alike] → `to` is the best range a client can name.
- [After sleep, a new message can be marked as read before the skipped ones above it are seen] → Existing behaviour for a selected buffer; the skipped messages appear directly above it.

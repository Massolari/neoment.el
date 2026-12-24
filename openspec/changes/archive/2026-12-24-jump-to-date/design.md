# Design

## Context

See proposal.md for the motivation and specs/room-timeline/spec.md for the required behavior. Relevant current state:

- `neoment-room--fetch-history (room callback &optional first-query)` loads one backward page with a hard-coded `limit` of `"20"`, updates `prev_batch` (`'end` at the start of history) and calls CALLBACK with `(:ok nil)` or `(:error ERR)`. When `prev_batch` is already `'end` it shows `No more messages to load` and passes an error, so callers check `'end` first.
- `neoment-room--load-and-find (buffer id &optional what target-ts found)` already loads pages without asking when given TARGET-TS, stopping at the same conditions this change needs. But on its stop conditions it shows `The <what> was not found...`, and it has no page size. Its wording does not fit a date jump, where "not found" is a normal outcome that still places point.
- `neoment-room--goto-message (id &optional what)` moves to a shown message, calls `push-mark`, skips the margin anchor and syncs every window's point; it shows `Found <what>`.
- `neoment-room--show-room-buffer (room-id callback &optional what)` selects (or opens) the room buffer and calls CALLBACK once it shows messages. Pinned messages and search already use it to leave a thread buffer for the room buffer.
- `neoment-room-events` holds every raw timeline event the room handled (messages, state events, reactions, redactions) by id; this is the "loaded" test. `neoment-room--oldest-timestamp` gives the oldest stored message time.
- Shown messages carry the `neoment-message` text property (their effective id); `neoment-room-message-at-point` returns the struct.
- Errors are plists `(:status :errcode :error ...)`; `neoment-http-error-message` formats them. v1 paths are built by hand (`neoment-api-room-summary`).
- `neoment-room-time-zone` is the zone messages and date separators are shown in (nil means local time).
- `j` is unbound in `neoment-room-mode-map`. Thread buffers use the same keymap. Preview buffers have their own map and are not covered.

## Goals / Non-Goals

**Goals:**
- One request path (helper -> command) and one loading seam that #321 replaces.
- Keyboard-only: the date prompt, the jump and the way back (`C-u C-SPC`) all work from point.

**Non-Goals:**
- `/context` loading, forward pagination, a detached timeline (#321).
- Filling a gap between loaded messages to reach the event (see Risks).
- The `neoment-room-jump-to-date-read-function` option.

## Decisions

### HTTP helper returns a cons
`neoment-api-timestamp-to-event (room-id ts dir callback)` in `neoment-http.el`, next to `neoment-api-room-summary`: `GET (concat "/_matrix/client/v1/rooms/" (neoment-api-encode room-id) "/timestamp_to_event")` with query `ts` (`number-to-string` of the integer) and `dir`. CALLBACK gets `(:ok (EVENT-ID . TS))`, or `(:error ERR)` unchanged; a success without a string `event_id` becomes `(:error (:error "No event in the answer"))`, as `neoment-api-resolve-alias` does.

### Date reading and conversion
`(require 'org)` inside the command, then `(org-read-date nil nil nil "Jump to date: ")` with `org-read-date-prefer-future` bound to nil (declared with `defvar` so the binding is dynamic): its default, t, turns a date without a year (`11-03`, `dec 20`, `3`) into next year's, which the future check then refuses. Weekday names (`mon`) still resolve forward even so; `-mon` and `-2w` go back, as the README says. With WITH-TIME and TO-TIME nil it returns a `YYYY-MM-DD` string, so a typed hour is dropped by construction. Parse it with `parse-time-string`, then `(encode-time (list 0 0 0 day month year nil -1 neoment-room-time-zone))` and multiply the seconds by 1000. The zone is `neoment-room-time-zone`, not the system zone, so the day matches the date separators the user sees; tests bind it to `"UTC0"`. The future check compares that midnight with the start of the current day in the same zone (`> today's midnight` refuses), so today is allowed.
- Alternative rejected: `read-string` and a custom parser. `org-read-date` already gives typed, relative and calendar input from the keyboard.

### Thread buffers: run on the room buffer
In a thread buffer, after reading the date, the command calls `neoment-room--show-room-buffer` and runs the jump in the buffer it hands over. This reuses the path pinned messages and search use, and needs no refusal message. In a room buffer the same call returns the current buffer at once, so there is one code path. The command starts with `neoment-room--ensure-room-buffer`.
- Alternative rejected: refusing with `Jump to date works in the room buffer`. One more key press for the user, for no simpler code.

### Lookup and fallback
`neoment-room--jump-to-date-lookup (buffer date-string ts dir origin)`: send `dir=f`; on `M_NOT_FOUND` with `dir=f`, call itself once with `dir=b` and a flag that adds the `No messages after ...` message; on `M_NOT_FOUND` with `dir=b`, `No messages found near <date>`. An error is "unsupported" when its errcode is `M_UNRECOGNIZED`, or its status is 404/405 and its errcode is not `M_NOT_FOUND`. Everything else: `Error jumping to date: <neoment-http-error-message>`. Answers that arrive after BUFFER was killed are dropped.

### Interim loading: `neoment-room--load-until-event`, the seam for #321
`neoment-room--load-until-event (buffer event-id ts callback)` is the only code that knows how an unloaded event is reached. It loops: when BUFFER is dead, stop silently; when `event-id` is in `neoment-room-events`, or `neoment-room--oldest-timestamp` is older than TS, or `prev_batch` is `'end`, re-render and call CALLBACK in BUFFER; otherwise call `neoment-room--fetch-history` with a page size of 100 and loop on success, showing `Error loading more messages: <e>` and stopping on failure. It shows `Loading more messages...` once, before the first page. No `y-or-n-p`.

When #321 lands, the body of this helper is replaced by a call to `neoment-room-goto-event` (load a slice with `/context`, then CALLBACK); the lookup, the placement of point and the messages around it stay unchanged.
- Alternative rejected: reusing `neoment-room--load-and-find` with TARGET-TS and FOUND. It has the same loop, but its stop paths print `The ... was not found` warnings that contradict a successful date jump, and threading a page size through it adds a sixth optional argument to a function three features share. A small separate loop keeps the seam obvious and leaves those callers untouched.

### Page size of 100
`neoment-room--fetch-history` gains a fourth optional argument LIMIT (integer, default 20) used for the `limit` query parameter. Only the jump passes 100: five times fewer round trips, and the server caps `limit` itself if it wants. `P` and gap loading are unchanged. `neoment-room-load-history` is not changed.

### Placing point
After loading (or at once when the event is loaded), `neoment-room--goto-nearest-message (event-id ts &optional mark)`:
1. If the event is shown and is not a state notice, move there.
2. Else walk the buffer's `neoment-message` property runs (`next-single-property-change`), take each shown message's timestamp, skip state notices (`neoment-message-is-state`, the messages `n`/`p` skip), and pick the first whose time is `>= ts`, else the last one. State notices are never chosen, even when nothing else is shown: one rule, the one `n`/`p` follow. Move there the same way `neoment-room--goto-message` does (`push-mark`, `goto-char`, `neoment-room--skip-anchor`, sync window points). Factor the shared "move to position" tail out of `neoment-room--goto-message` instead of copying it.
3. No shown message at all: leave point and show `No messages found near <date>`.

It returns the message point landed on, and the `Jumped to <date> (first message on ...)` text uses that message's timestamp, not the returned event's: when they differ (a reaction at 07:00, the next message at 08:15), the text names what the user sees.

### Where the mark goes
The answer arrives asynchronously, possibly after pages of history, and the user may move meanwhile. So the command records where point is when the jump starts, in the buffer `neoment-room--show-room-buffer` hands over, and the mark is set there, not at point at the time of the move. A plain marker does not survive: every re-render erases and re-inserts the buffer text, so it would collapse to the start of the buffer. The origin is therefore kept as a `neoment-room--position-anchor` (message key and offset, the same anchor re-renders use to keep point) and resolved with `neoment-room--anchor-position` just before the move. `neoment-room--move-to` gains an optional MARK position for this; `neoment-room--goto-message` (`R`, pinned messages) does not pass it and keeps setting the mark at point.

`neoment-room--goto-message` shows `Found <what>`; the jump binds or passes WHAT so its final message is the `Jumped to ...` text, shown after the move so it is the last thing in the echo area. `push-mark` happens once, in the move.

### Bindings
`"j" #'neoment-room-jump-to-date` in `neoment-room-mode-map`, `("j" "Jump to date" neoment-room-jump-to-date)` after `P` in the "Navigate" group of `neoment-room-menu`, and a `j` row in the README room buffer key table next to `P`.

## Risks / Trade-offs

- [Target inside a gap] When a limited sync left a gap and the returned event falls in it, backward pagination from `prev_batch` never reaches it; the oldest-message stop fires at once and point lands on the first message after the gap, just below the missing messages line, where `RET` loads it. → Acceptable interim behavior; #321 loads the slice directly.
- [Very old dates] Loading back to a date a year ago in a busy room can take many pages of 100. → Each page shows progress, the buffer can be killed to stop, and #321 removes the cost.
- [Server returns an event the user cannot read] The history pages then never contain it; the oldest-message or end stop ends the loop. → No infinite loop by construction.
- [`org` load time] The first `j` loads `org`. → Only on first use; no load at startup.

## Open Questions

- Whether `j` should also be bound in preview buffers (world-readable rooms). Deferred: preview buffers have their own loading path and the issue only asks for room buffers.

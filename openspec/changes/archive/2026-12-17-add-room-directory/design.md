# Design

## Context

See proposal.md for motivation and specs/room-directory/spec.md for the behavior. What the code looks like today:

- `neoment-space.el` is the closest model: a `special-mode` buffer whose lines carry a plist in the `neoment-space-item` text property, a per-buffer load counter (`neoment-space--load`, checked by `neoment-space--load-current-p`) that drops superseded `/hierarchy` responses, `neoment-space--insert`, which replaces the buffer text and moves point back to the line of the same item (key = room id + parent, with an avatar-line correction), and `neoment-space-enter`, which offers Join/Cancel for an unjoined item, then calls `neoment-api-join` and `neoment-rooms-open-room`.
- `neoment-rooms-open-room` chooses between the space and room buffers with `neoment-room-is-space`, which needs the room in the joined-rooms table. Right after a join, sync has not delivered the room yet, so a joined space opens as a room buffer (this affects `neoment-space-enter` today).
- Knocking (#216) has landed: `neoment-knock`, `neoment-room--knock` (sends the knock and reports `Knocked on <x>; …` / `Failed to knock on room <x>: <e>`), `neoment-room--offer-knock` (room summary after a forbidden join, then the deferred knock question) and `neoment-room-knocked-p` all exist. So this change connects the directory to the knock flow; no "not supported yet" fallback is needed.
- The invite prompt is `neoment-rooms--handle-invite` in `neoment-rooms.el`.
- `neoment-rooms.el` already holds generic UI helpers (`neoment-ui-schedule`, `neoment-ui-flush`, …) and is required by both `neoment-space.el` and the new file, and `neoment-rooms.el` must not require either of them (it uses `declare-function` for `neoment-space-open`).
- Requests go through `neoment-api-request`, so `neoment-http-shutdown` (run by `neoment-quit`) already drops their callbacks.

## Goals / Non-Goals

**Goals:**
- One new file, `neoment-room-directory.el`, structured like `neoment-space.el`.
- Share the join-or-open action, the stale-load check and "keep point on the same item" with the space buffer instead of copying them.
- Keep the server as a buffer-local value (always nil here) so #215 can add other servers without restructuring.

**Non-Goals:**
- Re-rendering the directory when sync changes memberships (a `[joined]` marker appears after `g`). The join action itself opens the room, so a stale marker never blocks anything.
- Re-rendering on window resize; `truncate-lines` keeps lines on one row, and `g` recomputes the topic width.
- Changing `neoment-space.el` behavior beyond the "joined space opens as a space" fix.

## Decisions

### API: `neoment-api-public-rooms`
`(cl-defun neoment-api-public-rooms (&key server search since (limit 30) callback))` next to `neoment-api-join` in `neoment-http.el`. It sends `POST /_matrix/client/v3/publicRooms`, `:query` `((server . SERVER))` (nil drops it, as `neoment-http-query-string` filters nil values), and the JSON body `((limit . LIMIT) [(since . SINCE)] (filter . ([(generic_search_term . SEARCH)] (room_types . [:null "m.space"]))))`. `:null` in a vector is encoded as JSON null by `neoment-json-encode`. `since` and the search term are left out when nil or blank. CALLBACK receives the raw `(:ok RESPONSE)` / `(:error ERR)`. Alternative: GET `/publicRooms` — rejected because it cannot filter or search.

### Buffer state
Buffer-local variables in `neoment-room-directory-mode`: `neoment-room-directory--server` (nil = own server), `--search` (string or nil), `--rooms` (entries shown, in order), `--next-batch`, `--loading` (non-nil while a request is in flight), `--failed` (non-nil after a failed first page) and `--load` (counter). The header line is `(:eval (neoment-room-directory--header))`, so it changes as soon as `--search` changes. The display server name is `(or server (neoment-api-server-name))`; the buffer name is `neoment-room-directory-buffer-name`.

### Rendering: one pure function, full re-render
`neoment-room-directory-render (rooms next-batch loading failed width)` returns the whole text; helpers `--label`, `--markers`, `--format-count`, `--room-line`. Every state change (request started, first page, next page, error) re-renders the whole buffer through the shared keep-point helper, keyed by room id. This handles appends too: a room at point keeps its line, and point on the `Load more…`/`Loading…` line falls back to the same line number, which is then the first room of the new page. Alternative: insert only the new page's lines — rejected, because the label column width depends on all rooms and two code paths would have to agree on the trailing line.

Line layout: `<label>` padded to a column of `min(40, widest label)` (truncated with `…` via `truncate-string-to-width`), where the label is `[<alias>  ]<name>` with the alias in `neoment-comment`, followed by the markers (`[joined] [invited] [space] [knock]`, in that order, `neoment-room-space` face), the count right-aligned in 6 columns, two spaces and the first topic line in `neoment-comment`, truncated to the remaining width of `window-body-width` of the window showing the buffer (80 when none). The topic is dropped when fewer than 10 columns remain. Each line carries `neoment-room-directory-room` = the entry alist; the `Load more…` line carries `neoment-room-directory-more` = t. Trailing line: `Loading…` when loading, else `Load more…` when `next-batch`; after the rooms, or alone. Empty results: `No rooms found`; failed first page: `Could not load rooms; press g to try again`.

Count: `<1000` → number; `<1e6` → `(/ n 100)` as tenths of k; else tenths of M; integer division truncates, and a `.0` is dropped (`1k`, `1.2k`, `999.9k`, `1.1M`).

### Loads and paging
- `neoment-room-directory--load-first (buffer)`: `cl-incf --load`, clear `--next-batch` and `--failed`, set `--loading`, re-render (old rooms stay, last line `Loading…`), request without `since`. On a current response: replace `--rooms` with `chunk`, set `--next-batch`, clear `--loading`, render with point fallback = first line.
- `neoment-room-directory-load-more` (`+`, and `RET` on the more line): `Already loading` when `--loading`, `No more rooms to load` when no `--next-batch`; otherwise set `--loading`, re-render, request with `since`, carrying the current `--load`. On a current response: append the rooms whose `room_id` is not listed yet, set `--next-batch`, clear `--loading`, render with fallback = same line.
- Search (`s`), reload (`g`, also `revert-buffer-function`) and creating the buffer all go through `--load-first`, so each increments the counter. A page started before a search carries the old number and is dropped, so its `next_batch` and rooms never reach the new results.
- Errors (current load only): clear `--loading`; for a first page also set `--failed` and empty `--rooms`; a page keeps `--next-batch` so `Load more…` returns. Message: `M_LIMIT_EXCEEDED` errcode → `The server is rate limiting requests; try again later`, else `Failed to load the room directory: ` + `neoment-http-error-message`, via `neoment-notify--error`.

### Shared helpers extracted from `neoment-space.el` (into `neoment-rooms.el`)
1. **Stale-load check** — `(neoment-ui-load-current-p BUFFER VARIABLE LOAD)`: BUFFER is live and the buffer-local VARIABLE equals LOAD. `neoment-space--load-current-p` is removed and its single caller in `neoment-space--fetch-page` uses `(neoment-ui-load-current-p buffer 'neoment-space--load load)`. `neoment-space--load` keeps its name (a test checks it is not made local outside a space buffer). Alternative: one shared buffer-local `neoment--load` — rejected, it would rename the space variable and couple unrelated modes.
2. **Keep point on the same item** — `(neoment-ui-replace-text TEXT PROPERTY KEY-FUNCTION KEY LINE)`: erase, insert TEXT, then go to the start of the first line whose PROPERTY value maps through KEY-FUNCTION to KEY (when KEY is non-nil), else to line LINE (clamped by `forward-line`). It binds `inhibit-read-only`. `neoment-space--insert` keeps computing its key (room id + parent), the avatar-line correction and the `neoment--bubble-edges` binding, and delegates the rest. The directory passes `neoment-room-directory-room`, a KEY-FUNCTION returning `room_id`, and LINE 1 (first page) or the current line (page append).
3. **Join or open** — `(neoment-rooms-join-or-open ROOM-ID VIA IS-SPACE &optional ON-ERROR)`: when the user is a member, open it; otherwise ask `Do you want to join this room?` (Join/Cancel), `neoment-api-join` with VIA, and on success open `(or joined-id ROOM-ID)`. Opening goes through `neoment-rooms-open-room`, which gains an optional IS-SPACE argument: the space buffer when IS-SPACE or `neoment-room-is-space`, the room buffer otherwise. A join error calls ON-ERROR with the error when given, else shows `Error joining room: <e>`. `neoment-space-enter` becomes: no item → message; else `(neoment-rooms-join-or-open id via is-space)`. This is what fixes "joined space opens as a room" in both buffers.

### RET dispatch in the directory (`neoment-room-directory-enter`)
In order: on the more line → `load-more`; no entry → `No room under the cursor`; member (`neoment-room-is-member-p`) → `neoment-rooms-open-room id is-space`; invited (`neoment-has-invited-room`) → `neoment-rooms--handle-invite id is-space` (its optional IS-SPACE is forwarded to `neoment-rooms-open-room`, so an accepted space invite opens as a space; room-list callers omit it); `join_rule` `knock` → `neoment-room-directory--knock`; `knock_restricted` already knocked (`neoment-room-knocked-p`) → the same already-knocked message as `--knock` (shared helper `neoment-room-directory--already-knocked`); `knock_restricted` → `neoment-rooms-join-or-open` with an ON-ERROR that calls `neoment-room--offer-knock` for `M_FORBIDDEN` (target = alias else id) and otherwise shows `Error joining room: <e>`; else `neoment-rooms-join-or-open id nil is-space`. `is-space` is `(equal room_type "m.space")`.

**Knock detection / #216 connection:** a room is a knock room purely from the directory entry's `join_rule` (`knock` / `knock_restricted`), which also drives the `[knock]` marker. Because #216 is merged, the handler calls the existing knock code directly (no `fboundp` guard): `--knock` shows `You already knocked on <x>; waiting for a member to accept` when `neoment-room-knocked-p` is true for the room id; otherwise it asks `This room requires knocking. Knock? ` with `y-or-n-p` and `Reason (optional): ` with `read-string`, then calls `neoment-room--knock` with the alias, else the id. RET runs in the command loop, so unlike `neoment-room--offer-knock` no `neoment--defer` is needed. `knock_restricted` tries the join first to match the `room-membership` rule "Restricted knock rooms are joined first". The `via` of joins and knocks is nil: `neoment-api--via` already adds the user's server, which owns this directory.

### Details buffer
`neoment-room-directory-details` (`i`) fills `*neoment: room details*` in `neoment-room-directory-details-mode` (derived from `special-mode`, so `q` is `quit-window`) and shows it with `pop-to-buffer`, which selects it. A dedicated mode, rather than `with-help-window`, lets `neoment--buffer-modes` cover it so `neoment-quit` kills it, and avoids clobbering the user's `*Help*`.

### Command and window
`neoment-room-directory` (autoloaded): `Not logged in` when `(not (neoment-logged-in-p))`, as `neoment-join` does. It finds the buffer whose mode is `neoment-room-directory-mode` and whose `--server` is nil; when missing it creates it, sets up the mode, and starts the first load. It shows the buffer with `(select-window (neoment-rooms-target-window))` + `switch-to-buffer`, as `neoment-rooms-open-room` does, so pressing `/` in the dedicated room list side window does not replace the list.

### Wiring
`neoment-rooms-mode-map`: `"/" #'neoment-room-directory` plus a `declare-function`. `neoment.el`: `(require 'neoment-room-directory)`, `("room_directory" . neoment-room-directory)` in `neoment-subcommands`, `("/" "Room directory" neoment-room-directory)` in the Rooms column of `neoment-menu` (`/` is free there and matches the list key), and both new modes in `neoment--buffer-modes`.

## Risks / Trade-offs

- [`neoment-room--knock` and `neoment-room--offer-knock` are private to `neoment-room.el`] → Same-package use, already the pattern (`neoment-space.el` calls `neoment-room--fetch-power-levels`); tests stub them by name.
- [Full re-render per page grows with the list] → Pages are 30 rooms and loading is manual; even hundreds of lines render instantly.
- [The topic width is computed at render time] → A narrower window later shows a cut line (no wrap, `truncate-lines`); `g` fixes it.
- [Refactoring `neoment-space-enter` / `neoment-space--insert` can regress space behavior] → The existing space tests (`neoment-space-open-and-actions`, the `neoment-space-reload-*` point tests, paging and stale-load tests) must stay green unchanged; one new test covers the sub-space fix.
- [A server that ignores `room_types` or returns overlapping pages] → Rooms already listed are skipped on append; a missing type just means no `[space]` marker.

## Migration Plan

None: new command and buffer; no stored data changes.

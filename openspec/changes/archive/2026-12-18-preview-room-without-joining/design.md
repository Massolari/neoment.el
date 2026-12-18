# Design

## Context

See proposal.md for motivation and specs/room-preview for the behaviour. What the code does today, and what constrains the approach:

- **Everything in a room buffer is keyed by room id through the client.** `neoment-room-render` starts with `(neoment-get-room room-id)`, which *creates* a room in `neoment-client-rooms` when it is missing. `neoment-room-render-buffer` returns early unless `(neoment-has-room neoment--room-id)`. Sender names go through `neoment-display-name id room-id` → `neoment--room-member-name` → `neoment-has-room`, and the room name through `neoment-room-display-name` → `neoment--any-room`. `neoment-media-add-images` and `neoment-media--create-image` (neoment-media.el:439, :273) also call `neoment-get-room neoment--room-id`. Anything in `neoment-client-rooms` is listed by `neoment-rooms`, shown in the rooms list and pickers, and written by `neoment-storage-cache-json`.
- **The event pipeline is already scoped to a room struct.** `neoment-events-handle(-multiple)` takes the struct and never looks rooms up by id (checked: no `neoment-get-room`/`neoment-has-room` in neoment-events.el). It notifies only for non-history events, resolves replies only when the room `is-tracked`, and signals changes with `neoment-client-mark-room-changed room-id`.
- **Send paths, and how each is reached today:**
  - Composer (`RET`, `r`, `e`, `t`), reactions (`a`, `A`, and `RET` on a reaction bubble via the text-property keymap `neoment-room-reaction-map`), redaction (`d`), read marker (`m`), upload (`u`, `U`), leave (`L`): interactive commands of `neoment-room-mode-map`, all reading `neoment--room-id`.
  - Automatic read markers/receipts: `neoment-room-render-buffer` calls `neoment-room-mark-read`/`-mark-thread-read` on every render of a selected buffer, and `neoment-room--on-window-change` does on window selection/buffer change — the latter only for buffers whose `major-mode` is `eq` to `neoment-room-mode`.
  - Typing notifications: Neoment sends none today (no typing endpoint in neoment-http.el), so there is nothing to keep out.
- **`eq major-mode 'neoment-room-mode` checks** (not `derived-mode-p`) are used by `neoment-room-buffers`, `neoment-room-refresh-all`, `neoment-room--on-window-change`, `neoment-room--next-buffer` and the rooms list's open rooms (neoment-rooms.el:368). `neoment-quit` uses `derived-mode-p` over `neoment--buffer-modes`.
- **History** (`neoment-room-load-history`) already takes a token from the room struct (`prev-batch`), processes the page's `state` before its `chunk`, and is reused by `P`. It looks the room up with `neoment-get-room`.
- **Join/knock**: the directory's `RET` (`neoment-room-directory-enter`) holds the full decision (member → open, invited → invite prompt, `knock` → knock prompt, `knock_restricted` → join then `neoment-room--offer-knock`, else `neoment-rooms-join-or-open`), all with `via`. The space buffer's `RET` uses `neoment-rooms-join-or-open` with the child's `via`. Space items carry `:room-id :via :is-space :parent :content` but not `world_readable` or `join_rule`.
- **Server limitation:** `/messages` on a room the user's homeserver does not participate in fails (Synapse does not peek over federation) even when the room is world readable; the room summary works over federation with `via`.

## Goals / Non-Goals

**Goals:**
- Render a preview with the exact same code as a room buffer (formatting, quotes, media, reactions).
- Make "nothing sent, nothing stored" hold by construction, not by a guard in every send path.
- Reuse the existing join/knock flow and `via` handling unchanged.

**Non-Goals:**
- Live updates (polling) while the preview is open; `g` reloads instead.
- Opening threads from a preview (thread bubbles show the count; `t` is not bound).
- Previewing over federation for rooms the homeserver is not in (the server's answer is reported as "can't be previewed").
- Changing `neoment-join`, the space buffer's `RET`, or the room buffer's behaviour.

## Decisions

### 1. A separate major mode, sharing the renderer — not `neoment-room-mode` with a flag

`neoment-preview-mode` is its own major mode derived from `special-mode`, in a new `neoment-preview.el`. It reuses rendering by calling the same functions as the room buffer: the body of `neoment-room-mode` that sets up the display (margins, fringe bar, display table, line/wrap prefix, visual-line, hl-line, markup invisibility, text-scale hook, filter-buffer-substring) moves into `neoment-room--setup-display`, called by both modes; the media hover hook is added to `neoment-preview-mode-hook` too.

Why not `neoment-room-mode` with a preview flag: the send surface is wide and partly implicit. Besides ~12 interactive commands, it includes the reaction bubble's text-property keymap, the read marking inside every `neoment-room-render-buffer`, the window-selection hook, the kill hook that untracks the room (`neoment-room--on-kill`), and the `eq major-mode` lookups that would start treating the preview as an open room (rooms list, `neoment-room-quit`'s next buffer, refresh). Each would need a guard, and any future command added to `neoment-room-mode-map` would be live in previews by default. With a separate mode:
- the keymap is an allowlist of read-only commands (parent `special-mode-map`), so a new room command is not reachable from a preview unless added on purpose;
- every `eq 'neoment-room-mode` check excludes previews for free (no read marking on window change, not an "open room" in the rooms list, not refreshed by sync);
- the preview has its own re-render entry point, which never calls `neoment-room-mark-read`.

Why not derive from `neoment-room-mode`: a derived mode inherits the parent body (kill hook that untracks a joined room of the same id, revert function, header line) and makes `derived-mode-p 'neoment-room-mode` true, which would silently include previews in future room-buffer checks. The duplication avoided by deriving is only the display setup, which a shared function removes.

The duplication the separate mode would otherwise cause (rendering) is avoided by splitting two functions in neoment-room.el:
- `neoment-room-render` → `neoment-room-render-room (room &optional thread-root-id read-only)` plus the old id-taking wrapper. `read-only` leaves out the unread marker, receipt line, typing line and read-only notice, and renders reaction bubbles without `neoment-room-reaction-map` (bound for the duration of the render through a dynamic variable read by `neoment-room--reaction-line`, so the message-line signatures do not change).
- `neoment-room-render-buffer` → a core `neoment-room--rerender (text)` that keeps point and window starts and places inline images, and the room wrapper that keeps the `neoment-has-room` check and the read marking. The preview calls the core with its own text.

### 2. Where the preview room lives: a struct outside the joined rooms

The preview room is an ordinary `neoment-room` struct created with `neoment-room--create :id ID :name ID :is-tracked t` (tracked, so it keeps all messages and resolves replies). It is never put in `neoment-client-rooms`. It is reachable in two ways:
- buffer-local `neoment-preview--room` in its preview buffer;
- a `preview-rooms` hash on the `neoment-client` struct (room id → struct), consulted **only** by the two read-only name lookups: `neoment-room-display-name` (after joined and invited rooms) and `neoment--room-member-name` (after joined and invited rooms). These are what the shared renderer uses for the room name and sender names. `neoment-has-room`, `neoment-get-room`, `neoment--any-room` and `neoment-rooms` are unchanged, so membership checks, the rooms list, pickers and storage never see a preview room. Joined rooms take precedence, so a room joined while its preview is open resolves to the real room.

Preview buffers leave `neoment--room-id` **nil**. All send paths read `neoment--room-id`, so none of them can address the previewed room from a preview buffer. A small accessor `neoment-room--buffer-room` (preview struct in a preview buffer, else `(neoment-has-room neoment--room-id)`) replaces `neoment-get-room neoment--room-id` / `neoment-has-room neoment--room-id` in the read-only helpers the preview binds: `neoment-room-message-at-point`, `neoment-room-show-event`, `neoment-room--goto-message`, `neoment-room--load-and-find`, `neoment-room-toggle-reply-quote`, and neoment-media.el's `neoment-media-add-images`, `neoment-media--create-image` and the hover popup's room id. Without this, `neoment-get-room nil` in media would create a room with id nil in the joined rooms.

Alternatives considered:
- *Put the preview in `neoment-client-rooms` with a flag.* Every consumer (`neoment-rooms`, rooms list, pickers, storage, sync, `neoment-user-rooms`, `neoment-room-is-member-p`) would need to skip it. Rejected: same "guard everywhere" problem as for send paths.
- *Let-bind a "current preview room" that `neoment-has-room`/`neoment-get-room` fall back to.* Breaks in async callbacks that run outside the binding, and a buffer-local variant leaks into timers and sync callbacks that run with the preview as current buffer (a sync after joining could then write the joined room's events into the preview struct). Rejected.
- *Pass the struct everywhere and drop id lookups from rendering.* Sender names and room names are looked up by id in ~10 places across client, events and room; the registry keeps that untouched.

### 3. A backstop for send commands run by name

Since `neoment--room-id` is nil in a preview, the send commands would mostly fail, but not cleanly (`neoment-room-redact` would ask for a reason first, then build a request for room nil). One helper, `neoment-room--ensure-room-buffer`, mirroring `neoment-space--ensure-buffer`, signals `Not in a room buffer` unless the current buffer is a `neoment-room-mode` buffer with a room id. The interactive write commands call it first: compose, reply, edit, open-thread (when it would start one), react-emoji/-text, toggle-reaction-at-point, redact, set-read-marker, leave, and the two upload commands in neoment-media.el. This is one line per command with no logic, and only matters for `M-x`; the keymap allowlist and nil room id are the real protection. Tests assert that each of them sends nothing in a preview.

### 4. What is fetched

- Alias → `GET /_matrix/client/v3/directory/room/{alias}` (new `neoment-api-resolve-alias`); its `servers` join the `via` list.
- `neoment-api-room-summary` (existing, with `via`) for name, canonical alias, topic, `world_readable`, `join_rule`, `room_type` and `membership`. `world_readable` false → cannot preview, without requesting messages; `room_type` `m.space` → open the space buffer; `membership` `join` → open the room. A failed summary is tolerated (servers without MSC3266).
- `GET /rooms/{id}/messages?dir=b&limit=20&filter={"lazy_load_members":true}` without `from`. The `state` of the answer then holds the member events of the page's senders, which `neoment-events-handle-multiple` stores as member names in the preview struct (as history already does).
- **Not** `GET /rooms/{id}/state`, as the issue suggested: in large public rooms (the ones a directory lists) the full state holds every member event and runs to megabytes. The summary plus lazy-loaded members give everything the buffer shows.

The summary and the first page are requested in sequence (summary first), because the summary decides whether a page is requested at all; the cost is one round trip.

History is generalized by extracting `neoment-room--fetch-history (room callback &optional first-query)` from `neoment-room-load-history`, which keeps its signature and calls it with `(neoment-get-room room-id)`. The preview passes its struct and, for the first page, a query with the filter and no `from`. `P` then uses `prev-batch` like a room does.

### 5. Refresh, re-render and lifetime

- Re-render: a function on `neoment-client-room-changed-functions` schedules (`neoment-ui-schedule`) a re-render of the preview buffers of that room id (all previews when nil). That covers fetched reply quotes and profile names. Sync never touches the preview struct, so there are no other triggers.
- `g`: the old struct's reply-cache entries are dropped before the fetch runs again (they are keyed by room id, so dropping them later would drop the new page's too); then a fresh struct replaces the old one (registry and buffer-local).
- Kill (`q`, `kill-buffer`, `neoment-quit`): a buffer-local `kill-buffer-hook` removes the registry entry and calls `neoment-events-forget-room-replies` on the struct (the global reply cache is keyed by `"<room-id> <event-id>"`), unless a tracked joined room with that id now exists, whose entries must stay.
- One preview buffer per room id; previewing again shows and reloads it.
- `neoment-preview-mode` is added to `neoment--buffer-modes`.

### 6. Joining from a preview

The decision in `neoment-room-directory-enter` (member / invited / knock / knock_restricted / join) moves into `neoment-rooms-join-or-knock (room-id &key alias join-rule via is-space on-joined)` in neoment-rooms.el; the directory's `RET` calls it with the entry's fields (behaviour unchanged, covered by the existing directory tests). `neoment-rooms-join-or-open` gains an optional `on-joined` callback, run with the joined id before the room opens. The preview's `j` calls `neoment-rooms-join-or-knock` with the join rule and alias from the opener (directory/space entry) or the summary, the accumulated `via`, and an `on-joined` that kills the preview buffer. The cannot-preview question (Join/Cancel or Knock/Cancel) is asked through `neoment--defer` and, on Join/Knock, uses the same function, so the flow is identical whichever way the user gets there.

### 7. Entry points

- `neoment-preview-room (target &optional via join-rule alias)`: autoloaded; interactive reads only the target. It opens buffers in `neoment-rooms-target-window`, like rooms and the directory.
- Directory `p`: entry's room id, `neoment-room-directory--via`, `join_rule`, canonical alias, and `world_readable` (false → cannot-preview question directly). `[preview]` marker from `world_readable`.
- Space `p`: `neoment-space--tree` adds `:world-readable`, `:join-rule` and `:alias` to each item; `p` passes them with the item's `:via`. `Preview` bubble from `:world-readable`.
- Both: joined → open; space → `neoment-space-open` (the existing read-only view of a space; for the directory, as for `RET`, `is-space` comes from the entry).

## Risks / Trade-offs

- [Synapse cannot preview rooms it is not in, even world-readable ones from another server's directory] → treated as "can't be previewed" with the join/knock offer; the `[preview]` marker only means world readable, and the spec says so.
- [The shared renderer grows a `read-only` parameter and a dynamic variable for reaction keymaps] → kept to the four decorations listed; tests render the same room both ways and compare the message lines.
- [A future room-buffer feature that looks rooms up with `neoment-get-room neoment--room-id` would create a nil room when called from a preview] → only commands bound in the preview map run there; the accessor is documented as the way for code shared with previews.
- [The registry is consulted for names after joined/invited rooms, so a stale preview could name a room the user left] → the entry lives only as long as its buffer.
- [Media fetched in a preview lands in the shared media cache] → that cache is keyed by mxc URL, holds no room data and is already cleared by `neoment-clear-cache`; accepted.
- [No live updates] → `g` reloads; polling can be added later without spec changes to existing behaviour.

## Migration Plan

None: new command, new buffer type, two new keys on free bindings. The storage format does not change.

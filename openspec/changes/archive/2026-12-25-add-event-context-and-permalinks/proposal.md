# Proposal

## Why

A message that is not loaded can only be reached by paging back from the live end. `R` pages 20 events at a time and asks a question for each page. Pinned messages and search results ask once and then page back without asking. Jump to date pages back 100 events at a time. For a message from last month, any of these can take dozens of round trips. Matrix permalinks (`https://matrix.to/#/!room:server/$event`, `matrix:roomid/...`) open in the web browser, so a link to a message in a room the user is in sends them out of Emacs (issue #321).

`GET /rooms/{roomId}/context/{eventId}` returns a window of the timeline around any event in one request. `GET /rooms/{roomId}/messages?dir=f` pages forwards from it. Together they let the room buffer show a detached window of the timeline and page it older and newer until it joins the live end again.

## What Changes

- **Detached timeline window.** A room can hold one detached segment: a contiguous run of events loaded around a target event, with its own backward and forward tokens. While it exists, the room buffer shows only that run. Sync, gap filling and the existing history pages keep feeding the live timeline. When the two runs share an event, or a forward page reaches the live end, they merge, and the buffer shows the live timeline again with point on the same message. When the buffer returns to live or is killed, the messages only the detached segment held are dropped.
- **Context request.** New `neoment-api-room-context` (`/context`, `limit=20`, lazy-loaded members). Its events and state are applied as history (`is-history`), so last activity, unread counts and current room state do not change. The existing history path already ignores old state, so no new state filter is needed.
- **One entry point to go to any event.** New public `neoment-room-goto-event (room-id event-id &optional via)`. It opens or selects the room buffer. A target the buffer shows is a plain jump with no request. A thread reply opens its thread buffer. Any other target is fetched with `/context` and the buffer switches to the detached window with point on it. A 404 or 403 shows `The message could not be found or you cannot see it` and leaves the buffer as it was.
- **Existing "go to event" features use it.** `R` (go to replied message), pinned messages (`v`, `RET` on a pin notice), search results (`RET`) and jump to date (`j`) all reach an unloaded event through it. **BREAKING (behaviour)**: the "load more messages?" questions and the page-until-found loops are removed (`neoment-room--load-and-find`, `neoment-room--offer-load-to-pinned`, `neoment-room--load-until-event`). A pinned or found thread reply whose root is not loaded opens its thread at once instead of first loading room history up to the root.
- **Paging the window.** `P` pages the segment the buffer shows backwards. New `>` (`neoment-room-load-newer`) pages a detached window forwards. In the live view `>` keeps `special-mode`'s `end-of-buffer`. New `.` (`neoment-room-goto-live`) returns to the live timeline, point at the end, mark on the message where the jump started. Both commands are added to the *Navigate* group of `neoment-room-menu`. A line at the bottom of a detached view names both keys, and `RET` on it loads newer messages.
- **Detached view rendering.** The header line says older messages are shown and names the key to return. The typing line, local echoes and missing messages lines are not shown in a detached view. The unread marker and read receipts are placed only when their event is in the window. Sending a main-timeline message from a detached view returns the buffer to live, where its echo is shown.
- **Read state.** Automatic read marking does not run while the room buffer shows a detached window. `m` still sets the marker explicitly.
- **Permalinks.** New `neoment-permalink.el` with `neoment-permalink-parse` (matrix.to and `matrix:` room and event links, `via` included; user links are not permalinks) and the autoloaded command `neoment-open-permalink`. `o` on a room or event permalink, and the link chooser of `o`, open it in Emacs: a joined room goes to the event (or opens the room), and an unjoined room offers to join through the link's `via` servers and then goes to the event. New user option `neoment-open-permalinks-in-emacs` (default `t`). Set to nil, links go to `browse-url` as today.

## Capabilities

### New Capabilities
- `permalinks`: parsing Matrix permalinks, opening them in Emacs from `o` and from `neoment-open-permalink`, joining unjoined rooms through `via`, and the user option.

### Modified Capabilities
- `room-timeline`: new requirements for the detached window (context request, rendering, header, bottom line, forward pagination, merging, return to live, dropping, read marking, unread marker and receipts, sending), the go to event entry point, and event-in-thread and not-found cases. "History pagination" pages the segment shown. Jump to date reaches its event through `/context` ("Loading history to reach the found event" is replaced, "Jump to date mark" changes).
- `message-actions`: "Load history to find replied message" is replaced by "Go to an unloaded replied message". New requirements for the `>` and `.` keys and their menu entries. `R` in a thread buffer goes to a parent outside the thread in the room buffer.
- `pinned-messages`: "Load history to reach a pinned message" is replaced by a context jump. "Jump to a pinned thread reply" no longer loads room history up to the root.
- `message-search`: "Load history to reach a result" is replaced by a context jump. "Jump to a result" changes for a thread reply whose root is not loaded.

## Impact

- `neoment-client.el`: new `neoment-segment` struct and a `detached` slot on `neoment-room` (in memory only, cleared by `neoment-room-set-tracked`). `prev-batch` stays the live timeline's back token, so `neoment-storage.el`, `neoment-gap.el` and `neoment-preview.el` need no token changes. Storage does not save `prev-batch` or the timeline today.
- `neoment-http.el`: `neoment-api-room-context`.
- `neoment-events.el`: recording which timeline event ids a page brought, for segment membership and merging.
- `neoment-room.el`: context loading, segment pagination (`neoment-room--paginate`), merge and drop, view filtering in rendering, the header line, the bottom line, read-marking guard, `neoment-room-goto-event`, `neoment-room-load-newer`, `neoment-room-goto-live`, the keymap and menu, `R`, the pinned, search and jump to date paths, and removal of the page-until-found helpers.
- `neoment-sync.el`, `neoment-gap.el`: live pages report their event ids so a detached window they reach merges.
- `neoment-compose.el`: return to live after sending from a detached view.
- `neoment-media.el`: permalink dispatch in `neoment-room-open-attachment` and its link chooser.
- New `neoment-permalink.el`, required by `neoment.el`. `neoment-config.el`: `neoment-open-permalinks-in-emacs`.
- `README.md`: key tables, menu, options, and the permalink section.
- Tests: `test/neoment-room-test.el`, `test/neoment-actions-test.el`, `test/neoment-search-test.el`, `test/neoment-preview-test.el`, `test/neoment-gap-test.el`, `test/neoment-media-test.el`, and a new `test/neoment-permalink-test.el`.
- Server support: `/context` and `dir=f` exist on every `v3` server. No capability check is needed.
- Out of scope: recording `limited` sync gaps as segments (`neoment-gap` already handles them), copying a permalink of a message, jumping inside preview (peek) rooms, and server-side search, jump to date and pinned messages as features (they exist and are only rerouted here).

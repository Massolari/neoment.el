# Proposal

## Why

Neoment can only join a room whose id or alias the user already knows (`neoment-join`) or a room listed in a space (`neoment-space.el`); nothing lets the user discover rooms. Element's "Explore rooms" dialog shows the homeserver's public room directory, and issue #213 asks for the same in Neoment: browse and search the user's own homeserver's directory and join from it, entirely from the keyboard.

## What Changes

- New command `neoment-room-directory` (autoloaded), requiring a login. It opens (or shows again) the buffer `*neoment: room directory <server>*` in the new `neoment-room-directory-mode` (derived from `special-mode`, with `hl-line-mode`) and immediately lists the server's public rooms in server order (popular first), with no prompt.
- One line per room: name (`name`, else `canonical_alias`, else `room_id`; the alias also shown when it differs from the name), markers `[joined]`, `[invited]`, `[space]`, `[knock]`, the shortened member count (`999`, `1.2k`, `12.3k`, `1.1M`) and the first topic line truncated to the window. Each line carries the room's data as a text property, so every command acts on the room at point.
- Header line `<server> — "<term>"` or `<server> — popular rooms`.
- Keys: `RET` (open / open space / invite prompt / knock flow / Join-Cancel then join / load more on the `Load more…` line), `i` (details buffer), `s` (search with its own minibuffer history; empty term returns to the popular rooms), `+` (next page), `g` (rerun the current search from the first page), `q` (quit the window), `/` (open the directory), `f` / `F` / `l` / `?` as in the space buffer.
- Paging: 30 rooms per page; a `Load more…` line when the response has `next_batch`; nothing loads by itself; a `Loading…` line during a request while the buffer stays usable.
- Since knocking (#216) has landed (`neoment-knock`, `neoment-room--knock`), `RET` on a `[knock]` room runs the knock flow (question, optional reason, knock request) instead of an "unsupported" message.
- Stale responses (from an older search, reload or buffer reset, including page requests carrying an old `next_batch`) are dropped with a per-buffer load counter.
- Errors are reported with `neoment-notify--error` and `neoment-http-error-message`; `M_LIMIT_EXCEEDED` gets a "try again later" message.
- New API function `neoment-api-public-rooms (&key server search since limit callback)` in `neoment-http.el` (`POST /_matrix/client/v3/publicRooms`), taking `server` for #215 but always called with nil here.
- Entry points: `/` in `neoment-rooms-mode-map`, the `room_directory` subcommand in `neoment-subcommands`, and "Room directory" in the Rooms column of `neoment-menu`.
- `neoment-quit` kills the directory buffer and its details buffer (modes added to `neoment--buffer-modes`).
- Shared helpers extracted from `neoment-space.el`: the join-or-open action, the stale-load check and keeping point on the same item across re-renders. Joining an unjoined space from the space buffer now opens it as a space (it currently opens as a room until sync knows the room type).

## Capabilities

### New Capabilities
- `room-directory`: browsing and searching the homeserver's public room directory, paging through it, and opening, joining or knocking on its rooms from the directory buffer.

### Modified Capabilities
- `rooms-list`: the room list binds `/` to open the room directory.
- `spaces`: after joining an unjoined space item, it opens as a space buffer rather than a room buffer.

## Impact

- New file `neoment-room-directory.el`; required from `neoment.el`.
- `neoment-http.el`: new `neoment-api-public-rooms`.
- `neoment-rooms.el`: `/` binding, new shared helpers (`neoment-rooms-join-or-open`, `neoment-ui-load-current-p`, `neoment-ui-replace-text`), optional IS-SPACE argument to `neoment-rooms-open-room`.
- `neoment-space.el`: `neoment-space-enter`, `neoment-space--insert` and `neoment-space--load-current-p` rewritten on top of the shared helpers, no other behavior change.
- `neoment.el`: subcommand, menu entry, `neoment--buffer-modes`, require.
- `README.md`: command, keys table, Evil snippet.
- New tests `test/neoment-room-directory-test.el`; small additions to `test/neoment-finishing-test.el` and `test/neoment-quit-test.el`.
- Out of scope: other servers' directories (#215), live search, avatars, directory suggestions in `neoment-join`, previews/peeking, publishing to the directory, third-party networks.

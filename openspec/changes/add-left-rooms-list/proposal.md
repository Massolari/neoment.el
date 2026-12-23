# Proposal

## Why

Since #309 the user can choose between "Leave" and "Leave and forget", but inside Neoment both look the same: the room disappears. A room that was left but not forgotten (by choice, because the forget request failed, because it was left from another client, or before #309) cannot be seen again, so the user has no later chance to forget it or to join it again (issue #337).

## What Changes

- New command `neoment-left-rooms` that opens the buffer `*neoment: left rooms*`, listing the rooms the user left, was kicked from or was banned from, and has not forgotten. Left rooms stay out of the main room list.
- The list comes from a one-off `GET /_matrix/client/v3/sync`, sent only when the buffer is created or reloaded: no `since`, `timeout=0`, `set_presence=offline`, and an inline filter with `room.include_leave: true`, a one-event timeline of membership events, a few state types with lazy-loaded members, presence, account data and ephemeral events filtered out, and the joined and invited rooms excluded with `room.not_rooms` while there are few enough of them. Only `rooms.leave` is read. The response does not change the client's rooms, the main sync token or the main sync filter.
- One line per room: the name (else the canonical alias, else the room id), what happened (`left`, `kicked by <who>`, `banned by <who>`, `unbanned by <who>`, rejected or withdrawn invites and knocks, plus `: <reason>` when there is one) and the date of the membership event.
- Keys, all acting on the room at point: `f` forgets the room after a yes/no question naming it, and removes the line only once the forget succeeded; `j` joins the room again and opens it, or shows the server's error and keeps the line; `n`/`p` move to the next/previous room; `g` reloads; `q` quits the window; `?` describes the mode.
- Loading, empty and error states in the buffer. A late response (after a reload, a killed buffer, a logout or an account switch) is dropped. The buffer is killed when the session ends (logout or login as another account), so it never stays loading or shows another account's rooms.
- Entry points: `M-x neoment-left-rooms`, the `neoment-command` subcommand `left_rooms`, and a "Left rooms" entry in the Rooms column of `neoment-menu`. `neoment-quit` kills the buffer.
- README: the command, its keys, and what forgetting removes.

## Capabilities

### New Capabilities
- `left-rooms`: the list of rooms the user left, was kicked or banned from and has not forgotten: its request, rendering, states, the forget and join actions on the room at point, keys and entry points.

### Modified Capabilities
<!-- None: the main sync, the room list and the leave/forget flow keep their requirements. -->

## Impact

- New file `neoment-left-rooms.el`, required from `neoment.el`; new tests `test/neoment-left-rooms-test.el`.
- `neoment-http.el`: a new `neoment-api-left-rooms` request function (the sync request with its own filter and query). `neoment-api-forget` (from #334) and `neoment-rooms-join-or-knock` are reused.
- `neoment-rooms.el`: `neoment-rooms-join-or-knock` gains a `:name` key naming the room in join messages (existing callers unchanged).
- `neoment.el`: `neoment-subcommands`, `neoment-menu` and `neoment--buffer-modes` gain the new command and mode.
- `README.md`: command table and a "Left rooms" section under Keys.
- `neoment-sync.el`: `neoment-sync--knock-name` is renamed to the public `neoment-sync-room-name-from-state` and `neoment-sync--forget-text` to the public `neoment-sync-forget-text`, both reused by the new module; the main sync filter and its processing of `rooms.leave` are unchanged.

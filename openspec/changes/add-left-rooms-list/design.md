# Design

## Context

See proposal.md for the motivation and specs/left-rooms/spec.md for the behavior.

- The main sync (`neoment-sync.el`) uses a fixed inline filter without `include_leave`, and `neoment-sync-process` applies a whole response to `neoment--client` (rooms, knocks, invites, token, gaps, hooks). The left rooms request must not go through it.
- `neoment-api-request` already drops a callback when the client it was sent for is no longer `neoment--client`, which covers logout (the client is reset) and account switches; a dropped callback would leave the buffer loading, so the buffer is killed on `neoment-client-reset-hook`, as the message search buffers are.
- `neoment-room-directory.el` is the model for a keyboard list buffer: buffer-local state, a load counter checked with `neoment-ui-load-current-p`, a pure render function returning the text, `neoment-ui-replace-text` keeping point on the same item, a text property carrying the entry on each line, `special-mode` with `hl-line-mode`, and the buffer shown in `neoment-rooms-target-window`.
- Reusable pieces: `neoment-api-forget` (from #334), `neoment-rooms-join-or-knock` (join with `:confirmed t`, knock rules, member-already-opens, open-when-free), `neoment-sync--room-key`, `neoment-sync--knock-name` (name from a list of state events: name, else canonical alias or first alt alias, else room id) and `neoment-sync--forget-text` (the forget result messages), `neoment-http-error-message`, `neoment-room-time-zone`.

## Goals / Non-Goals

**Goals:**
- A request that is cheap enough for accounts with many rooms and never touches client state.
- The same list-buffer conventions as the room directory, so keys, point handling and stale responses behave the same.

**Non-Goals:**
- Reading the history of a left room (`RET`, read-only room buffer): the follow-up in the issue.
- Caching the list between Emacs sessions, or updating it live from the main sync. The list is a snapshot refreshed with `g`.
- Bulk forget.

## Decisions

### A separate module, `neoment-left-rooms.el`
One file with the request handling, rendering, mode and command, like `neoment-room-directory.el`. The request itself is a small `neoment-api-left-rooms (not-rooms callback)` in `neoment-http.el`, next to the other `neoment-api-*` functions, so tests can stub `neoment-http-request` as usual.
*Alternative*: put it in `neoment-sync.el`. Rejected: the sync module owns the loop and its state; this request shares none of it.

### Request shape
`GET /_matrix/client/v3/sync` with `filter=<JSON>`, `timeout=0`, `set_presence=offline`, no `since`, no `full_state` (an initial sync returns full state anyway), and `:timeout 120` on the client side (an initial sync of a big account can take long; the main sync's 45 s is for long polls).
`set_presence=offline` matters: omitting it would mark the user online and override an `unavailable` status chosen by the user.
The filter is built as an alist and encoded with `neoment-json-encode`:

```json
{"presence":{"not_types":["*"]},
 "account_data":{"not_types":["*"]},
 "room":{"include_leave":true,
         "not_rooms":["!joined:s", "..."],
         "account_data":{"not_types":["*"]},
         "ephemeral":{"not_types":["*"]},
         "state":{"lazy_load_members":true,
                  "types":["m.room.name","m.room.canonical_alias","m.room.create",
                           "m.room.join_rules","m.room.member"]},
         "timeline":{"limit":1,"lazy_load_members":true,"types":["m.room.member"]}}}
```

The timeline keeps only member events with limit 1: for a left room the timeline ends at the user's own leave or ban, so that single event is the one the status needs. Lazy loading then brings the sender's member event into the state, which gives `<who>`'s display name. The state types are the ones needed for the name, the space flag (`m.room.create` `type`) and the join rule used by `j`.

### `not_rooms` only up to 50 rooms
`not_rooms` keeps joined rooms out of the response, but the filter travels in the URL; room ids are about 30–60 characters URL-encoded, so 50 ids keep the URL near 4 KB, under common 8 KB request-line limits.
*Alternatives*: upload the filter with `POST /user/{userId}/filter` and pass its id (one more request, and a filter id to cache per account); always send every id (URLs can exceed server limits on big accounts). Above the threshold, the narrow state and timeline filters already keep joined rooms small, and only `rooms.leave` is read.

### Response parsing is pure
`neoment-left-rooms--entries (response user-id)` turns `rooms.leave` into a list of plists `(:room-id :name :status :date :timestamp :space :join-rule :via)`, sorted as the spec says, without touching any global state. This is what the tests drive directly, and it is what keeps the client untouched: the response never reaches `neoment-sync-process`, `neoment-get-room` or the client token.
- Membership event: last `m.room.member` with `state_key` = user in the timeline, else in the state (same search as `neoment-sync--removal-event`, but also accepting events without a leave/ban check so a status is always derived).
- Previous membership: `unsigned.prev_content.membership`, used to tell rejected/withdrawn invites, withdrawn/declined knocks and unbans from leaves and kicks.
- `:via`: the server part of the room id (when it has one; v12 room ids may not) and of the sender of the membership event. `neoment-api--via` adds the user's server and `matrix.org`.
- Name: `neoment-sync--knock-name` already implements the name → alias → room id fallback over a list of state events; reuse it, renaming it to a non-private `neoment-sync-room-name-from-state` (keeping the knock caller) so a module does not call another's `--` function.

### Buffer state and loads
Buffer-local: `--entries`, `--loading`, `--failed` (nil, t or the error line), `--load` (counter) and `--client` (the client the list was loaded for). A response is applied only when `neoment-ui-load-current-p` holds and `--client` is still `neoment--client`; `neoment-api-request` already drops callbacks of a replaced client, the explicit check is a second guard. `neoment-left-rooms--kill-buffer` on `neoment-client-reset-hook` kills the buffer when the session ends (logout, login as another account), like `neoment-search--kill-buffers`: a request in flight at the reset never answers, so the buffer would otherwise stay `Loading…`, or list the previous account's rooms, and `neoment-left-rooms` would reuse it. `f` and `j` compare `--client` with `neoment--client` before sending anything.

### Rendering
`neoment-left-rooms-render (entries loading failed width)` returns the text, as the directory does. Columns: name padded/truncated to at most 40 columns with `…`, the date (`%Y-%m-%d %H:%M`, 16 columns, blank when unknown), then the status truncated to the remaining width. Each room line carries the entry in the `neoment-left-rooms-room` property; `neoment-ui-replace-text` keyed on the room id keeps point. After a line is removed, the buffer is re-rendered with the same line number as fallback, which gives the "next room" behavior of the spec.

### Actions reuse existing flows
- `f`: `yes-or-no-p` (as the removal notice does, since forgetting cannot be undone) then `neoment-api-forget`; the callback removes the entry by room id (if the buffer is live and the entry still listed) and re-renders. Messages come from `neoment-sync--forget-text`, made public as `neoment-sync-forget-text` so the module does not call another's `--` function.
- `j`: `neoment-rooms-join-or-knock` with `:confirmed t`, `:name` (the entry's name, a new key passed as the display name to `neoment-rooms--join` / `neoment-rooms-join-or-open`, never as the knock target; existing callers do not pass it), `:join-rule`, `:via`, `:is-space` and `:on-joined` removing the line. This brings the existing behaviors for free: an already joined room just opens, `knock` asks only a reason, `knock_restricted` offers a knock on `M_FORBIDDEN`, errors read `Error joining room: <e>`, and the room is not opened over a busy minibuffer.
*Alternative*: ask "Join this room?" first, as `RET` in the directory does. Rejected: `j` is an explicit key in a list whose only purpose is acting on these rooms.

### Keys and entry points
`f` forget, `j` join, `n`/`p` `next-line`/`previous-line` (as in the sessions buffer), `g` reload (also `revert-buffer-function`), `q` `quit-window`, `?` `describe-mode`; `RET` stays unbound for the read-only history follow-up. `neoment-subcommands` gets `("left_rooms" . neoment-left-rooms)`, `neoment-menu` gets `("x" "Left rooms" neoment-left-rooms)` in the Rooms column (`x` is free there), and `neoment--buffer-modes` gets `neoment-left-rooms-mode` so `neoment-quit` kills the buffer.

## Risks / Trade-offs

- [The request is slow or large on big accounts] → it is asynchronous, only sent on open and `g`, narrowed by filters, and abandoned after 120 s; the main sync keeps running.
- [Without `not_rooms` above 50 rooms, joined rooms still come back] → their state and timeline are narrowed to a few event types; only `rooms.leave` is read.
- [Left rooms may have little state, so names can be missing] → the room id fallback; the status and date still identify the room.
- [Some servers may not return old left rooms on an initial sync, or may cap them] → nothing to do client-side; the list shows what the server returns.
- [The snapshot goes stale (a room forgotten or rejoined from another client)] → `g` reloads; a refused forget or join shows the server's error and keeps the line.
- [Renaming `neoment-sync--knock-name` and `neoment-sync--forget-text`] → few callers in `neoment-sync.el`; mechanical renames.

## Open Questions

- The menu key `x` and the 50-room `not_rooms` threshold are easy to change later without touching the behavior described in the specs beyond the number.

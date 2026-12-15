# Design

## Context

See proposal.md for the motivation. Relevant current code:

- `neoment-join` (`neoment-room.el`) decides between DM, "already joined" (`neoment-room-is-member-p` for `!ids`, `neoment-room-aliases` of joined rooms for aliases) and `neoment-api-join`. On any error it shows `Failed to join room <x>: <e>` through `neoment-notify--error`.
- `neoment-api-join` (`neoment-http.el`) posts to `/_matrix/client/v3/join/<encoded>` with `:query ((via . (server-name "matrix.org" ...)))` and returns `(:ok ROOM-ID)` / `(:error ERR)`. `ERR` is a plist with `:status`, `:errcode`, `:error`; `neoment-http-error-message` turns it into text.
- `neoment-client` (`neoment-client.el`) holds `rooms` and `invited-rooms` hash tables. `neoment-sync-process` (`neoment-sync.el`) handles `rooms.invite`, `rooms.join`, `rooms.leave` and ignores `rooms.knock`. `neoment-sync--process-left` only acts on rooms that `neoment-has-room` / `neoment-has-invited-room` know.
- The room cache (`neoment-storage-cache-json` / `neoment-storage-load-cache-json`) persists `sync_token`, `rooms` and `invited_rooms`. Because the sync token is persisted, an incremental sync after a restart does not resend `rooms.knock` for an unchanged knock, so the knocked state must be persisted too, or it is lost on every restart.
- In the Matrix protocol an accepted knock becomes an **invite** (the room moves from `rooms.knock` to `rooms.invite`); the user then joins as for any invite. `neoment-events.el` already renders "had their knock to the room accepted by" for `knock` → `invite`.
- `neoment-subcommands` and `neoment-menu` live in `neoment.el`; `test/neoment-finishing-test.el` checks every subcommand is a command and that autoloaded commands appear in README.md.
- HTTP callbacks run from process filters. Prompts that start from a callback go through `neoment--defer` elsewhere (sync acknowledgement, OAuth), so they run from the command loop.

## Goals / Non-Goals

**Goals:**
- Knock from the keyboard with one command, and recover from a refused join without retyping the room.
- Keep a knocked set that survives restarts and that the room directory (#213) can query by room id.

**Non-Goals:**
- A "Knocked" section in the room list, or cancelling a knock from neoment.
- Auto-joining the invite that follows an accepted knock.
- Detecting the join rule before the first join attempt.
- Unstable/legacy room summary endpoints.

## Decisions

### 1. Knocked set: a hash table `room-id -> name` on the client

Add a `knocked-rooms` slot (`make-hash-table :test 'equal`) to `neoment-client`, next to `invited-rooms`, with small helpers in `neoment-client.el`:
- `neoment-room-knocked-p (room-id)` → non-nil when knocked (nil without a client),
- `neoment-knocked-room-ids ()` → list of ids,
- `neoment-knocked-room-name (room-id)`,
- `neoment-client-set-knocked (room-id name)` / `neoment-client-clear-knocked (room-id)`.

The value is the display name only (from `knock_state`: name, else canonical alias / first `alt_aliases`, else the id; for a knock sent from `neoment-knock`, the typed id or alias until sync provides better). It is needed for the "declined" message, and it is what a future Knocked section would show.

*Alternatives:* a full `neoment-invited-room`-like struct (members, topic, avatar) is more than any current consumer needs; a plain id list cannot name the room in the declined message. Knocked rooms are deliberately **not** added to `rooms` or `invited-rooms`, so the room list, pickers, `neoment-user-rooms`, and notifications are unaffected.

`neoment-remove-room` also clears the knocked entry, so every removal path (leave, "Not a known room") stays consistent. A new client (`neoment-client-reset`) starts with an empty table, so no extra reset hook is needed.

### 2. Sync: a `neoment-sync--process-knocked` step, then clearing in the existing steps

- `neoment-sync--process-knocked` runs first in `neoment-sync-process` (spec: Processing order). For each room it reads `knock_state.events` for the name and calls `neoment-client-set-knocked`, inside `neoment-events--guard` like the other steps, and returns the ids so `neoment-sync-after-functions` sees them (consumers such as the directory can refresh markers from there; no room buffer exists for them, so nothing else re-renders).
- `neoment-sync--process-invited` and `neoment-sync--process-joined` clear the knocked entry of each room they handle.
- `neoment-sync--process-left` gains a branch for a room that is knocked but not otherwise known: compute the removal event with `neoment-sync--removal-event` (timeline, then state, as today), clear the entry, and, when not initial and the event's sender is not the user, show `neoment-notify--message` "Your knock on <name> was declined", or "Your knock on <name> was declined and you were banned" when the event's membership is `ban`. It does not call `neoment-remove-room` (no room exists), so no removal hooks run and no buffers are killed. The id is returned with the removed ids.

*Alternative:* treating knocked rooms as "known" in the existing branch would run the removal hooks and the acknowledgement dialog, which are about rooms with buffers; a plain message fits a request that never got a room.

### 3. Persist as `knocked_rooms` in `cache.json`

`neoment-storage-cache-json` writes `(knocked_rooms . ((ID . NAME) ...))`; `neoment-storage-load-cache-json` reads it with `(alist-get 'knocked_rooms data)`, which is nil for older caches, so they load with an empty set. No version bump.

### 4. `neoment-api-knock (id-or-alias reason via callback)`

In `neoment-http.el` next to `neoment-api-join`. The `via` list computation is extracted into a helper (`neoment-api--via (via)`) used by both, so they cannot drift. The body is `((reason . REASON))` when REASON is a non-empty string, else an empty JSON object; the implementation must verify how `neoment-api-request` encodes an empty `:json` (nil may mean "no body") and pass an explicit empty object (e.g. `(make-hash-table)` or the encoder's empty-object form) if needed, since the endpoint expects a JSON body. On success it records the knocked entry (name = id-or-alias) unless the room is already knocked (sync may have recorded it with its real name before the response arrives), and calls back with `(:ok ROOM-ID)`, mirroring how `neoment-api-join` updates `invited-rooms` itself.

### 5. `neoment-api-room-summary (id-or-alias via callback)`

`GET /_matrix/client/v1/room_summary/<encoded>` with the same `via` query; calls back with the parsed object or the error. Used only after a refused join, so servers that lack it simply keep today's behaviour.

*Alternatives considered:*
- Offer a knock on **every** `M_FORBIDDEN` join: would also prompt for invite-only and banned cases, where knocking is pointless or refused; misleading.
- Parse the server's error text: not part of the spec and differs between servers.
- Look up `m.room.join_rules` via `/rooms/{id}/state`: requires membership or world-readable history, so it fails for exactly these rooms.

### 6. `neoment-join` → knock flow, and join-then-knock for `knock_restricted`

The `t` branch of `neoment-join` keeps calling `neoment-api-join`. Its error callback becomes: if `:errcode` is `M_FORBIDDEN`, request the summary; if its `membership` is `ban`, show the join error (a banned user cannot knock); if its `membership` is `knock`, or its `room_id` is already knocked locally, show `You already knocked on <x>; waiting for a member to accept`; otherwise, if its `join_rule` is `knock` or `knock_restricted`, `neoment--defer` a function that asks `y-or-n-p "This room requires knocking. Knock? "` and on yes runs the shared knock flow; in every other case show the existing `Failed to join room <x>: <e>` with the **join's** error.

Since the join is always tried first, the `knock_restricted` join-then-knock behaviour requested in the issue falls out of this flow at no extra cost: a user in an allowed room joins; anyone else is offered a knock. This is why the full fallback is implemented rather than the "always knock" limitation. `neoment-knock` itself never tries a join first: the user asked explicitly to knock, and the server accepts knocks on `knock_restricted` rooms.

The prompt is deferred so `y-or-n-p` and `read-string` run from the command loop, not from the HTTP process filter (the `neoment-sync--acknowledge` precedent), and so tests can stub `run-at-time` or call the deferred function directly. Since it runs from a timer, an error there (e.g. a minibuffer already active with `enable-recursive-minibuffers` nil) or a quit would otherwise be lost; the deferred function catches both and shows the join error followed by ` (run M-x neoment-knock to knock)`.

### 7. Shared knock flow in `neoment-room.el`

`neoment-knock (target reason)`: interactive spec reads `Room id or alias: ` and `Reason (optional): `. Body (target trimmed): login check → empty target → target starting with `@` (a user, not a room) → "already joined" check (the joined id is computed once) → already invited (`neoment-has-invited-room`: accept the invite instead) → `neoment-room--knock (target reason)`. The rejections send nothing. The "already joined" lookup is extracted from `neoment-join` into `neoment-room--joined-id (target)` and used by both. `neoment-room--knock` calls `neoment-api-knock` and shows the success/failure messages; `neoment-join`'s deferred prompt calls it after reading the reason.

Success text is `Knocked on <x>; you'll be invited once a member accepts` rather than the issue's "you'll join once a member accepts", because acceptance produces an invite that appears in the room list's Invited section, where `RET` joins it (see Context). The failure text `Failed to knock on room <x>: <e>` mirrors the join message; `M_FORBIDDEN` texts from the server ("You are banned...", "You are not allowed to knock...") are shown as-is.

### 8. Entry points

`("knock" . neoment-knock)` after `"join"` in `neoment-subcommands`; `("k" "Knock on a room" neoment-knock)` after `j` in the Rooms column of `neoment-menu` (`k` is unused there). `neoment-knock` gets `;;;###autoload`. README's command table gains a row, and the autoloaded-commands list in `neoment-readme-symbols-exist` gains `neoment-knock`.

### 9. No "Knocked" room list section (for now)

A section needs its own line type in `neoment-rooms.el` (grouping, sorting, icons, the `neoment-invited`-style text property), an `RET` action (cancel = `POST /rooms/<id>/leave`, which today also calls `neoment-remove-room`), and key help. That is not trivial, and the directory (#213) is the natural place where knocked rooms are seen. Because every action here is a command reachable from the menu and `neoment-command` and needs nothing at point, the keyboard-only workflow is complete without it. The knocked set already carries the names a section would need.

## Risks / Trade-offs

- [Servers without the stable `room_summary` endpoint (spec v1.15)] → `neoment-join` falls back to today's error; the user can still run `neoment-knock` (`k` in the menu). Adding the `im.nheko.summary` unstable path later only touches `neoment-api-room-summary`.
- [Knocked state can go stale if a leave for a knocked room is missed (e.g. cache restored with an old token beyond server retention)] → harmless for this change (nothing is displayed); the directory will only show a `[knocked]` marker. An initial sync does not clear it (the set is only added to and removed from per room); only a re-login, which starts a new client (`neoment-client-reset`), resets it. Joining via `neoment-join` reports "already knocked" from the stale entry, but `neoment-knock` still sends the knock.
- [Re-knocking a room already knocked on] → `neoment-knock` sends it as is; the server decides. No local short-circuit there, so stale or lost local state never blocks an explicit knock. `neoment-join` does not offer a second knock when the summary or the local set says the user already knocked.
- [Prompt deferred after an async failure may appear while the user is typing elsewhere] → same behaviour as other deferred prompts in neoment; the question names the action clearly.

## Migration Plan

None beyond the backward-compatible `knocked_rooms` cache key. Rollback: older versions ignore the unknown key.

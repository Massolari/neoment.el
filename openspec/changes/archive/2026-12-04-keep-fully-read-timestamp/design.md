# Design

## Context

See proposal.md - Why. Relevant current state:

- `neoment-room-event-timestamp` (`neoment-client.el:563`) looks only in `neoment-room-events` and the messages.
- An untracked room keeps no raw events, only a bounded set of recent event ids (`neoment-room-recent-event-ids`, a hash table plus a ring, capacity 256) to drop duplicates. On untrack it is filled with the ids of the newest raw events. It is not saved to disk. `neoment-events--add-pending` (`neoment-events.el:756`) `remhash`es the event from `neoment-room-events` and stores it in `neoment-room-pending-events`, a hash of TARGET-ID to a list of raw events.
- `neoment-room-set-tracked` (`neoment-client.el:300`) clears `events`, `pending-events` and all messages but the last one when the room buffer closes. Storage (`neoment-storage.el:292`, `:343`) saves `fully_read` and only the last message.
- In a sync, room account data (`m.fully_read`) is applied before the state block and the timeline (`neoment-sync.el:146-160`). So when another client moves the marker to an event in the same sync, the event is not known yet when `fully_read` changes.
- `fully_read` is written in five places: the `m.fully_read` handler (`neoment-events.el:1342`), `neoment-api-set-read-markers` (`neoment-http.el:489`), the send callback (`neoment-compose.el:176`), `neoment-room-set-read-receipt` (`neoment-client.el:603`) and storage load. Tests also `setf` it directly.
- The read receipt already solves the same problem: it records `:event-ts` when its event is known (`neoment-events--receipt`, `neoment-events.el:1206`) and that plist is saved. This design follows that pattern.

## Goals / Non-Goals

**Goals:**
- Know the fully-read event's timestamp whenever the client has seen that event: while pending, after the buffer closes, after a restart.
- Keep loading old caches without `fully_read_ts`.
- Keep the unread predicate and render free of side effects and network requests.

**Non-Goals:**
- **Fetching the event with `GET /rooms/{id}/event/{eventId}`.** There is a pattern for it (`neoment-events--fetch-reply`, `neoment-events.el:268`), but the only callers that need the timestamp are `neoment-room-unread-p` (run for every room on each room list refresh) and render. Both are pure. A fetch would need a trigger outside them, in-flight de-duplication, a client and "still the same marker" guard, a no-retry rule for 403/404 and a re-render afterwards. That is about as much code as the rest of the fix, for a narrow case: the client never saw the event (a sync gap, or a cache from before this change). Opening the room loads history, and the arrival hook below then records the timestamp. Not worth it now.
- Persisting the raw events or pending events.
- Approximating the timestamp of an event never seen (for example with the local time after a send). The send echo arrives in the next sync and the arrival hook records the real value.

## Decisions

### 1. Search pending events in `neoment-room-event-timestamp`

After the raw events table and before the messages, search the values of `neoment-room-pending-events` for an event whose `event_id` is ID and return its numeric `origin_server_ts`. The table is small (only tracked rooms, only relations waiting for a target), so a linear search is fine. Every caller gains from it: the receipt's `:event-ts`, `neoment-api-set-read-markers` and the unread anchor.

Alternative: a second index from event id to pending event. Rejected: it adds state that has to stay in sync with `add-pending`, release and untrack, for no measurable gain.

### 2. Keep the timestamp as `(EVENT-ID . TS)` in a new room slot

Add a slot `fully-read-ts` to `neoment-room`, holding a cons `(EVENT-ID . TS)` or nil. Readers use it only when its car `equal`s the current `neoment-room-fully-read`. A plain `setf` of `fully-read` (tests, future code) then can never pair a new id with an old timestamp. The stale cons is just ignored.

Alternatives: a bare number slot that every writer has to clear (easy to forget, and a wrong timestamp is worse than none), or turning `fully-read` itself into a plist (touches every reader and test).

### 3. A setter and a getter in `neoment-client.el`

- `neoment-room-set-fully-read (room id &optional ts)`: set `fully-read` to ID. The timestamp is TS when it is a number, else `neoment-room-event-timestamp`, else the kept one when the kept cons is already for ID. Store `(ID . TS)` when one is found, nil otherwise.
- `neoment-room-fully-read-timestamp (room)`: the live `neoment-room-event-timestamp` of `fully-read`, else the kept TS when its id matches. Live first, so a loaded event always wins.
- `neoment-room-unread-p` passes the kept TS (when its id matches `fully-read`) as FALLBACK-TS to `neoment-room--marker-covers-p` for the fully-read check, instead of nil. That function already tries the live lookup first.
- `neoment-room-set-read-receipt` calls the setter with the receipt's `:event-ts`.

Writers switched to the setter: the `m.fully_read` handler, `neoment-api-set-read-markers`, the compose send callback. Storage load sets the slot directly (decision 5).

### 4. Record the timestamp when the event arrives

At the start of `neoment-events-handle`, before the duplicate check and the tracked/untracked split, call a small helper: when the event's `event_id` equals `fully-read`, its `origin_server_ts` is a number and the kept cons is not already for that id, store `(ID . TS)`. Every path goes through `neoment-events-handle`: sync timeline, state block, history, pending release and the replaced-event path. So this covers the same-sync ordering, untracked rooms (whose events are never stored) and pending events (recorded before `add-pending` moves them). It runs before the duplicate check so that an event seen again (for example in history after a restart) still fills in a missing timestamp.

Alternative: hook only `neoment-events-handle-multiple`. Rejected: `neoment-events-handle` is also called directly (`neoment-sync.el:148`, `neoment-events.el:996`).

### 5. Storage: `fully_read_ts` next to `fully_read`

Save `fully_read_ts` as `neoment-room-fully-read-timestamp` (the live timestamp, else the kept TS when its id equals `fully_read`), else `:null` (see decision 8). On load, when `fully_read` is a string and `fully_read_ts` is a number, set the slot to `(fully_read . fully_read_ts)`. Anything else (missing key from old caches, null, wrong type) leaves it nil. Load sets the slot directly instead of calling the setter, because there is nothing to look up in a freshly loaded room.

Alternative: save the cons as an object. Rejected: the id would duplicate `fully_read`, and a flat number matches how other fields are stored.

### 6. `neoment-room--unread-anchor` uses the getter

Replace its `neoment-room-event-timestamp room fully-read` call with `neoment-room-fully-read-timestamp`, used only when FULLY-READ is the room's `fully-read` (always true at the one call site, `neoment-room.el:785`). Keep the FULLY-READ argument so the existing tests keep working.

### 7. Remember the timestamp with each recent event id

The recent event ids table of an untracked room maps each id to its `origin_server_ts` (a number) instead of `t`; `t` stays for events without a numeric one. `neoment-room-remember-event-id` takes an optional TS, and fills it in when the id is already remembered without one. Both writers pass it: the untracked branch of `neoment-events-handle` and `neoment-room--remember-tracked-event-ids` on untrack. `neoment-room-event-timestamp` falls back to `neoment-room-remembered-event-timestamp` last.

This covers the case the arrival hook cannot: an untracked room (or one whose buffer was closed) saw a reaction or edit `$r` in sync N, and in sync N+1 another client moves `fully_read` to `$r`. The setter's live lookup now finds the remembered timestamp, and the arrival hook is not needed (`$r` is a duplicate there anyway). It costs nothing in memory: same table, same 256 bound, a number in place of `t`. Membership tests (`neoment-room-seen-event-id-p`) keep working because any value is non-nil. Not persisted, as before. Pending events are not in the raw events table on untrack, so they are not remembered; for them the kept cons (decision 2) is what survives.

Alternative: document the case as a non-goal. Rejected, the fix is local and small.

### 8. Storage saves the best known timestamp

Storage saves `neoment-room-fully-read-timestamp` (live, else kept) rather than only the kept TS, so a marker set directly while its event is loaded still saves a timestamp.

## Risks / Trade-offs

- [Kept timestamp is tied to an id that is later redacted] → The marker only orders messages by time, and `origin_server_ts` of a redacted event does not change, so the kept value stays correct.
- [Another client moves `fully_read` to an event this client never receives] → Same as today: no marker, the predicate ignores `fully_read`. Recovered when history loads that event. The `/event` fetch was left out on purpose (Non-Goals).
- [Remembered ids are bounded] → After 256 newer events, an old `$r` is forgotten with its timestamp. Moving `fully_read` to it then behaves as an unknown event, recovered when history loads it.
- [Old caches] → No `fully_read_ts`, so behaviour is unchanged until the marker or its event is seen again.
- [Extra work per handled event] → One `equal` string comparison against `fully-read`. Negligible.
- No UI or key binding changes. Nothing new depends on the mouse.

## Migration Plan

None needed. The new cache field is optional in both directions: old versions ignore `fully_read_ts`, and this version accepts caches without it. Rollback is a plain revert.

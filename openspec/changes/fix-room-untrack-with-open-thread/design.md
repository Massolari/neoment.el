# Design

## Context

`neoment-room-mode` installs `neoment-room--on-kill` as a buffer-local `kill-buffer-hook` in every room and thread buffer (both go through `neoment-room--setup-buffer`, which calls `neoment-room-mode`). Today the hook does nothing in a thread buffer (`(not neoment--thread-root-id)` guard) and, in a room buffer, always calls `(neoment-room-set-tracked room nil)` and schedules `neoment-rooms-refresh`.

Thread buffers do not track the room themselves: they are opened only from a room buffer (`neoment-room-open-thread` → `neoment-room-open-thread-buffer`), render from the room's shared `messages`/`events`, and do not load history on their own. `neoment-room-buffers` already returns every live `neoment-room-mode` buffer of a room id, room and thread alike.

During `kill-buffer-hook` the dying buffer is still live and still listed by `buffer-list`, so it shows up in `neoment-room-buffers`.

## Goals / Non-Goals

**Goals:**
- Untrack a room exactly when its last live room/thread buffer is killed, in either kill order.
- Keep current behaviour when only a room buffer is open (existing tests stay green).

**Non-Goals:**
- Making a thread buffer load or fetch thread history on its own after the room buffer is gone (it keeps rendering the data already loaded, which tracking keeps alive and sync keeps updating).
- Changing `neoment-room-leave`, which only kills the current buffer; leaving removes the room via `neoment-api-leave`, so `neoment-has-room` is false and the hook is a no-op.
- Reference counting or a new "tracked by" field on the room struct.

## Decisions

1. **Derive "still in use" from live buffers instead of a counter.** In `neoment-room--on-kill`, drop the thread guard and untrack only when `(neoment-room-buffers neoment--room-id)` contains no buffer other than `(current-buffer)`. Alternatives: a per-room reference count incremented on open/decremented on kill — rejected, it can drift (buffers killed with hooks inhibited, errors mid-setup) and duplicates state Emacs already holds; or making thread buffers call `set-tracked t` on open — rejected, `set-tracked t` clears messages and would wipe the data the room buffer just loaded.

2. **Keep the room-list refresh tied to untracking.** The `run-at-time 0` call to `neoment-rooms-refresh` stays inside the branch that untracks, so it runs for whichever buffer (room or thread) actually untracks the room, and not when tracking is unchanged.

3. **Keep the `neoment-has-room` check.** After a leave or removal the room is gone and there is nothing to untrack.

4. **Bulk kills (`neoment-quit`).** Each kill sees the other still-live buffers, so only the last buffer of each room untracks it; outcome equals today's.

## Risks / Trade-offs

- [A thread buffer kept open after the room buffer is closed keeps the full room data in memory] → Intended: that is what lets the thread keep rendering; it is released when the thread buffer closes.
- [Reopening the room buffer while its thread buffer is open calls `set-tracked t`, which clears messages and reloads the first history page] → Same as reopening today; the thread re-renders from the reloaded data. Not changed by this fix.
- [Non-room buffers with a stale `neoment--room-id` (e.g. compose) could be counted] → `neoment-room-buffers` filters on `neoment-room-mode`, so only room and thread buffers count.

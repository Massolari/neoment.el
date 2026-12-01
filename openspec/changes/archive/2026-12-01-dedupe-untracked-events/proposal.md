# Proposal

## Why

Issue #37: `neoment-events-handle` (`neoment-events.el:809-812`) only records an event id in `room-events` when the room is tracked, so its duplicate check never fires in an untracked room (any room without an open buffer). An event delivered twice (overlapping syncs, a sync resumed from an older token, `neoment-rooms-refresh-room-state`) is applied again. The visible case is a reaction to the kept last message: the second delivery appends the same `(event-id . sender)` entry again, so the count doubles, and the cache saves it that way. The `matrix-events` spec already says "an event whose `event_id` was already seen SHALL be ignored" within a room; untracked rooms break that rule.

## What Changes

- An untracked room remembers the ids of the events it handled most recently, in a small bounded set (newest 256 ids, oldest dropped first). An event whose id is in that set is ignored, as in a tracked room.
- The set is cleared when a buffer opens, so history can deliver every event again (the "Opening the room after dropped relations" behaviour is unchanged). When a buffer closes, the set is seeded with the ids of the newest events seen while tracked, so a re-delivery right after close is still ignored.
- Adding a reaction becomes idempotent: a reaction whose event id is already listed on the message is not added again. This covers the case the bounded set cannot: a reaction re-delivered right after the buffer is closed, or after it fell out of the set.
- Tracked rooms keep using `room-events` for deduplication, unchanged.

## Capabilities

### New Capabilities

### Modified Capabilities
- `matrix-events`: new requirement "Untracked rooms remember recent event ids" (bounded set of recent ids, cleared on open and seeded on close) makes the existing "Event deduplication and ordering" rule hold in untracked rooms; "Reactions" states that the same reaction event is never listed twice.

## Impact

- `neoment-client.el`: new slot on `neoment-room` for the recent ids; `neoment-room-set-tracked` clears it on open and seeds it from `room-events` on close.
- `neoment-events.el`: `neoment-events-handle` checks and records ids for untracked rooms; the `m.reaction` branch skips an entry whose id is already present.
- `test/neoment-events-test.el`: new ERT cases.
- No API, dependency or cache-format change (the set is not persisted).
- Closes #37.

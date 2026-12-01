# Proposal

## Why

Issue #37: `neoment-events-handle` (`neoment-events.el:809-812`) only records an event id in `room-events` when the room is tracked, so its duplicate check never fires in an untracked room (any room without an open buffer). An event delivered twice (overlapping syncs, a sync resumed from an older token, `neoment-rooms-refresh-room-state`) is applied again. The visible case is a reaction to the kept last message: the second delivery appends the same `(event-id . sender)` entry again, so the count doubles, and the cache saves it that way. The `matrix-events` spec already says "an event whose `event_id` was already seen SHALL be ignored" within a room; untracked rooms break that rule.

## What Changes

- An untracked room remembers the ids of the events it handled most recently, in a small bounded set (newest 256 ids, oldest dropped first). An event whose id is in that set is ignored, as in a tracked room.
- The set is cleared whenever tracking changes, so opening a buffer still lets history deliver every event again (the "Opening the room after dropped relations" behaviour is unchanged), and closing a buffer does not keep ids from the tracked period.
- Adding a reaction becomes idempotent: a reaction whose event id is already listed on the message is not added again. This covers the case the bounded set cannot: a reaction re-delivered right after the buffer is closed, or after it fell out of the set.
- Tracked rooms keep using `room-events` for deduplication, unchanged.

## Capabilities

### New Capabilities

### Modified Capabilities
- `matrix-events`: new requirement "Untracked rooms remember recent event ids" (bounded set of recent ids, cleared on tracking changes) makes the existing "Event deduplication and ordering" rule hold in untracked rooms; "Reactions" states that the same reaction event is never listed twice.

## Impact

- `neoment-client.el`: new slot on `neoment-room` for the recent ids; `neoment-room-set-tracked` clears it.
- `neoment-events.el`: `neoment-events-handle` checks and records ids for untracked rooms; the `m.reaction` branch skips an entry whose id is already present.
- `test/neoment-events-test.el`: new ERT cases.
- No API, dependency or cache-format change (the set is not persisted).
- Closes #37.

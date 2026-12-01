# Design

## Context

See proposal.md (Why). Current state, checked against `main` at a63189f:

- `neoment-events-handle` (`neoment-events.el:800-892`) returns early when `(gethash id (neoment-room-events room))` is non-nil, but only stores `id` in `room-events` when `neoment-room-is-tracked` (`neoment-events.el:809-812`). In an untracked room the check is always false.
- `room-events` cannot simply be filled for untracked rooms. It holds raw events, and other code reads it as "the room knows this event": `neoment-events--handle-redaction` (`neoment-events.el:666-685`) takes a different path when the target is in `room-events`, `neoment-events--remaining-edit` scans it, and `neoment-room-set-tracked` (`neoment-client.el:242-252`) clears it on close. Filling it would also grow without bound in rooms that are never opened.
- An untracked room keeps only its newest non-state message (`neoment-room-add-message`, `neoment-client.el:224-238`), and opening the buffer clears messages and reloads history, which must be processed again (spec "Opening the room after dropped relations", test `neoment-events-untracked-dropped-reaction-on-open`).
- What re-delivery actually breaks in an untracked room today: the `m.reaction` branch (`neoment-events.el:866-885`) appends `(id . sender)` without checking for it, so a reaction to the kept message is counted twice and saved that way in the cache (`neoment-storage.el:196-203`). A re-delivered message also becomes a desktop notification candidate again (`neoment-notify-add-candidate`). Other side effects are already idempotent: activity setters compare timestamps, `neoment-room-add-message` ignores a message that is not newer, edits compare timestamps, redacting a redacted message is a no-op, and a thread reply cannot bump its root because the reply evicts the root as the kept message before the bump runs.

## Goals / Non-Goals

**Goals:**
- Untracked rooms ignore re-delivered events within a bounded window, matching the existing spec rule.
- A reaction event is never listed twice on a message, in any room state.

**Non-Goals:**
- Persisting the recent-id set in the cache. After a restart, a re-delivered reaction is still caught by the reaction check, and every other side effect is idempotent.
- Changing how tracked rooms deduplicate.
- Removing reactions on redaction in untracked rooms (a separate gap, listed in the report, not part of #37).

## Decisions

1. **A separate bounded set on the room, not `room-events`.** Add a `neoment-room` slot (for example `recent-event-ids`) holding a hash table of ids plus a FIFO of insertion order (a `ring` from `ring.el`). On insert at capacity, remove the oldest id from the table and let `ring-insert` overwrite the oldest slot, so recording an id is O(1). Clearing empties both in place. `neoment-events-handle` checks `room-events` for tracked rooms and this set for untracked ones, and records the id in the matching structure. Rejected: storing ids in `room-events` for untracked rooms (changes redaction and edit-revert paths, unbounded); storing a flag only (no way to bound it).

2. **Capacity 256, a `defconst`.** A sync timeline per room is small (default filters return tens of events), and overlapping syncs or a resumed token re-deliver the most recent events. 256 covers several syncs per room while keeping memory per untracked room small (hundreds of rooms × 256 short strings). Not a `defcustom`: users have no reason to tune it.

3. **Clear the set on open, seed it on close.** On untracked→tracked, `neoment-room-set-tracked` clears the set: history must be processed again (the spec scenario above), and `room-events` takes over deduplication. On tracked→untracked, before clearing `room-events`, it refills the set with the ids of the newest raw events in `room-events` (by `origin_server_ts`, up to the capacity). Otherwise an event seen while tracked and re-delivered right after close would be fully processed again; for a message that means a second desktop notification candidate (`neoment-notify-add-candidate`). Rejected: starting empty on close (leaves that duplicate; the reaction check below covers reactions only).

4. **Record every handled event with an id, including dropped relations.** A relation to a message the room does not keep is dropped; if it arrives again while still untracked it would be dropped again anyway, so recording it is harmless and keeps the rule simple: "seen id → ignore".

5. **Make reaction insertion idempotent as well.** In the `m.reaction` branch, when an entry with the same event id is already under `key`, change nothing and return nil (not changed). This is defence in depth: it covers ids evicted from the bounded set (including tracked-period ids beyond the capacity seeded on close, decision 3) and a restart that loses the set. It applies to tracked rooms too, where it is a no-op today because `room-events` already filters duplicates. Rejected: making only reactions idempotent and skipping the set (the issue's "or" option): it leaves the spec rule false for untracked rooms and leaves notification candidates duplicated.

6. **Do not change the "drops events" wording in "Room tracking".** It describes not keeping raw events; the new memory holds ids only and is described by the new requirement "Untracked rooms remember recent event ids".

## Risks / Trade-offs

- [An event re-delivered after more than 256 newer events is processed again] → Only reactions had a non-idempotent effect, and decision 5 covers them.
- [A legitimately new event reuses an id] → Matrix event ids are unique per room; no risk beyond today's tracked-room behaviour.
- [Struct slot added to `neoment-room`] → Rooms built by `neoment-storage--room-from-json` and `neoment-get-room` use the constructor, so the slot gets its default; no cache migration.

## Migration Plan

None. In-memory only; rollback is reverting the commit.

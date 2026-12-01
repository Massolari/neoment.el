## Context

See proposal.md - Why. Verified against current `main` (a63189f): in `neoment-events.el`, `neoment-events--handle-redaction` computes `redacts` as `(or (alist-get 'redacts event) (neoment-events--get event 'content 'redacts))` and, when it is nil, `(gethash nil events)` is nil, so in a tracked room the event goes to `neoment-events--add-pending` under the key `nil`. `neoment-events-handle-multiple` only resolves pending entries by a real `event_id`, so the entry is never consumed. Before that, the handler also calls `neoment-notify-forget-candidate` and (in the pending branch) `neoment-events--refresh-reply` with the bad id; with a non-string id (e.g. a number) `refresh-reply`'s `(concat room-id " " event-id)` signals `wrong-type-argument`. `neoment-sync--handle` catches it, but `neoment-sync-process` saves `next_batch` only after all rooms are processed, so the token is not advanced and the same batch, with the same bad event, is retried on every sync.

The edit branch of `neoment-events--handle-message` and the `m.reaction` branch of `neoment-events-handle` call `add-pending` with `(alist-get 'event_id relates)`, which has the same nil-key leak.

A message whose `m.relates_to.m.in_reply_to.event_id` is truthy but not a string goes to `neoment-events--reply-to`, whose `(concat room-id " " event-id)` signals the same `wrong-type-argument` and causes the same endless retry. When a stored edit is redacted, `neoment-events--handle-redaction` only checks the truthiness of the edit's `event_id`; an edit without one falls into the plain-message branch and reports a change although nothing is shown.

## Goals / Non-Goals

**Goals:**
- A redaction without a usable target id is a no-op that returns nil.
- No relation type can create a pending entry under an invalid key.

**Non-Goals:**
- Validating any other field of a redaction (sender power level, room version rules).
- Changing what happens to relations with a valid but unknown target.
- Changing the redaction text (owned by the in-flight `unify-redaction-text` change).

## Decisions

1. **Valid target id = non-empty string.** A small predicate (e.g. `neoment-events--event-id-p`) is used everywhere a relation target id is read. Alternative rejected: only checking for nil, as the issue literally says; a non-string `redacts` from a malformed or hostile event would still reach `concat` and signal an error.
2. **Pick the first valid id among top-level `redacts` and `content.redacts`.** Top-level keeps precedence (older room versions), but a garbage top-level value does not hide a valid `content.redacts` (room v11). Alternative rejected: keep plain `or`, which would ignore a redaction whose top-level field is a non-string but whose content field is valid.
3. **Early return in `neoment-events--handle-redaction`, before `neoment-notify-forget-candidate`.** An invalid redaction then touches nothing. Alternative rejected: only guarding `add-pending`; the handler would still call `refresh-reply` and `forget-candidate` with the bad id.
4. **Also guard `neoment-events--add-pending`** so it ignores an invalid target id. This fixes edits and reactions with one line and protects future callers. The edit branch additionally skips its `refresh-reply` call for an invalid id (same `concat` hazard). Alternative rejected: separate checks in each caller only; easy to forget in a new caller.
7. **Guard the reply cache at its entry points.** `neoment-events--reply-to` returns nil and `neoment-events--refresh-reply` does nothing for an invalid id, so no caller can build a cache key from it; the edit branch then calls `refresh-reply` unconditionally. The `m.in_reply_to` call site also checks the id, so an invalid one leaves `replying_to` nil and no event is fetched.
8. **Explicit checks where a target is looked up.** The reaction branch and the redaction of a stored edit test the target id with the predicate before looking the message up. A redaction of a stored edit with an invalid target returns nil and never reverts anything: that edit was never applied.
5. **New ADDED requirement instead of MODIFIED `Redactions`.** The unarchived `unify-redaction-text` change already modifies the `Redactions` requirement; a separate requirement avoids a merge conflict at archive time and states the rule for all relation types in one place.
6. **The ignored event is not removed from `events`.** It stays recorded for deduplication like any other handled event, so a repeated delivery is still skipped.

## Risks / Trade-offs

- [A server sends a valid id in a form we reject, e.g. empty string] → The Matrix spec requires event ids to be non-empty strings starting with `$`; we do not check the `$` prefix to avoid rejecting anything legitimate.
- [Edit with no `event_id` might be expected to show as a normal message] → Today it is already hidden (it is not pending-resolved nor displayed); keeping it hidden is unchanged behavior apart from no longer leaking a pending entry.

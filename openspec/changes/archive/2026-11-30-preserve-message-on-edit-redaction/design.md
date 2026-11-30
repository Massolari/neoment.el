# Design

## Context

An applied edit overwrites the stored message in place (`content`, `formatted-content`, `attachment`, `edit-data`, `id`), and the original version is not kept on the message. In a tracked room both the original event and the edit events stay in `room-events`; an untracked room keeps no raw events, only its last message. `edit-data` is persisted as a flat plist, so it cannot hold a nested snapshot. Today `neoment-events--handle-redaction` answers a redacted applied edit with `remhash` on the message, in both the tracked and the untracked branch. See proposal.md for motivation.

## Goals / Non-Goals

**Goals:**
- Redacting an applied edit reverts the message to its previous version in tracked and untracked rooms.
- Keep the existing guards: only an applied edit changes the message.

**Non-Goals:**
- Changing how edits are applied or ordered.
- Persisting the original across restarts (see Risks).
- Reverting reactions, replies or thread counts (they do not depend on the edit).

## Decisions

**1. Keep the original version in a new `original` slot on `neoment-message`.**
When an edit is applied to a message whose `original` is nil, store a plist `(:content :formatted-content :attachment)` taken before overwriting. It is set once and never changed by later edits. Alternatives: look the original event up in `room-events` (fails for untracked rooms, and the issue marks this as the open decision); put it inside `edit-data` (the storage layer flattens that plist, so nesting would need a storage change).

**2. Revert by recomputing from remaining edits, not by undoing.**
On redaction of an applied edit event E for message M (the existing guards decide "applied"): scan `room-events` for `m.room.message` events with `m.replace` relating to M's original id, that still have content (a redacted event has its content cleared), come from M's sender, and carry `m.new_content`. Take the one with the greatest `origin_server_ts`, excluding E, and apply it as a normal edit (content, formatted content, attachment, `edit-data`, id). With none, restore from `original` and clear `edit-data`, setting the id back to M's original id. Alternative: a stack of snapshots per edit; it breaks when a non-top edit is redacted, because later snapshots already contain its content.

**3. Redacting an older, superseded edit changes nothing visible.**
If E's timestamp is not the one in `edit-data`, M keeps the displayed version. The scan in decision 2 runs only when E is the edit currently applied.

**4. Untracked rooms use the same revert with an empty scan.**
They have no remaining edits to find, so the message returns to `original`. Their existing branch (redaction of the edit id of the last message) calls the same revert function in place of `remhash`.

**5. Missing `original` leaves the message untouched.**
A message restored from the on-disk cache has `edit-data` but no `original` (not persisted). If neither a remaining edit nor `original` exists, the message is left as is, not removed. Showing an edit's text that was retracted is better than losing the message.

**6. The room is marked as changed only when the revert changed what is shown.**
The "ignored" cases keep returning nil.

## Risks / Trade-offs

- [Message restored from cache, edit redacted later] → shows the retracted edit's text until the next full load; accepted, no storage format change.
- [Scan of `room-events` is O(n) per redaction of an edit] → redactions of edits are rare; no index is added.
- [`original` holds a second copy of content] → small, one per edited message.

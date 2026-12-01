# Design

## Context

Quotes live in `neoment-events--reply-cache` (`neoment-events.el`), keyed by `"<room-id> <event-id>"`. A quote is a separate `neoment-message`, filled by `neoment-events--fill-message` from a fetched event. All replies to the same event share it. Commit e5a14d9 added `neoment-events--refresh-reply`, which refills the quote from the room's message when that message is loaded. Otherwise it applies the received redaction or edit to the quote. Today it is called from:

- the edit path of `neoment-events--handle-message`, both for a loaded target and for an unknown one (tracked and untracked rooms);
- the redaction path of `neoment-events--handle-redaction`, for a loaded target and for an unknown target in a **tracked** room only.

Two paths leave the quote stale (see proposal.md, Why). Both were reproduced with ERT:

1. The untracked branch of `neoment-events--handle-redaction` (`(null target)` when the room is untracked) never calls `refresh-reply`. This includes its sub-case where the redaction targets the *applied edit* of the kept message: the message is reverted with `neoment-events--revert-edit`, but the quote keeps the edited text.
2. The reply cache survives `neoment-room-set-tracked` (it is only cleared on client reset). When the room is reopened, history delivers `$orig` already redacted (`unsigned.redacted_because`) or with a bundled edit. The message is added through the new-message branch of `handle-message`, which does not refresh quotes. A redaction event in the same history page finds its target already emptied and is ignored. So nothing updates the quote.

## Goals / Non-Goals

**Goals:**
- Every path that changes or (re)adds the replied message in the room also updates its cached quote.
- Reuse `neoment-events--refresh-reply`, so validation stays in one place.

**Non-Goals:**
- Reverting an unloaded quote to an *earlier edit* when its shown edit is redacted. Only the edit the quote shows is recorded, so it reverts to the version before its first edit (Decision 4). The same limitation exists for an untracked room's kept message and is tracked separately.
- Rendering quotes from the live room message instead of a cached copy.
- A redaction that arrives while the quote's fetch is still in flight, with the message not loaded. `refresh-reply` cannot apply a received event to a placeholder, and the fetch usually returns the event already redacted. See Risks.
- Changing when the cache is cleared.

## Decisions

### 1. Untracked redaction calls `refresh-reply` with the redaction event
In the untracked `(null target)` branch of `neoment-events--handle-redaction`, call `(neoment-events--refresh-reply room redacts event)` after the kept message has been handled. Calling it first would refill the quote from the kept message before it is redacted, when the kept message is the target. This mirrors the tracked branch and the edit path, which already do it in untracked rooms.

`refresh-reply` marks the room changed only when a quote exists. The handler's own return value stays as it is: nil when only a quote changed. This matches the edit path and the existing scenario "Untracked room drops relations…", which has no quote and so still does not mark the room.

When the redaction targets the kept message's applied edit, `redacts` is the edit's id, while the cache key is the original message's id (`"<room-id> <original-id>"`). So the branch makes a single `refresh-reply` call after its `cond`, keyed by `(if message (neoment-message-effective-id message) redacts)`. With a kept message, the quote is refilled from it (the source is then unused). `effective-id` is the original id whether the revert fell back to a remaining edit (the `edit_data` id stays the original) or to the original version (the message's `id` becomes the original). It is also the key the untracked room stores the message under, so `refresh-reply` finds it with `neoment-room-get-message`. Without a kept message, the redaction is applied to the quote of `redacts`, if any. The branch still returns the result of `revert-edit` for the applied-edit case.

*Alternative rejected:* drop the cache entry (`remhash`) on redaction. The waiting replies hold the quote object directly (`replying_to`), not the cache key. Dropping the entry would not change what they show until the room is re-rendered from fresh data. It would also add a network fetch.

### 2. Adding a message refreshes its quote
In the new-message branch of `neoment-events--handle-message`, after `neoment-room-add-message` and after any bundled `m.replace` has been applied, call `(neoment-events--refresh-reply room (alist-get 'event_id event))`. With no source, `refresh-reply` refills the quote from the room's message when one is stored, and does nothing otherwise. It is a single hash lookup when no quote exists, so the cost is negligible.

This covers reopen, pagination, and live re-delivery. The room's message is always the more current source: it comes from the same server and is no older than the fetched copy. The call is skipped when the reply cache is empty, so rooms without replies pay nothing.

A message with a bundled edit also reaches the quote through the edit path, since the bundled `m.replace` is handled as an edit of the now-loaded message. The new call is what refreshes a message that arrives already redacted.

### 3. A loaded message fills a placeholder quote
`refresh-reply` no longer skips a placeholder when the room stores the message: it fills the quote from it, and clears the entry's `:failed` flag and `:waiting` list. Without this, a quote whose fetch failed transiently stayed `…` after the message loaded, until another reply retried the fetch. A fetch that is answered after the quote was filled this way leaves it alone: the room's message is the more current source. A placeholder is still never changed from a received event alone.

*Alternatives rejected:*
- Clear the room's cache entries when the buffer is closed or opened. Every quote would be fetched again on each reopen, which costs network round trips. The replies created before the reload would also keep pointing at the old objects.
- Mark entries stale and refetch them lazily in `reply-to`. This needs extra state and still costs a fetch for each quote. The room's own message already has the right data.

### 4. A quote records the edit it shows
When `refresh-reply` applies a received edit to a quote of an unloaded message, it keeps the quote's pre-edit version in the `original` slot (`neoment-events--save-original`, shared with `neoment-events--apply-edit`) and records the edit's id as `:edit-id` in the quote's `edit-data`. The quote's own `id` stays the original id, unlike a room message: it is the id `neoment-room-goto-replied` jumps to. `fill-message` copies the source message's `original` and its `edit-data`, with the source's id (the applied edit's id) as `:edit-id`, so a quote filled from the room keeps this state after the room drops the message.

When a redaction finds no target (tracked room: no raw event; untracked room: no kept message), `neoment-events--revert-reply-edit` reverts each cached quote of the room whose `:edit-id` is `redacts` and whose message the room does not store, with `neoment-events--restore-original`, and marks the room changed. A stored message is reverted by the redaction itself and refills its quote. In a tracked room the redaction also stays pending, so loading the message later applies the pending edit and its redaction and refills the quote.

*Alternative rejected:* reuse `neoment-events--revert-edit` on quotes. It sets the message id to the remaining edit's id, and looks for remaining edits in the room's raw events, which do not hold edits of an unloaded message.

### 5. Spec the existing quote-follows behavior
`openspec/specs/matrix-events/spec.md` does not describe what e5a14d9 added. The delta adds it as a requirement, using the existing tests' scenarios, so the new rule has a base to extend.

## Risks / Trade-offs

- [A quote now carries `edit_data`] → Quotes are rendered without "(edited)" and are not persisted, so nothing shows or stores it.
- [A redacted edit of an unloaded quote reverts to the version before the quote's first edit, even if an older edit is still valid] → Non-goal (see Goals). A quote fetched with a bundled edit records that edited text as its original, which is then the version it reverts to.
- [`revert-reply-edit` scans the reply cache] → Only when a redaction has no target, and only when the cache is not empty. The cache holds one entry per quoted event.
- [Fetch in flight while the redaction arrives] → In a tracked room the redaction stays pending for when the target is loaded, and Decision 2 then applies to it. The fetched copy usually reflects the redaction already, since the server redacts before answering.
- [Rendering: the quote changes while the room is closed] → `refresh-reply` calls `neoment-client-mark-room-changed`, the same signal used by the edit path. The rooms list and any buffer re-render as usual.

## Migration Plan

None. This is in-memory state only.

## Open Questions

- Should an unloaded quote whose shown edit is redacted fall back to an earlier valid edit instead of its original (for example by fetching the event again)? Tracked separately, together with the same limitation of an untracked room's kept message.

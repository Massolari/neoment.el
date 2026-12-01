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
- Redacting an *edit* of a quoted message whose original is not loaded (an untracked room that does not keep it as its last message, or a tracked room that has not paginated that far). The quote does not know which edit event it shows, so the redaction cannot be matched. Reopening the room and loading the original fixes the quote through goal 1. See Risks.
- A redaction that arrives while the quote's fetch is still in flight. `refresh-reply` skips placeholders, and the fetch usually returns the event already redacted. See Risks.
- Changing when the cache is cleared.

## Decisions

### 1. Untracked redaction calls `refresh-reply` with the redaction event
In the untracked `(null target)` branch of `neoment-events--handle-redaction`, call `(neoment-events--refresh-reply room redacts event)` after the kept message has been handled. Calling it first would refill the quote from the kept message before it is redacted, when the kept message is the target. This mirrors the tracked branch and the edit path, which already do it in untracked rooms.

`refresh-reply` marks the room changed only when a quote exists. The handler's own return value stays as it is: nil when only a quote changed. This matches the edit path and the existing scenario "Untracked room drops relations…", which has no quote and so still does not mark the room.

When the redaction targets the kept message's applied edit, that call is a no-op: `redacts` is the edit's id, while the cache key is the original message's id (`"<room-id> <original-id>"`). After `neoment-events--revert-edit` returns non-nil, call `(neoment-events--refresh-reply room (neoment-message-effective-id message))` with no source, so the quote is refilled from the reverted message. `effective-id` is the original id whether the revert fell back to a remaining edit (the `edit_data` id stays the original) or to the original version (the message's `id` becomes the original). It is also the key the untracked room stores the message under, so `refresh-reply` finds it with `neoment-room-get-message`. This mirrors the tracked branch, which refreshes with `edited-id` only when the revert changed the message. The branch still returns the result of `revert-edit`.

*Alternative rejected:* drop the cache entry (`remhash`) on redaction. The waiting replies hold the quote object directly (`replying_to`), not the cache key. Dropping the entry would not change what they show until the room is re-rendered from fresh data. It would also add a network fetch.

### 2. Adding a message refreshes its quote
In the new-message branch of `neoment-events--handle-message`, after `neoment-room-add-message` and after any bundled `m.replace` has been applied, call `(neoment-events--refresh-reply room (alist-get 'event_id event))`. With no source, `refresh-reply` refills the quote from the room's message when one is stored, and does nothing otherwise. It is a single hash lookup when no quote exists, so the cost is negligible.

This covers reopen, pagination, and live re-delivery. The room's message is always the more current source: it comes from the same server and is no older than the fetched copy.

*Alternatives rejected:*
- Clear the room's cache entries when the buffer is closed or opened. Every quote would be fetched again on each reopen, which costs network round trips. The replies created before the reload would also keep pointing at the old objects.
- Mark entries stale and refetch them lazily in `reply-to`. This needs extra state and still costs a fetch for each quote. The room's own message already has the right data.

### 3. Spec the existing quote-follows behavior
`openspec/specs/matrix-events/spec.md` does not describe what e5a14d9 added. The delta adds it as a requirement, using the existing tests' scenarios, so the new rule has a base to extend.

## Risks / Trade-offs

- [The quote is refilled with `fill-message`, which copies `was_redacted` but not `edit_data`] → The quote does not show "(edited)" state today either. No regression.
- [A redacted *edit* of an unloaded quoted message keeps the edited text in the quote] → Non-goal for now. An untracked room's kept message is loaded, so Decision 1 covers it. Once the original is loaded, Decision 2 refreshes the quote from the room's correctly reverted message. Recorded as an open question.
- [Fetch in flight while the redaction arrives] → In a tracked room the redaction stays pending for when the target is loaded, and Decision 2 then applies to it. The fetched copy usually reflects the redaction already, since the server redacts before answering.
- [Rendering: the quote changes while the room is closed] → `refresh-reply` calls `neoment-client-mark-room-changed`, the same signal used by the edit path. The rooms list and any buffer re-render as usual.

## Migration Plan

None. This is in-memory state only.

## Open Questions

- Should a quote remember the id of the edit it shows, so that redacting that edit can revert an unloaded quote (for example by fetching it again)? This can be added later without changing these requirements.

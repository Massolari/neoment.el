# Design

## Context

For the motivation, see proposal.md, section "Why".

How the code works today:

- `neoment-room-add-message` makes an untracked room keep only its newest non-state message. When a newer message arrives it calls `clrhash` on `messages` and stores the new one. When a room stops being tracked, `neoment-room-set-tracked` clears `events`, `pending-events` and `state-ids`, and keeps only the last message. When a room starts being tracked again, all its messages are cleared and history is reloaded.
- `neoment-events--apply-edit` saves the version before the first edit in the message's `original` slot (`neoment-events--save-original`). It sets `edit-data` to `(:id ORIGINAL :timestamp TS)` and sets the message id to the edit's id.
- `neoment-events--revert-edit` asks `neoment-events--remaining-edit` for the newest valid edit, other than the redacted one, found in `neoment-room-events`. It falls back to `original`. In an untracked room, `events` is always empty.
- The untracked branch of `neoment-events--handle-redaction` (the `(null target)` clause) finds the kept message by its id or its applied-edit id (`neoment-room-find-message`). It then either redacts the message or calls `revert-edit`, and then calls `refresh-reply`. When the message is loaded, `refresh-reply` fills the quote from the message with `fill-message`, so a correct revert of the message also fixes its quote. A redacted edit that was not applied matches no message. It then goes only to the reaction check and to `neoment-events--revert-reply-edit`.
- Quotes are separate `neoment-message` objects in `neoment-events--reply-cache`. When the replied message is not stored, `refresh-reply` applies edits to the quote directly, with `edit-data` `(:id ORIGINAL :timestamp TS :edit-id EDIT)`. `revert-reply-edit` can only call `restore-original`, because it knows no other edit. This is true in tracked rooms as well.
- `neoment-storage` saves a fixed set of message fields. `original` is not saved.

## Goals / Non-Goals

**Goals:**
- One local mechanism that serves the kept message of an untracked room and every cached quote.
- No network traffic, and no change to how tracked rooms revert their loaded messages.

**Non-Goals:**
- Rebuilding edit history for messages restored from the disk cache. They already have no `original`, and they keep today's behavior: such a message is left unchanged.
- Fetching `/relations` to find edits that were never received.

## Decisions

### D1: A small edit list on the message, not refetching

Add a slot `edits` to `neoment-message`. It holds a list of `(:edit-id ID :timestamp TS :new-content NEW-CONTENT)`, newest first, with at most `neoment-events--max-remembered-edits` entries (a `defconst`, 8). The slot is not persisted, just like `original`.

Why: it is local and synchronous, and it is enough to fix the bug. The edits are already in hand when they arrive. The option "mark stale and refetch" would need an async `/relations/<id>/m.replace` call, error and retry handling, and a placeholder state for both the message and its quotes. That goes against the existing rule that untracked rooms do not fetch (see `skip-reply-fetch-untracked`). And the effort for this issue is "small".

Why on the message and not on the room: the list then belongs to the object it describes. When an untracked room replaces its kept message (`clrhash` in `neoment-room-add-message`), or a room starts being tracked again (`clrhash` in `set-tracked`), the old list goes away with its message, with no extra reset code. A list on the room would need to be reset by hand every time the kept message changes, and that would be easy to get wrong. The same slot also works on quotes, which are `neoment-message` objects too. They are the other place where the same bug shows up.

The list is bounded because a message can be edited any number of times. Only the newest edits are likely to be redacted and needed again. 8 entries of small content plists cost little.

### D2: Record every valid edit, applied or not

The recording code goes in a helper, `neoment-events--remember-edit (message edit-id ts new-content)`. It replaces any entry with the same id, inserts the new entry in timestamp order, and cuts the list down to the maximum size. It is called:

- in the edit branch of `neoment-events--handle-message`, after the checks for sender, state and redaction, and *before* the "not newer than the applied edit" check. That way an older edit that arrives late is still remembered (spec scenario "An older edit arriving late is remembered").
- in the edit branch of `neoment-events--refresh-reply` for quotes, after the checks for sender and redaction, also before the timestamp check.

Edits are recorded in tracked rooms too. So when the buffer is closed, the kept message already carries its history (spec scenario "Edits seen while tracked are remembered after closing").

### D3: Where a revert looks for the remaining edit

`neoment-events--remaining-edit` keeps scanning `neoment-room-events` in a tracked room, because those events are the full record. In an untracked room it picks the newest entry of the message's `edits` list whose id is not the redacted one. To keep a single path, its result becomes a normalized plist `(:edit-id :timestamp :new-content)` in both cases, and `revert-edit` uses that plist. Before reverting, `revert-edit` removes the redacted id from the message's list. Re-applying the remaining edit through `apply-edit` does not record it a second time: only the event handlers call `remember-edit`, and `apply-edit` does not.

For quotes, `neoment-events--revert-reply-edit` does this for each matching quote of a message the room does not store:
- When the quote shows the redacted edit (`:edit-id` matches), drop that entry, then apply the newest remaining entry (content, and `edit-data` with that entry's `:timestamp` and `:edit-id`), or call `restore-original` when the list is empty.
- Otherwise, just drop the entry from the quote's list. Nothing shown changes, so this does not count as a change.

### D4: Forget redacted edits that were not applied

- Untracked branch of `handle-redaction`: when no kept message has the id `redacts`, and it is not a reaction, remove `redacts` from the `edits` of the kept messages as well, next to the existing `revert-reply-edit` call. The return value stays nil, because nothing shown changed.
- Tracked edit branch: when the redaction target is an edit of a stored message, remove `redacts` from `edited`'s list whether or not it was the applied edit. Today, redacting an edit that was not applied only clears the raw event's content, so the list would keep that edit and could bring it back after the room is untracked.
- In both tracked cases, when `edited` forgot the edit, its cached quote's list is replaced by a copy of `edited`'s list (`neoment-events--copy-reply-edits`) without marking the room changed, since nothing shown changed. Otherwise the quote would keep the redacted edit and could revert to it once the room no longer stores `edited`.
- `neoment-events--apply-redaction` sets `edits` to nil, next to clearing `edit-data`. This works for messages and for quotes.

### D5: Quotes copy the list from the room's message

`neoment-events--fill-message` copies `(copy-sequence (neoment-message-edits source))` into the quote, just as it already copies `original`. So when the room later drops the message, the quote can still revert to the room's earlier edit. This is why the expected result of the existing test `neoment-events-reply-quote-loaded-then-unloaded-redacted-edit` changes from `question` to `new` (the spec's MODIFIED requirement "Reply quotes follow edits and redactions"). The list must be copied because both objects remove entries in place.

Every change to a stored message's list reaches its quote: an applied edit or a revert refills the quote with `refresh-reply`, while an edit that is remembered but not applied (an older edit arriving late) and a forgotten unapplied edit (D4) only copy the list into the quote with `neoment-events--copy-reply-edits`, which does not mark the room changed. `remember-edit` stores a non-number timestamp as 0, so a malformed `origin_server_ts` can never make a later sort of the list fail.

## Risks / Trade-offs

- [More than 8 edits, and then most of them redacted] → After the remembered entries run out, the revert falls back to the original even though an older valid edit exists. This is still better than today, the limit is documented in the spec, and reopening the room reloads the full history.
- [Message restored from the disk cache with an edit but no list and no `original`] → It stays unchanged on revert, which is today's behavior (`neoment-events-redact-edit-without-original`). This is accepted.
- [Changed expectation in an existing test] → The new behavior is the correct one, and the change is recorded in the delta spec, so it is not a silent change.
- [The list could hold an edit that some other path later makes invalid] → Every path that can make an edit invalid either redacts it (the edit is removed from the list) or redacts the message (the whole list is cleared). Entries pass the same validation as applied edits before they are recorded.

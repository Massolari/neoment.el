# Design

## Context

See proposal.md - Why. Current state (all in `neoment-events.el` unless noted):

- `neoment-events--reply-cache` maps `"ROOM EVENT"` to `(:message QUOTE :waiting REPLIES :failed BOOL)`. `neoment-events--reply-to` returns the cached QUOTE (creating a placeholder and fetching when absent, even when the room already holds the event) and stores it in the reply's `replying-to` slot. The QUOTE's `id` is always the replied event id (fill, fetch and redaction all keep it), which is the key the room stores the message under (`neoment-message-effective-id` = original id).
- Readers of `replying-to`: the timeline (`neoment-room--message-lines`, `neoment-room.el:719`), `neoment-room-goto-replied` (`neoment-room.el:1810`, uses the quote's id), compose's edit-of-a-reply mentions (`neoment-compose.el:613`), and `neoment-events-forget-room-replies`.
- The buffer is re-rendered from the model as a whole whenever a handler returns non-nil (sync after-hook, history callback) or `neoment-client-mark-room-changed` runs. There is no per-message render cache, so the quote text in the buffer is rebuilt on every re-render; nothing needs a targeted "re-render the replies of X" trigger.
- `refresh-reply` call sites and what each does today:

| Site | Target | Handler returns | Purpose today |
|---|---|---|---|
| edit, target missing (`:963`) | not loaded | nil | apply edit event to quote, mark changed |
| `copy-reply-edits`, edit not applied (`:986`) | loaded | nil | copy remembered edits into quote |
| edit applied (`:988`) | loaded | t | copy message into quote |
| message added (`:1020`) | loaded (just added) | t | fill placeholder / sync quote (also covers pending replay and bundled `m.replace`, which go through the edit path) |
| redaction, target missing, tracked (`:1138`) | not loaded | nil | apply redaction to quote, mark changed |
| redaction, untracked (`:1174`) | kept message or not loaded | changed | sync from kept message, else apply event |
| redaction of a stored message (`:1188`) | loaded | t | copy message into quote |
| `copy-reply-edits` after redacting an edit (`:1199`) | loaded | - | copy remembered edits into quote |
| redacted applied edit reverted (`:1215`) | loaded | t | copy message into quote |
| fetch callback | not loaded | - | fill quote, mark changed |

- Messages leave a room's table only in `neoment-room-set-tracked` (both directions clear it; untracking keeps the last message) and in `neoment-room-add-message` for an untracked room (a newer message replaces the kept one), both in `neoment-client.el`. `neoment-client-room-untracked-functions` runs after the table is already cleared.

## Goals / Non-Goals

**Goals:**
- One source of truth for a loaded replied message: the room's table.
- The cache is touched for loaded targets only at two moments: when the reply is created and when the target leaves the table.

**Non-Goals:**
- Changing how quotes of unloaded messages follow edits/redactions (`refresh-reply` with a SOURCE event, `revert-reply-edit`, fetch, retry, untracked rules stay as specified).
- Changing the cache key, the `:waiting`/`:failed` bookkeeping, or the untracked-room rule that replies are not resolved.
- Persisting quotes.

## Decisions

### D1. Resolve the shown quote at read time
Add `neoment-room-replied-message (room message)` in `neoment-client.el`: with QUOTE = `replying-to`, return `(or (neoment-room-get-message room (neoment-message-id QUOTE)) QUOTE)`, or nil. The timeline and compose use it. Lookup is by the quote's id with `get-message` (the table key), not `find-message`, so a stored message showing an edit (whose own `id` is the edit id) is found by its original id. `neoment-room-goto-replied` keeps using the quote's id (the replied event id), not the resolved message's `id`, which would be the edit id.

*Alternative:* store only the replied id on the reply and look the cache up by key at render. Rejected: the `replying-to` slot already carries the id and is what `:waiting` and the late-fetch identity checks (`eq` on the placeholder) rely on; replacing it touches far more code and tests.

*Alternative:* make `replying-to` point at the live message itself when loaded. Rejected: the reply would then hold a message that can leave the table, and the fallback would have to be re-attached at that moment for every reply instead of once per cache entry.

### D2. Snapshot the quote when a loaded target leaves the table
Add `neoment-client-messages-removing-functions`, run with ROOM and the list of messages about to be removed, before the removal, from `neoment-room-set-tracked` (both directions) and the untracked branch of `neoment-room-add-message`. `neoment-events` hooks a function that, for each removed message with a cache entry under its effective id, runs `neoment-events--fill-message` into the quote (which copies `edits`, `original` and edit data, so reverts keep working), and clears `:failed` and `:waiting`. The existing untracked hook (`forget-room-replies`) still runs afterwards and drops the entries it drops today.

This replaces every loaded-target sync: the applied-edit, add, redaction and revert `refresh-reply` calls and both `copy-reply-edits` calls (`copy-reply-edits` is deleted). They are only needed so that the copy is right when the message leaves; filling once at that moment gives the same result. Re-rendering is unaffected: each removed call sits on a path whose handler already returns non-nil (table above), except `copy-reply-edits`, which never changed anything shown.

*Alternative:* reorder `neoment-client-room-untracked-functions` to run before clearing. Rejected: it does not cover the untracked add-message replacement or re-tracking, and changes an existing hook's contract.

*Alternative:* keep syncing quotes in untracked rooms only. Rejected: keeps most of the code this change removes.

### D3. Narrow `refresh-reply` to unloaded targets
`refresh-reply` returns early when the room stores EVENT-ID, and no longer fills from the room's message; its remaining job is applying SOURCE (edit or redaction) to the quote, with its `mark-room-changed`. Kept call sites: edit with missing target (`:963`), tracked redaction with missing target (`:1138`), untracked redaction (`:1174`, which now acts only when REDACTS is not the kept message or its applied edit). `revert-reply-edit` is unchanged (already limited to unloaded targets).

### D4. Do not fetch loaded targets; protect waiting replies from late answers
`neoment-events--reply-to` checks `neoment-room-get-message` first. When the target is loaded: reuse the entry if any (clearing `:failed`, not retrying), else create one whose quote is filled from the message (no placeholder, no fetch, empty `:waiting`). The fetch callback, before its unavailable branch, checks whether the room now stores the target: if so it fills the quote from the message, clears `:waiting`/`:failed`, and keeps the entry, so a late 404 never sets a waiting reply's `replying-to` to nil. This takes over what the add-time `refresh-reply` (`:1020`) did for placeholders.

## Risks / Trade-offs

- [A path removes a message from the table without running the new hook, leaving a stale fallback] → Only the two functions in `neoment-client.el` remove messages; tests cover both directions of `set-tracked` and the untracked replacement. Even then, the stale copy shows only while the target is unloaded; any reload makes it live again.
- [Many tests assert on the cached quote object (`neoment-message-content quote`) for loaded targets] → Change those assertions to the resolved message (`neoment-room-replied-message`), or to the quote after the target leaves; the observable expectations stay the same.
- [Untracked-room scenarios where the kept message is a quoted target (tests `untracked-redacts-kept-message`, `untracked-redacted-edit`) no longer update the cached copy while the message is kept] → The copy is refreshed when the kept message is replaced or the room is re-tracked (D2); tests assert via the resolver while kept and on the copy afterwards.
- [Fewer fetches changes request counts in tests] → Update the counts; it aligns with the Replies requirement.

## Migration Plan

None: in-memory state only. Rollback is reverting the commit.

# Proposal

## Why

The reply cache (`neoment-events--reply-cache`, keyed `"<room-id> <event-id>"`) is only cleared when the client is reset. When a room buffer is closed, `neoment-room-set-tracked` clears the room's messages, events and pending events, but its cached reply quotes stay. An untracked room never reads them again (it resolves no replies, and opening the buffer reloads history), so over a long session the cache grows without limit with entries nothing uses (issue #70).

## What Changes

- When a room stops being tracked, every reply-cache entry of that room is removed, except the entry quoted by the room's kept last message (its `replying_to`). An untracked room thus holds at most one entry, and that visible quote keeps following edits and redactions as "Reply quotes follow edits and redactions" (#46) requires. Entries of other rooms are kept.
- `neoment-client.el` gains an abnormal hook, run with the room when it stops being tracked, so `neoment-events.el` can drop the room's entries without `neoment-client.el` requiring it (`neoment-events.el` already requires `neoment-client.el`).
- A reply fetch that completes after its entry was dropped (or replaced by a new entry for the same event, after the room was tracked again) no longer touches the cache entry that is now under its key; it only fills its own placeholder (and marks the room as changed, as before).
- The kept entry's waiting replies are trimmed to the kept message when the room stops being tracked, so it no longer references the closed buffer's messages.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: adds the requirements "Untracked rooms keep only their kept message's reply quote": closing a buffer drops the room's cached reply quotes except the one its kept message quotes, whose waiting replies are trimmed to that message; and "Late reply fetches leave newer cache entries alone": a late reply fetch from before then does not alter a newer cache entry for the same event.

## Impact

- `neoment-client.el`: new hook variable, run from `neoment-room-set-tracked` when untracking, after the room is marked untracked.
- `neoment-events.el`: new helper that removes one room's reply-cache entries except the kept message's quote, added to that hook; the `neoment-events--fetch-reply` callback checks that the entry still holds its placeholder.
- `test/neoment-events-test.el`, `test/neoment-room-test.el`: new tests.
- No API, storage or dependency changes.

# Proposal

## Why

Issue #91: a reply's quote is a separate `neoment-message` copy kept in `neoment-events--reply-cache`, and every change to the replied message must be copied into it by hand (`neoment-events--refresh-reply` at seven call sites, plus `neoment-events--copy-reply-edits`). Each missed path or id mismatch has produced a stale quote (#24, #46, the edit-redaction cases). When the replied message is loaded in the room, the room already holds its current version, so the copy is redundant work that can go wrong.

## What Changes

- Rendering a reply, editing a reply (compose mentions) and other readers of the quote resolve the replied message from the room's live message table when it is loaded, and use the cached quote only when it is not.
- The cached quote becomes a fallback for replied messages the room does not hold. Changes to a loaded replied message are no longer copied into it: the `refresh-reply` calls on loaded targets (applied edit, redaction of a stored message, revert after a redacted edit, message added, and the pending replays and bundled edits that reach those paths) and both `copy-reply-edits` calls go away.
- When a loaded replied message is about to leave the room's message table (the buffer is closed, the room is opened again, or an untracked room replaces its kept message), its cached quote, if any, is refreshed from it once, so the quote keeps following edits and redactions while the message is not loaded.
- `refresh-reply` stays only to apply a received edit or redaction event to the quote of a message the room does not hold (tracked and untracked rooms), and `revert-reply-edit` stays as is. The fetch callback keeps marking the room as changed.
- A reply to a loaded message no longer fetches the replied event: its quote is filled from the loaded message. This matches the existing Replies requirement ("fetched asynchronously if not loaded").
- A fetch that answers after the replied message was loaded leaves the reply's quote in place, even when the answer is a final failure.

Visible behaviour is unchanged except that loaded replied messages are no longer fetched, and quotes of loaded messages can no longer go stale.

## Capabilities

### New Capabilities

### Modified Capabilities
- `matrix-events`: reply quotes read the loaded replied message; the cached quote is a fallback that is synced from events only while the message is not loaded, and from the message when it leaves the room. Requirements "Reply quotes follow the room's message" and "A loaded message fills a pending quote" are restated in those terms; new requirements cover the live lookup, the refresh when a message leaves the room, and no fetch for loaded targets.

## Impact

- `neoment-events.el`: new resolver for the shown quote; `neoment-events--reply-to`, `neoment-events--fetch-reply`, `neoment-events--refresh-reply` (narrowed), the edit and redaction handlers and `neoment-events--handle-message` (call sites removed); `neoment-events--copy-reply-edits` deleted; new snapshot function on a client hook.
- `neoment-client.el`: a hook run before messages leave a room's message table (`neoment-room-set-tracked`, untracked `neoment-room-add-message`).
- `neoment-room.el`: reply quote rendering (`neoment-room--message-lines`) uses the resolver.
- `neoment-compose.el`: edit-of-a-reply mentions use the resolver.
- Tests in `test/neoment-events-test.el` (many assert on the cached quote object) and a few in room/compose tests.
- No API, persisted data or dependency changes.

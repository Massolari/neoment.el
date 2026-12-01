# Proposal

## Why

Issue #46: a reply can keep quoting text that was later redacted. Commit e5a14d9 made cached reply quotes follow live edits and redactions in an open room, but two paths still leave a stale quote in `neoment-events--reply-cache`. Both were reproduced with ERT against the current code:

1. A redaction that arrives while the room's buffer is closed (untracked room) never reaches the cached quote. Edits in the same situation do reach it.
2. When the room is opened again, history delivers the replied message already redacted (or already edited, as a bundled `m.replace`). The room's message is right, but the quote reuses the cache entry and keeps the old text.

So after closing and reopening a room, a reply can still show the text of a message that is now `[Redacted]`. That is a privacy problem, not just a display glitch.

## What Changes

- A redaction of a quoted message received in an untracked room updates the cached quote, the same way an edit already does. When the redaction targets the applied edit of the room's kept message, the quote is refreshed from the reverted message. The room still keeps no pending events.
- When the replied message is added to a room (live, from history, or after reopening the buffer), any cached quote of it is refilled from that message. This covers messages that arrive already redacted or with a bundled edit, and a quote still waiting for, or left without, its fetch (`:failed`).
- A quote records the id of the edit it shows. Redacting that edit while the quoted message is not loaded reverts the quote to the version it had before its first edit, in tracked and untracked rooms.
- The behavior that e5a14d9 added (quotes follow live edits and redactions, validated like messages) is written into the `matrix-events` spec, which does not describe it yet.

## Capabilities

### New Capabilities

### Modified Capabilities
- `matrix-events`: new requirements for keeping reply quotes in sync with the replied message, and an untracked room's dropped edits and redactions still update cached quotes.

## Impact

- `neoment-events.el`: `neoment-events--handle-redaction` (untracked branch) and `neoment-events--handle-message` (new-message branch) call the existing `neoment-events--refresh-reply`. `neoment-events--refresh-reply` fills placeholder quotes from a loaded message. A quote's `edit-data` gains an `:edit-id` key and its `original` slot is used as for room messages, through the new helpers `neoment-events--save-original`, `neoment-events--restore-original` and `neoment-events--revert-reply-edit`. Quotes are not persisted, so storage is unchanged.
- `test/neoment-events-test.el`: new tests for the untracked redaction and the reopen paths.
- No API, dependency or persistence change.
- Closes #46.

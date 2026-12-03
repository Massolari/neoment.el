# Proposal

## Why

When a room is untracked (no open buffer), it keeps only its last message and no raw events. `neoment-events--remaining-edit` looks for the previous valid edit by scanning `neoment-room-events`, which is always empty in an untracked room. So redacting the newest edit of the kept message always reverts it to its original content, even when an older edit is still valid. Since PR #85 (#46), the same wrong text is also copied into cached reply quotes (issue #90). A cached quote of a message the room does not store has the same problem in tracked rooms too: it can only go back to its original.

Example: in an untracked room, the kept message `$h` says "hello". Edit `e1` changes it to "v1", then edit `e2` changes it to "v2". When `e2` is redacted, `$h` shows "hello" instead of "v1", and so do its quotes, until the room is opened again.

## What Changes

- Each message, and each cached reply quote, keeps a small list of the valid edits it has received: their ids, timestamps and new content. The list has a fixed maximum size and is not persisted.
- Redacting the applied edit in an untracked room reverts the kept message to the newest edit in that list that is not redacted, or to the original version when the list has none. Tracked rooms keep using their raw events.
- Redacting an edit that was not applied removes it from the list of the message or quote that has it, so that a later revert can never bring it back. Nothing shown changes.
- Redacting the applied edit shown by a quote of a message the room does not store reverts the quote to the newest remaining edit in the quote's own list, not always to the original.
- A quote filled from the room's message also copies that message's edit list. So after the room drops the message, the quote still knows the earlier edits.
- The list is cleared when its message is redacted. It belongs to the message object, so it goes away when an untracked room replaces its kept message with a newer one, and when a room starts being tracked and reloads its messages.

## Capabilities

### New Capabilities
<!-- none -->

### Modified Capabilities
- `matrix-events`: in untracked rooms, redacting the newest edit reverts to the newest remaining edit, not the original. Quotes of messages the room does not store revert the same way. A quote filled from the room's message now reverts to that message's earlier edit, where before it went back to the original.

## Impact

- `neoment-client.el`: a new non-persisted `edits` slot on `neoment-message`.
- `neoment-events.el`: `neoment-events--handle-message` (edit branch), `neoment-events--apply-edit`, `neoment-events--remaining-edit`, `neoment-events--revert-edit`, `neoment-events--apply-redaction`, `neoment-events--handle-redaction` (tracked edit branch and untracked branch), `neoment-events--refresh-reply`, `neoment-events--revert-reply-edit` and `neoment-events--fill-message`.
- `neoment-storage.el`: no change. The list is not saved, just like `original`.
- `test/neoment-events-test.el`: new ERT tests. `neoment-events-reply-quote-loaded-then-unloaded-redacted-edit` changes its expected result.
- No new network calls and no new dependencies.

# Proposal

## Why

Issue #123: when the newest edit of a message set an attachment and that edit is redacted, the message reverts to the previous edit's text but keeps the redacted edit's attachment. A redacted edit must never be shown again, and its attachment is part of what it showed.

Example: message `$h` (text) is edited by `$e1` (text only) and then by `$e2` (an image). Redacting `$e2` shows `$e1`'s text with `$e2`'s image still attached.

## What Changes

- Reverting a message to a remaining edit (after its applied edit is redacted) takes the attachment from that edit, or from the message's original version when that edit has no usable attachment. The redacted edit's attachment is dropped.
- The same applies to every revert path: a stored message in a tracked room, the kept message of an untracked room (PR #122, merged), and the reply quote of a message the room does not store (PR #122). Quotes of stored messages are refilled from the message and so follow it.
- Applying a normal (non-revert) edit is unchanged: an edit without a usable attachment still keeps the attachment the message currently shows.

## Capabilities

### New Capabilities

### Modified Capabilities
- `matrix-events`: adds a requirement that reverting to a remaining edit shows that edit's attachment, else the original's, never the redacted edit's.

## Impact

- `neoment-events.el`: `neoment-events--revert-edit` and `neoment-events--revert-reply-edit` (the remaining-edit branches).
- `test/neoment-events-test.el`: new regression tests.
- No API, cache format or dependency changes.

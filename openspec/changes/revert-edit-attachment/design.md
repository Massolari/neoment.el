# Design

## Context

`neoment-events--apply-new-content` sets a message's attachment only when the new content has a usable one; otherwise the message keeps what it shows (requirement "Edits keep or ignore attachments"). Reverting reuses it:

- `neoment-events--revert-edit` (stored message, tracked or untracked room) calls `neoment-events--apply-edit` with the remaining edit, which calls `apply-new-content`.
- `neoment-events--revert-reply-edit` (quote of a message the room does not store, added by PR #122, merged) calls `apply-new-content` with the remaining edit.

At revert time the message still shows the redacted edit's attachment, so a remaining edit without an attachment keeps it. The fallback branches (no remaining edit) use `neoment-events--restore-original`, which already restores `:attachment` from `original`, so they are correct. Quotes of stored messages are refilled by `neoment-events--fill-message` and follow the message.

## Goals / Non-Goals

**Goals:**
- Every revert-to-a-remaining-edit path shows that edit's attachment, else the original's.

**Non-Goals:**
- Changing live, pending or bundled edits that carry no attachment: they keep keeping the current attachment.
- Replaying the whole edit chain to reproduce what live arrival order would have shown.

## Decisions

**Reset the attachment to the original's before applying the remaining edit.** In both revert branches that apply a remaining edit, when the message (or quote) has an `original`, set its attachment to `(plist-get original :attachment)` first, then apply the edit as today. `apply-new-content` then overrides it when the remaining edit has a usable attachment. A small helper (e.g. `neoment-events--apply-reverted-content`) keeps the two call sites identical; in `revert-edit` the reset happens just before `apply-edit` (whose `save-original` is a no-op here, since the message already has edit data).

Alternatives considered:
- *Change `apply-new-content` to always use the original's attachment when the content has none*: would also change normal edits, which the spec says keep the current attachment. Rejected (out of scope).
- *Replay all remaining edits oldest to newest*: reproduces "chained" keeping (e.g. `$e1` image, `$e2` text, redact `$e3` shows `$e1`'s image), but the untracked and quote paths only remember up to 8 edits and the tracked path only finds the newest one. The original-based fallback matches how a message loaded with a bundled edit is built (`neoment-events-event-to-message` takes the outer content's attachment when `m.new_content` has none), so it is the consistent rule.

**No `original`.** A message restored from the cache shows an edit but has no `original` (see `neoment-events--save-original`). Then the attachment is left as is, as today: nothing better is known.

## Risks / Trade-offs

- [Chained attachment differs from live] A message edited by `$e1` (image B), `$e2` (text), `$e3` (image C) showed B after `$e2` live; reverting to `$e2` after redacting `$e3` shows the original's attachment instead. → Accepted: it matches what a fresh load of the message with `$e2` bundled shows.
- [Cache-restored messages] Without `original` the redacted edit's attachment may stay. → Pre-existing limitation, unchanged.

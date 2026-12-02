## Context

A reply quote is a `neoment-message` cached in `neoment-events--reply-cache`. It is changed by these paths in `neoment-events.el`:

- `neoment-events--fill-message` (called from `neoment-events--fetch-reply` and from `neoment-events--refresh-reply` when the room holds the message) copies the displayed fields from a source message. Since commit 7d95c31 (#46) it copies `:id` and `:timestamp` of the source's edit data, adds `:edit-id` (the source's current id, which is the shown edit's id), and copies `original`.
- `neoment-events--refresh-reply`, when the room does not hold the message, applies a live edit itself: it saves `original` and sets `edit-data` to `(:id ORIG :timestamp TS :edit-id EDIT)`.

So the room-fill path and the live-edit path already agree. The fetch path does not when the fetched event has a usable bundled edit: `neoment-events--event-message-fields` returns `neoment-events-event-to-message` of the replacement event itself. That message has no edit data, no `original`, the replacement's id and the replacement's timestamp, so the quote records no edit and takes the wrong timestamp.

Rendering: `neoment-room--message-lines` (`neoment-room.el` ~653-666) draws a quote as sender plus body lines and never reads the quote's `edit-data`; "(edited)" is added only for the message's own lines. A quote's edit data is internal state used by:

- the ordering check in `refresh-reply` (`(< (plist-get edit-data :timestamp) ts)`), which ignores an edit older than the one shown;
- `neoment-events--revert-reply-edit`, which matches `:edit-id` and needs `original` to revert the quote when the shown edit is redacted.

## Goals / Non-Goals

**Goals:**
- Settle issue #74 with "copy `edit_data`", on every fill path, and pin it with spec scenarios and ERT tests.
- Make a fetched quote with a bundled edit record that edit, its `original` and the outer event's timestamp.

**Non-Goals:**
- Showing "(edited)" on quotes.
- Changing how quotes are rendered, fetched or cached.

## Decisions

- **Keep copying edit data in `fill-message` instead of omitting it from quotes.** Omitting it would break the ordering check and the revert-on-redaction of the shown edit.
- **Fix the bundled-edit fetch in `event-message-fields`, not in `fill-message` or `fetch-reply`.** It builds the message from the outer event, saves its version with `neoment-events--save-original`, takes the shown fields (content, formatted content, mentions, attachment) from the message of the replacement event as before, and sets edit data `(:id ORIG :timestamp EDIT-TS)` and the message id to the edit's id, as `neoment-events--apply-edit` does for a room message. The outer timestamp is kept. `fill-message` then derives `:edit-id` from that id, exactly as for a room message, and `fetch-reply` already resets the quote's id to the original event id. The same validity checks as before (usable `m.new_content`, outer event not redacted, same sender) gate the bundled edit.
- **Not `neoment-events--apply-edit` itself.** The existing scenario "Fetched replacement without a usable attachment" requires the replacement's top-level attachment when `m.new_content` has no usable one; `apply-edit` would keep the outer event's. Taking the fields from the replacement's message keeps that; only when the replacement gives no attachment at all is the outer event's kept, as a live edit does.
- **Tests follow existing helpers** (`neoment-events-test`, `neoment-events-test-reply-fetch`, `neoment-events-test-edit`, `neoment-events-test-redact`, and the untrack-then-newer-message pattern) to make the room drop `$orig`.

## Risks / Trade-offs

- [The room-fill tests pass right away, since that fix already exists] → Check during apply that they fail when the `edit-data` copy in `fill-message` is temporarily set to nil. The bundled-edit fetch tests must fail before the `event-message-fields` change.

## Context

A reply quote is a `neoment-message` cached in `neoment-events--reply-cache`. It is changed by two paths in `neoment-events.el`:

- `neoment-events--fill-message` (called from `neoment-events--fetch-reply` and from `neoment-events--refresh-reply` when the room holds the message) copies the displayed fields from a source message.
- `neoment-events--refresh-reply`, when the room does not hold the message, applies a live edit itself and sets `edit-data` to `(:id ORIG :timestamp TS :edit-id EDIT)`.

Issue #74 was filed when `fill-message` did not copy `edit-data`. Commit 7d95c31 (#46) has since changed it to copy `:id` and `:timestamp` from the source and add `:edit-id` (the source's current id, which is the shown edit's id), plus `original`. Both paths now produce the same shape. The issue is open only because nothing records or tests that.

Rendering: `neoment-room--message-lines` (`neoment-room.el` ~653-666) draws a quote as sender plus body lines and never reads the quote's `edit-data`; "(edited)" is added only for the message's own lines (~694-698). So a quote's edit data is not visible; it is internal state used by:

- the ordering check in `refresh-reply` (`(< (plist-get edit-data :timestamp) ts)`), which ignores an edit older than the one shown;
- `neoment-events--revert-reply-edit`, which matches `:edit-id` to revert the quote when the shown edit is redacted.

## Goals / Non-Goals

**Goals:**
- Settle issue #74 with "copy `edit_data`" (the option already in the code), and pin it with spec scenarios and ERT tests.

**Non-Goals:**
- Showing "(edited)" on quotes.
- Changing how quotes are rendered, fetched or cached.

## Decisions

- **Keep copying edit data in `fill-message` instead of omitting it from quotes in both paths.** Omitting it would break the ordering check (an older live edit would overwrite a quote that shows a newer edit, once the room drops the message) and the revert-on-redaction of the shown edit, which needs `:edit-id`. Copying costs nothing and is already in place.
- **No production code change.** Tests are added first; if one fails, the fix goes in `neoment-events--fill-message` only.
- **Tests follow existing helpers** (`neoment-events-test`, `neoment-events-test-reply-fetch`, `neoment-events-test-edit`, and the untrack-then-newer-message pattern of `neoment-events-reply-quote-untracked-redacted-edit`) to make the room drop `$orig`.

## Risks / Trade-offs

- [The tests pass right away, since the fix already exists] → Check during apply that each new test fails when the `edit-data` copy in `fill-message` is temporarily set to nil, so they really cover the regression.

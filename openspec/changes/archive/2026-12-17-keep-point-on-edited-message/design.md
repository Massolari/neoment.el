# Design

## Context

`neoment-room-render-buffer` saves an anchor for point, and for each window's point and start, with `neoment-room--position-anchor`: the message key (the `neoment-message` text property, the message's effective id) plus an offset. After erasing and re-inserting the buffer it resolves each anchor with `neoment-room--anchor-position`, which finds the first character of the message with `text-property-any`. That function compares values with `eq`.

Verified in the code (`neoment-events.el`):

- Before any edit, the key is the message's own `neoment-message-id` string.
- The first edit (`neoment-events--apply-edit`, and the bundled-edit path in `neoment-events--event-message-fields`) sets `edit-data :id` to the `event_id` taken from the edit event's `m.relates_to`, a different string object, and replaces `neoment-message-id` with the edit's id. The effective id is now that new string.
- Each later edit sets `edit-data :id` again from the new event, another new string.

So after any edit the key saved before the render is `equal` but not `eq` to the property in the new text, `text-property-any` returns nil, and the `(null pos)` branch returns `point-max`. A batch reproduction (handle `$a`, handle `$b`, point on `$a`, handle an `m.replace` edit of `$a` through `neoment-events-handle`, render) leaves point at the end of the buffer with no `neoment-message` property; with an `equal` lookup point stays on `$a`. `neoment-room--image-position` already compares with `equal`, so anchors on image lines are not affected beyond the first lookup.

## Goals / Non-Goals

**Goals:**
- Resolve anchors by id value, so point, window point and window start survive edits of the anchored message.

**Non-Goals:**
- Changing how edits store ids (making the effective id keep its old string object). That would rely on string identity across the code and still break for messages rebuilt from the cache or from history.
- Rewriting the other `text-property-any` callers that work today (see Risks).

## Decisions

**Find the message start with an `equal` scan of `neoment-message` property runs.** Walk the buffer with `next-single-property-change` on `neoment-message` from `point-min`, and return the first position whose property is `equal` to the key. This is the same pattern `neoment-room--image-position` uses for images. Put it in a small helper (for example `neoment-room--message-position`) and call it from `neoment-room--anchor-position` in place of `text-property-any`.

Alternatives considered:
- `text-property-search-forward` with its default `equal` predicate: also correct, but it moves point and returns a match struct; the explicit loop is shorter in a function that must not move point, and matches existing code.
- Interning ids, or saving the anchor key from the message struct after the render: more moving parts for the same result.

The rest of `neoment-room--anchor-position` (offset walk, clamping to the message end, image branch, `point-max` fallback when the message is really gone) stays as it is.

**Regression tests through the event path.** In `test/neoment-room-test.el`, add messages with `neoment-room-test-handle-msg`, render with `neoment-room-test-buffer`, put point inside a body that is not the last one, handle an edit with `neoment-events-handle` and `neoment-room-test-edit-event`, then call `neoment-room-render-buffer` and check that point is on the message (its `neoment-message` property is `equal` to the id and point is not `point-max`). Pass the target id as `(copy-sequence "$a")` so the test does not depend on how the reader or byte compiler shares string literals. Cover: an edit by another user, an own edit (sender `@me:s`), a second edit of the same message, and a window case (buffer shown in a selected window, window start and point on the edited message, both still on it after the render).

## Risks / Trade-offs

- [The scan is linear in the number of message runs] → It runs a handful of times per render, which already rebuilds the whole buffer; `text-property-any` is linear too.
- [Other `text-property-any` lookups by id] → `neoment-room--goto-message` already works around `eq` by trying each message's effective id from the room table; `neoment-room--quote-bounds` (used by `neoment-room--toggle-quote`) takes its id from the message struct, which the synchronous render uses as is, so it matches. Neither moves point to the wrong place today, so they stay out of this change; they could use the new helper later.

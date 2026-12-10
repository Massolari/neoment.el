# Design

## Context

- `neoment-room-edit` (`neoment-room.el`) calls `neoment-compose-open` with `:relation (:type replace :message MESSAGE)`. `neoment-compose-open` (`neoment-compose.el`) prefills `(neoment-message-content message)`, the plain `body`, keeping only non-empty lines, and leaves the buffer empty when the edit's attachment `:filename` equals that body.
- A message's `formatted-content` already holds the shown version's `formatted_body`: `neoment-events--formatted-body` keeps it only for `format` `org.matrix.custom.html` and never the `"* "` edit fallback, and edits (bundled or live) update it from `m.new_content`.
- `neoment-room--body-text` (`neoment-room.el`) is the conversion forward and the timeline use: `neoment-markdown-from-html` of the formatted content when present, else the body, with NUL characters removed.
- neoment sends every text message with a `formatted_body`: `neoment-compose--html-with-mentions` runs `neoment-markdown-to-html` on the body and turns each mention of a user with a known display name into `<a href="https://matrix.to/#/@user:s">Name</a>`.
- The HTML-to-markdown conversion is not the inverse of the markdown-to-HTML one. A mention pill comes back as `[Alice](https://matrix.to/#/@alice:s)`, a markdown link, and `neoment-markdown-to-html` does not treat a user id inside a link as a mention, so it would not be in `m.mentions`. Some text also changes: `a_b_c` is sent as `a<em>b</em>c` and comes back as `a*b*c`.

## Goals / Non-Goals

**Goals:**
- Prefill edits of formatted messages written elsewhere with their formatting, using the forward conversion.
- Leave the prefill of messages written in neoment byte-for-byte as today.
- Keep mentions working when an edit is prefilled from converted HTML.

**Non-Goals:**
- Making the HTML-to-markdown conversion lossless, or changing what forward or the timeline show.
- Keeping blank lines in the prefill (the current "non-empty lines" rule stays).

## Decisions

1. **Reuse `neoment-room--body-text` for the conversion.** It is the forward conversion the issue asks to reuse. `neoment-compose.el` calls it with a `declare-function` (as `neoment-room.el` does for compose); compose buffers are only opened from room buffers, so `neoment-room` is loaded. Alternative considered: moving the function to `neoment-markdown.el` or `neoment-events.el`; rejected as a rename with no behavior gain.

2. **Prefer the plain body when it reproduces the formatted content.** The helper (for example `neoment-compose--edit-text (message room-id)`) returns the plain content when the formatted content is nil or equals `(car (neoment-compose--html-with-mentions content room-id))`, i.e. what neoment would send for that body in the compose buffer's room. Otherwise it returns the converted text. This keeps neoment's own messages exactly as typed (avoiding the lossy round trip) and still catches any message whose formatting the body does not carry. Alternative considered: always converting, as forward does; rejected because it would rewrite the user's own markdown (`my_var` to `my*var*`, NUL removal, blank-line loss already present) on every edit. Alternative considered: detecting "written in another client"; there is no reliable marker, and the round-trip test is the actual condition that matters.

3. **Turn mention pills back into user ids in the converted text.** A new function in `neoment-markdown.el` (for example `neoment-markdown-unlink-mentions`) replaces each markdown link `[text](https://matrix.to/#/ID)` whose ID, after percent-decoding, matches `neoment-markdown-mention-regexp` in full, by the ID. Links to rooms, aliases or events, and links whose ID is not a whole user id, are kept. It runs only on the converted text in the edit path, not inside `neoment-room--body-text`, so forward keeps sending pills as plain links and does not start pinging users. On sending, `neoment-compose--html-with-mentions` turns the id back into a pill and lists it in `m.mentions` when the display name is known (the existing rule).

4. **The attachment-caption check keeps using the plain body.** "Filename equals content" decides whether the body is a caption, which is a property of `body`, not of the HTML. When the body equals the filename the buffer stays empty even if a `formatted_body` exists.

5. **Where the choice is made.** The prefill stays in `neoment-compose-open` (tests and other callers open edits with just the message), replacing the direct `neoment-message-content` read. `neoment-room-edit` is unchanged.

## Risks / Trade-offs

- [The round-trip test depends on current display names] A neoment message with a mention whose display name changed no longer reproduces its formatted content, so it is converted. → Decision 3 turns the pill back into the id, giving the same text the user typed in the common case; only lossy constructs (intraword `_`) can differ.
- [Any matrix.to user link becomes a mention] A deliberate link like `[profile](https://matrix.to/#/@alice:s)` would become `@alice:s` and, if Alice has a display name, mention her on send. → Matches how clients render such links (as pills); acceptable.
- [Conversion is lossy for some HTML] Tables, nested lists, headings beyond `h3`, colors, etc. are flattened by `neoment-markdown-from-html`. → Same as forward and the timeline; the user sees the result before sending and can cancel.
- [Cross-file private call] `neoment-compose.el` calls `neoment-room--body-text`. → `declare-function` keeps byte-compilation clean; `make compile` checks it.

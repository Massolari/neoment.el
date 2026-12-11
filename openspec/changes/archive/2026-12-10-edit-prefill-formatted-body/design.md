# Design

## Context

- `neoment-room-edit` (`neoment-room.el`) calls `neoment-compose-open` with `:relation (:type replace :message MESSAGE)`. `neoment-compose-open` (`neoment-compose.el`) prefills `(neoment-message-content message)`, the plain `body`, keeping only non-empty lines, and leaves the buffer empty when the edit's attachment `:filename` equals that body.
- A message's `formatted-content` already holds the shown version's `formatted_body`: `neoment-events--formatted-body` keeps it only for `format` `org.matrix.custom.html` and never the `"* "` edit fallback, and edits (bundled or live) update it from `m.new_content`.
- `neoment-room--body-text` (`neoment-room.el`) is the conversion forward and the timeline use: `neoment-markdown-from-html` of the formatted content when present, else the body, with NUL characters removed.
- `neoment-markdown-from-html` writes some constructs in a display-only form that `neoment-markdown-to-html` does not read back: blockquotes as `┃ ` lines, spoilers as `[Spoiler](<text>)` and custom emoticons as `[img: :name:](mxc://…)`. The compose syntax for them is `> ` lines and `>!text<!` (parsed by `neoment-markdown--quotes-and-spoilers`); custom emoticons have none.
- neoment sends every text message with a `formatted_body`: `neoment-compose--html-with-mentions` runs `neoment-markdown-to-html` on the body and turns each mention of a user with a known display name into `<a href="https://matrix.to/#/@user:s">Name</a>`.
- The HTML-to-markdown conversion is not the inverse of the markdown-to-HTML one. A mention pill comes back as `[Alice](https://matrix.to/#/@alice:s)`, a markdown link, and `neoment-markdown-to-html` does not treat a user id inside a link as a mention, so it would not be in `m.mentions`. Some text also changes: `a_b_c` is sent as `a<em>b</em>c` and comes back as `a*b*c`.

## Goals / Non-Goals

**Goals:**
- Prefill edits of formatted messages written elsewhere with their formatting, using the forward conversion in an editable mode whose output sends back as the same constructs.
- Leave the prefill of messages written in neoment byte-for-byte as today.
- Keep mentions working when an edit is prefilled from converted HTML.

**Non-Goals:**
- Making the HTML-to-markdown conversion lossless, or changing what forward or the timeline show (their output is unchanged).
- Keeping blank lines in the prefill (the current "non-empty lines" rule stays).

## Decisions

1. **Reuse `neoment-markdown-from-html` with an EDITABLE argument.** The edit path calls `(string-replace "\0" "" (neoment-markdown-from-html formatted t))`, the conversion forward uses through `neoment-room--body-text`. With EDITABLE non-nil, blockquotes become `> ` lines, spoilers `>!text<!` (tags dropped, entities decoded, newlines turned into spaces since the syntax is one line; the spoiler reason is dropped, as compose has no syntax for it) and custom emoticons their `title` or `alt` shortcode text (for example `:party:`). Without it the output is unchanged, so forward and the timeline are unaffected. Calling the public `neoment-markdown.el` function directly avoids a cross-module call to the private `neoment-room--body-text` and its `declare-function`. Alternatives considered: calling `neoment-room--body-text` (sends a literal `┃` and `[Spoiler](<…>)` when the prefill is sent unchanged); post-processing its output (the display forms are ambiguous with typed text).

2. **Prefer the plain body when it reproduces the formatted content.** The helper (for example `neoment-compose--edit-text (message room-id)`) returns the plain content when the formatted content is nil or equals `(car (neoment-compose--html-with-mentions content room-id))`, i.e. what neoment would send for that body in the compose buffer's room. Before comparing, each user mention pill `<a href="https://matrix.to/#/@user:s">TEXT</a>` is replaced on both sides by its user id (`neoment-compose--unpill-mentions`), so the comparison ignores display names: a neoment message still prefills its plain body after a mentioned user renames, or leaves and is no longer pilled on send. Otherwise it returns the converted text. This keeps neoment's own messages exactly as typed (avoiding the lossy round trip) and still catches any message whose formatting the body does not carry. Alternative considered: always converting, as forward does; rejected because it would rewrite the user's own markdown (`my_var` to `my*var*`, NUL removal, blank-line loss already present) on every edit. Alternative considered: detecting "written in another client"; there is no reliable marker, and the round-trip test is the actual condition that matters.

3. **Turn mention pills back into user ids in the converted text.** A new function in `neoment-markdown.el` (`neoment-markdown-unlink-mentions`) replaces each markdown link `[text](https://matrix.to/#/ID)`, whose text may hold one level of brackets (bridged names like `[Discord] Carol`), and whose ID, after percent-decoding, matches `neoment-markdown-mention-regexp` in full, by the ID. Links to rooms, aliases or events, and links whose ID is not a whole user id, are kept. It runs only on the converted text in the edit path, not in the display conversion, so forward keeps sending pills as plain links and does not start pinging users. On sending, `neoment-compose--html-with-mentions` turns the id back into a pill and lists it in `m.mentions` when the display name is known (the existing rule).

4. **The attachment-caption check keeps using the plain body.** "Filename equals content" decides whether the body is a caption, which is a property of `body`, not of the HTML. When the body equals the filename the buffer stays empty even if a `formatted_body` exists.

5. **Kept mentions follow the edit text.** When an edit of a reply whose replied-to message is a placeholder keeps the stored mentions the text does not name (`neoment-compose--unnamed-mentions`), "named" is computed from the edit text (Decision 2), the text actually prefilled, not from the plain body.

6. **Where the choice is made.** The prefill stays in `neoment-compose-open` (tests and other callers open edits with just the message), replacing the direct `neoment-message-content` read. `neoment-room-edit` is unchanged.

## Risks / Trade-offs

- [The round-trip test depends on current display names] Handled by comparing pills by user id only (Decision 2).
- [Any matrix.to user link becomes a mention] A deliberate link like `[profile](https://matrix.to/#/@alice:s)` would become `@alice:s` and, if Alice has a display name, mention her on send. → Matches how clients render such links (as pills); acceptable.
- [Conversion is lossy for some HTML] Tables, nested lists, headings beyond `h3`, colors, etc. are flattened by `neoment-markdown-from-html`. → Same as forward and the timeline; the user sees the result before sending and can cancel.
- [Spoiler reason and multi-line spoilers] The editable form drops the reason and joins lines. → Compose has no syntax for either; the user sees the result before sending.
- [Custom emoticons become text] Sending the edit unchanged sends the shortcode, not the image. → Compose cannot insert custom emoticons; text is the sane fallback.

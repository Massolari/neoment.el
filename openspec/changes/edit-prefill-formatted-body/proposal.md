# Proposal

## Why

Editing a message prefills the compose buffer with the message's plain `body` (issue #146). When the message has a `formatted_body` that the body does not reproduce, such as bold, links, lists or code written in another client, the user sees text without that formatting, and sending the edit replaces the formatted message with one built from the plain body: the formatting is lost. The same happens for an attachment caption. Forwarding (`neoment-room-forward`) already converts `formatted_body` to markdown with `neoment-room--body-text`; editing should use the same conversion.

## What Changes

- The edit prefill (text messages and attachment captions) uses the message's `formatted_body` converted to markdown by `neoment-markdown-from-html`, the conversion forward uses, in a new editable mode: blockquotes, spoilers and custom emoticons come out in compose syntax (`> `, `>!text<!`, the shortcode) instead of their display form, so sending the prefill unchanged keeps them. Display and forward output are unchanged.
- When the message has no formatted content, or its formatted content is the HTML neoment would send for its plain body in this room (mention pills compared by user id, so renames do not matter), the plain body is prefilled as today. Messages written in neoment, and plain messages from other clients, therefore keep the exact markdown the user typed (the conversion is not lossless, for example `a_b_c` comes back as `a*b*c`).
- In the converted text, a mention pill (a markdown link whose URL is `https://matrix.to/#/<user id>`, as neoment and other clients send mentions) becomes the bare user id, so that sending the edit mentions that user again in `m.new_content` instead of sending a plain link.
- The rich-reply fallback (`<mx-reply>`) is dropped from the prefill by the conversion, so editing a reply written in another client no longer prefills the quoted text.
- Unchanged: an attachment whose plain body equals its filename still opens with an empty buffer; empty lines are still dropped from the prefill; forward still sends mention pills as links.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: "Initial content" prefills the markdown converted from the formatted content when the plain content does not reproduce it, with mention pills turned back into user ids.

## Impact

- `neoment-compose.el`: `neoment-compose-open` computes the edit prefill through a new helper that chooses between the plain body and the converted formatted content, reusing `neoment-markdown-from-html` and `neoment-compose--html-with-mentions`; kept mentions of an edit are computed from that text.
- `neoment-markdown.el`: an EDITABLE argument to `neoment-markdown-from-html`, and a small helper that turns matrix.to user links in markdown back into user ids (uses `neoment-markdown-mention-regexp`).
- `neoment-room.el`: no change.
- `test/neoment-compose-test.el`, `test/neoment-actions-test.el`, `test/neoment-markdown-test.el`: new cases.
- No API, cache format or dependency changes.

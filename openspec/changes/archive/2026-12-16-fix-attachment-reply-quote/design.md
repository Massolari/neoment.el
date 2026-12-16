# Design

## Context

See proposal.md for motivation. `neoment-room--message-lines` (`neoment-room.el`) builds both the quote and the body of a message. The body part checks `neoment-message-attachment` and calls `neoment-room--attachment-bubble`. The quote part only splits `neoment-room--body-text` of the replied message into lines, dropping empty ones, so an empty body gives no line.

The data is already there: the quote message carries the attachment, both when it is filled from a loaded message (`neoment-events--fill-message`) and when it is fetched (`neoment-events--event-message-fields`). Redaction leaves a message with no attachment.

This is the only place that shows a replied message's content. The compose buffer has no preview: it only names the sender in its buffer name (`Replying to <name>`).

## Goals / Non-Goals

**Goals:**
- One rendering for an attachment, in the message and in its quote.

**Non-Goals:**
- A preview of the replied message in the compose buffer.
- Playing or opening the replied attachment from the quote. Commands at point keep acting on the reply that owns the line. From the keyboard, `R` goes to the replied message, where `o` opens it.
- Inline images in quotes.

## Decisions

**Reuse `neoment-room--attachment-bubble` in the quote.** When the replied message has an attachment, call it with the attachment and the body text, push `┃ ` plus the bubble, and use the returned caption (or the empty string) in place of the body in the existing line loop. It already decides when the body is only the file name, so the quote and the original cannot disagree. Alternative: show a placeholder only when the body is empty. Rejected: a voice message with body `Voice message` would still not show the bubble the issue asks for.

**All attachment types, not only audio.** The cause is the same and a condition on the type would be extra code for a worse result. The visible effect is that quotes of images and files gain a bubble.

**Faces come from the existing line styling.** `neoment-room--style-line` adds `neoment-comment` beneath existing faces to lines starting with the bar, so the bubble keeps its own faces and needs no special case. The emote prefix already excludes messages with an attachment.

**Inline images are unaffected.** `neoment-media-add-images` works from the header line and the attachment of the message that owns it, never from a quote.

## Risks / Trade-offs

- [Quotes of captioned attachments are one line taller] → Accepted: the original is shown the same way.
- [The bubble in a quote looks openable, but `o` there answers `No attachment on this message` for a text reply] → Accepted: this is the rule for every quote line, and `R` then `o` works.

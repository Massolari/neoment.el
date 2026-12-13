# Design

## Context

`neoment-room-forward` calls `neoment-compose-send` with `neoment-room--body-text` of the message (markdown, from `formatted_body` when present) as the caption, and `(neoment-room--compose-attachment attachment)` without a body. `neoment-compose-message-content` already turns a blank caption with an attachment into `body` = filename with no `format`/`formatted_body` (#112), but a filename body is not blank, so it is rendered as markdown.

Editing already solves the same problem: `neoment-room-edit` passes the message's plain content to `neoment-room--compose-attachment` (which then fills a missing filename from a body that `neoment-room-filename-p` accepts), and `neoment-compose-open` starts with an empty caption when the attachment's `:filename` equals that plain content. The timeline (`neoment-room--attachment-bubble`) also hides a caption equal to the filename.

## Goals / Non-Goals

**Goals:**
- Forward a filename-only attachment message captionless, using the same rule as edit.

**Non-Goals:**
- Changing how a real caption is converted (HTML -> markdown -> HTML round trip stays as for text messages).
- Changing `neoment-compose-message-content` or the edit path.

## Decisions

- **Resolve the attachment with the body, like edit.** Call `(neoment-room--compose-attachment (neoment-message-attachment message) (neoment-message-content message))`. This reuses the edit's filename resolution, so an event without `filename` whose body is `x.png` gets `:filename "x.png"`. Alternative: compare only against the event's `filename` — rejected, it leaves the common no-`filename` case broken and diverges from edit.
- **Pass an empty caption when the plain content equals the resolved filename.** In `neoment-room-forward`, if the resolved attachment's `:filename` is a string `equal` to the message's plain content (the same test as `neoment-compose-open`), send `""` as the body; otherwise send `neoment-room--body-text` as today. The compose blank-caption rule then produces `body` = filename and no `format`/`formatted_body`. Alternative: add a new helper or special-case in compose — rejected as unnecessary; the blank-caption path already exists.
- Compare against the plain `content`, not the markdown from HTML, since the filename is what the sender put in `body`.

## Risks / Trade-offs

- [A sender really captioned a file with exactly its filename] → it forwards captionless with the same `body`; the visible result is identical, only the `formatted_body` is dropped. Acceptable and consistent with timeline and edit.
- [Body looks like a file name but is a caption, e.g. `see.png` on an image without `filename`] → treated as filename, as edit and the timeline already do.

# Design

## Context

All `m.room.message` content is built by `neoment-compose-message-content` (neoment-compose.el). It always starts from `msgtype m.text`, `body`, `format org.matrix.custom.html` and `formatted_body` (the markdown rendered to HTML), then, with an attachment, swaps `msgtype` and appends `filename`/`url`/`info`. Its callers that pass attachments are `neoment-compose-send-and-close` (via `neoment-compose-send`; it already tests the body with `string-blank-p` and allows a blank body only when there is an attachment) and `neoment-room-forward` (passes `neoment-room--body-text` of the source, which can be `""`). The upload path (`neoment-media-upload`) already stores the bare file name (`file-name-nondirectory`) as `:filename`; no existing path sets `body` to the filename. Compose's edit flow never passes an attachment today, but the function supports it and has tests for it.

## Goals / Non-Goals

**Goals:**
- Blank caption + attachment → `body` is the filename, no `format`/`formatted_body`, in every content the function builds (plain, reply, thread, an edit's `m.new_content` and outer fallback).

**Non-Goals:**
- Changing the receiving/display side (it already hides a caption equal to the filename).
- Fixing forwarded attachments that lack a filename sending `"filename": {}` (separate bug).
- Changing what the compose buffer considers "nothing to send".

## Decisions

- **Fix in `neoment-compose-message-content`, not in `neoment-compose-send-and-close`.** One place covers compose, forward and edit. The alternative (substituting the filename in send-and-close) would miss forwarding and still emit `formatted_body`.
- **Blank = `string-blank-p`**, the same test send-and-close uses, so whitespace-only captions count as blank. Effective body = the attachment's `:filename` when it is a non-empty string, otherwise `"attachment"` (the generic name the media-attachments spec already uses for nameless attachments).
- **Compute the effective body once, early**, and use it for `body` and the edit fallback `"* " + body`. When the caption is blank, skip the HTML/mention step and build the base content without `format`/`formatted_body`, rather than deleting the keys afterwards (which would also need the existing `copy-alist` care for shared backquote constants). Mentions from `reply-sender`/`kept-mentions` still apply; the filename is not scanned for mentions.
- Without an attachment nothing changes (a blank body cannot be sent from compose anyway).

## Risks / Trade-offs

- [A filename that looks like markdown or a mention] → it goes only into plain `body`, with no `formatted_body`, and is not scanned for mentions, so no accidental pings or rendering.
- [Editing such a message later inserts the filename as editable caption text] → already the case for media events from other clients; out of scope.

# Proposal

## Why

Compose lets the user send an attachment with a blank caption, and the event then goes out with `body: ""` plus an empty `format`/`formatted_body`. For media messages the Matrix spec says `body` is the filename when there is no caption, so clients that show `body` (or use it as the filename/alt text) show nothing (issue #112).

## What Changes

- When an attachment message's caption is blank (empty or whitespace only, the same test compose already uses to decide whether there is anything to send), the content's `body` is the attachment's filename, and the content has no `format` or `formatted_body`.
- The same applies to every path that builds attachment content: the compose buffer (`C-c C-c`), forwarding a message with an attachment, and an edit that carries an attachment (inside `m.new_content`, with the outer fallback `body` being `"* "` + filename).
- If the attachment has no usable filename (not a non-blank string, which can happen when forwarding an event that lacked one), `body` falls back to `attachment`.
- A non-blank caption is unchanged: it stays the `body`, with the HTML `formatted_body`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `message-compose`: the "Attachment message" requirement gains the blank-caption rule (body is the filename, no `format`/`formatted_body`); a new "Edit with an attachment and a blank caption" requirement states the same rule for `m.new_content` and the outer `"* "` fallback.

## Impact

- `neoment-compose.el`: `neoment-compose-message-content` (the single place that builds attachment content; used by `neoment-compose-send`, hence by `neoment-compose-send-and-close` and `neoment-room-forward`).
- `test/neoment-compose-test.el`: new tests.
- No API, dependency or storage changes. The receiving side is already fine: `neoment-room--attachment-bubble` hides the caption when `body` equals the filename.

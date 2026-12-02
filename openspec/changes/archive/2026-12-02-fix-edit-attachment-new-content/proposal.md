# Proposal

## Why

`neoment-compose-message-content` adds the attachment fields (`msgtype`, `filename`, `url`, `info`) after it has built the edit wrapper, so an edit that carries an attachment puts them on the outer event instead of inside `m.new_content`. Receivers, neoment included, take an edit's content only from `m.new_content`, so the attachment change is ignored and the outer fallback becomes a malformed media event (issue #73). The path is not reachable from the compose buffer today, but it will be as soon as editing a media message's attachment or caption is supported.

## What Changes

- When an edit (`:replace`) also has an attachment, the attachment's `msgtype`, `filename`, `url` and `info` go inside `m.new_content`, next to its caption `body`, `format`, `formatted_body` and `m.mentions`.
- The outer content of such an edit stays the plain text fallback the Matrix spec asks for: `msgtype` `m.text`, `body` `"* "` + caption, the top-level `m.mentions` and the `m.replace` relation, with no `filename`, `url` or `info`.
- Messages that are not edits keep their current attachment content, and edits without an attachment are unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: adds a requirement for the content of an edit that carries an attachment.

## Impact

- `neoment-compose.el`: `neoment-compose-message-content` only; `neoment-compose-send` and its callers keep their signatures.
- `test/neoment-compose-test.el`: new ERT cases for an edit with an attachment.
- No change on the receiving side: `neoment-events-event-to-message` already reads the attachment from `m.new_content`.
- No API, storage or dependency changes.

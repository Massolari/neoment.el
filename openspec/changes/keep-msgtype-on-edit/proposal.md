# Proposal

## Why

Editing an `m.emote` or `m.notice` message with `e` (`neoment-room-edit`) sends an edit whose `m.new_content` has `msgtype` `m.text` (issue #148). `neoment-compose-message-content` always builds text content as `m.text`, and the message struct does not record the msgtype, so compose cannot know better. Per the Matrix spec, `m.new_content` replaces the whole content, so other clients turn the emote or notice into a plain text message. This is the same class of bug as #126 (media edits, fixed by `keep-attachment-on-edit`).

## What Changes

- A message records the `msgtype` of the version it shows: from `m.new_content` for an edit, else from the content. It follows later edits and reverts like the content does, and it is kept in the stored room cache. A cache written before this change loads with no msgtype.
- An edit of a message without an attachment whose msgtype is `m.emote` or `m.notice` sends that msgtype in `m.new_content` and in the outer `"* "` fallback. Every other message without an attachment is still edited as `m.text`.
- Edits of attachment messages are unchanged: their msgtype still comes from the attachment, and the outer fallback stays `m.text`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: "Edit event" sends the edited message's msgtype when it is `m.emote` or `m.notice`, instead of always `m.text`.
- `matrix-events`: a new "Message msgtype" requirement: a message records the msgtype of the version it shows, through edits, reverts and the stored cache.
- `message-actions`: a new "Edit keeps an emote or notice" requirement covers the `e` flow end to end.

## Impact

- `neoment-client.el`: new `msgtype` slot in `neoment-message`.
- `neoment-events.el`: `neoment-events-event-to-message` sets it; `neoment-events--apply-new-content` updates it; `neoment-events--save-original` / `--restore-original` keep and restore it.
- `neoment-storage.el`: saves and loads it as `msgtype`.
- `neoment-compose.el`: `neoment-compose-message-content` and `neoment-compose-send` take a `:msgtype` key; `neoment-compose-send-and-close` passes the edited message's msgtype.
- Tests: `test/neoment-events-test.el`, `test/neoment-compose-test.el`, `test/neoment-actions-test.el`.
- No change to how emotes or notices are displayed.

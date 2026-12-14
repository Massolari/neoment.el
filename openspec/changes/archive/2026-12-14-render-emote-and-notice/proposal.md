# Proposal

## Why

Emotes (`m.emote`, sent by `/me waves` in other clients) and notices (`m.notice`, sent by bots) render exactly like plain `m.text` in the room timeline (issue #192). An emote reads as `waves` next to the sender, losing the third-person meaning, and bot output cannot be told apart from human messages. Since #148, every `neoment-message` already records the `msgtype` of the version it shows, so the renderer can tell them apart without any new event parsing.

## What Changes

- An `m.emote` text message renders its first body line as `* <sender> <body>` (Element's convention), with `* <sender> ` in the sender's per-room name face and marked as decoration, so copying still yields only the message's markdown.
- An `m.notice` text message renders its body lines in a new, customizable `neoment-notice` face (muted), layered under the faces that markdown styling, links and mentions already give.
- A reply quote of an emote shows `* <sender> ` before its first quoted line; a quote of a notice is unchanged (quotes are already in the comment face).
- Both follow the shown version: an edit that changes the msgtype, a reverted edit and the room cache all change the rendering accordingly; a redacted message (which records no msgtype) renders as any other redacted message.
- The emote and notice styling applies to text messages only: a message that shows an attachment renders as it does today.
- Out of scope: sending emotes (a `/me` compose command), and the last-message preview in the rooms list and desktop notifications.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-timeline`: adds a requirement for how emote and notice messages (and quotes of emotes) render in room and thread buffers.

## Impact

- `neoment-room.el`: `neoment-room--message-lines` (body and reply-quote lines).
- `neoment-faces.el`: new `neoment-notice` face.
- `test/neoment-room-test.el`: rendering tests.
- No change to event parsing, storage, or the cache format.

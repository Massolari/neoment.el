# Proposal

## Why

A reply to an audio message whose body is empty shows only `┃ <sender>:` with nothing below it, so it is not clear what is being replied to (issue #224). The quote is built from the replied message's body text alone and ignores its attachment.

## What Changes

- The reply quote of a message with an attachment shows the same bubble as the original message, on its own `┃ ` line, followed by the caption when there is one.
- This holds for every attachment type, not only audio: they share the same cause, and an image, file, video or location with an empty body is quoted empty too.
- A quoted attachment whose body is only its file name, which today shows as the bare file name, now shows that name inside the bubble, as the original does.
- Quotes of messages without attachment are unchanged.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `room-timeline`: new requirements for the reply quote of a message with an attachment and the look of its bubble.

## Impact

- `neoment-room.el`: the reply quote part of `neoment-room--message-lines`, used by room and thread buffers.
- `test/neoment-room-test.el`: new tests.
- No change to events, storage, compose, media commands, key bindings or dependencies.

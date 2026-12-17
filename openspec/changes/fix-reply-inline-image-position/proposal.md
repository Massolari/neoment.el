# Proposal

## Why

When a reply is itself an image (or a video or location with a thumbnail), the inline image lands inside the reply quote, between `┃ <sender>:` and the quoted text, and above the message's own attachment bubble (issue #227). The image is placed below the first line of the message, which for a reply is the quote's sender line, not the line that belongs to the image.

## What Changes

- The inline image of a message is placed on its own line directly below the message's own attachment bubble, so for a reply it comes after the whole reply quote, and a caption still follows the image.
- Messages without a reply quote look exactly as today: their bubble is their header line.
- `z` also toggles the image from the attachment bubble line, which for a reply is no longer the header line; it keeps working from the header line and the image line.
- When an image is scrolled into view, the line kept visible above it is the attachment bubble line (today: the line above the image, which is also the bubble line once the image is placed there).

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `media-attachments`: the Inline images requirement places the image below its attachment bubble instead of below the message header; a new Inline image placement in replies requirement puts a reply's image after the whole quote; the Image zoom requirement also accepts the bubble line.

## Impact

- `neoment-room.el`: `neoment-room--message-lines` marks the attachment bubble line with a new text property.
- `neoment-media.el`: `neoment-media-add-images` takes its markers from that property instead of `neoment-header`; `neoment-media--image-key-at-point` also accepts it; docstrings of `neoment-media--place-image`, `neoment-media--start-above` and `neoment-media--show-image` that say "header" are updated.
- `test/neoment-media-test.el`: new tests for a reply that is an image.
- No change to events, storage, compose, key bindings or dependencies.

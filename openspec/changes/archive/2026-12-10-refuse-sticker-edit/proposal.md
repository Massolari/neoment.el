# Proposal

## Why

Pressing `e` on the user's own sticker opens compose in edit mode, and saving sends an `m.room.message` with `m.relates_to.rel_type = m.replace` that targets the `m.sticker` event (issue #145). The Matrix spec requires a replacement to have the same event type as the event it replaces, so other clients ignore this edit: the user sees a change that nobody else sees. A sticker also has no caption to edit, so there is nothing a valid edit could change.

## What Changes

- A message remembers whether it came from an `m.sticker` event. This survives later edits to its content and the saved room cache.
- `e` on the user's own sticker shows `Stickers cannot be edited` and opens no compose buffer, like `e` on a location message.
- `e` on someone else's sticker keeps showing `You can only edit your own messages`.
- Other actions on stickers (reply, react, redact, forward, open) are unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-actions`: a new "Stickers cannot be edited" requirement makes `e` refuse the user's own sticker.
- `matrix-events`: a message built from an `m.sticker` event records that it is a sticker, and this is kept across edits and the stored room cache.

## Impact

- `neoment-client.el`: new `is-sticker` slot in `neoment-message`.
- `neoment-events.el`: `neoment-events-event-to-message` sets it for `m.sticker` events.
- `neoment-storage.el`: saves and loads it (`is_sticker`), defaulting to false for caches written before this change.
- `neoment-room.el`: `neoment-room-edit` refuses stickers.
- Tests in `test/neoment-actions-test.el` and `test/neoment-events-test.el`.

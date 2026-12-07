# Proposal

## Why

The space buffer shows a space's name, topic and room tree, but not its avatar, even though the room info buffer already shows room avatars. Showing the space's image makes the space easier to recognise at a glance and makes the two buffers consistent.

## What Changes

- In graphical frames, the space buffer shows the space's avatar on its own line between the space name and the empty line before `Topic:`.
- The avatar comes from the root entry of the `/hierarchy` response (`avatar_url`). If that entry has none, the locally known avatar of the space room is used.
- Only `mxc://` avatars are downloaded. The image is shown at most 16 columns wide and 8 lines tall, the same size the room info buffer uses.
- When there is no usable avatar, the frame is a terminal, or the download fails, the buffer looks exactly as it does today. No placeholder text is added.
- Reloading (`g`) never shows the avatar twice.
- `o` opens the space avatar with the attachment handler (origin `avatar`), or shows `No avatar image to open`. It also works in terminal frames.
- `z` switches the shown avatar between 16×8 and the window size, or shows `No avatar image to zoom`. The zoom setting survives `g`.

Assumption: "the space image" means the space's own avatar (`m.room.avatar`). Avatars of the child rooms in the tree are out of scope.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `spaces`: the "Space layout" requirement gains the space avatar line in graphical frames, and a new "Space avatar actions" requirement adds the `o` (open) and `z` (zoom) keys.

## Impact

- `neoment-space.el`: the reload path fetches and inserts the avatar after rendering. The pure text renderer `neoment-space-render` stays unchanged.
- Reuses `neoment-media-image-file` (download with on-disk cache) and `neoment-events-mxc-p`. No new dependencies.
- `neoment-space-mode-map`: new `o` and `z` bindings. Open reuses `neoment-media-download` and `neoment-on-open-attachment-function`, as room info does.
- `README.md`: the Space buffer column of the `o` / `z` row in the keys table.
- `test/neoment-space-info-test.el`: new tests for choosing the avatar URL, inserting the image, opening it and zooming it.

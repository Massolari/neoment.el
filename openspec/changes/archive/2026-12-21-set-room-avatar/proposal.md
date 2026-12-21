# Proposal

## Why

The room avatar can only be changed from another client: neoment shows it in the room info buffer (`o` opens it, `z` zooms it) but cannot set or remove it. #255 added the "Room settings" entry points (room info buffer and the room menu `M`) with permission checks for the name and topic; the avatar is the missing room setting (issue #257).

## What Changes

- New `neoment-moderation-set-avatar`: reads an image file with `read-file-name`, checks that its content is an image, uploads it, and sends `m.room.avatar` with `{url, info: {mimetype, size, w, h}}` (`w`/`h` only when Emacs can measure the image).
- New `neoment-moderation-set-avatar-from-clipboard`: the same, with the clipboard image saved to a temporary PNG as the room buffer's clipboard upload does; the temporary file is deleted afterwards.
- New `neoment-moderation-remove-avatar`: after a `y-or-n-p` confirmation, sends `m.room.avatar` with the empty content `{}`. A room without an avatar shows a message and sends nothing.
- All three check, before any prompt, that the user may send `m.room.avatar` (power level vs `events["m.room.avatar"]`, else `state_default`), and refuse with `You need power level <n> to change the avatar in <room>`, like the name and topic. Upload errors (such as a file too large for the server) are shown with the server's message.
- On success the room's avatar URL is updated locally and the room's buffers and the room info buffer re-render, so the new avatar (a new `mxc://`, therefore a new cache file) or `No image` shows at once, without waiting for the sync.
- Room info buffer: `O` set from a file, `C` set from the clipboard, `D` remove; the avatar line of a joined room shows these keys next to `[o] open`.
- Room command menu `M`, *Room settings* group: `c` set avatar, `C` set avatar from the clipboard, `D` remove avatar, inapt when the power level does not allow `m.room.avatar`.
- `neoment-media-upload` takes an optional mimetype, so the avatar is uploaded with the type detected from its content.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-moderation`: new requirements for setting the room avatar from a file or the clipboard and removing it, with permission, validation and error behaviour.
- `room-info`: the avatar line shows the set/remove keys; new `O`, `C`, `D` keys (new requirement).
- `message-actions`: the room command menu's *Room settings* group gains the avatar entries.

## Impact

- `neoment-moderation.el` (new commands), `neoment-room-info.el` (keys, avatar line, wrappers), `neoment-room.el` (menu entries, wrappers, `:inapt-if-not` predicate), `neoment-media.el` (optional mimetype argument of `neoment-media-upload`).
- `README.md` key tables.
- Tests in `test/neoment-moderation-test.el`, `test/neoment-actions-test.el`, room info tests.
- Matrix API: `POST /_matrix/media/v3/upload`, `PUT /rooms/<r>/state/m.room.avatar/`.

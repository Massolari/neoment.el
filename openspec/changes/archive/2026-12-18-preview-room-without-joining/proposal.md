# Proposal

## Why

The only way to see what a room is like is to join it. Joining is visible to the room's members, adds the room to the rooms list and may trigger notifications, so browsing the room directory or a space's rooms means joining and leaving rooms just to read a few messages. Matrix lets clients read world-readable rooms without joining, and other clients offer a preview (issue #249).

## What Changes

- New command `neoment-preview-room` that reads a room id or alias and opens a read-only preview of its recent timeline without joining.
- New preview buffer (its own major mode, `neoment-preview-mode`) that renders messages exactly as a room buffer does, is marked `Preview — not joined` in its header line, has no composer and sends nothing to the room: no messages, reactions, edits, redactions, read receipts or read markers.
- From the preview, `j` joins through the existing join/knock flow with the `via` servers known for the room, and the joined room then opens as a normal room buffer; `q` closes the preview. `P` loads older messages, and the read-only room commands (move between messages, go to the replied message, expand a reply quote, open/save attachments, zoom images, show the raw event) work as in a room buffer.
- When the room cannot be previewed (not world readable, or the server answers `M_FORBIDDEN`/not found), say `This room can't be previewed; join it to read messages` and offer to join or knock instead of showing an empty buffer.
- `p` in the room directory and in the space buffer previews the room on the current line, passing the line's `via` servers along; `p` on a joined room opens it, and on a space opens the existing space buffer (the read-only view of a space).
- The directory marks world-readable rooms with `[preview]`; the space buffer marks world-readable rooms the user has not joined with a `Preview` bubble.
- Previewed rooms are never stored: they never enter the client's joined rooms, the room cache or the rooms list, and their data is dropped when the preview buffer is killed.
- `neoment-join` is unchanged: joining never offers a preview.

## Capabilities

### New Capabilities

- `room-preview`: reading a room's recent timeline without joining it — the preview command, the preview buffer and its keys, what it fetches, the cannot-preview case, joining from the preview, and the guarantee that nothing is sent or stored.

### Modified Capabilities

- `room-directory`: room line markers gain `[preview]`; the directory keys gain `p` (preview the room at point).
- `spaces`: room lines gain a `Preview` bubble; the space buffer gains `p` (preview the item at point).

## Impact

- New file `neoment-preview.el` (command, mode, fetching, registry clean-up) and new tests `test/neoment-preview-test.el`.
- `neoment-room.el`: the renderer and the position-preserving re-render are split so they can render a room struct that is not a joined room; the reaction bubble keymap is left out in a preview; the room buffer display setup is moved into a function shared by both modes; a buffer-room accessor replaces direct `neoment-get-room neoment--room-id` lookups in read-only commands; send commands check that they run in a room buffer; history loading works on a room struct.
- `neoment-client.el`: an in-memory registry of preview rooms on the client (never serialized), consulted only by the room display name and member name lookups.
- `neoment-media.el`: inline images and image sizing use the buffer-room accessor (a preview buffer would otherwise create a joined room through `neoment-get-room`).
- `neoment-rooms.el`: the directory's join/knock decision is shared so the preview's `j` reuses it; `neoment-rooms-join-or-open` gains an on-joined callback.
- `neoment-room-directory.el`, `neoment-space.el`: `p` binding, markers, and the space items record `world_readable`, `join_rule` and the canonical alias.
- `neoment-http.el`: an alias resolution endpoint (`GET /_matrix/client/v3/directory/room/{alias}`).
- `neoment.el`: `neoment-quit` kills preview buffers too.
- No new dependencies. No change to storage format.

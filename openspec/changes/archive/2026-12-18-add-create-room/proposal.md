# Proposal

## Why

Neoment can join rooms, browse the directory, preview rooms and start direct messages, but it cannot create an ordinary room: a user who wants a room for a project or a group chat has to switch to another client and come back (issue #256). The only `createRoom` call is the hard-coded body of `neoment-api-create-dm`, so #254 (create spaces) and this issue both need a general helper first.

## What Changes

- New `neoment-api-create-room` in `neoment-http.el`: sends `POST /_matrix/client/v3/createRoom` with an alist of options as the body and answers `(:ok ROOM-ID)` or `(:error ERR)`. `neoment-api-create-dm` becomes a thin caller of it with the same body as today. #254's space creation uses it too, with `creation_content: {"type": "m.space"}`.
- New `neoment-api-capabilities` for `GET /_matrix/client/v3/capabilities`, used only to pick a room version for rooms restricted to space members.
- New command `neoment-create-room`. All input goes through the minibuffer, in this order:
  - name (required, asked again while blank);
  - topic (empty to skip);
  - who can join: invite only, or public (one keypress, `read-multiple-choice`);
  - for a public room, its address localpart (`my-room` → `#my-room:server`) and whether to publish it in the server's room directory;
  - users to invite, with `completing-read-multiple` over the users known from joined rooms (empty to skip).
  Then it creates the room (`private_chat` or `public_chat` preset, `room_alias_name`, `visibility: "public"` only when published, `invite`), shows `Created room <name>` and opens it; on failure it shows `Failed to create room: <server message>` (e.g. a taken address).
- New command `neoment-space-create-room`, run from a space buffer: the same questions, plus a third join choice, `space members` (join rule `restricted` to members of the space), and the room is created as a child of the buffer's space: `m.space.parent` is set on the new room through `initial_state`, then `m.space.child` is sent on the space. It refuses with the existing no-permission message when the user may not manage the space, before asking anything.
- Keys: a `c` prefix in the rooms list and in the space buffer, with `c r` creating a room (the rooms list: a plain room; the space buffer: a room in that space) and `c s` creating a space (the rooms list) or a subspace (the space buffer). `c` is free in both maps; `C` stays create space / create subspace from #254. The global `neoment-menu` gains `R` "Create a room" (`C` there is "Create a space" and `c` is Clear cache) and `neoment-command` gains `create_room`.
- No encryption option: neoment does not support E2EE, so rooms are created unencrypted.

## Capabilities

### New Capabilities

- `room-creation`: creating rooms — the `createRoom` helper and its answer, the create-room command and its prompts, the request it sends, the result messages, creating a room as a child of a space (parent/child events, the restricted join rule and room version choice), and the entry points (command name, dispatcher, global menu).

### Modified Capabilities

- `rooms-list`: "Rooms list general keys" gains `c r` (create a room).
- `spaces`: the space buffer gains `c r` (create a room in this space), and "Space commands outside a space buffer" covers the new command.
- `room-membership`: a new requirement states that DM creation goes through the shared `createRoom` request (same body and messages) and that an answer without a room id is now an error instead of opening a nil room; "Join a direct message" itself is unchanged.

## Impact

- `neoment-http.el`: `neoment-api-create-room`, `neoment-api-capabilities`; `neoment-api-create-dm` rewritten on top of the helper (same body; a missing `room_id` now becomes an error instead of opening a nil room).
- New `neoment-create.el` with `neoment-create-room`, the shared prompt flow, the body builder and the room version choice.
- `neoment-space.el`: `neoment-space-create-room`, a `c` prefix map in `neoment-space-mode-map`.
- `neoment-rooms.el`: a `c` prefix map in `neoment-rooms-mode-map`.
- `neoment.el`: `create_room` subcommand, `R` in `neoment-menu`, require/autoload of the new command.
- Tests: new `test/neoment-create-test.el`; DM tests keep passing unchanged.
- README/keys documentation if it lists the rooms list and space keys.
- No new dependencies, no storage format change.

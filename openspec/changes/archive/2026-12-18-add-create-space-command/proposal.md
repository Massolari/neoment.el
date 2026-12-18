# Proposal

## Why

neoment can view spaces and manage their children, but cannot create a space (issue #254). A user who wants to put rooms into a new space must switch to another client to create it, then come back to add rooms.

## What Changes

- New command `neoment-create-space`: it asks in the minibuffer for a name (required), a topic (optional; leave it empty to skip) and a visibility, private (invite only) or public. Public also asks for an address localpart (e.g. `my-space` → `#my-space:<server>`) and publishes the space in the server's room directory.
- The space is created with `POST /_matrix/client/v3/createRoom` and `creation_content.type = "m.space"`, preset `private_chat` or `public_chat`, and `power_level_content_override.events_default = 100`. Public spaces also get `room_alias_name` and `visibility: "public"`.
- On success the new space buffer opens and `Created space <name>` is shown. On failure `Error creating space: <server message>` is shown (e.g. a taken alias).
- New command `neoment-space-create-subspace`, in a space buffer: it creates a space the same way, with `m.space.parent` (canonical, `via` the user's server) in `initial_state`, then sends `m.space.child` with `via` on the current space. It needs the permission to manage the current space's rooms (`neoment-space--may-manage-p`) and membership of it; without them it refuses before any prompt.
- New general helper `neoment-api-create-room` taking the `createRoom` body as an alist; `neoment-api-create-dm` calls it, sending the same body as today.
- Keys: `C` in the room list (`neoment-rooms-mode-map`) runs `neoment-create-space`; `C` in the space buffer (`neoment-space-mode-map`) runs `neoment-space-create-subspace`. `neoment-menu` gains `C` "Create a space", and `neoment-command` gains the subcommand `create_space`. The README key tables list them.
- Everything works from the keyboard: inputs are read with `read-string` and `read-multiple-choice`, and the subspace targets the space of the current buffer.

Out of scope: creating ordinary rooms, creating a room inside a space, a space avatar at creation, a "space members only" (restricted) visibility for subspaces.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `spaces`: new requirements for creating a space and a subspace; `neoment-space-create-subspace` joins the commands that refuse to run outside a space buffer.
- `rooms-list`: `C` added to the general keys of the room list.

## Impact

- `neoment-http.el`: new `neoment-api-create-room`; `neoment-api-create-dm` reuses it.
- `neoment-space.el`: new commands `neoment-create-space` (autoloaded) and `neoment-space-create-subspace`, prompt helper, `C` binding.
- `neoment-rooms.el`: `C` binding in `neoment-rooms-mode-map`.
- `neoment.el`: `neoment-menu` entry and `create_space` in `neoment-subcommands`.
- `README.md`: key tables and the spaces section.
- Tests in `test/neoment-space-info-test.el` (and the rooms keymap test).
- No new dependencies. The room list picks up the new space on the next sync, through `neoment-room-room-type`.

# Proposal

## Why

Matrix lets a user go by a different display name and avatar in each room (Element's `/myroomnick` and `/myroomavatar`), for example a work name in one community and a nickname in another. Neoment shows other members' room names, but offers no way to change your own name or avatar in one room: issue #266, the per-room counterpart of the global profile commands added for #263.

## What Changes

- New autoloaded commands acting on the room of the current room buffer or room info buffer:
  - `neoment-set-room-display-name`: reads your name in that room, pre-filled with the current one; empty input, after confirmation, resets it to your global profile name.
  - `neoment-set-room-avatar`: reads an image file, uploads it and makes it your avatar in that room; with a prefix argument it resets to your global avatar instead.
  - `neoment-reset-room-avatar`: resets your avatar in that room to your global avatar, after confirmation.
- Each change re-reads your current `m.room.member` state event from the server and sends it back with only `displayname` or `avatar_url` replaced, so the other field and `membership` are kept. When the fetched membership is not `join` (or there is no member event), nothing is sent and `you are not joined` is shown, so a stale local state never joins the room again. The server's error is shown on refusal.
- After a successful name change the room shows the new name at once (sync still wins later).
- Room info buffer (joined rooms): a new line `My name here: <name>`, followed by ` (profile: <global name>)` when it differs from your global name, with hints for the new keys `n` (set my name here) and `M` (set my avatar here; `C-u M` resets it). The issue suggested `A` for the avatar, but `A` already adds an address there.
- Room command menu (`M` in a room buffer): a new `@` `My profile here` entry in the *Room* group opening a small menu: `n` set name, `a` set avatar, `A` reset avatar.
- Live `m.room.member` events of your own user no longer overwrite the cached global profile name with a room nickname; when one of them renames you to something other than the cached global name, the profile name is fetched again from the profile endpoint, keeping the cached name meanwhile. Without this, setting a room nickname would make the rooms list header (and rooms without a room name) show the nickname.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `user-profile`: adds the per-room display name and avatar commands, their errors, reset behaviour and local name update.
- `room-info`: adds the `My name here:` line to the layout and the `n` / `M` keys.
- `message-actions`: adds the `@` `My profile here` menu to the room command menu.
- `matrix-events`: the user's own live member events no longer set the cached global name; a rename to a differing name fetches the profile name again instead.

## Impact

- `neoment-profile.el`: new per-room section (requests, commands, transient menu).
- `neoment-room-info.el`: new layout line and key bindings.
- `neoment-room.el`: room command menu entry.
- `neoment-events.el`: `neoment-events--store-member-name` own-user branch.
- `neoment-client.el`: small helper to apply your own room name locally.
- Tests in `test/neoment-profile-test.el`, `test/neoment-events-test.el`, `test/neoment-room-test.el` / room info tests; `README.md`.
- Matrix API: `GET`/`PUT /_matrix/client/v3/rooms/{roomId}/state/m.room.member/{userId}`, `GET /_matrix/client/v3/profile/{userId}`, media upload. No new dependencies.

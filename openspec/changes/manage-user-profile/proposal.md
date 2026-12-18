# Proposal

## Why

Neoment can read other people's profile names but cannot show or change the logged-in user's own profile, so changing a display name or avatar means leaving Emacs for another client (issue #263). The upload and profile-read plumbing already exists, so the gap is small.

## What Changes

- New command `neoment-profile` that opens a profile buffer (`*neoment-profile*`, its own major mode) for the logged-in user. It shows the user id, display name and avatar, fetched with `GET /_matrix/client/v3/profile/{userId}`. Keys, all working from point with the keyboard:
  - `n` set the display name (prompt pre-filled with the current name; empty input clears it after a yes/no confirmation)
  - `a` set the avatar from an image file chosen with file-name completion
  - `A` remove the avatar (after a yes/no confirmation)
  - `o` open the avatar with the attachment handler and `z` zoom it, as in the room info buffer
  - `g` refresh, `q` quit, `?` key help
- Standalone commands that work without the buffer: `neoment-profile-set-display-name`, `neoment-profile-set-avatar`, `neoment-profile-remove-avatar`. They are prefixed `neoment-profile-` because `neoment-set-display-name` already names the internal display-name cache setter.
- `P` in the rooms list opens the profile buffer in the window next to the list. `neoment-profile` is also reachable from the Neoment menu (`P`, "Profile", Settings column) and from the `neoment-command` subcommand `profile`.
- After a successful display name change, the local name caches are updated at once, so the rooms list header, room buffers and mentions show the new name before the server's membership events arrive through sync. Room-specific nicknames set elsewhere are left alone.
- Every change reports success or failure in the echo area. A refused change shows the server's error message (for example `M_FORBIDDEN` when the admin disabled profile changes, or `M_TOO_LARGE` for the upload) and the buffer keeps showing the old values.
- `neoment-quit` also kills the profile buffer (it is a Neoment buffer, already covered by the existing quit requirement).

## Capabilities

### New Capabilities

- `user-profile`: viewing and changing the logged-in user's global Matrix profile: the profile buffer and its keys, the standalone commands, the profile requests, the local cache update after a change, and error reporting.

### Modified Capabilities

- `rooms-list`: the general keys gain `P` (open the user's profile).
- `client-configuration`: the top-level commands gain `neoment-profile` and the dispatcher gains the `profile` subcommand.

## Impact

- New file `neoment-profile.el` (mode, rendering, commands, requests) and new tests `test/neoment-profile-test.el`.
- `neoment-client.el`: a helper that applies a new own display name to the global cache and to the room names that matched the old global name.
- `neoment-rooms.el`: `P` binding.
- `neoment.el`: require the new file, add the mode to `neoment--buffer-modes`, the `profile` subcommand and the menu entry.
- `README.md`: document the profile buffer keys, the commands and the rooms-list `P` key.
- Reuses `neoment-media-upload`, `neoment-media-image-file`, `neoment-media-open-image` and `neoment-media-avatar-size`. No new dependencies, no storage format change.
- Out of scope: per-room display names and avatars, extended profile fields (MSC4133), password, 3PID and device management.

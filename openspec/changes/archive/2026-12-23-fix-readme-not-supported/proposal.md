# Proposal

## Why

The README's "Not supported" section (issue #293) still says Neoment lacks "per-room display
names and avatars" and "room settings other than the name and the topic". Both are now
supported: `neoment-set-room-display-name`, `neoment-set-room-avatar` and
`neoment-reset-room-avatar` set your own name and avatar per room, and the room menu (`M`) and
the room information buffer change the room avatar, join rule, history visibility, guest
access, required power levels, read-only mode and room addresses (including room directory
publication). The stale paragraph tells readers that documented features do not exist.

## What Changes

- Remove "per-room display names and avatars" from the "Not supported" paragraph of
  `README.md`.
- Replace "room settings other than the name and the topic" with the one room-level action
  that really is still missing: upgrading a room to a new room version (Neoment shows an
  upgraded room's notice with the new room's address, but cannot upgrade a room itself).
- Add pinned messages, which Neoment does not handle (no `m.room.pinned_events` support).
- Keep the items that remain unsupported: end-to-end encryption (encrypted rooms are not
  readable), voice and video calls, and server-wide moderation (policy lists, server ACLs,
  reporting).
- Open the paragraph with "Like the original, Neoment does not support ..." instead of "As in
  the original:".
- Documentation only: no code, keybinding or behavior changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. No spec-level behavior changes; the change sets `skip_specs: true`.

## Impact

- `README.md`, "Not supported" section only.
- No code, tests, specs or dependencies are affected.

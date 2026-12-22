# Proposal

## Why

The Permissions section of the room info buffer lists the level each action needs, but not the user's own level in the room, so it does not tell which of the listed actions the user can do (issue #291).

## What Changes

- The Permissions section of a joined room shows `Your level: <level label>` right under the header and hint line, before the permission lines, e.g. `Your level: Moderator (50)`.
- The label uses the same format as the permission lines (`Admin (100)`, `Moderator (50)`, `Default (N)`, `Custom (N)`); a room creator (room version 12 or later) is shown as `Your level: Creator`.
- With unknown power levels the section keeps showing only `Permissions unknown`; no own-level line.
- The own-level line is not a permission line: `RET` and `S` on it act as on any other non-permission line.

## Capabilities

### New Capabilities

### Modified Capabilities
- `room-info`: the *Permissions section* requirement gains the own-level line.

## Impact

- `neoment-room-info.el`: `neoment-room-info--permissions` adds the line.
- `neoment-moderation.el`: `neoment-moderation-level-label` gives `Creator` for the level `creator`.
- `README.md`: the Permissions paragraph mentions the line.
- Tests in `test/neoment-space-info-test.el` and `test/neoment-moderation-test.el`.

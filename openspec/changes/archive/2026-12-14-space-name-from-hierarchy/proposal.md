# Proposal

## Why

Issue #152: a space buffer gets its name from `neoment-room-display-name`, which returns the raw room ID when the room is not known locally. For a space the user has not joined, such as a sub-space opened with `RET` from a parent's hierarchy, the buffer is named `*neoment-space: !abc123:server*`, the title line shows `!abc123:server`, and `o` saves the avatar as `_abc123_server.<ext>`. The `/hierarchy` response already gives the root entry's `name` (and `canonical_alias`), but nothing reads it.

## What Changes

- Add one helper in `neoment-space.el` that returns the name of a room for the space buffer, given the hierarchy rooms:
  - a room known locally (joined or invited) keeps its `neoment-room-display-name`, so joined spaces look the same as today;
  - otherwise the room's own hierarchy entry gives the name: its non-empty `name`, then its non-empty `canonical_alias`;
  - otherwise the room ID.
- The space title line (`neoment-space-render`) uses this helper with the fetched hierarchy.
- `o` (`neoment-space-open-avatar`) names the opened avatar after this helper's result, so an unjoined space's avatar is saved as `<Space_Name>.<ext>`.
- After a hierarchy load finishes, the space buffer is renamed to `*neoment-space: <name>*` with that name. `rename-buffer` is called with UNIQUE, so another buffer of the same name is never overwritten. The buffer keeps the room-ID name only while `Loading space...` is shown, or when the hierarchy fails.
- `neoment-space--name`, used in add/remove/suggested messages, uses the same helper, so it now also falls back to `canonical_alias` and treats invited rooms as known.

Out of scope: the topic of an unjoined space, which is also read only from local state (reported separately).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `spaces`: adds "Space name" (how the name of the space is chosen and where it is used: title line, buffer name, opened avatar) and "Space buffer rename" (rename after a current hierarchy load). Existing requirements stay as they are; their `<name>` and "named after the space name" now resolve through "Space name".

## Impact

- `neoment-space.el`: new name helper; `neoment-space-render`, `neoment-space-buffer-name`, `neoment-space--fetch-page`, `neoment-space-open-avatar` and `neoment-space--name` use it.
- `test/neoment-space-info-test.el`: tests for an unjoined space (title, buffer name, avatar file name) and for the fallbacks.
- `openspec/specs/spaces/spec.md`: two added requirements (on archive).
- No change to joined spaces, to `neoment-room-display-name` or to other buffers. Space buffers are found by `neoment-space--id`, not by name, so renaming does not affect `neoment-space-open`.

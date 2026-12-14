# Proposal

## Why

The space buffer reads the space topic only from the locally known (joined) room. For a space the user has not joined, such as a sub-space opened with `RET` from a parent's hierarchy, it always shows `No topic`, even when the `/hierarchy` root entry carries a `topic` (issue #203). The space name already falls back to the hierarchy entry (#152); the topic should too.

## What Changes

- When the space is not a joined room, the space buffer's `Topic:` section uses the non-empty `topic` of the space's own hierarchy entry (the entry whose `room_id` is the space ID).
- A joined space keeps using its local topic, unchanged.
- No other entry is used: if the hierarchy has no entry for the space, or that entry has no non-empty topic, `No topic` is still shown.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `spaces`: adds a "Space topic" requirement defining where the space buffer's topic comes from, including the hierarchy fallback for unjoined spaces.

## Impact

- `neoment-space.el`: `neoment-space-render` topic lookup; the hierarchy-entry lookup in `neoment-space--display-name` (added by #152) is factored out so both use it.
- `test/neoment-space-info-test.el`: new render tests.
- No API, dependency or storage changes.
- The worktree branch predates the merge of #152 (PR #205); `origin/main` must be brought in before implementing, since the reused lookup and the `Space name` requirement live there.

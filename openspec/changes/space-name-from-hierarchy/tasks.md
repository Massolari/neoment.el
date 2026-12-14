# Tasks

## 1. Space name helper

- [x] 1.1 In `neoment-space.el`, add `neoment-space--display-name (room-id rooms)` as in design.md: `neoment-room-display-name` when `neoment--any-room` knows ROOM-ID; else the non-empty string `name`, then the non-empty string `canonical_alias`, of the ROOMS entry whose `room_id` is ROOM-ID (no `(car rooms)` fallback); else ROOM-ID. Reimplement `neoment-space--name` as `(neoment-space--display-name room-id neoment-space--hierarchy)`. Verify with `make compile` (no warnings).
- [x] 1.2 Add `neoment-space-display-name` to `test/neoment-space-info-test.el` and cover: a joined space with a different hierarchy name gives the local name; an unknown room gives the hierarchy `name`; an empty `name` gives `canonical_alias`; an empty or missing `name` and `canonical_alias` gives the room ID; a hierarchy whose only entry is another room gives the room ID; an invited room gives its invite name. Verify that the test passes.

## 2. Title, avatar name and buffer name

- [x] 2.1 In `neoment-space-render`, use `(neoment-space--display-name space-id rooms)` for the title line. In `neoment-space-open-avatar`, pass `(neoment-space--display-name neoment-space--id neoment-space--hierarchy)` as the name. Give `neoment-space-buffer-name` an optional ROOMS argument and build the name with the helper. Verify that the existing `neoment-space-render-layout`, `neoment-space-open-and-actions` and `neoment-space-open-avatar` tests still pass unchanged.
- [x] 2.2 In `neoment-space--fetch-page`, after the final render inside `with-current-buffer buffer`, call `(rename-buffer (neoment-space-buffer-name space-id neoment-space--hierarchy) t)`. Only a current, successful load reaches this code. Verify with `make compile`.
- [x] 2.3 Add a test that opens an unjoined space `!abc:s` (not created with `neoment-get-room`) whose stubbed hierarchy root entry has `name` `Plugins` and a WebP `mxc://` avatar. Assert that the buffer is named `*neoment-space: Plugins*` after the load, that the first line is `Plugins`, and that `o` gives the attachment handler `:filename` `Plugins.webp`. In the same test or a sibling, assert that the buffer gets a unique `*neoment-space: Plugins*<N>` name when a buffer named `*neoment-space: Plugins*` already exists, and that the other buffer keeps its name. Also assert that when the hierarchy request fails, the buffer keeps its room-ID name. Verify that the tests pass.

## 3. Verification

- [x] 3.1 Run `make compile lint test` and verify that all pass with no new warnings.
- [x] 3.2 Run `openspec validate space-name-from-hierarchy --strict` and verify that it passes.
- [ ] 3.3 By hand, keyboard only: open a joined space, move to an unjoined sub-space, and press `RET`. Verify that the buffer name and title line show the sub-space's name, not its ID, and that `o` (if it has an avatar) opens a file named after the sub-space. Then press `g` and verify that the buffer name does not change. Record the result in the PR description.

## Workflow follow-up

- Archive the change after review, which applies the `spaces` delta (new "Space name" and "Space buffer rename") to `openspec/specs/spaces/spec.md`.

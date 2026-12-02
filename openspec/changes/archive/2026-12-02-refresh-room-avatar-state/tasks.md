# Tasks

## 1. Apply the avatar on `u`

- [x] 1.1 Add `"m.room.avatar"` to `neoment-rooms--refreshed-state-types` and `(neoment-room-avatar-url room)` to `neoment-rooms--state-snapshot` in `neoment-rooms.el`. Verify with new ERT cases in `test/neoment-rooms-test.el`: avatar `mxc://s/old` → fetched `mxc://s/new` updates the avatar, shows `State updated for dev` and adds no message to a tracked room; fetched empty-content `m.room.avatar` clears the avatar and shows `State updated for dev`; fetched identical URL shows `No new state for dev`.

## 2. Re-render an open room info buffer

- [x] 2.1 In `neoment-room-info.el`, extract the info-buffer lookup from `neoment-room-info-open` into a helper and add `neoment-room-info-refresh (room-id)` that re-renders that buffer when it is live. Verify `neoment-room-info-open` tests in `test/neoment-space-info-test.el` still pass.
- [x] 2.2 In `neoment-rooms-refresh-room-state`, when the snapshot changed, call `neoment-room-info-refresh` under `fboundp` (add a `declare-function`). Verify with an ERT case: open the info buffer of a room with avatar `mxc://s/old`, run `u` fetching an empty-content `m.room.avatar`, and check the info buffer text contains `No image`.

## 3. Checks

- [x] 3.1 Run `make test`, `make compile` and `make lint`. Verify all pass with no new warnings.

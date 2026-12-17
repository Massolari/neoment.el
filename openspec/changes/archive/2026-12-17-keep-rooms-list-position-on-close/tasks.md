# Tasks

## 1. Keep point when a room leaves Buffers

- [x] 1.1 Add `neoment-rooms--section-at (pos)` in `neoment-rooms.el` returning the `neoment-section` of the nearest header line at or before POS (nil when none); add an ERT test in `test/neoment-rooms-test.el` that renders a list with Buffers, Rooms and a space subtree and checks the helper on a header line, a room line, a preview line and a room inside the space subtree; verify with `make test`
- [x] 1.2 In `neoment-rooms-refresh`, record whether point was on a `room` key inside Buffers before erasing, and after re-rendering treat a found key that is no longer inside Buffers as not found (use the existing line-number fallback); verify `make lint` passes
- [x] 1.3 Add ERT test "close the chat of a room far down the list": with `neoment-rooms--open-room-ids` stubbed to return a low-priority room `Z` plus enough other rooms to put `Z`'s normal line far below, render, put point on `Z` in Buffers, change the stub to return nil, call `neoment-rooms-refresh`, and assert point is on the same line number and column; verify with `make test`
- [x] 1.4 Add ERT test "another chat stays open": open ids `A` and `Z`, point on `Z` in Buffers, close `Z`, refresh, assert same line number and that point is not on `Z`'s line in its normal section; verify with `make test`
- [x] 1.5 Add ERT tests that following still works: point on room `B` in Rooms follows `B` after its order changes (sync re-sort), and follows `B` into Buffers when it is opened; verify with `make test`
- [x] 1.6 If the test environment shows the room list in a window, also assert the window start line is unchanged after closing (skip this assertion in batch if no window is available); verify with `make test`

## 2. Integration check

- [x] 2.1 Run the full suite and lint (`make test`, `make lint`) and confirm no regressions in existing room list, fold and refresh-state tests
- [x] 2.2 `openspec validate keep-rooms-list-position-on-close --strict` passes

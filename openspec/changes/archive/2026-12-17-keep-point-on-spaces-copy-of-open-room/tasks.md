# Tasks

## 1. Prefer the same section when restoring point

- [x] 1.1 Add an optional SECTION argument to `neoment-rooms--goto-key` in `neoment-rooms.el`: for room keys, move to the first match whose `neoment-rooms--section-at` is SECTION, else to the first match; section keys behave as before. Verify existing `neoment-rooms-*` tests still pass (`make test`).
- [x] 1.2 In `neoment-rooms-refresh`, save the section of point (via `neoment-rooms--section-at`) for room keys before erasing, and pass it to `neoment-rooms--goto-key`; keep the `was-in-buffers` check unchanged. Verify the close-room tests (`neoment-rooms-close-*`) and follow tests (`neoment-rooms-refresh-follows-*`) still pass.
- [x] 1.3 Add an ERT test in `test/neoment-rooms-test.el`: an open room that is a child of an unfolded space, point on its Spaces line, `neoment-rooms-refresh`, then assert point is on that room's line and `neoment-rooms--section-at` is `spaces`. Verify it fails without 1.1/1.2 and passes with them.
- [x] 1.4 Add an ERT test for the same setup with point on the room's Buffers line, asserting point stays in `buffers` after refresh. Verify it passes.
- [x] 1.5 Run the full test suite and `make compile lint` with no new warnings (`make test`).
- [x] 1.6 Add ERT tests for a space child that is not open: point on its Rooms line stays in `rooms` after refresh; point on its Rooms line follows to `buffers` when it is opened; point on its Spaces line stays in `spaces` when it is opened. Verify the first and third fail without 1.1/1.2.

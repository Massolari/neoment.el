# Tasks

## 1. Regression tests (failing first)

- [x] 1.1 In `test/neoment-room-test.el`, add an ERT test near `neoment-room-stable-rerender`: handle `$a` and `$b` with `neoment-room-test-handle-msg`, render with `neoment-room-test-buffer`, move point into the body of `$a`, handle an edit of `$a` by `@bob:s` with `neoment-events-handle` and `neoment-room-test-edit-event` (target passed as `(copy-sequence "$a")`), call `neoment-room-render-buffer`, and assert point is not `point-max` and `(get-text-property (point) 'neoment-message)` is `equal` to `"$a"`. Verify with `make test` that it fails before the fix (point ends at `point-max`).
- [x] 1.2 Extend the test (or add sibling tests) for an own edit (sender `@me:s`) and a second edit of the already edited message; verify both fail before the fix.
- [x] 1.3 Add a window test using `neoment-room-test-selected` (or `save-window-excursion` with the buffer shown): set window start and window point on `$a`, handle the edit, render, and assert `window-start` and `window-point` are still on `$a`; verify it fails before the fix.

## 2. Fix the anchor lookup

- [x] 2.1 In `neoment-room.el`, add a helper that returns the first position whose `neoment-message` property is `equal` to a key, walking runs with `next-single-property-change` (same pattern as `neoment-room--image-position`), and use it in `neoment-room--anchor-position` instead of `text-property-any`; verify the tests from group 1 pass with `make test`.
- [x] 2.2 Run the full suite with `make test`, and `make compile` for byte-compile warnings; verify both succeed with no new failures or warnings.

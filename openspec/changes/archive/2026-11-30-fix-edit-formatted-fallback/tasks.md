# Tasks

## 1. Fix the edit content

- [x] 1.1 In `neoment-events-event-to-message`, compute `body` and `formatted` from `m.new_content` when present (checking its own `format`), and from the outer content otherwise. Verify with the tests in 2.1 and `make test`.

- [x] 1.2 Share the format check (`neoment-events--formatted-body`) with `neoment-events--apply-new-content`, and ignore an edit whose `m.new_content` has no string `body` (`neoment-events--new-content`) on the live, quote-refresh and fetched paths.

## 2. Tests

- [x] 2.1 Add tests in `test/neoment-events-test.el` for the three new scenarios: plain-text edit with a `"* <b>old</b>"` outer fallback, formatted edit, and format taken from `m.new_content`. Verify that the first and third fail before 1.1 and that all pass after.
- [x] 2.3 Add live-path tests for the three scenarios, and tests for an edit without a body on both paths.
- [x] 2.2 Run the full suite and lint (`make test`, and `make lint` if present). Verify that both pass.

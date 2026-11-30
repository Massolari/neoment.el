# Tasks

## 1. Fix the edit content

- [x] 1.1 In `neoment-events-event-to-message`, compute `body` and `formatted` from `m.new_content` when present (checking its own `format`), and from the outer content otherwise. Verify with the tests in 2.1 and `make test`.

## 2. Tests

- [x] 2.1 Add tests in `test/neoment-events-test.el` for the three new scenarios: plain-text edit with a `"* <b>old</b>"` outer fallback, formatted edit, and format taken from `m.new_content`. Verify that the first and third fail before 1.1 and that all pass after.
- [x] 2.2 Run the full suite and lint (`make test`, and `make lint` if present). Verify that both pass.

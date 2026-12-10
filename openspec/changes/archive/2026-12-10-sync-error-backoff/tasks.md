# Tasks

Tests replace `neoment-sync--schedule` and record each delay, newest first, in `neoment-sync-test--scheduled` (`test/neoment-sync-test.el`).

## 1. Backoff on consecutive errors

- [x] 1.1 In `neoment-sync.el`, add `neoment-sync--max-retry-delay` (60) next to `neoment-sync--retry-delay`, and a helper `neoment-sync--error-delay` that returns `(min neoment-sync--max-retry-delay (* neoment-sync--retry-delay (expt 2 (1- (min count 30)))))` for an error count COUNT >= 1 (the `min` against the maximum does the real capping; the exponent clamp only keeps numbers small). Verify with `make compile` (no warnings).
- [x] 1.2 Change `neoment-sync--error` to always increment `neoment-sync--error-count`, add `\nRetrying...` to the message while the count is <= 3, and schedule `(neoment-sync--error-delay neoment-sync--error-count)`. Leave the non-local-exit fallback in `neoment-sync--handle` on `neoment-sync--retry-delay`. Update `neoment-sync-retries` to expect `neoment-sync-test--scheduled` = `(8 4 2 1)` with the same four messages, and keep `neoment-sync-top-level-error-advances-token` expecting `(1)`. Verify with `make test`.
- [x] 1.3 Add a test that nine consecutive failed syncs schedule `(60 60 60 32 16 8 4 2 1)`. Verify with `make test`.
- [x] 1.4 Add a test: three failed syncs, one successful sync, then a failed sync; the last scheduled delay is 1 and the last error message ends with `Retrying...`. Verify with `make test`.
- [x] 1.5 Add a test: two failed syncs, then a response whose processing leaves by a non-local exit (reuse `neoment-sync-test-throwing-event`), then a failed sync; the delays are `(4 1 2 1)` (newest first). Verify with `make test`.

## 2. Reset on start

- [x] 2.1 In `neoment-sync-start`, set `neoment-sync--error-count` to 0 before running. Add a test: five failed syncs, then `neoment-sync-start` and a failed sync; the last scheduled delay is 1 and its message ends with `Retrying...`. Verify with `make test`.
- [x] 2.2 Update the Commentary of `neoment-sync.el` to say errors are retried with a doubling delay capped at 60 s, reset by a successful sync or a start. Verify by reading the file header.
- [x] 2.3 In `neoment-sync--run`, cancel `neoment-sync--timer` when it is a timer before clearing it. Add a test: `neoment-sync-start` with a pending timer cancels it (it is no longer in `timer-list`). Verify with `make test`.
- [x] 2.4 Add a test: a failed sync, then a response whose processing raises a top-level error; the delays are `(2 1)`. Verify with `make test`.

## 3. Integration

- [x] 3.1 Run `make all` (compile, lint, test). Verify that it passes with no new warnings.

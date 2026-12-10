# Proposal

## Why

After a sync error the next sync always runs 1 s later (`neoment-sync--retry-delay`), however many errors came before. When the homeserver is down or unreachable, the client sends a `/sync` request every second for as long as the outage lasts, and shows an error message every second too (issue #99). After 3 errors only the `Retrying...` suffix goes away; the retry rate does not change.

## What Changes

- Any sync error counts toward the backoff, including a failure to process a response the server sent (an error raised by `neoment-sync-process`). This limits error spam and load, and a response that fails to process every time is rare.
- The delay before retrying after a sync error doubles with each consecutive error: 1 s, 2 s, 4 s, 8 s, 16 s, 32 s, then 60 s for every later error.
- `neoment-sync--error-count` keeps counting past 3, so it can drive the delay. The message rule stays: `Error syncing: <error>\nRetrying...` for the first 3 consecutive errors, `Error syncing: <error>` after that.
- A successful sync resets the backoff, so the next error waits 1 s again (the count is already reset there today).
- `neoment-sync-start` resets the backoff too, as `neoment-sync-stop` already does. Calling it by hand while a retry is pending already sends a sync right away; with the reset, a failure of that sync waits 1 s, not the old long delay.
- The fallback retry after a non-local exit out of processing (for example, quitting the debugger) keeps its fixed 1 s delay and does not count as an error.
- Error messages are limited by the backoff itself: at most one per retry, so at most one per 60 s during a long outage. No separate rate limit is added.

Out of scope: showing the retry delay in the error message, making the base or maximum delay a user option, and jitter.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-sync`: the "Sync error retries" requirement changes from a fixed 1 s retry to an exponential backoff capped at 60 s, reset by a successful sync and by `neoment-sync-start`.
- `matrix-sync`: the "Single continuous loop" requirement no longer says the next sync starts right away after a handled error; it starts after the error backoff delay. The next sync after a success still starts right away, and the non-local-exit retry keeps its 1 s delay.

## Impact

- `neoment-sync.el`: `neoment-sync--error` (delay and counting), a small helper that returns the delay for the current count, a maximum-delay constant, and `neoment-sync-start` (reset the count), and `neoment-sync--run` (cancel a pending timer, so a start while a retry is pending does not leave it armed).
- `test/neoment-sync-test.el`: `neoment-sync-retries` expects growing delays; new tests for the 60 s cap, the reset after a success and the reset in `neoment-sync-start`.
- No API, storage or dependency changes.

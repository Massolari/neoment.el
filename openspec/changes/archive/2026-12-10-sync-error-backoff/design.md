# Design

## Context

See proposal.md - Why. In `neoment-sync.el`:

- `neoment-sync--error` shows the error, increments `neoment-sync--error-count` only while it is below 3, and always calls `(neoment-sync--schedule neoment-sync--retry-delay)` (1 s).
- `neoment-sync--handle` resets the count to 0 after a successful sync and schedules the next sync at 0 s. Its `unwind-protect` cleanup schedules a retry after `neoment-sync--retry-delay` when processing left by a non-local exit and nothing was scheduled.
- `neoment-sync-stop` resets the count; `neoment-sync-start` does not.
- Tests replace `neoment-sync--schedule` and record each delay (newest first) in `neoment-sync-test--scheduled`.

## Goals / Non-Goals

**Goals:**
- One place computes the error retry delay from the error count.
- The count stays bounded in meaning: the message rule still uses "count <= 3".
- Any sync error, including a failure to process a response, counts toward the backoff.

**Non-Goals:**
- New user options, jitter, or a different status `kind` while waiting.
- Changing the non-local-exit fallback or the success path delay (0 s).

## Decisions

1. **Count every error, compute the delay from the count.** `neoment-sync--error` increments the count first, then picks the message (`Retrying...` while the count is <= 3) and schedules `(neoment-sync--error-delay count)`, a helper returning `(min neoment-sync--max-retry-delay (expt 2 (1- (min count 7))))`. Clamping the exponent keeps the numbers small for very long outages. `neoment-sync--retry-delay` (1) stays as the base and is still used by the non-local-exit fallback; a new constant `neoment-sync--max-retry-delay` is 60.
   - Alternative: keep a separate "current delay" variable that doubles. Rejected: two pieces of state that must be reset together; the count already exists and is already reset in the right places.
   - The message condition moves from "before incrementing, count < 3" to "after incrementing, count <= 3", which gives the same messages.

2. **Reset in `neoment-sync-start`.** Setting `neoment-sync--error-count` to 0 there covers login, `sync_start` and a manual `M-x neoment-sync-start`. A start while a retry timer is pending sends a request right away. `neoment-sync--schedule` only replaces the timer when the next sync is scheduled, which may not happen before the pending timer fires; until then the old timer would stay armed, fire an extra `/sync` later, bump the freshly reset count and take over `neoment-sync--timer`. So `neoment-sync--run` cancels `neoment-sync--timer` (when it is a timer) before clearing it. When `--run` is called by that timer itself, cancelling it is harmless.
   - Alternative: cancel the pending timer only in `neoment-sync-start`. Rejected: cancelling in `--run` covers every path that sends a sync, with the same code.

3. **Processing failures back off too.** When the server answered but `neoment-sync-process` raised an error, `neoment-sync--handle` reports it through `neoment-sync--error`, so it counts toward the backoff like a network error. This limits error spam and load, and a response that fails to process every time is rare, so the longer wait costs little.

4. **Non-local exit fallback keeps 1 s and leaves the count alone.** It only happens after a response arrived (the server is reachable), and each one comes from the user quitting the debugger, so it cannot hammer the server on its own.

5. **No separate notification rate limit.** One message per retry, and with the backoff that is at most one per 60 s after the first few minutes of an outage. The existing `Retrying...` rule is kept as is.

6. **No delay in the message.** Adding `Retrying in N s...` would change a message other tests and the spec check, for little gain; left for a later change.

## Risks / Trade-offs

- [After a long outage the client can wait up to 60 s after the server is back before it syncs again] → The user can run `neoment-sync-start`, which sends a sync right away and resets the backoff.
- [Network errors that end quickly (e.g. one dropped request) now wait longer on the second error] → Only 2 s; the first error still retries after 1 s.

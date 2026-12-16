# Design

## Context

`url-retrieve` opens its connection with `:nowait t`. On Linux with glibc, Emacs then starts the host lookup in a helper thread (`getaddrinfo_a`), even for `127.0.0.1`. The socket exists only once the Lisp side processes input and picks up the answer. If the process is deleted before that, `Fdelete_process` (`src/process.c`; the same code in 29.1, 31.1 and master) does this:

```c
bool canceled = gai_cancel (p->dns_request) != EAI_NOTCANCELED;
if (!canceled && !inhibit_sentinels)
  {
    struct gaicb const *req = p->dns_request;
    while (gai_suspend (&req, 1, NULL) != 0)
      continue;
```

`gai_suspend` returns `EAI_ALLDONE` (non-zero) when every request it is given has already finished. So if the lookup is running at `gai_cancel` and finished at `gai_suspend`, the loop never ends and `C-g` cannot stop it. If the lookup is slow, the loop ends but Emacs is blocked until the resolver answers or gives up.

`kill-buffer` deletes the processes of the buffer through the same function.

Neoment ends a request early in three places, and each one calls `delete-process`:

- `neoment-sync-stop`, on the process of the sync request. `neoment-quit` runs it first, and so do logout, an expired session and the "Stop sync" command.
- `neoment-http-shutdown`, which `neoment-quit` runs next.
- `neoment-http--kill-buffer`, when a request times out.

The other `delete-process` and `kill-buffer` calls work on mpv, notification processes, the SSO listener, the player's local socket and Neoment's own buffers, not on HTTP client connections.

In each of these places the request reaches the loop in one of two ways:

1. **New connection.** The request ends right after it was sent, with its lookup pending. `delete-process` hangs.
2. **Reused connection.** The request uses a connection kept open from an earlier one. Deleting that connection runs `url-http-end-of-document-sentinel`. No response has arrived, so it assumes the server closed an idle connection and calls `url-http` again. That opens a new connection in the same buffer, with a new lookup, and the `kill-buffer` that follows hangs. The sync loop normally reuses its connection, so this is the usual case when quitting.

### Evidence

All on Linux (aarch64, Debian 13, glibc 2.41), with Emacs built from the release tarballs with debug symbols. The hang was also seen with the x86_64 `silex/emacs` images.

- **Backtraces of hung processes**, the same on 29.1 and 31.1. The process uses a full CPU, the lookup has finished (`__return = 0`), and `gai_suspend` returns -103 (`EAI_ALLDONE`) on each call.
  - `shutdown-ends-request`: `gai_suspend` ← `Fdelete_process` ← `neoment-http-shutdown` (way 1).
  - `shutdown-spares-foreign-request`: `gai_suspend` ← `Fdelete_process` ← `kill_buffer_processes` ← `Fkill_buffer` ← the cleanup of the test, which deletes a connection in use and then kills its buffer (way 2).
- **Cause confirmed**: preloading a `gai_suspend` that returns 0 in place of `EAI_ALLDONE`, with no other change, removes the hang of `shutdown-ends-request`.
- **Without Neoment** (`minimal.el`): a loop of `make-network-process` with `:nowait t` followed by `delete-process` hangs too, with `127.0.0.1` and with `localhost`.
- **Reused connection** (`reuse.el`): `neoment-http-shutdown` and a timeout each open one new connection today, and none with the fix.
- **Real quit** (`quit.el`): `neoment-quit` with a sync in flight on a reused connection opens one new connection, even when only `neoment-http-shutdown` and the timeout are fixed, because `neoment-sync-stop` runs first. With a name server that does not answer, it blocks Emacs for 10 s. With the fix there is no new connection and it takes 0.00 s.
- **Name server that does not answer** (`freeze.el`), 29.1 and 31.1: `neoment-http-shutdown` blocks Emacs for 9.8 s, and a request with a 1 s timeout blocks it until 10 s. The same happens on a reused connection when its lookup thread has ended (10.1 s, `reuse-freeze.sh`). With the fix, the shutdown takes 0.00 s and Emacs keeps running after the timeout.

Emacs processes that hung, 8 running at a time (`rates.sh`):

| Tests | Code | Rounds per process | 29.1 | 31.1 |
| --- | --- | --- | --- | --- |
| `shutdown-ends-request` | today | 500 | 26 of 40 | 24 of 40 |
| `shutdown-ends-request` | today, preloaded `gai_suspend` | 500 | 0 of 40 | 0 of 40 |
| `shutdown-ends-request` | fixed | 500 | 0 of 40 | 0 of 40 |
| `shutdown-spares-foreign-request` | today | 300 | 4 of 24 | 6 of 24 |
| `shutdown-spares-foreign-request` | fixed | 300 | 0 of 40 | 0 of 40 |
| `neoment-sync-start` then `neoment-sync-stop` (`stop.el`) | today | 500 | 20 of 40 | 15 of 40 |
| `neoment-sync-start` then `neoment-sync-stop` (`stop.el`) | fixed | 500 | 0 of 40 | 0 of 40 |
| Tests of quitting and stopping sync | fixed | 40 | 0 of 40 | 0 of 40 |
| All tests that end a request early | today | 25 | 2 of 24 | 4 of 24 |
| All tests that end a request early | fixed | 40 | 0 of 40 | 0 of 40 |

The hung CI runs left no backtrace, so their cause is inferred: they stopped in exactly the two tests that hang here, on the same Emacs versions.

## Goals / Non-Goals

**Goals:**
- When Neoment ends a request, `delete-process` never runs on a connection whose lookup is pending, directly or through `kill-buffer`.

**Non-Goals:**
- Fixing Emacs, or protecting other packages from the bug.
- Changing how requests are sent or retried.

## Decisions

### Detach the connection, then delete it or defer the delete

A private `neoment-http--delete-process` replaces `delete-process` in `neoment-http-shutdown` and `neoment-http--kill-buffer`:

1. For a network process that has a buffer, meaning that a request is using it, clear its buffer, set its filter and sentinel to `ignore`, and clear its exit query flag. `url.el` then cannot send the request again, and `kill-buffer` cannot delete the process. Two kinds of process are left as they are:
   - An idle connection (no buffer) keeps its sentinel, because it removes the connection from the ones `url.el` reuses. Without it, the next request to the same server fails on Emacs 31.1 with `Wrong type argument: stringp, nil`.
   - A `curl` process of the `plz` backend, because `plz` cleans up in its own sentinel.
2. If the lookup is not pending, call `delete-process`, as today.
3. If it is pending, set a sentinel that resets the sentinel to `ignore` and deletes the process. Emacs runs it when the connection opens or fails, and there is no lookup left by then.

`(process-contact PROCESS t t)` (the last argument is NO-BLOCK, available in 29.1) returns nil exactly while a network process has no socket. Together with the status `connect`, it detects a pending lookup without waiting.

Alternatives considered:
- **Only defer the delete**, leaving the sentinel of other connections alone. This was the first prototype. It fixes way 1 but not way 2.
- **Wait for the lookup before deleting** (`process-contact` without NO-BLOCK). It is a one-line fix for the endless loop, but quitting would still freeze with a slow name server. It also runs timers and filters in the middle of the shutdown, where new requests could start.
- **Open connections without `:nowait`.** Every request would block Emacs during its lookup.
- **Change only the tests**, to wait before shutting down. CI would pass while users could still hang.
- **Skip the tests, or rely on `timeout-minutes`.** This hides the cause.

### Cancel the sync request by its buffer

`neoment-sync-stop` calls a new public function, `neoment-http-cancel`, with the buffer of the request. `neoment-sync--process` becomes `neoment-sync--buffer`, read from the process when the request is sent.

The process cannot identify the request, because the variable can hold a process that is doing something else:
- After an `M_UNKNOWN_TOKEN` answer, the connection of the sync goes back to the pool while the token is refreshed, and any request can reuse it, including one of another package. A buffer belongs to a single request and is killed when its response is handled, so a late cancel does nothing.
- When the token is stale, `neoment-api-request` returns the process of the token refresh, which other requests may be waiting for.

Because of the second case, `neoment-http-cancel` also reports an error to the callback of the request, as deleting a new connection does today. Otherwise the waiting requests, and a sync started right after, would hang until the refresh times out. For `url.el`, the request leaves in its buffer the function that its timeout already uses: report the error, then end the connection with `neoment-http--kill-buffer`. This also cancels the timeout timer. A `plz` process is only deleted, as today: `plz` then reports the error and kills the buffer. (On macOS it does neither, because it does not recognize the status text `killed: 9`. That is an older problem in `plz`, left out of this change.)

The error of the stopped sync itself is ignored, because `neoment-sync-stop` changes `neoment-sync--generation` first.

`neoment-quit` now runs `neoment-http-shutdown` before `neoment-sync-stop`. Its spec wants the results of ended requests to be discarded, but cancelling a token refresh reports an error to every request waiting for it. After the shutdown nothing is left to cancel.

Alternative considered: pass the process and check that its buffer is owned by Neoment. It spares other packages, but could end another Neoment request, such as a message being sent.

### Tests

Emacs on macOS has no asynchronous lookup, so a plain test would never reach the new branch there. The new test stubs `process-status` and `process-contact` during the call, on a real connection. The long Linux loop stays a manual check: the hang depends on timing, and the loop takes minutes.

Two tests can hang because of what they do themselves: `no-exit-query` deletes a new connection (way 1), and the cleanup of `shutdown-spares-foreign-request` is way 2. Both must use Neoment's functions instead.

### CI limit

`timeout-minutes: 10` on every job. The test suite takes about 15 s, and the rest of the job is installing Emacs and the dependencies. The spec allows up to 15 minutes, so the value can grow a little without a spec change.

## Risks / Trade-offs

- [A connection can outlive `neoment-quit` until its attempt ends] → It has no buffer, callback or request to send, and closes on its own. The spec says so.
- [A server that never completes the connection keeps the process until the system gives up] → Same as above; it does not block Emacs or its exit.
- [The timeout timer of a request ended by `neoment-quit` is no longer cancelled by the `url.el` callback, which does not run any more] → `neoment-http-shutdown` uses the function left in the buffer (see "Cancel the sync request by its buffer") to cancel it. The timer of a request that was redirected can remain. When it fires, the callback is dropped by the generation check and the buffer is already gone.
- [`url.el` itself, or another package, can still hang Emacs this way] → Out of scope; it needs the fix in Emacs.

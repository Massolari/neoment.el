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
3. If it is pending, clear its TLS parameters (see below) and set a sentinel that resets the sentinel to `ignore` and deletes the process. Emacs runs it when the connection opens or fails, and there is no lookup left by then.

`(process-contact PROCESS t t)` (the last argument is NO-BLOCK, available in 29.1) returns nil exactly while a network process has no socket. Together with the status `connect`, it detects a pending lookup without waiting.

Alternatives considered:
- **Only defer the delete**, leaving the sentinel of other connections alone. This was the first prototype. It fixes way 1 but not way 2.
- **Wait for the lookup before deleting** (`process-contact` without NO-BLOCK). It is a one-line fix for the endless loop, but quitting would still freeze with a slow name server. It also runs timers and filters in the middle of the shutdown, where new requests could start.
- **Open connections without `:nowait`.** Every request would block Emacs during its lookup.
- **Change only the tests**, to wait before shutting down. CI would pass while users could still hang.
- **Skip the tests, or rely on `timeout-minutes`.** This hides the cause.

### Skip the TLS handshake of a deferred connection

For `https`, Emacs runs the sentinel only after the TLS handshake and the checks of the Network Security Manager. Left alone, an ended request would still do the handshake, and Emacs could ask about a certificate after the user quit.

So before deferring, `neoment-http--delete-process` clears the pending parameters with `(gnutls-asynchronous-parameters process nil)`. While the lookup is pending the handshake has not started, and it only starts if there are parameters when the socket connects (`connect_network_socket`). Without them, `wait_reading_process_output` runs the "open" sentinel as for a plain connection, and the process is deleted. The code is the same in 29.1 and 31.1. Checked on both with a self-signed server: before, the server got a ClientHello and Emacs asked; with the fix, neither happens.

The function is missing in an Emacs built without GnuTLS, where `https` does not work anyway, so the call is guarded with `fboundp`.

Alternative considered: a repeating timer that deletes the process once its lookup is over. It needs more code, and the handshake could start before the timer runs.

### The mark of a request is the function that ends it

`neoment-http--owned` already marks the buffers of Neoment's requests and is handed on to redirected buffers, even when `url.el` killed the first one. Its value is now the function that ends the request, instead of `t`:

- For `url.el`, it is the function the timeout uses. It reports an error and then kills every buffer with the same mark, so the whole redirect chain. It does nothing once the request is done. It also cancels the timeout timer, so `neoment-http-shutdown` calls it for every buffer.
- For `plz`, it deletes the `curl` process, as today; `plz` then reports the error and kills the buffer. (On macOS it does neither, because it does not recognize the status text `killed: 9`. That is an older problem in `plz`, left out of this change. `neoment-http-shutdown` kills the buffer itself.)

A request that timed out is done, so the `url.el` callback no longer reads a response that arrives later, and a download writes no file.

### Cancel the sync request each time it is sent, never a token refresh

The process that `neoment-api-request` returns cannot identify the sync request:
- After an `M_UNKNOWN_TOKEN` answer, the connection of the sync goes back to the pool while the token is refreshed, and any request can reuse it, including one of another package.
- When the token is stale, the process is the one of the token refresh. Other requests, such as a message being sent, may be waiting for it, so stopping sync must not end it.
- A sync sent after a refresh, or resent after a 401, is never returned at all.

So `neoment-api-request` takes a `:send-function`, called each time the request is about to be sent with a function that sends it and returns its process. Sync uses it for two things:
- It does nothing when `neoment-sync--generation` has changed, so a sync stopped while it waits for a refresh is not sent.
- Otherwise it sends the request and stores the function that ends it in `neoment-sync--cancel`, from `neoment-http-cancel-function`. `neoment-sync-stop` calls it. The function belongs to a single request, so a late call does nothing.

A refresh goes on after sync stops, and a sync started right after joins it as any other request does. The error of the stopped sync is ignored, because `neoment-sync-stop` changes the generation first. `neoment-quit` can keep its order, sync first and then `neoment-http-shutdown`: stopping sync reports nothing to other requests.

Alternatives considered:
- **End the refresh too, and report an error to the requests waiting for it.** This was the first version. A message being sent while sync stopped failed with "Request cancelled".
- **Store the buffer of the request** instead of a function. `url.el` can kill the first buffer of a redirected request at any time, and the request could then not be ended.

### Tests

Emacs on macOS has no asynchronous lookup, so a plain test would never reach the new branch there. The new test stubs `process-status`, `process-contact` and `gnutls-asynchronous-parameters` during the call, on a real connection. One more test uses a real pending lookup to check that an `https` server gets no data; it is skipped where there is none. The long Linux loop stays a manual check: the hang depends on timing, and the loop takes minutes.

Two tests can hang because of what they do themselves: `no-exit-query` deletes a new connection (way 1), and the cleanup of `shutdown-spares-foreign-request` is way 2. Both must use Neoment's functions instead.

### CI limit

`timeout-minutes: 10` on every job. The test suite takes about 15 s, and the rest of the job is installing Emacs and the dependencies. The spec allows up to 15 minutes, so the value can grow a little without a spec change.

## Risks / Trade-offs

- [A connection can outlive `neoment-quit` until its attempt ends] → It has no buffer, callback or request to send, and closes on its own. The spec says so.
- [A server that never completes the connection keeps the process until the system gives up] → Same as above; it does not block Emacs or its exit.
- [The timeout timer of a request ended by `neoment-quit` is no longer cancelled by the `url.el` callback, which does not run any more] → `neoment-http-shutdown` calls the function that ends the request (see "The mark of a request"), which cancels it, also for a redirected request.
- [`url.el` itself, or another package, can still hang Emacs this way] → Out of scope; it needs the fix in Emacs.

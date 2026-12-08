# Tasks

## 1. HTTP process registry and shutdown

- [x] 1.1 In `neoment-http.el`, add `neoment-http--processes` (an `eq` hash table) and register the live process returned by either backend in `neoment-http-request`, pruning dead entries on each add. Verify with a new ERT test in `test/neoment-http-url-test.el` that a url.el request's connection is registered while in flight.
- [x] 1.2 Add `neoment-http-shutdown`, which deletes the live registered processes, kills their Neoment buffers, and clears the table (see 5.2 for connections used by other packages). Verify with an ERT test: start a request to a test server that never answers, call `neoment-http-shutdown`, and assert that the process is not live and its buffer is gone.
- [x] 1.3 Cover the keep-alive case. Add a test server variant that answers HTTP/1.1 without `Connection: close`, finish one request so url.el pools the connection, call `neoment-http-shutdown`, and assert that the pooled connection is no longer live. Verify that the test fails before 1.1–1.2 and passes after.
- [x] 1.4 If `plz` is available (`skip-unless`), add a test asserting that `neoment-http-request` with the `plz` backend registers its `curl` process and that `neoment-http-shutdown` deletes it.

## 2. Silence aborted requests

- [x] 2.1 Add `neoment-http--generation`, increment it in `neoment-http-shutdown`, and make `neoment-http-request` drop its callback when the generation changed. For the url backend, the check goes inside `finish`, after the timer is cancelled. Verify with an ERT test that a callback of a request ended by shutdown is never called and that its timeout timer is cancelled.
- [x] 2.2 Make `neoment-api-request` capture the generation and skip `send` when it changed. Verify with an ERT test that stubs `neoment-http-ensure-token-function` to defer `send`, calls `neoment-http-shutdown`, runs the deferred `send`, and asserts that no request is made and the callback is not called.
- [x] 2.3 Verify with an ERT test that a request sent after `neoment-http-shutdown` runs its callback normally (restart case).

## 3. Wire into `neoment-quit`

- [x] 3.1 In `neoment.el`, call `neoment-http-shutdown` right after `neoment-sync-stop`, and `neoment-player--stop` before `neoment-media-shutdown`. Update the docstring. Verify by extending `neoment-quit-kills-everything-and-keeps-session` in `test/neoment-quit-test.el` to assert that the HTTP shutdown ran and that `Neoment closed` is still the only message.
- [x] 3.2 Add an ERT test to `test/neoment-quit-test.el`: with a live `neoment-player--state` (a sleep process named `neoment-mpv`, a temp directory and a `*neoment-player*` buffer), `neoment-quit` leaves no live process, deletes the directory, kills the buffer and sets `neoment-player--state` to nil.
- [x] 3.3 Add an end-to-end ERT test to `test/neoment-quit-test.el` using the loopback test server: start a request that never answers via `neoment-api-request`, run `neoment-quit`, and assert that no process from `neoment-http--processes` is live, that no error message is shown and that the callback did not run.

## 4. Integration checks

- [x] 4.1 Run `make test`, `make compile` and `make lint`, and verify that all pass with no new warnings.
- [ ] 4.2 Manually, in a real session with the url.el backend: open Neoment, wait for a few syncs, press `Q` and confirm, then run `M-x list-processes` and verify that no process connected to the homeserver remains. Then run `neoment` again and verify that sync resumes.

## 5. Review fixes

- [x] 5.1 Add `neoment-http-shutdown-hook`, run at the end of `neoment-http-shutdown`. Add hook functions that clear `neoment-token--waiters`, clear `neoment-media--downloads` (deleting leftover `.part` files) and `neoment-events--profile-requests`, and mark pending reply cache entries `:failed`. Verify with ERT tests in `test/neoment-quit-test.el` that a request sent after quitting during a real `neoment-token-ensure-fresh` refresh starts a new refresh and is sent, that a media download interrupted by quit is downloaded again through the loopback server, and that profile and reply fetches are sent again.
- [x] 5.2 Mark request buffers as owned (`neoment-http--owned`). In `neoment-http-shutdown`, delete a registered process only when its process buffer is nil or owned, and kill only owned buffers. Verify with an ERT test where another `url-retrieve` reuses a pooled Neoment connection: shutdown leaves the connection and the foreign buffer live.
- [x] 5.3 Follow url.el redirects: own the `url-redirect-buffer` of an owned buffer when it is killed and at shutdown, delete its process and kill it. Check the generation in the `url-retrieve` callback before reading the response. Verify with ERT tests that shutdown ends a redirected request's connection without running the callback, and that a response read after the generation changed writes no file.
- [x] 5.4 Call `neoment-auth-cancel-pending` from `neoment-quit`. Verify with an ERT test that a registered cancel function runs and that `Neoment closed` stays the only message.
- [x] 5.5 Make the `plz` shutdown test use a recording callback, wait 0.3 seconds, and assert that the callback never ran and no message was shown.
- [x] 5.6 Remove the redundant `declare-function` for `neoment-player--stop`, and note in the `neoment-quit` docstring that sends in flight are aborted.
- [x] 5.7 Run `make test`, `make compile` and `make lint` again, and verify that all pass.

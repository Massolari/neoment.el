# Tasks

## 1. HTTP process registry and shutdown

- [x] 1.1 In `neoment-http.el`, add `neoment-http--processes` (an `eq` hash table) and register the live process returned by either backend in `neoment-http-request`, pruning dead entries on each add. Verify with a new ERT test in `test/neoment-http-url-test.el` that a url.el request's connection is registered while in flight.
- [x] 1.2 Add `neoment-http-shutdown`, which deletes every live registered process, kills its buffer when it has one, and clears the table. Verify with an ERT test: start a request to a test server that never answers, call `neoment-http-shutdown`, and assert that the process is not live and its buffer is gone.
- [x] 1.3 Cover the keep-alive case. Add a test server variant that answers HTTP/1.1 without `Connection: close`, finish one request so url.el pools the connection, call `neoment-http-shutdown`, and assert that the pooled connection is no longer live. Verify that the test fails before 1.1–1.2 and passes after.
- [x] 1.4 If `plz` is available (`skip-unless`), add a test asserting that `neoment-http-request` with the `plz` backend registers its `curl` process and that `neoment-http-shutdown` deletes it.

## 2. Silence aborted requests

- [x] 2.1 Add `neoment-http--generation`, increment it in `neoment-http-shutdown`, and make `neoment-http-request` drop its callback when the generation changed. For the url backend, the check goes inside `finish`, after the timer is cancelled. Verify with an ERT test that a callback of a request ended by shutdown is never called and that its timeout timer is cancelled.
- [x] 2.2 Make `neoment-api-request` capture the generation and skip `send` when it changed. Verify with an ERT test that stubs `neoment-http-ensure-token-function` to defer `send`, calls `neoment-http-shutdown`, runs the deferred `send`, and asserts that no request is made and the callback is not called.
- [x] 2.3 Verify with an ERT test that a request sent after `neoment-http-shutdown` runs its callback normally (restart case).

## 3. Wire into `neoment-quit`

- [x] 3.1 In `neoment.el`, call `neoment-http-shutdown` right after `neoment-sync-stop`, and `neoment-player--stop` before `neoment-media-shutdown` (with `declare-function`). Update the docstring. Verify by extending `neoment-quit-kills-everything-and-keeps-session` in `test/neoment-quit-test.el` to assert that the HTTP shutdown ran and that `Neoment closed` is still the only message.
- [x] 3.2 Add an ERT test to `test/neoment-quit-test.el`: with a live `neoment-player--state` (a sleep process named `neoment-mpv`, a temp directory and a `*neoment-player*` buffer), `neoment-quit` leaves no live process, deletes the directory, kills the buffer and sets `neoment-player--state` to nil.
- [x] 3.3 Add an end-to-end ERT test to `test/neoment-quit-test.el` using the loopback test server: start a request that never answers via `neoment-api-request`, run `neoment-quit`, and assert that no process from `neoment-http--processes` is live, that no error message is shown and that the callback did not run.

## 4. Integration checks

- [x] 4.1 Run `make test`, `make compile` and `make lint`, and verify that all pass with no new warnings.
- [ ] 4.2 Manually, in a real session with the url.el backend: open Neoment, wait for a few syncs, press `Q` and confirm, then run `M-x list-processes` and verify that no process connected to the homeserver remains. Then run `neoment` again and verify that sync resumes.

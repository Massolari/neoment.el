# Tasks

The scripts named below (`rates.sh`, `freeze.el`, `reuse.el`, `reuse-freeze.sh`, `minimal.el`, `quit.el`) are investigation helpers kept outside the repository; design.md ("Evidence") describes what each one does, so they can be written again if they are gone.

## 1. Fix the hang

- [x] 1.1 In `neoment-http.el`, add `neoment-http--delete-process` as described in design.md, with a short comment on the Emacs bug, and use it in place of `delete-process` in `neoment-http-shutdown` and `neoment-http--kill-buffer`. Verify that `make compile` and `make lint` pass (lint on Emacs 31.1, as in CI).
- [x] 1.2 Add an ERT test for the pending lookup in `test/neoment-http-url-test.el`. It must work on every platform, so simulate the lookup: start a real `:nowait` connection to the test server with a buffer and, for the call only, stub `process-status` to return `connect` and `process-contact` to return nil. Assert that the process is still live with no buffer and no exit query, and is gone after `neoment-url-test-wait`, with no request received. Verify that it fails when the function only calls `delete-process`.
- [x] 1.3 Add an ERT test for the reused connection: finish one request on a keep-alive server, send a second one that is never answered, call `neoment-http-shutdown`, and assert that `url-http` was not called again and no client connection to the server is left. Add the same check for a request that reaches its timeout. Verify that both fail without 1.1.
- [x] 1.4 Extend `neoment-http-url-shutdown-closes-keep-alive`: after the shutdown, send another request to the same server and assert that it succeeds. Verify that on Emacs 31.1 it fails if `neoment-http--delete-process` also replaces the sentinel of an idle connection.
- [x] 1.5 Adjust the tests that can hang or assume an immediate delete. In `neoment-http-url-shutdown-ends-request`, check the buffer and the registry right after the shutdown, then wait for the process to be gone and assert that the server got no request. In `neoment-http-url-no-exit-query`, end the request with `neoment-http-shutdown` instead of `delete-process`. In `neoment-http-url-shutdown-spares-foreign-request`, end the foreign request with `neoment-http--kill-buffer` before deleting the process. Verify that `make test` passes.
- [x] 1.6 In `neoment-http.el`, make `neoment-http--owned` hold the function that ends the request, shared by the whole redirect chain, and use it for the timeout and in `neoment-http-shutdown`. Add `neoment-http-cancel-function` and the `:send-function` argument of `neoment-api-request`, and use them in `neoment-sync.el` with `neoment-sync--cancel` in place of `neoment-sync--process`, as described in design.md. Verify that `make compile` and `make lint` pass, and that no other `delete-process` or `kill-buffer` call can act on an HTTP client connection.
- [x] 1.7 Add ERT tests to `test/neoment-quit-test.el` for a real sync request, with `url.el`:
  - in flight on a reused connection, ended by `neoment-sync-stop` and by `neoment-quit`: no call to `url-http`, no client connection and no request buffer left. Verify that both fail when the ending function only calls `delete-process`.
  - `neoment-quit` while the sync request waits for the token refresh it started: another request waiting for it gets no error. Verify that it fails when stopping sync ends the refresh.
  - stopped and started again at once: the second sync is answered, and the late error of the first is ignored.
  - stopped while another request uses its old connection: that request gets its answer.
  - stopped while its token refresh is in flight, and optionally started again: another request waiting for the refresh gets its answer, there is one refresh, and the server gets no sync, or one when started again. Verify that it fails when stopping sync ends the refresh, and when the stale sync is sent.
  - stopped while a sync sent after a refresh, or resent after a 401, is in flight: no request buffer left. Verify that it fails when the resend is not tracked.
- [x] 1.8 Make `neoment-http-shutdown` cancel the timeout timers of the requests it ends, and assert it in `neoment-http-url-shutdown-drops-callback` right after the shutdown. Verify that the test fails without it.
- [x] 1.9 In the deferred branch of `neoment-http--delete-process`, clear the TLS parameters. Assert it in the test of 1.2, and add a test with a real `https` request whose lookup is pending (skipped where there is none): the server gets no data. Verify on Linux, 29.1 and 31.1, that both fail without it, and that no question about a self-signed certificate is asked after `neoment-http-shutdown`.
- [x] 1.10 Add ERT tests for a redirected request ended by its timeout and by `neoment-http-cancel-function`, both with the first buffer live and already killed by `url.el`: no request buffer and no client connection left. Verify that they fail when only the first buffer is killed, and when the mark is not shared.
- [x] 1.11 Do not read the response of a request that is done, and add an ERT test: a download reaches its timeout, its response arrives while the callback runs, and no file is written. Verify that it fails without the check.

## 2. Limit CI jobs

- [x] 2.1 Add `timeout-minutes: 10` to the `test`, `compile`, `lint` and `openspec` jobs in `.github/workflows/test.yml`. Verify that the YAML parses and that every entry under `jobs` has the key, e.g. `ruby -ryaml -e 'p YAML.load_file(".github/workflows/test.yml")["jobs"].transform_values { |j| j["timeout-minutes"] }'`.

## 3. Integration checks

- [x] 3.1 Run the loops on Linux with Emacs 29.1 and 31.1 on the final code (`rates.sh after`, with the fixed tree copied to `copy-test`, and including the tests of 1.7 to 1.11). Verify 0 hangs and 0 failures, and compare with the "before" rates in design.md.
- [x] 3.2 Run `freeze.el` in a container with an unreachable name server (`--dns 203.0.113.1`). Verify that `neoment-http-shutdown` returns in well under a second and the 1 s timeout does not block Emacs. Run `reuse.el` with `MODE=quit` and `MODE=timeout` and verify that no new connection is opened. Run `quit.el` (a real `neoment-quit` during a sync) both ways and verify the same.
- [x] 3.3 Run `make test`, `make compile`, `make lint` and `openspec validate --all --strict --no-interactive`. Verify that all pass.

## Workflow follow-up

- Confirm that the CI jobs pass on the pull request.
- Report the Emacs bug upstream (`M-x report-emacs-bug`), using `minimal.el`.
- Archive the change once merged.

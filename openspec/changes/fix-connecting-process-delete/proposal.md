# Proposal

## Why

The CI `test` job hangs at random in the `url.el` shutdown tests until GitHub's 6-hour limit, which also blocks later runs on `main` (issue #226). The cause is an endless loop in Emacs: on GNU/Linux, deleting a connection never returns when the lookup of its host name ends at that very moment.

Users of the `url.el` backend are exposed too, because Neoment deletes such connections in `neoment-quit`, when sync stops and when a request times out. They also hit a milder form: if the name server does not answer, Emacs freezes until the lookup gives up (about 10 seconds in our tests).

## What Changes

- Ending a `url.el` request whose host name is still being looked up no longer deletes its connection at once. The request is dropped right away and the connection is closed when the connection attempt ends, without a TLS handshake or a question about its certificate.
- Ending a request that reuses an open connection no longer makes `url.el` open a new connection to send it again. This happens today on every such quit, sync stop or timeout, and starts the lookup that can hang.
- Stopping sync ends only the sync request: not another request that now uses its old connection, and never a token refresh. It now also ends a sync request that was sent after a refresh or resent after a rejected token, and drops one that still waits for a refresh. Before, these kept running.
- A timeout or a sync stop ends a redirected request too, instead of leaving its connection and buffer open, and a download that timed out writes no file.
- The tests stop deleting connections in ways that can hang, and new tests cover these cases.
- Every CI job gets a `timeout-minutes` limit, so any future hang fails in minutes instead of hours.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `session-management`: ending a request never waits for a host name lookup, never sends the request again and ends its redirects; stopping sync never ends a token refresh; the "none of their processes is live once `neoment-quit` returns" scenario now excludes a connection whose lookup is pending.
- `continuous-integration`: adds a time limit for every job.

## Impact

- `neoment-http.el`: one new private function, used by `neoment-http-shutdown` and `neoment-http--kill-buffer`; one new public function, `neoment-http-cancel-function`; a `:send-function` argument in `neoment-api-request`; `neoment-http--owned` now holds the function that ends the request.
- `neoment-sync.el`: `neoment-sync--process` becomes `neoment-sync--cancel`, the function `neoment-sync-stop` calls.
- `test/neoment-http-url-test.el`: five tests adjusted, seven added.
- `test/neoment-quit-test.el`: new tests for quitting and stopping sync; `test/neoment-sync-test.el`: the renamed variable.
- `.github/workflows/test.yml`: `timeout-minutes` on the `test`, `compile`, `lint` and `openspec` jobs.
- The `plz` backend is not affected: `curl` does its own lookup in a subprocess.
- The bug in Emacs remains and should be reported upstream; it is present in 29.1, 31.1 and the current development sources.

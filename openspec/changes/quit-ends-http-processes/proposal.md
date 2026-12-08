# Proposal

## Why

After `Q` (or `neoment-quit`), Neoment's network processes are still running: `list-processes` still shows connections to the homeserver, and requests that were in flight finish later and run their callbacks against a closed Neoment. The spec already says no Neoment process may remain after quit, but quit only deletes the one process stored as the sync request. That misses three things:

- **Keep-alive connections.** With the built-in `url.el` backend, a finished response hands its connection back to url.el's keep-alive pool, detached from the response buffer. Neoment's buffer cleanup never sees that connection, so it stays open indefinitely.
- **Other requests.** Requests other than the sync (room history, media downloads, read markers, typing, room state) are not tracked at all, so quit cannot stop them.
- **Requests delayed by a token refresh.** The sync request is stored as the return value of the request call. When the access token must be refreshed first, that value is not the sync request, and the real request starts later, after the refresh.

## What Changes

- `neoment-quit` ends every HTTP request Neoment has in flight and every connection Neoment opened to the homeserver, including connections that url.el keeps alive between requests. This works with both HTTP backends (`url.el` and `plz`).
- A request that was waiting for a token refresh at quit time is never sent.
- Callbacks of requests aborted by quit do nothing: no error message, no buffer redrawn or recreated, no state change.
- The audio player is stopped through its normal stop path, so its temp directory, control socket and player buffer are cleaned up as well, not only its `mpv` process.
- A pending login (SSO listener or OAuth device polling) is cancelled.
- A pooled url.el connection that another package is using at quit time is left alone.
- A later `neoment` in the same Emacs session starts fresh requests normally: a token refresh, media download, display name or reply fetch cut short by quit is started again when needed.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `session-management`: "Quit stops helper processes and timers" gains an audio player cleanup scenario. New requirements "Quit ends network requests and connections" (in-flight requests, keep-alive connections, requests waiting on a token refresh) and "Requests ended by quit have no effect" (silent aborted callbacks, normal restart).

## Impact

- `neoment-http.el`: track the processes and buffers of the requests it sends (following url.el redirects), add a shutdown function that deletes them and runs a shutdown hook, and drop callbacks of requests from before the shutdown.
- `neoment-token.el`, `neoment-media.el`, `neoment-events.el`: clear their in-flight markers from the shutdown hook.
- `neoment.el`: `neoment-quit` calls the HTTP shutdown, cancels a pending login and stops the player.
- `neoment-sync.el`: no behaviour change; deleting `neoment-sync--process` remains but is no longer the only safeguard.
- `test/neoment-quit-test.el`, `test/neoment-http-url-test.el`: new ERT tests.
- No change to logout, login or the saved session files. Quit still does not contact the server.

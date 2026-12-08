# Design

## Context

Every Neoment request goes through `neoment-http-request` (`neoment-http.el`). `neoment-api-request` wraps it for authenticated calls and may first wait for `neoment-token-ensure-fresh`. The backends:

- **`url.el` (`neoment-http--url`).** Returns the connection process of the `url-retrieve` buffer. When a response completes, `url-http-activate-callback` calls `url-http-mark-connection-as-free`, which runs `set-process-buffer proc nil` and puts the connection in `url-http-open-connections` for reuse. `neoment-http--kill-buffer` then finds no process on the response buffer, so the connection stays open after the request is done.
- **`plz`.** Starts one `curl` process per request and returns it.

`neoment-quit` (`neoment.el`) calls `neoment-sync-stop`, which deletes `neoment-sync--process`. That variable holds the return value of `neoment-api-request`. When the token is stale, that value comes from the refresh request instead, and the real sync request is sent later from the refresh callback. Nothing else in flight is tracked. Callbacks only check `(eq client neoment--client)`, and quit keeps the client, so an aborted request's callback still runs fully, for example to report a "Network error".

The player (`neoment-player.el`) owns an `mpv` process, a local IPC connection, a temp directory and the `*neoment-player*` buffer. `neoment-media-shutdown` deletes processes whose name starts with `neoment-mpv`, which kills the player's processes. It never calls `neoment-player--stop`, so `neoment-player--state`, the temp directory and the buffer are left behind.

## Goals / Non-Goals

**Goals:**
- One place in `neoment-http.el` that knows every process Neoment's requests use and can end them all.
- Aborted requests have no visible effect.
- A new `neoment` run in the same Emacs session works normally: no state left by an aborted request blocks it.

**Non-Goals:**
- Cancelling a single request (for example when one room buffer is killed). The registry makes this possible later, but it is not done here.
- Changing `neoment-logout`. It already stops sync and resets the client, and its own logout request must finish first.
- Closing url.el connections that Neoment never used, or a pooled Neoment connection while another package's request is using it.

## Decisions

### 1. A process registry in `neoment-http-request`

`neoment-http-request` adds the process its backend returns, when it is a live process, to `neoment-http--processes`, an `eq` hash table used as a set. Dead entries are pruned each time one is added, so the table stays small. The buffer of each request (the `url-retrieve` buffer, or the buffer of the `plz` curl process) is marked as owned with the buffer-local `neoment-http--owned`.

A url.el keep-alive connection is registered the first time Neoment uses it. It stays in the table after it returns to url.el's pool, because it is still live, so shutdown closes it too. When url.el reuses a pooled connection, the second registration is a no-op.

A pooled connection is shared: url.el may hand it to another package's `url-retrieve`, whose buffer then becomes the process buffer. `neoment-http-shutdown` therefore deletes a registered process only when its process buffer is nil (idle in the pool) or an owned buffer, and kills only owned buffers. A connection busy with a foreign request stays registered, so a later shutdown closes it once it is idle again.

*Alternative considered:* walk `url-http-open-connections` and delete the connections to the homeserver host. Rejected: it depends on url.el internals, misses `plz`, and could close connections other packages opened to the same host. With the registry, url.el only sees processes die. When `url-http-find-free-connection` later finds a dead process in its pool, it already skips and drops it.

*Alternative considered:* tag processes by name and delete by name prefix, as media and notify do. Rejected: url.el and `plz` name their processes themselves.

### 2. A request generation to silence aborted callbacks

`neoment-http--generation` is a counter that `neoment-http-shutdown` increments.

- `neoment-http-request` captures the counter when it sends a request. Its callback wrapper calls the caller's callback only while the counter is unchanged. For the url.el backend, the check sits in `finish`, so the timeout timer is still cancelled.
- `neoment-api-request` captures the counter when it is called. Its `send` closure does nothing if the counter has changed by then. This covers a request waiting on a token refresh: the refresh process is deleted, its callback is dropped, and even if the refresh had already completed, the waiting request is not sent.

*Alternative considered:* set `neoment--client` to nil on quit, so the existing client checks drop everything. Rejected: quit must keep the session in memory, and the client value is used by `neoment` on restart and by the saved session.

### 3. Redirects

url.el follows a 30x response by calling `url-retrieve-internal` again, which opens a new connection and a new buffer that `neoment-http-request` never saw. It records the new buffer in the buffer-local `url-redirect-buffer` of the old one, marks the old buffer dead and kills it at its next `url-retrieve`.

- An owned buffer has a buffer-local `kill-buffer-hook` that marks its redirect buffer as owned and registers its process, so the mark survives when url.el kills the old buffer.
- At shutdown, the `url-redirect-buffer` chain of every live owned buffer is followed, and those buffers are owned too. The processes of all owned buffers are deleted along with the registered ones.
- The `url-retrieve` callback checks the generation before reading the response (`neoment-http--url-result`). A response read after a shutdown is ignored, so a download writes no file, even on a connection the shutdown missed.

### 4. State waiting for a dropped callback

Several modules mark work as in flight and only clear the mark in the request's callback, which the generation check drops after a shutdown. Quit keeps `neoment--client`, so these marks would block the next `neoment` run. `neoment-http-shutdown` runs `neoment-http-shutdown-hook` after ending the requests, and each module clears its own state there. The hook keeps the dependency direction: `neoment-http.el` knows nothing about the modules, which already require it.

- `neoment-token.el`: `neoment-token--waiters` is set to nil, so the next stale-token request starts a new refresh instead of queuing behind the abandoned one.
- `neoment-media.el`: `neoment-media--downloads` is cleared and leftover `.part` files of those downloads are deleted, so the files are downloaded again.
- `neoment-events.el`: `neoment-events--profile-requests` is cleared, and reply cache entries still holding a placeholder are marked `:failed`, so they are fetched again the next time they are shown.

*Alternative considered:* call each cleanup from `neoment-quit`. Rejected: the state is tied to the requests, not to quit, and any future caller of `neoment-http-shutdown` would have to repeat the list.

### 5. `neoment-quit` order

The order is:

1. `neoment-sync-stop t`: bumps the sync generation, so the sync handler can never reschedule.
2. `neoment-http-shutdown`: ends all requests and connections and runs `neoment-http-shutdown-hook`.
3. `neoment-auth-cancel-pending`: closes a pending SSO listener and its timer, and stops OAuth device polling. It does nothing when no login is pending.
4. `neoment-ui-cancel-timer`.
5. `neoment-player--stop`: full cleanup through the player's own path. It must run before `neoment-media-shutdown`, which would otherwise kill the player's processes by name first.
6. `neoment-media-shutdown`.
7. `neoment-notify-shutdown`.
8. Kill the Neoment buffers, then cancel the UI timer again.

`neoment.el` requires `neoment-player` directly, so `neoment-player--stop` needs no `declare-function`. `neoment-sync--process` stays as is. It is harmless, and `neoment-sync-stop` is also called on its own, without quit.

### 6. Deleting a url.el process runs its sentinel

`delete-process` on a url.el connection runs url.el's sentinel, which may call Neoment's callback with an error. The generation check (decision 2) drops that call. The sentinel also kills the response buffer through `neoment-http--kill-buffer`. Shutdown kills any remaining buffer itself, because the sentinel may run before or after `delete-process` returns.

## Risks / Trade-offs

- [A token refresh is killed after the server rotated the refresh token] → The Matrix refresh rules keep the old refresh token valid until the new access token is used, so the next start refreshes again with the saved token. With a non-compliant server, the next start falls back to the existing expired-token flow and asks the user to log in.
- [A media download is killed mid-transfer] → Downloads write to a `.part` file and rename only on success (`neoment-media.el`), so the cache is never corrupted. A stale `.part` file may remain and is overwritten by the next download of the same media.
- [`plz` might not return the process in some version] → Registration only accepts `processp` values. For a backend that returns something else, the generation check still silences the callbacks, and a test with `plz` checks the return value when `plz` is installed.
- [A url.el connection shared with another package is closed] → Only connections Neoment itself used are registered, and a registered connection is deleted only while it is idle in the pool or serving a Neoment buffer (decision 1). Closing an idle pooled connection is safe for url.el, which drops it from the pool and opens a new one. Shutdown runs without yielding, so no foreign request can take the connection between the check and the deletion.
- [A message or upload is being sent at quit] → It is aborted and may or may not have reached the server. The `neoment-quit` docstring says so.

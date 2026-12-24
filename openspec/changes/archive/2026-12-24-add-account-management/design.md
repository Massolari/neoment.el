# Design

## Context

See proposal.md for the motivation and specs/ for the required behavior. Current state verified in the code:

- `neoment-uia-request (method path json callback)` (`neoment-uia.el`) sends, completes the password or SSO fallback stage from the command loop (`neoment--defer`) and resends. Its password stage clears the current password after the reply. A cancel reaches the callback as `(:error (:error "Operation canceled" :canceled t))`.
- `neoment-api-request` (`neoment-http.el`) already drops a reply when `neoment--client` was replaced. A request that fails with `M_UNKNOWN_TOKEN` (and no refresh token) calls `neoment-auth-session-expired`, which resets the client.
- `neoment-api-capabilities` returns the parsed `capabilities` object. JSON is parsed with `:false-object :false` and encoded with `:false` for false.
- `neoment-api-uuid` gives a random v4 UUID.
- `neoment-auth-get-account-management` returns `(:uri :actions)`, nil, or `(:error MESSAGE)`. `neoment-auth-account-management-url` adds `action=` and `device_id=`.
- `neoment-devices.el` holds `neoment-devices--oauth-p` (refresh `:kind` is `"oauth"`), `--browse (url what)`, `--account-page-url (info candidates device-id)` and `--open-account-page (candidates device-id what)`. They are not used outside that file. The tests only reach them through the commands. The "no page" message (`…manage sessions`) and the hint (`…, then press g to refresh`) are hard-coded.
- `neoment-auth-session-expired` and `neoment-logout` both run `neoment-sync-stop t`, `neoment-storage-clear-session` and `neoment-client-reset`.
- `neoment-ui-load-current-p` and `neoment-ui-replace-text` (`neoment-rooms.el`) are the load guard and the point-keeping renderer the sessions buffer uses.
- `neoment-menu` has `A` free. `neoment--buffer-modes` lists the modes `neoment-quit` kills.

## Goals / Non-Goals

**Goals:**
- Reuse UIA, capabilities and the account page code. The only new network code is thin endpoint wrappers.
- Keep the sessions buffer byte-for-byte identical in behaviour: its existing tests pass untouched.

**Non-Goals:**
- Caching capabilities. They are read per action, which is cheap and always current.
- Telling the user ahead of time that the server lacks the endpoints (for example, a legacy server that returns `M_UNRECOGNIZED`). The server's error is shown.

## Decisions

### Account page helpers move to `neoment-auth.el` with parameters
New public functions:
- `neoment-auth-oauth-session-p ()`
- `neoment-auth-account-page-url (info candidates &optional device-id)`, the same algorithm as today.
- `neoment-auth-browse-account-page (url what &optional hint)`. On success it shows `<What> on the page that opened` followed by HINT. Devices passes `", then press g to refresh"`, so its messages are unchanged.
- `neoment-auth-open-account-page (candidates device-id what &key no-page hint)`. NO-PAGE is the "no account page" message; it defaults to `The server did not say where to manage your account`, and devices passes its own sessions wording.

`neoment-devices.el` calls these directly. The old private names are deleted (the tests do not use them), so there are no aliases.
Alternative: keep the helpers in devices and `require` it from the account file. Rejected, because the account code would then depend on the sessions UI and its names.

### One local session cleanup helper
`neoment-auth-end-local-session (&optional client)` runs `neoment-sync-stop t`, `neoment-storage-clear-session` and `neoment-client-reset` with the homeserver of CLIENT (by default the current client). It does nothing when CLIENT is not the current client, whose session already ended. `neoment-auth-session-expired`, `neoment-logout` and deactivation use it, and each keeps its own message. Moving logout to it as well, not only session expiry as the issue says, removes the third copy and changes no behaviour.

### New password read with two separate `read-passwd` calls
The issue asks for `read-passwd` with CONFIRM. With CONFIRM, Emacs loops until the two entries match, so a mismatch never comes back to the caller. That conflicts with the issue's own test ("a mismatched new password sends nothing"). Two calls (`New password: `, `Repeat the new password: `) let a mismatch cancel with `The passwords do not match`. They also make the mismatch testable with a mocked `read-passwd`, and let both strings be cleared with `clear-string`. The repeat string is cleared right after the comparison. The new password is cleared in the UIA callback, or at once on any early exit (capabilities disabled cannot happen here, because capabilities are read before the prompts). Both `read-passwd` calls are wrapped in `condition-case` for `quit`.

### Order of steps for the legacy commands
- Change password: logged in → OAuth check → capabilities → passwords → logout question → UIA. Capabilities come first, so an SSO-only account is never asked for a password it does not have.
- Deactivate: OAuth check → `yes-or-no-p` → `read-string` of the user ID → erase question → pause sync → UIA. No capabilities check, because the spec defines none.
- Emails `a`/`d`: OAuth check → capabilities → prompts → requests.

Every prompt that follows a network reply runs through `neoment--defer` with an `(eq client neoment--client)` check, as `neoment-uia` does. The prompts that open first (directly from the command) run synchronously.

### Pause sync during deactivation
When the server deactivates the account, it invalidates the account's tokens. If the sync request hits `M_UNKNOWN_TOKEN` before the deactivation reply is processed, `neoment-auth-session-expired` resets the client. `neoment-api-request` then drops the deactivation reply: the user would see `Session expired, please log in again` and never `Account deactivated`. So the command records whether sync was running (`neoment-sync--running`) and calls `neoment-sync-stop t` just before `neoment-uia-request`. On failure or cancel, sync is restarted when it was running and the client is unchanged. Other one-off requests during the short window are not guarded (see Risks).
Alternative: show `Account deactivated` from a hook on session expiry. Rejected as fragile.

### Emails buffer mirrors the sessions buffer
`neoment-account-emails-mode` derives from `special-mode`, with buffer-local `--threepids`, `--load`, `--loading` and `--failed`, and a `neoment-client-reset-hook` function that shows `Not logged in`. Each line carries the `neoment-threepid` property `(MEDIUM . ADDRESS)`. Rendering uses `neoment-ui-replace-text` keyed on that cons, so point stays on the same address. On an OAuth session the load sends nothing and the body is the account page line. The decision is made at load time with `neoment-auth-oauth-session-p`. `o` is always bound. On a non-OAuth session it behaves like `neoment-account-open-page` and explains that the account page is OAuth-only.
The add flow keeps `client_secret`, `sid` and the address in a closure, not in buffer state. A retry calls the same `/3pid/add` step again, which goes through UIA again (Synapse checks UIA before the 3PID session, so a retry asks for the password again).

### HTTP wrappers
`neoment-http.el` gets `neoment-api-account-3pids`, `neoment-api-request-email-token (client-secret email send-attempt cb)` and `neoment-api-delete-3pid (medium address cb)`. Password, `3pid/add` and deactivate go through `neoment-uia-request` with their paths directly. `3pid/delete` is a plain request: the spec gives it no UIA, and Synapse asks for none.

### Menu
`neoment-account-menu` is a `transient-define-prefix` in `neoment-account.el`. Its `o` suffix uses `:if neoment-auth-oauth-session-p`. `neoment.el` binds `("A" "Account" neoment-account-menu)` after `D` and requires `neoment-account`.

## Risks / Trade-offs

- [Another request (for example a read receipt) fails with `M_UNKNOWN_TOKEN` after the server deactivated the account but before its reply is processed] → The window is short and sync, the main source, is paused. If it happens, the session still ends locally with the expiry message, which is safe.
- [Two-step password entry differs from `read-passwd` CONFIRM's re-prompt loop] → The user retypes by running the command again. The behaviour is explicit and testable.
- [OAuth servers whose metadata lacks `org.matrix.profile`] → The bare URI opens, as the sessions buffer already does.
- [A legacy server that disables 3PID changes without advertising `m.3pid_changes`] → The server's error is shown.
- [`read-string` for the user ID adds it to the minibuffer history] → The user ID is not secret. No history variable is passed, so nothing new is introduced.
- [The retry after `M_THREEPID_AUTH_FAILED` asks for the password again] → This is inherent to the server's ordering. It is documented in the README.

## Migration Plan

None. These are new commands, and the refactor is internal. Rolling back means reverting the change.

# Design

## Context

See proposal.md for motivation and specs/ for the required behavior.

Relevant existing code:

- `neoment-api-request` (`neoment-http.el`) sends authenticated requests and hands its callback `(:ok DATA)` or `(:error ERR)`; an HTTP error plist carries `:status`, `:errcode`, `:error` and the decoded body as `:data`. A 401 without `M_UNKNOWN_TOKEN` reaches the callback unchanged, so a UIA 401 (`flows`, `session`, `completed`, optional `errcode`) is readable from `:data`.
- The session kind is known from `neoment-client-refresh`: `(:kind "oauth" :token-endpoint … :client-id … :revocation-endpoint …)` for OAuth, nil for password/SSO (legacy) sessions. The current device id is `neoment-client-device-id` (the login requests send it, and it is saved in `data.json`).
- `neoment-auth-get-oauth-metadata` fetches `/_matrix/client/v1/auth_metadata` but returns nil unless the device-code grant is offered, and keeps no account management fields.
- `neoment-room-directory.el` is the closest list-style buffer: `special-mode` derived mode with `defvar-keymap`, one line per entry with a text property carrying the entry, `neoment-ui-replace-text` to re-render keeping point on the same key, a buffer-local load counter checked with `neoment-ui-load-current-p`, `neoment-rooms-target-window` to open next to the room list, `hl-line-mode`, and `revert-buffer-function`.
- Prompts after an HTTP reply go through `neoment--defer` (as in `neoment-sso--manual`, `neoment-oauth--show-instructions`); browser opening uses `browse-url` guarded by `neoment-auth-remote-session-p` with a message fallback.
- `neoment.el` owns `neoment-menu`, `neoment-subcommands` and `neoment--buffer-modes` (buffers killed by `neoment-quit`).

## Goals / Non-Goals

**Goals:**
- One new buffer that follows the room-directory conventions, everything from point.
- A UIA helper with a caller-agnostic interface, reusable later for password change or deactivation.
- No new persisted state.

**Non-Goals:**
- Session verification, cross-signing, E2EE device keys.
- Password change and a standalone "open account page" command (only the device-management fallback opens it).
- Multi-stage UIA flows beyond chaining supported stages; `m.login.recaptcha`, `m.login.email.identity`, `m.login.terms`, etc.
- Retrying a wrong password in a loop (the user presses `d`/`x` again).

## Decisions

- **New files `neoment-devices.el` and `neoment-uia.el`.** Keeps `neoment-auth.el` focused on login. `neoment-uia` requires only `neoment-client`, `neoment-http`, `neoment-notify` and `neoment-auth` (for `neoment-auth-remote-session-p`). Alternative: put UIA in `neoment-auth.el`; rejected because it is a separate protocol used by authenticated requests, not login.

- **UIA interface.** `(neoment-uia-request METHOD PATH JSON CALLBACK)`: sends `neoment-api-request` with JSON; on a 401 whose `:data` has `flows`, collects the usable flows (stages all in `neoment-uia-stage-functions`, extending `completed`) and their distinct next stages in server order; with one it is used, with several the user picks one with `completing-read` (require-match, labels `Password` / `Single Sign-On`, default the first; `C-g` cancels) from the command loop, then runs that stage's function with `(SESSION CONTINUE CANCEL)`; `CONTINUE` receives the `auth` alist and resends JSON plus `(auth . AUTH)`. A 401 with `errcode` in reply to a request that carried `auth` ends with that error (this is how Synapse reports a wrong password). CALLBACK gets the same `(:ok …)`/`(:error …)` shape as `neoment-api-request`; cancellation yields `(:error (:error "Operation canceled" :canceled t))` so callers can show it as a plain message. Stage functions are an alist `((\"m.login.password\" . neoment-uia--password-stage) (\"m.login.sso\" . neoment-uia--sso-stage))`, so adding a stage later is one entry.

- **Prompts deferred and client-checked.** Each stage runs under `neoment--defer`, and captures `neoment--client`; it does nothing if `(not (eq client neoment--client))` when the prompt returns (logout/quit/re-login in between). `quit` during `read-passwd`/`y-or-n-p` is caught and treated as cancel.

- **Password handling.** `read-passwd` (no history). The string goes into the `auth` alist of one resend only, held in a `let` of the stage closure, and is `clear-string`ed in that resend's callback, i.e. once the final result (success or error) arrived. Clearing earlier (e.g. in a `:send-function` wrapper) was rejected: `neoment-api-request` resends the same args after an `M_UNKNOWN_TOKEN` refresh, which would then send a blanked password. A request dropped because the client was reset never calls back; the password is then not cleared but left to garbage collection with the closure (clearing it from the reset path would need a registry of live passwords, for no real gain). The password never appears in a message; the identifier user is `(neoment-user-id)`.

- **SSO fallback.** URL `<homeserver>/_matrix/client/v3/auth/m.login.sso/fallback/web?session=<url-hexified S>`; `browse-url` unless `neoment-auth-remote-session-p`, with the same "could not open the browser" message pattern as `neoment-sso`. When the URL is only shown, it is also `kill-new`ed and the message says `(copied to the kill ring)`, since the confirmation prompt replaces the echo area. Then `y-or-n-p "Finished authenticating in the browser? "` and resend with `((session . S))`. No local listener: the fallback page posts back to the homeserver itself, and the spec defines completion as the client retrying.

- **Always `POST /delete_devices`, also for one session.** `d` sends `{"devices": [ID]}`. Reasons: one code path and one UIA call for `d` and `x`; and `DELETE` with a JSON body is not guaranteed by `neoment-http-request` (it adds a body only for what it is given, and the url.el/plz backends treat DELETE bodies differently). Alternative: `DELETE /devices/{id}`; rejected for those reasons, with no user-visible difference.

- **OAuth detection and account page.** An OAuth session is `(equal (plist-get (neoment-client-refresh client) :kind) "oauth")`. For `d`/`x` on such a session no `delete_devices` request is sent (MAS-backed servers do not offer UIA for it). A new `neoment-auth-get-account-management (homeserver callback)` GETs `/_matrix/client/v1/auth_metadata` and returns `(:uri URI :actions LIST)` (URI only when `neoment-auth-http-url-p`; actions from `account_management_actions_supported`), nil when there is no such URI, or `(:error MESSAGE)` when the request failed (shown as `Could not reach the server: MESSAGE`). Each use passes a preference list of `(ACTION . WITH-DEVICE-ID)` and the first listed action wins: `d` `org.matrix.device_delete`, `org.matrix.session_end` (with `device_id`); `x` `org.matrix.devices_list`, `org.matrix.sessions_list`; rename `org.matrix.device_view`, `org.matrix.session_view` (with `device_id`), then the list actions. Stable names (Matrix spec "Account management URL actions") come before the unstable MSC4191 ones that older servers list. None listed → bare URI. The URL is built by appending `action=…` (and `device_id=…`, hexified) with `?` or `&` depending on whether the URI already has a query, before any `#fragment`. Not cached: it is fetched once per use, which is rare. Alternative: save the URI in the `refresh` plist at login; rejected because it changes `data.json` and existing sessions would lack it.

- **Legacy session on a server without usable flows.** If UIA fails with "does not support" on a non-OAuth session, the error is shown as is; no account page guess.

- **Rename.** Plain `neoment-api-request 'put` (no UIA per the spec). On error for an OAuth session, show the error then `y-or-n-p "Open the account page? "` and open it with the view actions above.

- **Buffer model.** Buffer-local: `neoment-devices--devices` (list of alists as returned), `neoment-devices--marked` (list of device ids), `neoment-devices--load` (counter), `neoment-devices--loading`, `neoment-devices--failed`. Render function is pure (`neoment-devices-render DEVICES CURRENT-ID MARKED`; times formatted with `format-time-string "%Y-%m-%d %H:%M"` in local time) and returns a string with `neoment-device` text property = device id on each session line, so it is testable without a buffer. Columns: name padded to the widest name (max 30, truncated with `truncate-string-to-width`), device id padded, last seen, IP. Re-render via `neoment-ui-replace-text` keyed on the device id. Marks are pruned to listed ids after each load. Header line: `N sessions — [r] rename [d] log out [m] mark [u] unmark [x] log out marked [g] refresh`; the count is left out while the first load runs and after a failed load. Control characters (and U+0085, U+2028, U+2029) in the display name, device id and IP are replaced with spaces when rendered, so server text cannot break the one-line-per-session layout; the `neoment-device` property keeps the raw id.

- **Client reset.** `neoment-devices--clear-state` on `neoment-client-reset-hook` (as `neoment-profile--clear-state`): when the buffer is open it bumps the load counter (pending replies are dropped), clears devices and marks, and renders `Not logged in`. A reload while not logged in sends nothing and shows the same line. So after logout or an account switch `d`/`x` find no session and can never send the previous account's ids.

- **Buffer and window.** Single buffer `*neoment: sessions*`; `neoment-devices` selects `neoment-rooms-target-window`, switches to the buffer, and always reloads (sessions change outside Emacs; a stale list is worse than a reload). Keys `n`/`p` bound to `next-line`/`previous-line` for parity with other lists; `q` `quit-window`.

- **Menu key `D`.** Free in `neoment-menu`; placed in the Session column right after `L`. Subcommand name `devices`, matching the command name.

## Risks / Trade-offs

- [A homeserver whose UIA for `delete_devices` needs a stage we do not support] → clear error naming the stages; the user can still use another client. Nothing is sent without auth.
- [OAuth servers that still accept UIA, or legacy sessions on a server that migrated to MAS] → OAuth is decided from how *this* session logged in; a legacy session keeps using UIA, and if the server refuses, the error is shown.
- [The SSO fallback confirmation is answered yes before the browser step was done] → the resend gets a 401 with flows again and no `errcode`; the helper treats a 401 whose `completed` did not grow as a failure (`Authentication was not completed`), avoiding a loop.
- [Password string lingering in memory] → `clear-string` when the reply arrives; Emacs may still have copies in the encoded request buffer until GC — accepted, same as the login flow.
- [`last_seen_ts` of the current session lags] → shown as the server reports it; not special-cased.

## Open Questions

- Exact column widths and whether to use relative times (`5m`, `3d` as in the room list) instead of absolute ones; absolute was chosen because it is unambiguous for a security review, and this can be revisited without spec changes beyond the format line.

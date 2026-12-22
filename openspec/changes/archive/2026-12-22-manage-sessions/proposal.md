# Proposal

## Why

Every login creates a session (device) on the account, and old ones pile up: other machines, old Emacs installs, logins the user forgot. Neoment can only log out its own session (`neoment-logout`), so to see which sessions have access to the account, or to remove one, the user must open another client. This is a security task (issue #267).

## What Changes

- New command `neoment-devices` (file `neoment-devices.el`, mode `neoment-devices-mode`, buffer `*neoment: sessions*`) listing the account's sessions from `GET /_matrix/client/v3/devices`, one per line: mark column, display name, device id, last seen time and last seen IP. The current session is labelled `(this session)` and listed first; the others are sorted by last seen, newest first (sessions never seen last).
- Keys, all acting on the session on the line at point:
  - `r` rename (`PUT /devices/{deviceId}` `{"display_name"}`), also allowed on the current session;
  - `d` log out the session after confirmation; on the current session it refuses and points to `neoment-logout`;
  - `m` mark / `u` unmark (both move to the next line), `x` log out every marked session after one confirmation, in one `POST /delete_devices` request; the current session cannot be marked;
  - `g` refresh, `q` quit, `?` help.
- Logging out other sessions needs re-authentication. A new generic User-Interactive Auth helper (`neoment-uia.el`) runs a request, and on a 401 carrying `flows` and `session` completes one stage and repeats the request with `auth`. When several usable flows start with different stages (e.g. password or SSO), the user picks one with `completing-read` (the server's first is the default); with one, it is used without asking:
  - `m.login.password`: reads the password with `read-passwd`, sends it once, and clears it; it is never stored;
  - `m.login.sso`: opens `/_matrix/client/v3/auth/m.login.sso/fallback/web?session=…` in the browser (or, over SSH or when the browser fails, shows the URL and copies it to the kill ring), asks the user in Emacs to confirm when done, then repeats with `{"session"}`;
  - other stages: fails with a message naming the stages offered.
- OAuth sessions (next-gen auth, MSC3861) do not use UIA: `d` and `x` open the account management page from `account_management_uri` of `GET /_matrix/client/v1/auth_metadata`, with the first action the server lists as supported, preferring the stable names of the Matrix spec "Account management URL actions" over the unstable MSC4191 ones: `org.matrix.device_delete` / `org.matrix.session_end` with `device_id` for `d`, `org.matrix.devices_list` / `org.matrix.sessions_list` for `x`, else the bare URI. Listing and renaming still use the client API; when renaming is refused on an OAuth session, the user is offered the account page (`org.matrix.device_view` / `org.matrix.session_view` with `device_id`, then the list actions, then the bare URI). A failed metadata request says the server could not be reached, distinct from a server that names no account page.
- Logging out or switching accounts (`neoment-client-reset-hook`) empties the sessions buffer, so no key can act on another account's device ids.
- `neoment-menu` gets `D` "Sessions" in the Session column, next to "Log out"; `neoment-command` gets the `devices` subcommand; `neoment-quit` kills the sessions buffer.

## Capabilities

### New Capabilities
- `device-management`: the sessions buffer, its rendering and sort order, rename, logging out one or several sessions, the OAuth account page fallback, and how it is reached and killed.
- `interactive-auth`: the generic User-Interactive Auth helper (password and SSO fallback stages, session handling, cancellation, password confidentiality).

### Modified Capabilities
None. `client-configuration`'s *Top-level commands* list is not extended (its requirement is already over the length limit and is kept whole); how `neoment-devices` is reached is owned by `device-management`, as `room-directory` does for its own command.

## Impact

- New `neoment-devices.el` and `neoment-uia.el`; `neoment.el` requires them and gets the menu entry, the subcommand and the mode in `neoment--buffer-modes`.
- `neoment-http.el`: endpoint helpers `neoment-api-devices` and `neoment-api-rename-device`; `delete_devices` is sent through the UIA helper.
- `neoment-auth.el`: a helper that fetches the account management URI and supported actions from `auth_metadata` (the existing `neoment-auth-get-oauth-metadata` returns nil unless the device-code grant is offered, so it is not reused as is).
- `README.md`: command table, a "Sessions" keys section, and the menu.
- Tests: new `test/neoment-devices-test.el` (buffer, keys, UIA flows with a mocked `neoment-http-request`).
- No change to saved files (`data.json` format unchanged), no new dependency.

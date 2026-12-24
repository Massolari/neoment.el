# Proposal

## Why

Changing the password, managing the account's email addresses and deactivating the account still send a Neoment user to another client or to the server's web page. Neoment already has what these tasks need: User-Interactive Auth (`neoment-uia.el`, used by session logout), the server capabilities reader (`neoment-api-capabilities`) and the OAuth account page opening of the sessions buffer. On next-gen auth (OAuth 2.0 / MAS) servers, which do not offer the legacy endpoints, the same commands can open the account management page with the matching action, as `d` and `x` in the sessions buffer already do.

## What Changes

- New autoloaded command `neoment-account-change-password`: checks `m.change_password`, reads the new password twice (hidden), asks whether to log out the other sessions, and sends `POST /_matrix/client/v3/account/password` through UIA. The new password is cleared once the reply arrives. On an OAuth session it opens the account page with `org.matrix.profile` instead.
- New autoloaded command `neoment-account-deactivate`: two confirmations (a `yes-or-no-p` and typing the full user ID), an `erase` question, `POST /_matrix/client/v3/account/deactivate` through UIA, and on success the local session is cleared without `/logout`. On an OAuth session it opens the account page with `org.matrix.account_deactivate` instead.
- New autoloaded command `neoment-account-emails`: a `*neoment: emails*` buffer listing the account's third-party IDs (`GET /account/3pid`), one per line, where `a` adds an email (requestToken, validation link, `/3pid/add` through UIA, retry with the same session on failure), `d` removes the email at point, `g` refreshes and `o` opens the account page. `m.3pid_changes` disabled blocks `a` and `d`. Phone numbers are listed read-only. On an OAuth session `a` and `d` open the account page and the buffer says emails are managed there.
- New autoloaded command `neoment-account-open-page` opening the bare account management page on an OAuth session.
- New transient `neoment-account-menu` (`p`, `e`, `o` on OAuth only, `X`), bound as `A` "Account" in the Session column of `neoment-menu`; new `neoment-command` subcommands `change_password`, `account_emails`, `deactivate_account` and `account_page`; `neoment-quit` kills the emails buffer.
- Refactor: the account page helpers of `neoment-devices.el` (`--oauth-p`, `--browse`, `--account-page-url`, `--open-account-page`) move to `neoment-auth.el` as public functions, with the "no account page" message and the "after opening" hint taken as parameters. The sessions buffer keeps its exact behaviour and messages.
- Refactor: the local session cleanup (stop sync, clear storage, reset the client) becomes one helper in `neoment-auth.el`, used by session expiry, logout and deactivation.
- README: commands table, menu entry and an "Account" section with the emails buffer keys.

## Capabilities

### New Capabilities
- `account-management`: changing the password, listing, adding and removing the account's email addresses, deactivating the account, the OAuth account page fallback of each, and how these commands are reached.

### Modified Capabilities
- `device-management`: the sessions buffer's account page opening is shared with the account commands; a requirement states that its URLs and messages stay as they are.

## Impact

- New file `neoment-account.el`; new test file `test/neoment-account-test.el`.
- `neoment-auth.el`: new public account page helpers and the local session cleanup helper; `neoment-auth-session-expired` and `neoment-logout` use the helper (behaviour unchanged).
- `neoment-devices.el`: uses the moved helpers; `test/neoment-devices-test.el` must keep passing unchanged.
- `neoment.el`: menu, subcommands, `neoment--buffer-modes`, `require` of the new file.
- `neoment-http.el`: thin wrappers for the account endpoints.
- `README.md`.
- Matrix endpoints newly used: `/account/password`, `/account/3pid`, `/account/3pid/email/requestToken`, `/account/3pid/add`, `/account/3pid/delete`, `/account/deactivate`.
- Out of scope: phone number add and validation, identity server bind/unbind and `id_server`, logged-out password reset, registration, display name and avatar, cross-signing reset.

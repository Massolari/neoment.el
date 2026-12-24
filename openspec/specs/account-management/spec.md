# account-management Specification

## Purpose

Lets the user change the password, manage the account's email addresses and deactivate the account from Emacs, with every action working from the keyboard. On servers that use OAuth 2.0 for login, the same commands open the server's account management page instead.

## Requirements

### Requirement: Account commands need a session
`neoment-account-change-password`, `neoment-account-deactivate`, `neoment-account-emails` and `neoment-account-open-page` SHALL show `Not logged in` and send nothing when there is no active session.

#### Scenario: Not logged in
- **WHEN** the user is not logged in and runs `neoment-account-change-password`
- **THEN** `Not logged in` is shown and no request is sent

### Requirement: Change password capability
On a session that did not log in with OAuth, changing the password SHALL first read the server capabilities. When `m.change_password` has `enabled: false`, it SHALL show `The server does not allow changing the password here` and send nothing else. When the capabilities request fails, or `m.change_password` is missing, the change SHALL be allowed and the server left to refuse it.

#### Scenario: Disabled by the server
- **WHEN** `/capabilities` returns `m.change_password` with `enabled: false` and the user runs `neoment-account-change-password`
- **THEN** `The server does not allow changing the password here` is shown, no password is asked and no `/account/password` request is sent

#### Scenario: Capabilities unavailable
- **WHEN** the capabilities request fails with HTTP 500
- **THEN** the new password is asked as usual

### Requirement: New password entry
The new password SHALL be read twice with hidden input (`New password: `, then `Repeat the new password: `). An empty first answer or `C-g` at either prompt SHALL show `Operation canceled`. When the two answers differ it SHALL show `The passwords do not match`. In both cases no request SHALL be sent.

#### Scenario: Mismatch
- **WHEN** the user types `one` then `two`
- **THEN** `The passwords do not match` is shown and no `/account/password` request is sent

#### Scenario: Empty password
- **WHEN** the user answers the first prompt with an empty string
- **THEN** `Operation canceled` is shown and nothing is sent

### Requirement: Change password request
After the password entry the user SHALL be asked `Log out your other sessions? `. The client SHALL send `POST /_matrix/client/v3/account/password` with `{"new_password": P, "logout_devices": B}` through User-Interactive Auth, whose password stage asks for the current password. Success SHALL show `Password changed` and keep the current session. A failure SHALL show `Could not change the password: <error>`; cancelling authentication SHALL show `Operation canceled`.

#### Scenario: Password changed
- **WHEN** the user enters `new-secret` twice, answers yes to `Log out your other sessions? ` and the server accepts the request
- **THEN** the request body has `new_password` `new-secret` and `logout_devices` true, `Password changed` is shown and the user stays logged in

#### Scenario: Keep other sessions
- **WHEN** the user answers no to `Log out your other sessions? `
- **THEN** the request body has `logout_devices` false

#### Scenario: Weak password
- **WHEN** the server answers 400 with errcode `M_WEAK_PASSWORD` and error `Password too short`
- **THEN** `Could not change the password: Password too short` is shown

### Requirement: New password confidentiality
The new password MUST NOT be logged, shown, put in the kill ring or minibuffer history, or kept in a variable that outlives the request. The repeated entry SHALL be cleared as soon as it was compared, and the new password string SHALL be cleared once the reply to the request arrives, when the client is reset before that (the reply is then never handled), or at once when nothing is sent.

#### Scenario: Cleared after the reply
- **WHEN** the password change request got its reply
- **THEN** the string that held the new password no longer contains it

#### Scenario: Cleared on client reset
- **WHEN** the client is reset while the password change request is in flight, or while the current password is still to be asked
- **THEN** the string that held the new password no longer contains it

#### Scenario: Cleared on mismatch
- **WHEN** the two entries differ
- **THEN** both strings are cleared

### Requirement: Deactivation confirmations
On a session that did not log in with OAuth, deactivating SHALL ask a `yes-or-no-p` question stating that the account cannot be reactivated and that its user ID cannot be registered again, then ask the user to type the full user ID. A no, `C-g`, or a typed ID that differs from the user ID (after trimming spaces) SHALL show `Operation canceled` and send nothing.

#### Scenario: Declined
- **WHEN** the user answers no to the first question
- **THEN** the user ID is not asked and no request is sent

#### Scenario: Wrong user ID
- **WHEN** the user confirms and then types `@other:s` while logged in as `@me:s`
- **THEN** `Operation canceled` is shown and no `/account/deactivate` request is sent

### Requirement: Deactivation request
After the confirmations the user SHALL be asked `Erase your messages for future users too? `. The client SHALL send `POST /_matrix/client/v3/account/deactivate` with `{"erase": B}` through User-Interactive Auth. A failure SHALL show `Could not deactivate the account: <error>` and keep the session; cancelling authentication SHALL show `Operation canceled` and keep the session.

#### Scenario: Erase requested
- **WHEN** the user confirms twice and answers yes to the erase question
- **THEN** the request body has `erase` true

#### Scenario: Server error after authentication
- **WHEN** the deactivation request fails with HTTP 500 after the password stage
- **THEN** `Could not deactivate the account: HTTP 500` is shown and the user is still logged in

### Requirement: Failures after the session ended
When the client changed while a password change, deactivation or email removal was in flight (for example because the request was rejected with `M_UNKNOWN_TOKEN` and the session expired), its failure SHALL NOT be shown, so the message of that change stays visible, and deactivation SHALL NOT restart sync.

#### Scenario: Session expired during deactivation
- **WHEN** the deactivation request fails with `M_UNKNOWN_TOKEN` and the session expires
- **THEN** `Session expired, please log in again` stays the last message shown, `Could not deactivate the account` is not shown and sync is not restarted

### Requirement: Local cleanup after deactivation
When the server accepts the deactivation, the client SHALL stop sync, delete the saved session, cache and UI state, reset the client and show `Account deactivated`, without sending `/logout`. Sync SHALL be paused while the deactivation request is in flight, so a rejected token on the sync request cannot end the session first, and SHALL resume when deactivation fails or is cancelled and sync was running before.

#### Scenario: Deactivated
- **WHEN** the server answers 200 to `/account/deactivate`
- **THEN** the user is logged out locally, `data.json` is deleted, `Account deactivated` is shown and no `/logout` request is sent

#### Scenario: Sync resumes after a failure
- **WHEN** sync was running and the deactivation request fails
- **THEN** sync is running again

### Requirement: Email addresses buffer
`neoment-account-emails` SHALL show the buffer `*neoment: emails*` next to the room list and load the account's third-party IDs with `GET /_matrix/client/v3/account/3pid`. It SHALL show `Loading…` while loading, `No email addresses` when the list is empty and `Could not load email addresses: <error>; press g to try again` on failure. Each time the command runs the buffer SHALL be shown and reloaded.

#### Scenario: Open the buffer
- **WHEN** the user is logged in and runs `neoment-account-emails`
- **THEN** `*neoment: emails*` is shown and `GET /_matrix/client/v3/account/3pid` is sent

#### Scenario: Load failure
- **WHEN** the list request fails with HTTP 500
- **THEN** the buffer shows `Could not load email addresses: HTTP 500; press g to try again`

### Requirement: Email address lines
Each third-party ID SHALL have one line showing its kind (`Email` for `email`, `Phone` for `msisdn`) and its address, phone lines also reading `(cannot be changed here)`. Control characters in server text SHALL be shown as spaces. Each line SHALL carry its medium and address so every key acts on the line at point.

#### Scenario: Lines
- **WHEN** the server lists the email `me@example.org` and the phone number `15551234567`
- **THEN** one line shows `Email` and `me@example.org`, another shows `Phone`, `15551234567` and `(cannot be changed here)`

### Requirement: Email address input
`a` SHALL read `Email address to add: `. An empty answer or `C-g` SHALL show `Operation canceled`; text without `@` SHALL show `Not an email address: <text>`. Neither SHALL send a request.

#### Scenario: Invalid address
- **WHEN** the user presses `a` and enters `nobody`
- **THEN** `Not an email address: nobody` is shown and no token request is sent

### Requirement: Add an email address
After reading the address, `a` SHALL send `POST /_matrix/client/v3/account/3pid/email/requestToken` with a new random `client_secret`, the address and `send_attempt` 1, then ask `Click the link sent to <address>, then confirm here.  Finished validating the email? `. On yes it SHALL send `POST /_matrix/client/v3/account/3pid/add` with the same `client_secret` and the returned `sid` through User-Interactive Auth, show `Email <address> added` and reload.

#### Scenario: Email added
- **WHEN** the user presses `a`, enters `new@example.org`, the token request returns `sid` `S1` and the user answers yes
- **THEN** the question asked is `Click the link sent to new@example.org, then confirm here.  Finished validating the email? `, `/3pid/add` is sent with `sid` `S1` and the `client_secret` of the token request, `Email new@example.org added` is shown and the list reloads

#### Scenario: Token request refused
- **WHEN** the token request fails with errcode `M_THREEPID_IN_USE` and error `Email in use`
- **THEN** `Could not send the validation email: Email in use` is shown and `/3pid/add` is not sent

#### Scenario: Not confirmed
- **WHEN** the user answers no to `Click the link sent to <address>, then confirm here.  Finished validating the email? `
- **THEN** `Operation canceled` is shown and `/3pid/add` is not sent

### Requirement: Retry adding an email address
When `/3pid/add` fails (for example with `M_THREEPID_AUTH_FAILED` because the link was not clicked yet), the client SHALL ask `Could not add <address>: <error>.  Try again? `, so the failure stays visible while the question is asked. On yes it SHALL send `/3pid/add` again with the same `client_secret` and `sid`; on no it SHALL stop. Cancelling authentication SHALL show `Operation canceled` without asking.

#### Scenario: Link not clicked yet
- **WHEN** `/3pid/add` for `new@example.org` fails with `M_THREEPID_AUTH_FAILED` and error `Not validated`, and the user answers yes to `Could not add new@example.org: Not validated.  Try again? `
- **THEN** a second `/3pid/add` request is sent with the same `client_secret` and `sid`

### Requirement: Remove an email address
`d` SHALL ask `Remove the email <address>? ` for the email on the current line and, on yes, send `POST /_matrix/client/v3/account/3pid/delete` with `{"medium": "email", "address": A}`, then show `Email <address> removed` and reload. A failure SHALL show `Could not remove <address>: <error>`. No line SHALL show `No email address on this line`; a phone line SHALL show `Phone numbers cannot be changed here`; neither sends a request.

#### Scenario: Remove
- **WHEN** point is on `old@example.org` and the user presses `d` and answers yes
- **THEN** `/3pid/delete` is sent with medium `email` and address `old@example.org`, and the list reloads

#### Scenario: Declined
- **WHEN** the user answers no
- **THEN** `Operation canceled` is shown and nothing is sent

#### Scenario: Phone line
- **WHEN** point is on a phone line and the user presses `d`
- **THEN** `Phone numbers cannot be changed here` is shown and nothing is sent

### Requirement: Email changes capability
Before `a` or `d` sends anything on a session that did not log in with OAuth, the client SHALL read the server capabilities. When `m.3pid_changes` has `enabled: false` it SHALL show `The server does not allow changing email addresses here` and send nothing else. A failed capabilities request or a missing `m.3pid_changes` SHALL allow the change.

#### Scenario: Disabled
- **WHEN** `m.3pid_changes` is `enabled: false` and the user presses `a`
- **THEN** the message is shown, no address is asked and no token request is sent

### Requirement: Email addresses buffer keys and lifecycle
The buffer SHALL bind `a`, `d`, `o` (account page), `g` (refresh), `q` (quit window), `n`/`p` (next/previous line) and `?` (key help) in a keymap derived from `special-mode`, and show the keys in its header line. Refreshing SHALL keep point on the same address. Replies arriving after the buffer was killed, after a newer load, or after logout SHALL have no effect; after a client reset the buffer SHALL show `Not logged in`.

#### Scenario: Logout with the buffer open
- **WHEN** the list is shown, the client is reset and then the earlier load's reply arrives
- **THEN** the buffer shows `Not logged in` and the reply is ignored

#### Scenario: Stale load
- **WHEN** the user presses `g` twice and the first reply arrives after the second
- **THEN** the buffer shows the second reply

### Requirement: Account page fallback on OAuth sessions
On a session that logged in with OAuth, the account commands SHALL send none of the legacy account requests. They SHALL open `account_management_uri` of `GET /_matrix/client/v1/auth_metadata` with `action=org.matrix.profile` (change password, emails `a`, `d` and `o`) or `action=org.matrix.account_deactivate` (deactivate) when the metadata lists that action, else the bare URI. Deactivation SHALL open the page without asking the confirmations.

#### Scenario: Change password on OAuth
- **WHEN** the session is an OAuth session whose metadata lists `org.matrix.profile` and the user runs `neoment-account-change-password`
- **THEN** the browser opens `account_management_uri` with `action=org.matrix.profile`, no password is asked and no `/capabilities` or `/account/password` request is sent

#### Scenario: Deactivate on OAuth
- **WHEN** the metadata lists `org.matrix.account_deactivate` and the user runs `neoment-account-deactivate`
- **THEN** the browser opens `account_management_uri` with `action=org.matrix.account_deactivate` and no `/account/deactivate` request is sent

#### Scenario: Action not listed
- **WHEN** the metadata lists no actions and the user runs `neoment-account-change-password`
- **THEN** the browser opens the bare `account_management_uri`

#### Scenario: Emails buffer on OAuth
- **WHEN** an OAuth session runs `neoment-account-emails`
- **THEN** the buffer reads `Email addresses are managed on the account page; press o to open it`, no `/account/3pid` request is sent, and `a`, `d` and `o` open the account page with `action=org.matrix.profile`

### Requirement: Account page messages
Opening the account page SHALL show `<What> on the page that opened`, What being `Change your password`, `Deactivate your account`, `Manage your email addresses` (followed by `, then press g to refresh` in the emails buffer) or `Manage your account`. Over SSH, or when the browser cannot be opened, the URL SHALL be shown instead.

#### Scenario: Remote session
- **WHEN** Emacs runs over SSH and an OAuth session runs `neoment-account-deactivate`
- **THEN** no browser is started and the message shows the account page URL

#### Scenario: Browser opened
- **WHEN** an OAuth session runs `neoment-account-change-password` and the browser opens
- **THEN** `Change your password on the page that opened` is shown

### Requirement: Account page unavailable
A failed metadata request SHALL show `Could not reach the server: <error>`, and metadata without an http(s) `account_management_uri` SHALL show `The server did not say where to manage your account`. No browser SHALL be started.

#### Scenario: No account page
- **WHEN** the metadata has no `account_management_uri`
- **THEN** `The server did not say where to manage your account` is shown

#### Scenario: Server unreachable
- **WHEN** the metadata request fails with a network error
- **THEN** `Could not reach the server: <error>` is shown and no browser is started

### Requirement: Open the account page
`neoment-account-open-page` SHALL open the bare `account_management_uri` on an OAuth session. On another session it SHALL show `The account page is only used by accounts that log in with OAuth` and send nothing.

#### Scenario: Not OAuth
- **WHEN** a password session runs `neoment-account-open-page`
- **THEN** the message is shown and no metadata request is sent

### Requirement: Account commands reachable
The account commands SHALL be autoloaded. `neoment-account-menu` SHALL offer `p` Change password, `e` Email addresses, `o` Account page (shown only on an OAuth session) and `X` Deactivate account, and SHALL be bound to `A`, labelled `Account`, in the Session column of `neoment-menu`, next to `Sessions`. `neoment-command` SHALL offer `change_password`, `account_emails`, `deactivate_account` and `account_page`. `neoment-quit` SHALL kill the emails buffer.

#### Scenario: Menu
- **WHEN** the user opens `neoment-menu`, presses `A`, then `p`
- **THEN** `neoment-account-change-password` runs

#### Scenario: Subcommand
- **WHEN** the user runs `neoment-command` and picks `account_emails`
- **THEN** `neoment-account-emails` runs

#### Scenario: Account page hidden
- **WHEN** a password session opens `neoment-account-menu`
- **THEN** `o` is not offered

#### Scenario: Quit
- **WHEN** the emails buffer is open and the user runs `neoment-quit`
- **THEN** the emails buffer is killed

# Spec Delta

## MODIFIED Requirements

### Requirement: Password login
Password login SHALL prompt `Username: ` (only if no Matrix ID was entered) and `Password: ` with hidden input. An empty answer to either SHALL cancel with `Login cancelled`. It SHALL `POST /_matrix/client/v3/login` with type `m.login.password`, identifier `m.id.user`, `refresh_token: true` and the `device_id`. It SHALL store the access token, refresh token, `expires_at` and `user_id`, and switch to `well_known.m.homeserver.base_url` if the response includes one.

#### Scenario: Successful password login
- **WHEN** the server returns `access_token`, `refresh_token`, `expires_in_ms` and `user_id`
- **THEN** `expires_at` = now + `expires_in_ms`/1000 and the login completes

#### Scenario: Name of the session
- **WHEN** a password or SSO login is sent
- **THEN** its body has `initial_device_display_name` `Neoment (Emacs)`

### Requirement: Device id from the server
After a login by any method, the client SHALL use and save the `device_id` the server returned, in the login response or, for OAuth, in the `whoami` response. When the server returns none or an empty one, the client SHALL keep the id it asked for.

#### Scenario: Server picks another id
- **WHEN** a password login asked for `EMACSAB12CD34EF` and the server answers with `device_id` `XYZ`
- **THEN** `data.json` holds `XYZ` and the sessions buffer marks `XYZ` as this session

#### Scenario: No device id in the answer
- **WHEN** the `whoami` response of an OAuth login has no `device_id`
- **THEN** the requested device id is kept

## ADDED Requirements

### Requirement: New device id for a new session
A login SHALL ask for a new random device id of at least 10 letters and digits when Emacs has no earlier session, and after a session that was logged out, deactivated or no longer exists on the server. After a session that may still exist, such as a soft logout, a login in the same Emacs SHALL ask for the same id, so that its encryption keys stay in use.

#### Scenario: Two logins
- **WHEN** the user logs in, logs out and logs in again
- **THEN** the two logins ask for different device ids, and neither is `emacs-matrix-client`

#### Scenario: Soft logout
- **WHEN** the session expires with `soft_logout: true`, no refresh is possible, and the user logs in again without restarting Emacs
- **THEN** the login asks for the same device id

#### Scenario: Session removed while another Emacs uses its keys
- **WHEN** the server reports that the session no longer exists, and its keys are kept because another Emacs uses them
- **THEN** the next login asks for a new device id

### Requirement: Device id of a saved session that is too old
When a saved session was too old to be restored, a login SHALL ask for its device id when the homeserver is the same and the entered Matrix ID or username is that of the saved session. When a different user was entered, it SHALL ask for another id. When no user is entered before the login, an Emacs without an earlier session SHALL ask for a new id.

#### Scenario: Saved session too old
- **WHEN** Emacs starts with a saved session of `@me:s` that is older than 7 days and has no refresh token, and the user logs in as `me` on the same homeserver
- **THEN** the login asks for the saved device id

#### Scenario: Saved session of another user
- **WHEN** the user logs in as `other`, or on another homeserver, after such a session was refused
- **THEN** the login does not ask for the saved device id

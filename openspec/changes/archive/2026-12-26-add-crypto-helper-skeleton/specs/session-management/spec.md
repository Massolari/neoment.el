# Spec Delta

## ADDED Requirements

### Requirement: Encryption keys deleted with the session
After a successful logout or account deactivation, or when the server reports that the session no longer exists, the client SHALL stop the encryption helper and then delete the whole key store of that user and device. If the deletion fails, an error SHALL name the directory and the session SHALL still end.

#### Scenario: Logout
- **WHEN** the user logs out and the server accepts it
- **THEN** no helper runs and the key store directory is gone, with SQLite's side files

#### Scenario: Refused logout
- **WHEN** the logout request fails
- **THEN** the helper keeps running and the key store is kept

#### Scenario: Helper uninstalled
- **WHEN** a key store exists, the helper program is no longer found, and the user logs out
- **THEN** the key store is deleted

#### Scenario: Another account's keys
- **WHEN** `@a:s` logs out and a key store of `@b:s` exists
- **THEN** the key store of `@b:s` is kept

#### Scenario: Removed session with a refresh token
- **WHEN** a request and then the token refresh fail with `M_UNKNOWN_TOKEN` without `soft_logout`
- **THEN** the session expires and the key store is deleted

### Requirement: Session that no longer exists
The client SHALL take `M_UNKNOWN_TOKEN` without `soft_logout: true`, or `invalid_grant` for an OAuth refresh, as the server's report that the session no longer exists. When there is a refresh token, only the answer to a refresh SHALL count.

#### Scenario: Access token refused
- **WHEN** a request of a session with a refresh token fails with `M_UNKNOWN_TOKEN` without `soft_logout`
- **THEN** the encryption keys are not deleted before a refresh was answered

### Requirement: Encryption keys kept otherwise
The key store SHALL be kept, and used again by the next session of the same user and device, after `neoment-quit`, an Emacs exit, a restart, a soft logout, and a session that ended for any other reason, such as an unclear refresh failure or a new access token that is refused as well. When the session expires while another Emacs uses the key store, it SHALL be kept too, but a logout SHALL delete it. A token refresh SHALL NOT disturb the running helper.

#### Scenario: Soft logout
- **WHEN** the session expires with `soft_logout: true` and no refresh is possible, and the user logs in again with the same device id
- **THEN** the same device keys are used

#### Scenario: Refused by a proxy
- **WHEN** a token refresh fails with a 403 that has no Matrix error code
- **THEN** the session expires and the key store is kept

#### Scenario: Keys used by another Emacs
- **WHEN** the helper could not open the key store because another Emacs uses it, and the session expires
- **THEN** the key store is kept

#### Scenario: Token refreshed
- **WHEN** the access token is refreshed while the helper runs
- **THEN** the same helper keeps running

### Requirement: Quit stops the encryption helper
`neoment-quit` SHALL stop the encryption helper and cancel a scheduled restart, so no helper process remains after it returns, and SHALL keep the key store. When Emacs exits in any way, the helper SHALL end too, and it SHALL NOT make Emacs ask for confirmation.

#### Scenario: Quit
- **WHEN** a helper runs and the user runs `neoment-quit`
- **THEN** no helper process is live, no message about a crash is shown, and the key store is kept

#### Scenario: Helper that does not answer
- **WHEN** the helper does not exit when asked and the user runs `neoment-quit`
- **THEN** it is killed after at most 2 seconds

#### Scenario: Emacs killed
- **WHEN** Emacs dies without running its exit hooks
- **THEN** the helper ends by itself

### Requirement: Saved files stay deleted
When a session ends, an answer to an earlier request SHALL NOT save it again, also when it arrives while the client waits for the encryption helper to exit.

#### Scenario: Refresh answered during logout
- **WHEN** the user logs out, and a token refresh is answered while the encryption helper is exiting
- **THEN** `data.json` does not exist afterwards

## MODIFIED Requirements

### Requirement: Handling M_UNKNOWN_TOKEN
On `401 M_UNKNOWN_TOKEN`, the client SHALL resend once if the token changed since the request was sent. With a refresh token, it SHALL refresh and resend once, whatever `soft_logout` says, since some servers do not set it for an expired token. When the refused token came from a refresh less than 60 seconds ago, it SHALL NOT refresh again and the session SHALL be treated as expired. Without a refresh token the session SHALL be treated as expired.

#### Scenario: Soft logout
- **WHEN** a request fails with `M_UNKNOWN_TOKEN` and `soft_logout: true`
- **THEN** the client refreshes and retries that request exactly once

#### Scenario: Expired token without soft logout
- **WHEN** a request fails with `M_UNKNOWN_TOKEN` without `soft_logout` and the refresh succeeds
- **THEN** the request is resent with the new token and the session and its encryption keys are kept

#### Scenario: New token refused as well
- **WHEN** the refresh succeeds and requests with the new token fail with `M_UNKNOWN_TOKEN` too
- **THEN** no second refresh is sent, the session expires and the encryption keys are kept

### Requirement: Refresh failure handling
On a permanent refresh failure (4xx other than 408/429), the client SHALL re-read `data.json` and adopt a different refresh token stored there for the same homeserver, user and device. If there is none, the session expires. Transient failures (network, 5xx, 408, 429) MUST NOT end the session.

#### Scenario: Token rotated by another instance
- **WHEN** refresh returns 400 and `data.json` holds a different refresh token for the same user, homeserver and device
- **THEN** that token is adopted and the session continues

#### Scenario: Tokens of another device
- **WHEN** refresh returns 400 and `data.json` holds tokens of the same user with another `device_id`
- **THEN** they are not adopted and the session expires

#### Scenario: Transient refresh failure
- **WHEN** refresh fails with 503
- **THEN** the session stays active and the next request tries to refresh again

### Requirement: Session expiry
When the session expires, the client SHALL stop sync, delete the saved session, reset the client and show `Session expired, please log in again` exactly once, even when many requests fail at the same moment.

#### Scenario: Many failures at once
- **WHEN** five in-flight requests of a session without a refresh token all fail with a non-soft `M_UNKNOWN_TOKEN`
- **THEN** the expiry message is shown once

### Requirement: Cached encrypted message
The cached message SHALL record under `is_undecryptable` whether it is an encrypted message's placeholder, and loading it SHALL restore that, with the placeholder text that applies at that moment. A cache without the key SHALL load the message as a normal one and SHALL NOT signal an error.

#### Scenario: Placeholder survives a restart
- **WHEN** a room whose last message is encrypted is saved and the session is restored
- **THEN** the restored message is still a placeholder

#### Scenario: Older cache
- **WHEN** a cached message has no `is_undecryptable` key
- **THEN** it loads as a normal message

#### Scenario: Helper installed since then
- **WHEN** a placeholder was saved without the helper installed and is loaded after installing it
- **THEN** its text no longer says that encryption support is not installed

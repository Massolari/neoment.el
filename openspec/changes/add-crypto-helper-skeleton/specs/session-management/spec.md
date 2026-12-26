# Spec Delta

## ADDED Requirements

### Requirement: Encryption keys deleted with the session
After a successful logout or account deactivation, or when the server reports that the session no longer exists (`M_UNKNOWN_TOKEN` without `soft_logout: true`, or `invalid_grant` for an OAuth refresh), the client SHALL stop the encryption helper and then delete the whole key store of that user and device. If the deletion fails, an error SHALL name the directory and the session SHALL still end.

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

### Requirement: Encryption keys kept otherwise
The key store SHALL be kept, and used again by the next session of the same user and device, after `neoment-quit`, an Emacs exit, a restart, a soft logout, and a session that ended for any other reason, such as an unclear refresh failure. A token refresh SHALL NOT disturb the running helper.

#### Scenario: Soft logout
- **WHEN** the session expires with `soft_logout: true` and no refresh is possible, and the user logs in again with the same device id
- **THEN** the same device keys are used

#### Scenario: Refused by a proxy
- **WHEN** a token refresh fails with a 403 that has no Matrix error code
- **THEN** the session expires and the key store is kept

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

## MODIFIED Requirements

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

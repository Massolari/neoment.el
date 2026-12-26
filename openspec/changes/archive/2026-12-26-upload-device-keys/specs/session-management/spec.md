# Spec Delta

## MODIFIED Requirements

### Requirement: Session files
The client SHALL save credentials in `<user-emacs-directory>/neoment/data.json` (`user_id`, `homeserver`, `device_id`, `access_token`, `refresh_token`, `expires_at`, `refresh`, `last_save`), with the file mode given in "Private data files". It SHALL also save `ui_state.json` and `oauth_clients.json` there, and `cache.json` plus `media/` in a cache directory. A saved session without a `device_id` SHALL be restored with the id `emacs-matrix-client`.

#### Scenario: Credentials file permissions
- **WHEN** the session is saved
- **THEN** `data.json` exists with the mode given in "Private data files"

#### Scenario: Session of an earlier version
- **WHEN** a saved session has the `device_id` `emacs-matrix-client`
- **THEN** it is restored with that id and stays logged in

### Requirement: Save cadence
The session SHALL be saved on login, after every 10th successful sync, and after every token refresh, when `neoment-save-session` is non-nil. The save after a sync SHALL happen when the next sync request may be sent, so after the wait for the encryption helper.

#### Scenario: Saving disabled
- **WHEN** `neoment-save-session` is nil and login succeeds
- **THEN** `data.json` and `cache.json` are not written (`oauth_clients.json` may still be written)

#### Scenario: Tenth sync with a helper
- **WHEN** the tenth sync response is processed and the helper then stores its crypto sections
- **THEN** the session is saved once, after that, with the token of the tenth response

## ADDED Requirements

### Requirement: Saved sync token and encryption
While the encryption helper has not stored the crypto sections of a response, the `sync_token` written to `cache.json` SHALL be the one that response was requested with, or null for the first sync. The crypto sections themselves SHALL NOT be saved.

#### Scenario: Token refresh before the answer
- **WHEN** a response to `since=s1` with `next_batch` `s2` is processed, and the session is saved for a token refresh before the helper answered
- **THEN** `cache.json` has the token `s1`

#### Scenario: Emacs dies before the answer
- **WHEN** Emacs is killed after that save and started again
- **THEN** the first sync uses `since=s1`, so the server sends the to-device events of `s2` again

#### Scenario: Encryption turned off
- **WHEN** the helper is given up while sections wait, and the session is then saved
- **THEN** `cache.json` has the newest token

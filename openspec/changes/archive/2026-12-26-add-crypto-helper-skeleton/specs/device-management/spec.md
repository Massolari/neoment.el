# Spec Delta

## ADDED Requirements

### Requirement: Encryption keys when sessions are removed
Logging out other sessions from the sessions buffer SHALL NOT touch this session's encryption keys. When this session is removed somewhere else, such as in another client or on the account page, its keys SHALL be deleted once the server rejects the session, as in "Encryption keys deleted with the session".

#### Scenario: Other session logged out
- **WHEN** the user logs out the session `ABC` with `d` and it is not the current one
- **THEN** the encryption helper keeps running and the key store is kept

#### Scenario: Removed from another client
- **WHEN** this session is removed in another client, and the next request, and the token refresh if there is a refresh token, answer `M_UNKNOWN_TOKEN` without `soft_logout`
- **THEN** the session expires, the helper is stopped and its key store is deleted

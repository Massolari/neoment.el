# Spec Delta

## ADDED Requirements

### Requirement: Device id from the server
After a login by any method, the client SHALL use and save the `device_id` the server returned, in the login response or, for OAuth, in the `whoami` response. When the server returns none or an empty one, the client SHALL keep the id it asked for.

#### Scenario: Server picks another id
- **WHEN** a password login asked for `emacs-matrix-client` and the server answers with `device_id` `XYZ`
- **THEN** `data.json` holds `XYZ` and the sessions buffer marks `XYZ` as this session

#### Scenario: No device id in the answer
- **WHEN** the `whoami` response of an OAuth login has no `device_id`
- **THEN** the requested device id is kept

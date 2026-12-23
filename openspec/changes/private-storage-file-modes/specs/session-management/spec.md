# Spec Delta

## ADDED Requirements

### Requirement: Private data directories
The client SHALL create the data directory `<user-emacs-directory>/neoment/`, its `cache/` directory and the media directory `cache/media/` with mode 0700. When Neoment writes a file into one of them or uses the media directory, and that directory or a data directory above it has another mode, the client SHALL set it to 0700. The client SHALL NOT change the mode of `<user-emacs-directory>` itself.

#### Scenario: Fresh save
- **WHEN** the session is saved and no `neoment/` directory exists
- **THEN** `neoment/` and `neoment/cache/` exist with mode 0700

#### Scenario: Directories from an older version
- **WHEN** `neoment/` and `neoment/cache/` exist with mode 0755 and the session is saved
- **THEN** both have mode 0700

#### Scenario: Media directory
- **WHEN** the media directory is used and does not exist yet
- **THEN** `neoment/cache/media/` exists with mode 0700, and `neoment/` and `neoment/cache/` have mode 0700

#### Scenario: Emacs directory left alone
- **WHEN** `<user-emacs-directory>` has mode 0755 and the session is saved
- **THEN** `<user-emacs-directory>` still has mode 0755

### Requirement: Private data files
Every file the client writes in its data directories, `data.json`, `cache.json`, `ui_state.json` and `oauth_clients.json`, SHALL have mode 0600 after the write, including a file that existed with another mode. When the file system rejects a mode change (for example on Windows), the client SHALL still write the file and SHALL NOT signal an error.

#### Scenario: Session and cache files
- **WHEN** the session is saved
- **THEN** `data.json` and `cache.json` have mode 0600

#### Scenario: UI state and OAuth client files
- **WHEN** the fold state of the room list is saved and an OAuth client id is saved
- **THEN** `ui_state.json` and `oauth_clients.json` have mode 0600

#### Scenario: Cache from an older version
- **WHEN** `cache.json` exists with mode 0644 and the session is saved
- **THEN** `cache.json` has mode 0600

#### Scenario: Mode change rejected
- **WHEN** the file system signals an error when the mode of `cache.json` is changed and the session is saved
- **THEN** `cache.json` holds the new cache and no error is signalled

## MODIFIED Requirements

### Requirement: Session files
The client SHALL save credentials in `<user-emacs-directory>/neoment/data.json` (`user_id`, `homeserver`, `device_id`, `access_token`, `refresh_token`, `expires_at`, `refresh`, `last_save`), with the file mode given in "Private data files". It SHALL also save `ui_state.json` and `oauth_clients.json` there, and `cache.json` plus `media/` in a cache directory. The default `device_id` SHALL be an Emacs-specific constant (e.g. `emacs-matrix-client`).

#### Scenario: Credentials file permissions
- **WHEN** the session is saved
- **THEN** `data.json` exists with the mode given in "Private data files"

# Spec Delta

## MODIFIED Requirements

### Requirement: Top-level commands
The package SHALL provide autoloaded interactive commands:
- `neoment`
- `neoment-join`, `neoment-knock`, `neoment-logout`
- `neoment-pick-room`, `neoment-pick-open-room`
- `neoment-sync-start`, `neoment-sync-stop`
- `neoment-reload-config`, `neoment-clear-cache`
- `neoment-toggle-rooms-list`
- `neoment-notification-settings` (global notification settings)
- `neoment-profile` (the logged-in user's profile)
- the dispatcher `neoment-command`, which offers these as subcommands with completion

#### Scenario: Dispatcher
- **WHEN** the user runs `neoment-command` and picks `logout`
- **THEN** the logout flow starts

#### Scenario: Knock is autoloaded
- **WHEN** Neoment is installed but not loaded and the user runs `M-x neoment-knock`
- **THEN** the knock command runs

#### Scenario: Profile is autoloaded
- **WHEN** Neoment is installed but not loaded and the user runs `M-x neoment-profile`
- **THEN** the profile command runs

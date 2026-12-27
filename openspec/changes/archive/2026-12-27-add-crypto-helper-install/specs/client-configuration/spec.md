# Spec Delta

## MODIFIED Requirements

### Requirement: Encryption helper option
The option `neoment-crypto-program` SHALL name the encryption helper, as a program looked up in `exec-path` or as an absolute file name. With its default, `neoment-crypto`, the helper that `neoment-crypto-install` installed SHALL be used when there is one, else the one in `exec-path`. With nil the client SHALL behave as when the helper is not installed. A change SHALL apply the next time a helper is started.

#### Scenario: Default
- **WHEN** `neoment-crypto` is in a directory of `exec-path`, none was installed by Neoment, and the option has its default value
- **THEN** that program is started

#### Scenario: Installed by Neoment
- **WHEN** the option has its default value, an older `neoment-crypto` is in `exec-path`, and Neoment installed one
- **THEN** the one Neoment installed is started, also after a restart of Emacs

#### Scenario: Installed one deleted
- **WHEN** the user deletes the program that Neoment installed
- **THEN** the one in `exec-path` is used again

#### Scenario: File name
- **WHEN** the option is the absolute name of an executable file outside `exec-path`
- **THEN** that file is started

#### Scenario: Customized with an installed helper
- **WHEN** Neoment installed a helper and the option names another program
- **THEN** the program the option names is started

#### Scenario: Disabled
- **WHEN** the helper is installed and the option is nil
- **THEN** no helper starts, no error is shown and placeholders say that encryption support is not installed

# Spec Delta

## ADDED Requirements

### Requirement: Encryption helper option
The option `neoment-crypto-program` SHALL name the encryption helper, as a program looked up in `exec-path` or as an absolute file name. With nil the client SHALL behave as when the helper is not installed. Its default SHALL be `neoment-crypto`. A change SHALL apply the next time a helper is started.

#### Scenario: Default
- **WHEN** `neoment-crypto` is in a directory of `exec-path` and the option has its default value
- **THEN** that program is started

#### Scenario: File name
- **WHEN** the option is the absolute name of an executable file outside `exec-path`
- **THEN** that file is started

#### Scenario: Disabled
- **WHEN** the helper is installed and the option is nil
- **THEN** no helper starts, no error is shown and placeholders say that encryption support is not installed

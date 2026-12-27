# Spec Delta

## MODIFIED Requirements

### Requirement: Encrypted attachments without a helper
When an encrypted file is not stored yet and the helper is not ready, it SHALL NOT be downloaded, and the reason SHALL be the one an encrypted message would show then: that encryption support is not installed, with the hint to the install command where a message has it, `Unable to decrypt yet: encryption is starting` or `Unable to decrypt: encryption is off`.

#### Scenario: Encryption is off
- **WHEN** encryption was turned off after a message was decrypted, and the user presses `o` on its attachment
- **THEN** `Error fetching attachment: Unable to decrypt: encryption is off` is shown and no request is made

#### Scenario: Helper removed
- **WHEN** the helper was deleted after a message was decrypted, sync was started again, the option has its default value, and the user presses `o` on its attachment
- **THEN** `Error fetching attachment: Unable to decrypt: encryption support is not installed (M-x neoment-crypto-install)` is shown and no request is made

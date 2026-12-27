# Spec Delta

## ADDED Requirements

### Requirement: Links of encrypted messages
A link in a message from an encrypted event, or in an encrypted edit of a message, SHALL be treated as a link in a room known to be encrypted, whatever is known of the room's encryption.

#### Scenario: Room believed to be unencrypted
- **WHEN** `neoment-url-previews` is t, `neoment-url-previews-in-encrypted-rooms` is nil, and a decrypted message with a link is shown in a room known to be unencrypted
- **THEN** no preview is requested for it, and `b` on the link says `URL previews are disabled in encrypted rooms`

# Spec Delta

## MODIFIED Requirements

### Requirement: Protocol version check
The first request SHALL be `hello`, and the helper SHALL answer it with its protocol version and refuse any earlier command. When the version is not the one the client needs, the client SHALL stop the helper, not start it again by itself, and show `The encryption helper speaks protocol <theirs>, but Neoment needs <ours>`.

#### Scenario: Different version
- **WHEN** the helper answers `hello` with protocol 3 and the client needs 4
- **THEN** the message names 3 and 4, the helper is stopped, no passphrase is sent to it, and Neoment works without encryption

#### Scenario: Command before hello
- **WHEN** the helper receives `init` before `hello`
- **THEN** it replies with the error code `hello_required`

### Requirement: Decrypted content stays in memory
Decrypted text SHALL NOT be written to a file by Neoment, except the attachments and thumbnails it stores in the media directory (see media-attachments "Encrypted attachments are decrypted") and saves for the user. It SHALL NOT appear in `*Messages*`. An error raised while an event of an encrypted room, or a decrypted event, is processed SHALL be shown with its kind only, without the data of the error.

#### Scenario: Saved session
- **WHEN** the last message of an unopened room was decrypted to `secret` and the session is saved
- **THEN** no file of Neoment holds `secret`

#### Scenario: Error in a decrypted event
- **WHEN** a decrypted event with the text `secret` raises an error while it is applied
- **THEN** a message names the kind of error, and `*Messages*` does not hold `secret`

#### Scenario: Error in a waiting event
- **WHEN** a decrypted edit waits for its target, a history page brings the target, and applying the edit raises an error that quotes it
- **THEN** the report of the skipped event names the room and the kind of error only

#### Scenario: Attachment
- **WHEN** the last message of an unopened room is an encrypted image `cat.png` whose file was opened, and the session is saved
- **THEN** the decrypted image is in the media directory with mode 0600, and `cache.json` holds neither `cat.png` nor the key of the file

## ADDED Requirements

### Requirement: Decrypt attachment command
The helper SHALL answer `decrypt_attachment`, given the `file` object of an event, the path of its ciphertext and the path of a file to create, by writing the decrypted file. It SHALL read and write in pieces, SHALL NOT overwrite an existing file, and SHALL answer with success only when the SHA-256 hash of the ciphertext is the one of the `file` object. It SHALL leave the ciphertext as it is. The command SHALL work without an open key store.

#### Scenario: Round trip
- **WHEN** a file of 1 MB is encrypted as the Matrix specification says and given to the helper with its `file` object
- **THEN** the created file has the original bytes

#### Scenario: Empty file
- **WHEN** the encrypted file is empty and its hash is right
- **THEN** an empty file is created

#### Scenario: File exists
- **WHEN** there is already a file at the path to create
- **THEN** the answer is an error and that file is unchanged

### Requirement: Failed attachment decryption
When an attachment is not decrypted, the helper SHALL remove the file it created and answer with an error code: `wrong_hash` when the hash differs, `file_error` when a file cannot be read or written, or `bad_request` for a malformed `file` object, such as another version, algorithm or key length. The helper SHALL go on with the next request. No error SHALL repeat a value of the `file` object.

#### Scenario: Changed ciphertext
- **WHEN** one byte of the ciphertext was changed, or the file was cut short
- **THEN** the code is `wrong_hash` and there is no file at the path to create

#### Scenario: No hash
- **WHEN** the `file` object has no `sha256` hash
- **THEN** the code is `bad_request` and no file is created

#### Scenario: Missing ciphertext
- **WHEN** the ciphertext file does not exist
- **THEN** the code is `file_error` and no file is created

#### Scenario: Request afterwards
- **WHEN** a decryption failed with any of these codes
- **THEN** the helper is not restarted and answers the next request

### Requirement: Attachments do not hold up messages
The client SHALL give the helper one attachment at a time, and the others SHALL wait. An attachment SHALL NOT wait for a sync response to be stored. When the helper crashes or stops answering, attachments that waited or were being decrypted SHALL end with an error.

#### Scenario: Room full of images
- **WHEN** 30 images finish downloading at once and an encrypted message arrives
- **THEN** the helper is given the message after at most one more image

#### Scenario: Crash
- **WHEN** the helper dies while it decrypts one of three attachments
- **THEN** each of the three ends once, with an error

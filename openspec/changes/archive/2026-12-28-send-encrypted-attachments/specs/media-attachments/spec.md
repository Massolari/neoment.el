# Spec Delta

## RENAMED Requirements

- FROM: `### Requirement: No attachment upload for encrypted rooms`
- TO: `### Requirement: Plain upload only to a room known to be unencrypted`

## MODIFIED Requirements

### Requirement: Upload file
`u` SHALL prompt `Enter file path: `. A missing file shows `File does not exist: <p>`. Otherwise, for a room that is not encrypted, it SHALL `POST /_matrix/media/v3/upload?filename=<name>` with the file bytes and its detected mimetype, and open compose with attachment `{filename, url: content_uri, mimetype, size}`. For an encrypted room see "Attachment upload for encrypted rooms".

#### Scenario: Successful upload
- **WHEN** the user uploads an existing `report.pdf`
- **THEN** compose opens titled `... with the attachment report.pdf`

### Requirement: Plain upload only to a room known to be unencrypted
A file SHALL be uploaded unencrypted for a message only after the room is known to be unencrypted, following the same check as a send (see matrix-encryption). When the room turns out to be encrypted at that check, before the request is made or during the upload, the client SHALL go on with the encrypted upload. When its encryption cannot be determined, or the user left the room, the reason SHALL be shown as an error and no compose buffer SHALL open.

#### Scenario: Encrypted room
- **WHEN** the user presses `u` in an encrypted room and picks `report.pdf`
- **THEN** no request holds the content of `report.pdf`, whether encrypting it works or not

#### Scenario: Unknown encryption that turns out encrypted
- **WHEN** the user picks a file in a room of unknown encryption, the encryption fetch answers 200 and the helper is ready
- **THEN** only the ciphertext is uploaded

#### Scenario: Encrypted during a token refresh
- **WHEN** an upload waits for a token refresh and a sync makes the room encrypted
- **THEN** the file is not uploaded in plaintext, and its ciphertext is uploaded when the helper is ready

#### Scenario: Encrypted during the upload
- **WHEN** the room becomes encrypted while the file is being uploaded
- **THEN** no compose buffer opens for that upload, and the file is encrypted and uploaded again when the helper is ready

#### Scenario: Left during the upload
- **WHEN** the user leaves the room while the file is being encrypted or uploaded
- **THEN** `You are not in this room` is shown and no compose buffer opens

#### Scenario: Check fails
- **WHEN** the user presses `U` in a room of unknown encryption and the encryption fetch fails
- **THEN** no upload request is made and `Could not check whether the room is encrypted` is shown

## ADDED Requirements

### Requirement: Attachment upload for encrypted rooms
For an encrypted room, `u` and `U` SHALL encrypt the file on this computer, upload only the ciphertext, as `application/octet-stream` and without the file name, and open compose with the encrypted attachment and the name, mimetype and size of the original file.

#### Scenario: File
- **WHEN** the user presses `u` in an encrypted room with a ready helper and picks `report.pdf`
- **THEN** one upload is made, with a ciphertext, and neither its URL nor its headers name `report.pdf` or `application/pdf`; compose opens titled `... with the attachment report.pdf`

#### Scenario: Clipboard image
- **WHEN** the clipboard holds an image and the user presses `U` in an encrypted room with a ready helper
- **THEN** the image is encrypted, its ciphertext is uploaded and compose opens with it

#### Scenario: Helper not ready
- **WHEN** the user presses `u` or `U` in an encrypted room and encryption is off
- **THEN** `This room is encrypted and encryption is off` is shown, no file is asked for, the clipboard is not read and nothing is uploaded

### Requirement: Failed encrypted upload
When a file for an encrypted room cannot be encrypted or its ciphertext cannot be uploaded, `Error uploading file: <reason>` SHALL be shown once, no compose buffer SHALL open, and the file SHALL NOT be uploaded in plaintext. The user can try again with the same key.

#### Scenario: Helper crashes
- **WHEN** the helper dies while it encrypts the file
- **THEN** no upload request is made and one error with the reason is shown

#### Scenario: Unreadable file
- **WHEN** the user picks a file they may not read
- **THEN** no upload request is made and `Error uploading file: Could not encrypt the file: ...` is shown

#### Scenario: Too large for the server
- **WHEN** the upload of the ciphertext answers 413
- **THEN** the error is shown and no other upload request is made

### Requirement: Temporary files of uploads
The files Neoment makes for an upload, the ciphertext and the clipboard image, SHALL be readable by the user only and SHALL be deleted once the upload succeeded, failed, was refused or was quit, and when the user logs out, the session changes, or Neoment or Emacs quits. This SHALL hold for unencrypted rooms too. A file the user picked SHALL NOT be changed or deleted.

#### Scenario: Successful upload
- **WHEN** a clipboard image was uploaded to a room, encrypted or not
- **THEN** neither the image nor its ciphertext is left in the temporary directory

#### Scenario: Failed upload
- **WHEN** encrypting or uploading a clipboard image fails
- **THEN** neither the image nor its ciphertext is left in the temporary directory

#### Scenario: Logout during an upload
- **WHEN** the user logs out while a ciphertext is being uploaded
- **THEN** the temporary files are deleted and no compose buffer opens

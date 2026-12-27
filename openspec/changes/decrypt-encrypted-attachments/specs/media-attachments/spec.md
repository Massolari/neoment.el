# Spec Delta

## MODIFIED Requirements

### Requirement: Authenticated media download
Media SHALL be downloaded from `<hs>/_matrix/client/v1/media/download/<server>/<id>` with the `Authorization` header and stored in the media directory `<user-emacs-directory>/neoment/cache/media/`. Images for display SHALL be cached by `mxc://` URL. Every stored file SHALL belong to one `mxc://` URL and, when it was encrypted, one key, vector and hash (see Media file names), and SHALL NOT be reused for another, even under the same name.

#### Scenario: Same image twice
- **WHEN** two messages reference the same `mxc://` image
- **THEN** it is downloaded once

#### Scenario: Same name, different media
- **WHEN** `mxc://s/a1` is downloaded under the name `General.png`, and then `mxc://s/a2` is downloaded under the same name
- **THEN** `mxc://s/a2` is fetched from the homeserver and stored in a different file, and the file of `mxc://s/a1` is not returned for it

#### Scenario: Same name, same media
- **WHEN** `mxc://s/a1` is downloaded twice under the name `General.png`
- **THEN** it is fetched once and both downloads return the same file

### Requirement: Media file names
A file stored in the media directory SHALL be named `<stem>-<hash><ext>`, where `<stem><ext>` is the requested name, sanitised, and `<hash>` depends only on the `mxc://` URL and, for an encrypted file, its key, IV and hash. `<ext>` SHALL be the last extension if it is a dot and 1 to 15 ASCII letters or digits; otherwise the whole name is the stem. The stem SHALL be cut, never inside a character, so the name plus `.part` stays under 255 bytes.

#### Scenario: Extension kept after the hash
- **WHEN** `mxc://s/doc` is stored under the name `report.pdf`
- **THEN** the file name starts with `report-`, ends in `.pdf`, and contains the hash between them

#### Scenario: Name without extension
- **WHEN** `mxc://s/x` is stored under the name `notes`
- **THEN** the file name is `notes-<hash>`

#### Scenario: Unusual extension
- **WHEN** a name ends in `.` followed by more than 15 characters, or by characters that are not ASCII letters or digits
- **THEN** that part is kept in the stem and the file name has no extension after the hash

#### Scenario: Very long name
- **WHEN** a name has a 300-character stem and the extension `.png`
- **THEN** the file name, with `.part` appended, is shorter than 255 bytes and still ends in `.png`

#### Scenario: Long multibyte name
- **WHEN** a name has 200 three-byte characters followed by `.jpg`
- **THEN** the file name, with `.part` appended, is shorter than 255 bytes, is valid UTF-8, and ends in `.jpg`

#### Scenario: Empty name
- **WHEN** the name is empty
- **THEN** the stem is `media`

#### Scenario: Same URL with and without encryption
- **WHEN** one message has `mxc://s/a` as its plain `url`, another has it in a `file` object, and both attachments are opened
- **THEN** they are stored in two files, the second one decrypted

#### Scenario: Same URL with another key
- **WHEN** two messages have `file` objects with the URL `mxc://s/a` and the same hash, but different keys
- **THEN** opening the first does not change what opening the second gives

## ADDED Requirements

### Requirement: Encrypted attachments are decrypted
A file described by a `file` or `thumbnail_file` object SHALL be downloaded from its `url` like any other media, decrypted by the encryption helper, stored in the media directory, and then used as a plain attachment: shown inline, opened, played or saved. It SHALL appear under its final name only when it is complete and its hash was checked. A stored file SHALL be reused, also without a helper. Its name SHALL NOT need to be ASCII, whatever coding system Emacs uses for file names.

#### Scenario: Open an encrypted PDF
- **WHEN** the user presses `o` on a message with the encrypted file `report.pdf`
- **THEN** `Fetching attachment report.pdf...` is shown, the ciphertext is downloaded, and the handler gets a decrypted file ending in `.pdf` with mode 0600, and no ciphertext is left

#### Scenario: Inline image
- **WHEN** a decrypted image message is shown in a GUI frame
- **THEN** the image is shown below its bubble, and `z`, `+`, `-` and `o` work on it as on a plain image

#### Scenario: Audio
- **WHEN** the user presses `o` on an encrypted audio message and `mpv` is available
- **THEN** the audio player plays the decrypted file

#### Scenario: Save
- **WHEN** the user presses `s` on an encrypted image and gives a new file name
- **THEN** the decrypted image is saved there with the default file mode

#### Scenario: Opened again without the helper
- **WHEN** an encrypted attachment was opened, encryption is turned off, and the user presses `o` on it again
- **THEN** it opens, without a download

#### Scenario: Asked for twice
- **WHEN** the user presses `o` twice on an attachment before it is decrypted
- **THEN** one download and one decryption are made, and the attachment is opened twice

#### Scenario: Encrypted file with a name that is not ASCII
- **WHEN** the encrypted file `résumé.pdf` is opened while Emacs encodes file names as Latin-1
- **THEN** the file is decrypted and opened, and its name starts with `résumé-`

### Requirement: The requests for one download are independent
When several requests wait for one download, encrypted or not, each SHALL be answered, also when the handler of another one fails or is quit. A file that cannot be given its final name SHALL be reported like a failed download. A failing handler SHALL show the same error for an encrypted file as for a plain one.

#### Scenario: First request quit
- **WHEN** the user presses `O` and then `o` on an attachment before it is downloaded, and quits the prompt for the program with `C-g`
- **THEN** the attachment is still opened for `o`

#### Scenario: Save into a missing directory
- **WHEN** the user saves an encrypted file into a directory that does not exist
- **THEN** the error is the one shown for a plain file

### Requirement: Failed decryption of an attachment
When an encrypted file cannot be decrypted, `Error fetching attachment: <reason>` SHALL be shown where a failed download shows it, nothing SHALL be opened or saved, and neither ciphertext nor decrypted data SHALL stay in the media directory. The user can try again with the same command.

#### Scenario: Wrong hash
- **WHEN** the downloaded file does not have the hash of the event and the user pressed `o` or `s`
- **THEN** `Error fetching attachment: The file is damaged or was changed on the server` is shown, no program is started, no file is saved, and the media directory has no file for it

#### Scenario: Helper crashes
- **WHEN** the helper dies while it decrypts the file
- **THEN** one error is shown, the partly decrypted file is deleted, and pressing `o` after the restart opens the file

### Requirement: Encrypted attachments without a helper
When an encrypted file is not stored yet and the helper is not ready, it SHALL NOT be downloaded, and the reason SHALL be the one an encrypted message would show then: `Unable to decrypt: encryption support is not installed`, `Unable to decrypt yet: encryption is starting` or `Unable to decrypt: encryption is off`.

#### Scenario: Encryption is off
- **WHEN** encryption was turned off after a message was decrypted, and the user presses `o` on its attachment
- **THEN** `Error fetching attachment: Unable to decrypt: encryption is off` is shown and no request is made

### Requirement: Inline images that cannot be decrypted
An inline image that fails to decrypt SHALL be left out without a message, and SHALL NOT be downloaded again for display in the session; `o`, `O` and `s` SHALL still try, and after they succeed it is shown again. An image that is already stored SHALL stay shown when one of these commands fails. An inline image left out because the helper was not ready, or went away while the image waited, SHALL be shown once the helper is ready.

#### Scenario: Damaged image
- **WHEN** an image with a wrong hash is in an open room that renders ten times
- **THEN** it is downloaded once, no error is shown, and its bubble stays

#### Scenario: Command fails on a shown image
- **WHEN** an encrypted image is shown inline, `o` on it fails to decrypt, and the room renders again
- **THEN** the image is still shown

#### Scenario: Image that crashes the helper
- **WHEN** the helper dies each time it is given one image, and its room is open
- **THEN** the helper is started again once, and the other images of the room are shown

#### Scenario: Helper starts later
- **WHEN** a room buffer with decrypted messages is rendered while the helper restarts
- **THEN** its encrypted images appear after the helper is ready, without a key press

### Requirement: Thumbnails of encrypted media
A video or location with an encrypted thumbnail SHALL show it inline, decrypted. The client SHALL NOT request a thumbnail from the server for any attachment. An encrypted video without a thumbnail SHALL show only its bubble.

#### Scenario: Encrypted video
- **WHEN** an encrypted video has a `thumbnail_file` and is shown in a GUI frame
- **THEN** only the thumbnail is downloaded, decrypted and shown, and no request goes to a `/thumbnail/` endpoint

### Requirement: Downloads end with the session
When the user logs out, the session changes or Neoment quits, media downloads and decryptions in progress SHALL have no further effect, and their partial files SHALL be deleted. The same file SHALL be downloaded again when it is asked for later.

#### Scenario: Logout during a download
- **WHEN** the user logs out while `mxc://s/a` is being downloaded, logs in again and opens the same attachment
- **THEN** a new download is made and the attachment opens

#### Scenario: Quit during a decryption
- **WHEN** Neoment quits while the helper decrypts a file
- **THEN** the media directory has no partial file of it

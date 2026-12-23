# Spec Delta

## MODIFIED Requirements

### Requirement: Authenticated media download
Media SHALL be downloaded from `<hs>/_matrix/client/v1/media/download/<server>/<id>` with the `Authorization` header and stored in the media directory `<user-emacs-directory>/neoment/cache/media/`. Images for display SHALL be cached by `mxc://` URL. Every stored file SHALL belong to exactly one `mxc://` URL (see Media file names): a file stored for one URL is never reused for another URL, even when the caller asks for the same name.

#### Scenario: Same image twice
- **WHEN** two messages reference the same `mxc://` image
- **THEN** it is downloaded once

#### Scenario: Same name, different media
- **WHEN** `mxc://s/a1` is downloaded under the name `General.png`, and then `mxc://s/a2` is downloaded under the same name
- **THEN** `mxc://s/a2` is fetched from the homeserver and stored in a different file, and the file of `mxc://s/a1` is not returned for it

#### Scenario: Same name, same media
- **WHEN** `mxc://s/a1` is downloaded twice under the name `General.png`
- **THEN** it is fetched once and both downloads return the same file

## ADDED Requirements

### Requirement: Private media files
Every file the client stores in the media directory, a download or the copy made to open an `mxc://` image, SHALL have mode 0600 once it is stored, including a file that existed there with another mode. When the file system rejects a mode change, the file SHALL still be stored and returned without an error.

#### Scenario: Downloaded attachment
- **WHEN** a download into the media directory completes and the HTTP layer wrote the file with mode 0644
- **THEN** the stored file has mode 0600

#### Scenario: Opened mxc image copy
- **WHEN** an `mxc://` avatar is opened and its copy in the media directory already exists with mode 0644
- **THEN** the copy has mode 0600 when it is passed to the open handler

#### Scenario: Cached file from an older version
- **WHEN** a file for the requested `mxc://` URL already exists in the media directory with mode 0644 and it is requested again
- **THEN** it is returned without a new download and has mode 0600

### Requirement: Saved attachment file mode
An attachment saved with `s` to a new file SHALL get the user's default file mode, not the mode of the copy in the media directory. Saving over an existing file SHALL keep that file's mode.

#### Scenario: Saved file uses the default mode
- **WHEN** the default file mode is 0644 and the user saves an attachment to a new file
- **THEN** the saved file has mode 0644 while the copy in the media directory has mode 0600

#### Scenario: Overwritten file keeps its mode
- **WHEN** the user saves an attachment over an existing file with mode 0640 and confirms the overwrite
- **THEN** the file has mode 0640

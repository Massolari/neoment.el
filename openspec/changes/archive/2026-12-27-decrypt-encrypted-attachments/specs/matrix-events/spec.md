# Spec Delta

## MODIFIED Requirements

### Requirement: Message attachments
Messages with msgtype `m.image`, `m.file`, `m.audio` or `m.video`, and `m.sticker` events (as image), all with an mxc `content.url` or a usable `content.file` (see Encrypted file object), SHALL carry an attachment. The media download URL SHALL be `<hs>/_matrix/client/v1/media/download/<server>/<id>`. Video and location thumbnails SHALL come from `info.thumbnail_file` or `info.thumbnail_url`, and `thumbnail_info`.

#### Scenario: Image attachment
- **WHEN** an `m.image` has url `mxc://s/abc`
- **THEN** the attachment url is `<hs>/_matrix/client/v1/media/download/s/abc` and `mxc_url` is `mxc://s/abc`

#### Scenario: Encrypted image attachment
- **WHEN** an encrypted event is decrypted to an `m.image` with a usable `file` whose `url` is `mxc://s/enc`, `filename` `cat.png` and `info` `{w:640, h:480, size:10}`
- **THEN** its attachment has the `mxc_url` `mxc://s/enc`, that file name, size and dimensions, and is marked as encrypted

#### Scenario: Encrypted sticker
- **WHEN** an `m.sticker` has a usable `file` and no `url`
- **THEN** it has an image attachment that is marked as encrypted

### Requirement: Attachment thumbnails
A video or location attachment SHALL carry a thumbnail whenever `info.thumbnail_file` is usable (see Encrypted file object) or `info.thumbnail_url` is an mxc URI; when `info` is not an object there is none. `info.thumbnail_info` is optional: its `w` and `h` give the width and height when they are positive integers, and its string `mimetype` the mimetype. Any other value leaves them unknown and SHALL NOT cause an error.

#### Scenario: Video thumbnail without thumbnail_info
- **WHEN** an `m.video` message with url `mxc://s/v` has `info.thumbnail_url` `mxc://s/t` and no `info.thumbnail_info`
- **THEN** its attachment has a thumbnail with url `<hs>/_matrix/client/v1/media/download/s/t`, and no width, height or mimetype

#### Scenario: Location thumbnail without thumbnail_info
- **WHEN** an `m.location` message with `geo_uri` `geo:1,2` has `info.thumbnail_url` `mxc://s/t` and no `info.thumbnail_info`
- **THEN** its attachment has a thumbnail with mxc url `mxc://s/t`

#### Scenario: Thumbnail size from thumbnail_info
- **WHEN** an `m.video` message has `info.thumbnail_url` `mxc://s/t` and `info.thumbnail_info` `{"w": 1, "h": 2, "mimetype": "image/jpeg"}`
- **THEN** its thumbnail has width 1, height 2 and mimetype `image/jpeg`

#### Scenario: Malformed thumbnail_info
- **WHEN** an `m.video` message has `info.thumbnail_url` `mxc://s/t` and `info.thumbnail_info` is `"x"`, or is an object with `w` `"1"` and `h` `null`
- **THEN** it has a thumbnail with no width or height, and processing the event signals no error

#### Scenario: Thumbnail size that is not a positive integer
- **WHEN** an `m.video` message has `info.thumbnail_url` `mxc://s/t` and `info.thumbnail_info` with `w` and `h` both `0`, both `-5` or both `1.5`
- **THEN** it has a thumbnail with no width or height

#### Scenario: info that is not an object
- **WHEN** an `m.location` message has `info` `"x"`, `5` or `true`
- **THEN** its attachment has no thumbnail, and processing the event signals no error

#### Scenario: No thumbnail without an mxc thumbnail_url
- **WHEN** an `m.video` message has `info.thumbnail_info` but `info.thumbnail_url` is absent or not an mxc URI
- **THEN** its attachment has no thumbnail

#### Scenario: Encrypted thumbnail
- **WHEN** an `m.video` message has a usable `info.thumbnail_file` with the url `mxc://s/t` and `info.thumbnail_info` `{"w": 1, "h": 2}`
- **THEN** its thumbnail has the mxc url `mxc://s/t`, width 1 and height 2, and is marked as encrypted

#### Scenario: Encrypted thumbnail of a location
- **WHEN** an `m.location` message with `geo_uri` `geo:1,2` has a usable `info.thumbnail_file`
- **THEN** its location attachment has the encrypted thumbnail

### Requirement: Edits carry attachments
When an applied `m.replace` edit has an `m.new_content` whose `msgtype` is an attachment type (image, video, audio, file or location) with an mxc `url` or a usable `file` (or, for a location, a `geo_uri` of the form `geo:lat,lon` as defined in Location attachments), the target message's attachment SHALL become the one it describes, built as for a normal message of that type. This SHALL hold for live, pending and embedded (`unsigned["m.relations"]["m.replace"]`) edits.

#### Scenario: Notice edited into a video
- **WHEN** an `m.notice` message `$n` from `@alice:s` is edited by `@alice:s` with `m.new_content` of `msgtype` `m.video`, `url` `mxc://s/vid`, `filename` `video.mp4` and `info` `{duration: 12000, w: 480, h: 864, size: 2726771, mimetype: "video/mp4"}`
- **THEN** message `$n` has a video attachment with that url, duration, size and mimetype, and its content is the edit's `body`

#### Scenario: Edit embedded in the original event
- **WHEN** the original event arrives with an `unsigned["m.relations"]["m.replace"]` from the same sender whose `m.new_content` is a video
- **THEN** the message has the video attachment

#### Scenario: Pending edit with an attachment
- **WHEN** an edit with a video `m.new_content` arrives before its target, and the target then arrives from the same sender
- **THEN** the target has the video attachment

#### Scenario: Encrypted edit with a new file
- **WHEN** an encrypted image message is edited by a decrypted edit whose `m.new_content` is an `m.file` with a usable `file`
- **THEN** the message has the encrypted file attachment of the edit

## ADDED Requirements

### Requirement: Encrypted file object
A `file` or `thumbnail_file` object SHALL be usable when its `url` is an mxc URI, `v` is `v2`, `key.alg` is `A256CTR`, and `key.k`, `iv` and `hashes.sha256` are base64 of 32, 16 and 32 bytes, with or without padding. When such a field is an object with any field, it SHALL be used instead of the `url` or `thumbnail_url` next to it, and when it is not usable there SHALL be no attachment or thumbnail. Any other value SHALL count as absent. None of these SHALL cause an error.

#### Scenario: Both given
- **WHEN** a message has a usable `file` with the url `mxc://s/enc` and a `url` `mxc://s/plain`
- **THEN** its attachment is the encrypted `mxc://s/enc`

#### Scenario: Unusable file
- **WHEN** an `m.file` message has the `url` `mxc://s/plain` and a `file` whose `v` is `v3`, whose `key` is `"x"`, or that has no `hashes`
- **THEN** it has no attachment, its body is shown as text, and processing the event signals no error

#### Scenario: File that is not an object
- **WHEN** an `m.image` message has the `url` `mxc://s/plain` and the `file` `5`, `"x"` or `[]`
- **THEN** its attachment is the plain `mxc://s/plain`

#### Scenario: In an event that is not encrypted
- **WHEN** an `m.room.message` that was sent in the clear has a usable `file`
- **THEN** it has the same attachment as a decrypted message with that `file`

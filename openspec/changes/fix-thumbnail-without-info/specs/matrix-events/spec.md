# Spec Delta

## ADDED Requirements

### Requirement: Attachment thumbnails
A video or location attachment SHALL carry a thumbnail whenever `info.thumbnail_url` is an mxc URI; when `info` is not an object there is no thumbnail. `info.thumbnail_info` is optional: when it is an object, its `w` and `h` give the thumbnail width and height when they are positive integers, and its string `mimetype` the mimetype. Any other value of these fields, or of `thumbnail_info` itself, leaves them unknown. None of these cases SHALL cause an error.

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

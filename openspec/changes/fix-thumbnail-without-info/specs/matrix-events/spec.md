# Spec Delta

## ADDED Requirements

### Requirement: Attachment thumbnails
A video or location attachment SHALL carry a thumbnail whenever `info.thumbnail_url` is an mxc URI. `info.thumbnail_info` is optional: when it is an object, its numeric `w` and `h` give the thumbnail width and height and its string `mimetype` the mimetype; any other value of these fields, or of `thumbnail_info` itself, leaves them unknown and SHALL NOT cause an error.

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

#### Scenario: No thumbnail without an mxc thumbnail_url
- **WHEN** an `m.video` message has `info.thumbnail_info` but `info.thumbnail_url` is absent or not an mxc URI
- **THEN** its attachment has no thumbnail

## MODIFIED Requirements

### Requirement: Attachment info validation
An image, sticker, file, audio or video attachment SHALL read `content.info` only when it is an object. Its `w` and `h` SHALL be used only when they are positive integers, `size` and `duration` only when they are non-negative integers, and `mimetype` only when it is a string. An image or sticker SHALL keep a valid `size` like file, audio and video do. Any other value, including an `info` that is not an object, SHALL leave that detail unknown. The attachment SHALL still be created from its mxc `url`, and none of these cases SHALL cause an error.

#### Scenario: Well-formed info
- **WHEN** an `m.image` with url `mxc://s/i` has `info` `{"mimetype": "image/png", "w": 10, "h": 20, "size": 300}`
- **THEN** its attachment has mimetype `image/png`, width 10, height 20 and size 300

#### Scenario: Sticker keeps its size
- **WHEN** an `m.sticker` event with url `mxc://s/st` has `info.size` `42`
- **THEN** its image attachment has size 42

#### Scenario: info that is not an object
- **WHEN** an `m.image`, `m.file`, `m.audio` or `m.video` message with an mxc `url` has `info` `"x"`, `5`, `true`, `false` or `["a"]`
- **THEN** it has an attachment with that url and no mimetype, width, height, size or duration, and processing the event signals no error

#### Scenario: Sticker with info that is not an object
- **WHEN** an `m.sticker` event with url `mxc://s/st` has `info` `"x"`
- **THEN** it has an image attachment with mxc url `mxc://s/st`, and processing the event signals no error

#### Scenario: Image size that is not a positive integer
- **WHEN** an `m.image` with an mxc `url` has `info.w` and `info.h` both `"10"`, both `null`, both `false`, both `0`, both `-5` or both `1.5`
- **THEN** its attachment has no width or height, and processing the event signals no error

#### Scenario: Malformed size and duration
- **WHEN** an `m.audio` or `m.video` message with an mxc `url` has `info.size` and `info.duration` both `"1"`, both `-1`, both `1.5` or both `false`, or an `m.file` or `m.image` message has `info.size` set to one of those values
- **THEN** its attachment has no size or duration

#### Scenario: Zero size and duration are kept
- **WHEN** an `m.audio` message with an mxc `url` has `info.size` `0` and `info.duration` `0`
- **THEN** its attachment has size 0 and duration 0

#### Scenario: Non-string mimetype
- **WHEN** an `m.file` message with an mxc `url` has `info.mimetype` `3` or `false`
- **THEN** its attachment has no mimetype

#### Scenario: Malformed info does not stop a sync batch
- **WHEN** one sync response contains an `m.image` whose `info` is `"x"` and, after it, a well-formed text message in the same room
- **THEN** both messages are added to the room timeline

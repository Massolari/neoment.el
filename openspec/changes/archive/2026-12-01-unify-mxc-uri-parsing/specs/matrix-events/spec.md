## ADDED Requirements

### Requirement: mxc URI recognition
A string SHALL count as an mxc URI only when it is exactly `mxc://<server>/<media-id>` where `<server>` is a Matrix server name (DNS name or IPv4 address not made of dots alone, or `[IPv6]`, with an optional port) and `<media-id>` is one or more ASCII letters, digits, `_` or `-`. Every mxc check SHALL use this rule; anything else SHALL be treated as not mxc.

#### Scenario: Valid mxc URI
- **WHEN** a URL is `mxc://s/abc`
- **THEN** it counts as an mxc URI and its download URL is `<hs>/_matrix/client/v1/media/download/s/abc`

#### Scenario: Malformed mxc URIs are rejected
- **WHEN** a URL is `mxc://s/`, `mxc://s/?x`, `mxc://s/#a`, `mxc://s/abc?x`, `mxc://s/a/b`, `mxc:///abc`, `https://s/abc` or a non-string
- **THEN** it does not count as an mxc URI and has no download URL

#### Scenario: Whitespace and control characters are rejected
- **WHEN** a URL contains a newline, carriage return or space in its server or media id, e.g. `mxc://s/a\nHost: evil` or `mxc://s/a b`
- **THEN** it does not count as an mxc URI and has no download URL

#### Scenario: Non-ASCII and percent signs are rejected
- **WHEN** a URL is `mxc://s/é`, `mxc://é.example/abc` or `mxc://s/a%2Fb`
- **THEN** it does not count as an mxc URI and has no download URL

#### Scenario: Dot segments are rejected
- **WHEN** a URL is `mxc://../..`, `mxc://./x`, `mxc://../x` or `mxc://s/..`
- **THEN** it does not count as an mxc URI and has no download URL

#### Scenario: Thumbnail with a malformed mxc URL
- **WHEN** an `m.video` message has a valid `url` and `info.thumbnail_info`, and `info.thumbnail_url` is `mxc://s/?x`
- **THEN** the attachment has no thumbnail, rather than a thumbnail with no url

#### Scenario: Attachment with a malformed mxc URL
- **WHEN** an `m.image` message has `url` `mxc://s/#a`
- **THEN** it has no attachment

### Requirement: mxc download URL
Given a homeserver, every string that counts as an mxc URI SHALL map to `<hs>/_matrix/client/v1/media/download/<server>/<media-id>`, with `<server>` and `<media-id>` percent-encoded. Without a homeserver argument or a client, the conversion SHALL return no URL rather than signal an error.

#### Scenario: Server with a port or an IPv6 literal
- **WHEN** a URL is `mxc://s.example:8448/abc` or `mxc://[::1]:8448/abc`
- **THEN** it counts as an mxc URI and its download URL is `<hs>/_matrix/client/v1/media/download/s.example%3A8448/abc` or `<hs>/_matrix/client/v1/media/download/%5B%3A%3A1%5D%3A8448/abc`

#### Scenario: No homeserver and no client
- **WHEN** `mxc://s/abc` is converted without a homeserver argument and there is no client
- **THEN** no download URL is returned and no error is signalled

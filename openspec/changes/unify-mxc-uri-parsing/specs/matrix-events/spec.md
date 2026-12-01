## ADDED Requirements

### Requirement: mxc URI recognition
A string SHALL count as an mxc URI only when it is exactly `mxc://<server>/<media-id>`, with `<server>` and `<media-id>` non-empty and containing no `/`, `?` or `#`. Every mxc check (attachments, thumbnails, edits, forwarding, emoticons, reactions, avatars, downloads) SHALL use this rule, and every string that counts as an mxc URI SHALL map to `<hs>/_matrix/client/v1/media/download/<server>/<media-id>`. Anything else SHALL be treated as not mxc.

#### Scenario: Valid mxc URI
- **WHEN** a URL is `mxc://s/abc`
- **THEN** it counts as an mxc URI and its download URL is `<hs>/_matrix/client/v1/media/download/s/abc`

#### Scenario: Malformed mxc URIs are rejected
- **WHEN** a URL is `mxc://s/`, `mxc://s/?x`, `mxc://s/#a`, `mxc://s/abc?x`, `mxc://s/a/b`, `mxc:///abc`, `https://s/abc` or a non-string
- **THEN** it does not count as an mxc URI and has no download URL

#### Scenario: Thumbnail with a malformed mxc URL
- **WHEN** an `m.video` message has a valid `url` and `info.thumbnail_info`, and `info.thumbnail_url` is `mxc://s/?x`
- **THEN** the attachment has no thumbnail, rather than a thumbnail with no url

#### Scenario: Attachment with a malformed mxc URL
- **WHEN** an `m.image` message has `url` `mxc://s/#a`
- **THEN** it has no attachment

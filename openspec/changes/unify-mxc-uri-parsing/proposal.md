## Why

`neoment-events-mxc-p` and `neoment-events-mxc-to-url` use different regexps, so they disagree on what an mxc URL is (issue #33). `mxc://s/?x` or `mxc://s/#a` pass the `mxc-p` check, but `mxc-to-url` returns nil for them, so a video thumbnail can be built with `:url nil`. The converse is also loose: `mxc-to-url` matches only a prefix, so `mxc://s/abc?x` or `mxc://s/a/b` silently download media `abc` or `a`.

## What Changes

- Define a single notion of a valid `mxc://` URI: exactly `mxc://<server>/<media-id>` following the Matrix spec grammar. `<server>` is a DNS name or IPv4 address (not made of dots alone) or a bracketed IPv6 literal, with an optional port; `<media-id>` is `[A-Za-z0-9_-]+`. The server and media id are percent-encoded into the download URL.
- `neoment-events-mxc-to-url` returns nil, instead of signalling an error, when no homeserver is given and there is no client.
- Every place that checks or converts an mxc URL (attachments, thumbnails, edits, forwarding, emoticons, custom reactions, room avatars, media downloads) uses that one definition, so any URL accepted as mxc always yields a download URL.
- URLs with an empty media id, a query, a fragment, extra path segments, whitespace or control characters, non-ASCII, `%`, or dot-segment servers (`mxc://../..`) are no longer treated as mxc. Today some of them were accepted and placed unescaped into an authenticated request URL (risking header injection or a request to another endpoint with the access token); after this change they give no attachment/thumbnail/emoticon and are not fetched.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `matrix-events`: adds a requirement defining which `mxc://` URIs are recognised and how they map to the download URL, shared by every mxc check.

## Impact

- Code: `neoment-events.el` (`neoment-events-mxc-p`, `neoment-events-mxc-to-url`). All other callers (`neoment-media.el`, `neoment-room.el`, `neoment-room-info.el`) already go through these two helpers and need no change.
- Tests: `test/neoment-events-test.el` gains cases for the shared parser and the thumbnail case.
- No API or dependency changes. Closes #33.

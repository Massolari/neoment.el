# Proposal

## Why

Messages often carry links, and today the only way to learn what a link is about is to open it in a browser. The homeserver's URL preview endpoint (`GET /_matrix/client/v1/media/preview_url`, spec v1.11) returns the page's Open Graph title and description, so a keyboard user can read them from point without leaving Emacs (issue #317). Previews leak which URLs the user looked at to the homeserver and add clutter, so they are on demand by default and never fetched in encrypted rooms unless the user asks for it.

## What Changes

- Track whether a joined room is encrypted: an `m.room.encryption` state event (live, state block or history) marks the room encrypted for good. The value is cached in `cache.json`. When it is not known (a cache written before this change, whose rooms will not see the event again in an incremental sync), it is fetched once from `GET /rooms/{roomId}/state/m.room.encryption/` before any preview is requested; until it is known the room counts as encrypted.
- Fetch URL previews through the authenticated helper, with the event's `origin_server_ts` as `ts`, for `http(s)` URLs only and never for `matrix.to` links. Results (including empty previews and permanent failures) are kept in a per-session, in-memory cache keyed by URL; concurrent requests for one URL are merged. A server that answers `M_UNRECOGNIZED` (or a bare 404/405) is remembered as not supporting previews for the session. The cache is cleared on client reset (login, logout, session expiry, restore) and on quit.
- New command `neoment-room-preview-link`, bound to `b` in `neoment-room-mode-map` (room and thread buffers) and listed as `b` "Preview link" in the Message group of `neoment-room-menu`. On a link it previews that link; elsewhere on a message it takes the message's links like `o` (one is used directly, several are chosen with `completing-read`, prompt `Preview link: `). The result is shown in the existing posframe popup near point in GUI frames, and in the echo area otherwise: bold title, description, then site and URL. It refuses in encrypted rooms unless `neoment-url-previews-in-encrypted-rooms` is non-nil. A late result never moves point or takes the minibuffer.
- Optional automatic previews (`neoment-url-previews`, default nil): messages in or near the visible part of a room buffer get a short block under their body (bar, bold title, description cut to `neoment-url-preview-description-lines` lines) for up to `neoment-url-preview-max-per-message` links. The block is rendered from the cache, is decoration (not copied), belongs to its message for `n`/`p` and commands at point, and does not disturb point or window start when it appears.
- New user options in `neoment-config.el`: `neoment-url-previews`, `neoment-url-previews-in-encrypted-rooms`, `neoment-url-preview-max-per-message`, `neoment-url-preview-description-lines`; new face `neoment-url-preview`.

## Capabilities

### New Capabilities
- `url-previews`: fetching, caching and showing homeserver URL previews of message links, on demand and automatically, and the privacy rules (encrypted rooms, which URLs are sent, no disk cache).

### Modified Capabilities
- `matrix-events`: new requirements for tracking a room's encryption from `m.room.encryption`, a state fetch, and the room-list state refresh.
- `session-management`: the cached joined room fields gain `encrypted` (true, false or null for unknown).

## Impact

- Code: `neoment-client.el` (room slot), `neoment-events.el` (handle `m.room.encryption`), `neoment-rooms.el` (state refresh), `neoment-storage.el` (save/load), `neoment-media.el` (preview fetch, cache, popup, automatic placement), `neoment-room.el` (command, key, menu, block rendering hook, anchors that skip preview lines), `neoment-config.el` (options), `neoment-faces.el` (face).
- API: `GET /_matrix/client/v1/media/preview_url`, `GET /_matrix/client/v3/rooms/{roomId}/state/m.room.encryption/`. Servers older than v1.11 (no authenticated media) get no previews, as they already get no media downloads.
- Tests: `test/neoment-media-test.el`, `test/neoment-room-test.el`, `test/neoment-events-test.el`, and the storage round-trip tests.
- Out of scope: `og:image` thumbnails, a disk cache, fetching pages directly, previews in the room preview buffer (`neoment-preview-mode`), bundled previews in outgoing messages (MSC4095), and E2EE itself.

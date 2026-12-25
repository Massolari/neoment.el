# permalinks Specification

## Purpose

Lets Matrix permalinks to rooms and events (matrix.to links and `matrix:` URIs) open inside Neoment instead of a web browser, going to the linked message or room and offering to join rooms the user is not in.

## Requirements

### Requirement: matrix.to permalinks
A `https://matrix.to/#/<room>` or `https://matrix.to/#/<room>/<event>` link (also `http`), with optional `?via=<server>` parameters, SHALL be a permalink. `<room>` is a room id (`!`) or an alias (`#`), `<event>` an event id (`$`). Each part SHALL be percent-decoded after the path is split, so an event id may hold an encoded `/` (`%2F`), and every `via` SHALL be kept, in order.

#### Scenario: Event link with servers
- **WHEN** the link is `https://matrix.to/#/!abc%3Aexample.org/%24ev1?via=example.org&via=other.net`
- **THEN** it names the room `!abc:example.org`, the event `$ev1` and the servers `example.org` and `other.net`

#### Scenario: Alias link
- **WHEN** the link is `https://matrix.to/#/%23dev%3Aexample.org`
- **THEN** it names the room `#dev:example.org`, no event and no servers

#### Scenario: Event id with a slash
- **WHEN** the link is `https://matrix.to/#/!r:s/$abc%2Fdef`
- **THEN** it names the room `!r:s` and the event `$abc/def`

### Requirement: matrix URI permalinks
A `matrix:roomid/<id>` or `matrix:r/<alias>` URI, optionally followed by `/e/<event>` and `?via=<server>` parameters, SHALL be a permalink. The parts have no sigil: `!`, `#` and `$` SHALL be added. Other query parameters SHALL be ignored.

#### Scenario: Room id with event
- **WHEN** the URI is `matrix:roomid/abc:example.org/e/ev1?via=example.org&action=join`
- **THEN** it names the room `!abc:example.org`, the event `$ev1` and the server `example.org`

#### Scenario: Alias
- **WHEN** the URI is `matrix:r/dev:example.org`
- **THEN** it names the room `#dev:example.org` and no event

### Requirement: Links that are not permalinks
User links (`https://matrix.to/#/@...`, `matrix:u/...`), links with an empty or malformed room part, and any other URL SHALL NOT be permalinks.

#### Scenario: User link
- **WHEN** the link is `https://matrix.to/#/@alice:example.org`
- **THEN** it is not a permalink, and `o` on it opens it with `browse-url` as before

#### Scenario: Other site
- **WHEN** the link is `https://example.org/#/!abc:example.org`
- **THEN** it is not a permalink

### Requirement: Opening a permalink with o
When `neoment-open-permalinks-in-emacs` is non-nil, `o` on a permalink in a room buffer, or a permalink chosen from the links `o` offers on a message, SHALL open it in Neoment as in "Permalink to a joined room" and "Permalink to a room not joined", instead of `browse-url`. `O` SHALL keep running the chosen program on it.

#### Scenario: Event link at point
- **WHEN** point is on a link to `$ev1` of the joined room `!abc:example.org` and the user presses `o`
- **THEN** no browser opens and point moves to `$ev1` in the room buffer of `!abc:example.org`

#### Scenario: Chosen from several links
- **WHEN** the user presses `o` on a message with a web link and a permalink and chooses the permalink
- **THEN** it opens in Neoment

### Requirement: Permalink to a joined room
A permalink to a joined room, named by id or by an alias the user knows or the server resolves, SHALL go to its event as in room-timeline "Go to an event", or open the room buffer when it names no event. A failed alias resolution SHALL show `Could not resolve <alias>: <e>`.

#### Scenario: Room link without event
- **WHEN** the permalink names the joined room `#dev:example.org` and no event
- **THEN** the room buffer of that room is opened and no context request is sent

#### Scenario: Unknown alias
- **WHEN** the alias is not one of a joined room and resolving it returns a room the user is in
- **THEN** the event is gone to in that room

### Requirement: Permalink to a room not joined
A permalink to a room the user is not in SHALL ask `Do you want to join this room?` with `j` join and `c` cancel. On join, the room SHALL be joined through the link's servers and, once joined, the event gone to or the room opened. Join errors SHALL be shown as when joining a room by id.

#### Scenario: Join and go
- **WHEN** the user opens a permalink to `$ev1` of a room they are not in, with `via=example.org`, and presses `j`
- **THEN** the join is sent with `server_name=example.org`, and once joined point moves to `$ev1` in that room's buffer

#### Scenario: Cancel
- **WHEN** the user presses `c`
- **THEN** nothing is sent and no buffer opens

### Requirement: Open a permalink from anywhere
The autoloaded command `neoment-open-permalink` SHALL read a URL in the minibuffer, defaulting to the link or URL at point, and open it as `o` does. A URL that is not a permalink SHALL show `Not a Matrix room or message link`. Without a session it SHALL show `Not logged in`.

#### Scenario: Pasted link
- **WHEN** the user runs `M-x neoment-open-permalink` in another buffer and enters a matrix.to event link of a joined room
- **THEN** point moves to the event in that room's buffer

#### Scenario: Default from point
- **WHEN** point is on a `matrix:` URI in any buffer and the user runs the command
- **THEN** the minibuffer default is that URI

### Requirement: Permalinks in the browser option
The user option `neoment-open-permalinks-in-emacs`, `t` by default, SHALL control whether `o` opens permalinks in Neoment. When nil, `o` SHALL call `browse-url` on every web link, as before. `neoment-open-permalink` SHALL open in Neoment whatever its value.

#### Scenario: Option off
- **WHEN** the option is nil and the user presses `o` on a matrix.to event link
- **THEN** `browse-url` is called with the link

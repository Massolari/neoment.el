# url-previews Specification

## Purpose

Lets the user read the title and description of a link in a message, as the homeserver's URL preview endpoint returns them, on demand from point or automatically under messages, while keeping the privacy cost of previews low.

## Requirements

### Requirement: URL preview request
A URL preview SHALL be requested with an authenticated `GET /_matrix/client/v1/media/preview_url`, with the query parameters `url` and `ts`, where `ts` is the `origin_server_ts` of the message that holds the link. The response's `og:title`, `og:description` and `og:site_name` SHALL be read; every field is optional and an empty object is a valid preview with nothing to show.

#### Scenario: Request of a message link
- **WHEN** a preview is requested for `https://example.org/a` in a message sent at `1700000000000`
- **THEN** one authenticated GET is sent to `/_matrix/client/v1/media/preview_url` with `url` `https://example.org/a` and `ts` `1700000000000`

#### Scenario: Empty response
- **WHEN** the server answers `{}`
- **THEN** the preview has no title, description or site

### Requirement: URLs sent for preview
Only `http://` and `https://` URLs SHALL be sent for preview. `matrix.to` links (users, rooms and events), `mxc://` URLs, mention pills, spoilers and the links of a reply quote MUST NOT be sent. A message whose only links are of these kinds SHALL count as having no previewable link.

#### Scenario: Room permalink not sent
- **WHEN** the message is `see https://matrix.to/#/#dev:s and https://example.org` and a preview of the message is requested
- **THEN** only `https://example.org` is a candidate and `https://matrix.to/#/#dev:s` is never sent

#### Scenario: Other scheme not sent
- **WHEN** the only link of the message is `ftp://files.example/x`
- **THEN** no preview request is sent and the message counts as having no previewable link

### Requirement: URL preview cache
Preview results SHALL be kept in memory for the session only, keyed by URL, and never written to disk. A URL with a cached preview, empty preview or permanent failure (a 4xx other than 408 and 429) SHALL NOT be requested again in the session. Concurrent requests for one URL SHALL be merged into one request whose result reaches every caller.

#### Scenario: Same URL twice
- **WHEN** the preview of `https://example.org` is requested, answered, and requested again
- **THEN** only one request is sent and both callers get the same preview

#### Scenario: Concurrent requests merged
- **WHEN** the preview of `https://example.org` is requested twice before the first answer
- **THEN** only one request is sent and both callers get its result

#### Scenario: Permanent failure cached
- **WHEN** the server answers `403 M_FORBIDDEN` for `https://intranet.example`
- **THEN** no further request for that URL is sent in the session

#### Scenario: Nothing written to disk
- **WHEN** previews were fetched and Neoment saves its cache
- **THEN** no file written by Neoment contains a previewed URL or its preview

### Requirement: Transient URL preview failures
A transient failure (network error, 408, 429 or 5xx, including `M_LIMIT_EXCEEDED`) SHALL be remembered so that automatic previews do not request that URL again in the session, but the preview command SHALL request it again. No request SHALL be retried automatically in a loop.

#### Scenario: Rate limited automatic preview
- **GIVEN** automatic previews are on and the preview of `https://example.org` failed with `429 M_LIMIT_EXCEEDED`
- **WHEN** the room buffer re-renders
- **THEN** no new request for `https://example.org` is sent

#### Scenario: Command after a transient failure
- **GIVEN** the preview of `https://example.org` failed with a network error
- **WHEN** the user runs the preview command on that link
- **THEN** a new request is sent

### Requirement: Unsupported URL previews
When the server answers a preview request with errcode `M_UNRECOGNIZED`, or with 404 or 405 and no errcode, the client SHALL remember for the session that the server has no URL previews and SHALL send no more preview requests. The preview command SHALL then say `URL previews are not available on this homeserver`.

#### Scenario: Previews disabled on the server
- **WHEN** a preview request is answered `404 M_UNRECOGNIZED`
- **THEN** no further preview request is sent in the session, for any URL

#### Scenario: Command after the server refused
- **GIVEN** the server answered `M_UNRECOGNIZED` earlier in the session
- **WHEN** the user runs the preview command on a link
- **THEN** `URL previews are not available on this homeserver` is shown and nothing is requested

### Requirement: URL preview cache cleared on reset
The URL preview cache, the requests in flight and the unsupported-server flag SHALL be forgotten whenever the client is reset (login, logout, session expiry, session restore) and when Neoment quits. A preview response requested before the reset MUST NOT enter the new client's cache.

#### Scenario: Logout clears previews
- **WHEN** a preview of `https://example.org` is cached and the user logs out and logs in again
- **THEN** a new preview of `https://example.org` sends a new request

#### Scenario: Late response after reset
- **WHEN** a preview request started before a client reset returns after it
- **THEN** the cache of the new client is unchanged and no popup or block shows it

### Requirement: No URL previews in encrypted rooms
In a room known to be encrypted, or whose encryption is not yet known, no preview SHALL be requested unless `neoment-url-previews-in-encrypted-rooms` is non-nil. In a room known to be encrypted the preview command SHALL then say `URL previews are disabled in encrypted rooms` (see Failed encryption checks for an unknown one). When the encryption of the room is unknown, it SHALL be fetched first and the preview SHALL go on only if the room is not encrypted.

#### Scenario: Encrypted room
- **WHEN** the room is encrypted, `neoment-url-previews-in-encrypted-rooms` is nil and the user runs the preview command on a link
- **THEN** `URL previews are disabled in encrypted rooms` is shown and no preview request is sent

#### Scenario: Encrypted room allowed
- **WHEN** the room is encrypted, `neoment-url-previews-in-encrypted-rooms` is t and the user runs the preview command on a link
- **THEN** the preview is requested

#### Scenario: Unknown encryption
- **GIVEN** the room's encryption is unknown
- **WHEN** the user runs the preview command on a link
- **THEN** the room's `m.room.encryption` state is fetched first, and the preview is requested only when that fetch answers 404

#### Scenario: Unknown encryption fetch fails
- **GIVEN** the room's encryption is unknown
- **WHEN** the encryption fetch fails with a 500
- **THEN** no preview request is sent and the room's encryption stays unknown

### Requirement: Failed encryption checks
When the fetch of an unknown room encryption fails (a network error or an answer other than 200 or `404 M_NOT_FOUND`), the preview command SHALL say `Could not check whether the room is encrypted`. The failure SHALL be remembered per room until the client is reset: automatic previews SHALL NOT fetch that room's encryption again, while the preview command SHALL.

#### Scenario: Command when the check fails
- **GIVEN** the room's encryption is unknown
- **WHEN** the user runs the preview command on a link and the encryption fetch fails with a 500 or a network error
- **THEN** `Could not check whether the room is encrypted` is shown and no preview request is sent

#### Scenario: Failed check not repeated by automatic previews
- **GIVEN** `neoment-url-previews` is t, the room's encryption is unknown and its encryption fetch failed
- **WHEN** the room buffer re-renders or scrolls
- **THEN** no new encryption request is sent, and the preview command still sends one

#### Scenario: Reset forgets the failure
- **GIVEN** automatic previews stopped fetching a room's encryption after a failure
- **WHEN** the client is reset
- **THEN** the next automatic scan fetches it again

### Requirement: Re-render when the encryption is learned
When an encryption fetch changes the room's encryption, the room's buffers SHALL be re-rendered, so cached previews show at once.

#### Scenario: Room learned to be unencrypted
- **GIVEN** `neoment-url-previews` is t, a message's link has a cached preview and the room's encryption is unknown
- **WHEN** the encryption fetch answers `404 M_NOT_FOUND`
- **THEN** the room buffer re-renders and shows the preview block without waiting for another change

### Requirement: Preview link command
`b` in room and thread buffers SHALL preview a link of the message at point. On a link it SHALL preview that link. Elsewhere on a message it SHALL take the message's previewable links: one is used without asking, several are offered with `completing-read` (prompt `Preview link: `, candidates and order as for opening a link). `neoment-room-menu` SHALL list `b` "Preview link" in its Message group.

#### Scenario: On a link
- **WHEN** the cursor is on `docs` of `[docs](https://example.org) and https://b.example` and the user presses `b`
- **THEN** the preview of `https://example.org` is requested and nothing is asked

#### Scenario: One link elsewhere on the message
- **WHEN** the cursor is on the header line of a message whose only link is `https://example.org` and the user presses `b`
- **THEN** the preview of `https://example.org` is requested and nothing is asked

#### Scenario: Several links
- **WHEN** the cursor is off the links of `[a](https://a.example) and https://b.example` and the user presses `b`
- **THEN** the user is asked `Preview link: ` with the candidates `a — https://a.example` and `https://b.example`, in that order

#### Scenario: No link
- **WHEN** the message at point has no previewable link and the user presses `b`
- **THEN** `No link on this message` is shown and nothing is requested

#### Scenario: Minibuffer busy
- **WHEN** the message has several links, the minibuffer is already active and the user runs the command
- **THEN** nothing is asked and nothing is requested

#### Scenario: Menu entry
- **WHEN** the user opens `neoment-room-menu`
- **THEN** the Message group lists `b` "Preview link"

### Requirement: Preview command on a refused link
When the cursor is on a link that may not be previewed (see URLs sent for preview), the preview command SHALL say `This link cannot be previewed` and request nothing, without falling back to another link of the message.

#### Scenario: On a matrix.to link
- **WHEN** the cursor is on `https://matrix.to/#/#dev:s` of `see https://matrix.to/#/#dev:s and https://example.org` and the user presses `b`
- **THEN** `This link cannot be previewed` is shown and nothing is requested or asked

### Requirement: Preview link display
The preview SHALL be shown as the bold title, then the description, then the site name and URL, with whitespace runs collapsed and HTML entities decoded. In a GUI frame with posframe it SHALL appear in the popup near the cursor; otherwise in the echo area. An empty preview SHALL show `No preview available for URL`.

#### Scenario: Popup in a GUI frame
- **WHEN** the preview of `https://example.org` arrives with title `Example`, description `An example page.` and site `Example Inc`, in a GUI frame with the cursor still on the message
- **THEN** the popup near the cursor shows `Example` in bold, `An example page.`, and `Example Inc — https://example.org`

#### Scenario: Terminal frame
- **WHEN** the same preview arrives in `emacs -nw`
- **THEN** the echo area shows the title, description and site line

#### Scenario: Entities decoded
- **WHEN** the title is `Tom &amp; Jerry&#39;s`
- **THEN** it is shown as `Tom & Jerry's`

#### Scenario: Empty preview
- **WHEN** the server answers `{}` for `https://example.org`
- **THEN** `No preview available for https://example.org` is shown

#### Scenario: Request error
- **WHEN** the preview request fails with `502 M_UNKNOWN`
- **THEN** an error naming the failure is shown and the cursor does not move

### Requirement: Late preview results
A preview result that arrives after the cursor left the message it was requested for, or after its buffer stopped being the selected window's buffer, SHALL NOT be shown in a popup and SHALL NOT be shown in the echo area. A result MUST never move the cursor or use the minibuffer. The popup SHALL close when the next command moves the cursor off the message.

#### Scenario: Cursor moved away
- **WHEN** the user presses `b` on a message, then `n`, and the preview arrives afterwards
- **THEN** no popup and no echo-area text is shown and the cursor stays where `n` left it

#### Scenario: Popup closes on the next motion
- **WHEN** a preview popup is shown and the next command moves the cursor to another message
- **THEN** the popup is hidden when that command ends

### Requirement: Fetching message only while current
`Fetching preview...` SHALL be shown only while the cursor is still on the message and the minibuffer is not active, also when it follows an encryption fetch.

#### Scenario: Cursor left before the encryption answer
- **GIVEN** the room's encryption is unknown and the user pressed `b` on a message
- **WHEN** the cursor moves to another message, or the minibuffer becomes active, before the encryption fetch answers 404
- **THEN** the preview is requested and `Fetching preview...` is not shown

### Requirement: Preview popup replaced by other objects
While a preview popup is shown, moving the cursor onto a reaction, emoticon or link of the same message, other than the link the preview was shown for, SHALL replace the preview popup with that object's popup or URL.

#### Scenario: Another link or a reaction
- **WHEN** a preview popup is shown and the cursor moves to another link or a reaction of the same message
- **THEN** the URL of that link, or the popup of that reaction, replaces the preview popup

#### Scenario: Plain text and the previewed link keep it
- **WHEN** a preview popup is shown and the cursor moves to plain text of the message, or back onto the previewed link
- **THEN** the preview popup stays

### Requirement: Automatic URL previews
When `neoment-url-previews` is non-nil, the room buffer SHALL request previews for the messages that are in or near a window showing it, at most `neoment-url-preview-max-per-message` links per message, in message order. Messages far from every window SHALL NOT be requested. When `neoment-url-previews` is nil, rendering SHALL send no preview request.

#### Scenario: Option off
- **WHEN** `neoment-url-previews` is nil and a room with link messages is rendered
- **THEN** no preview request is sent

#### Scenario: Visible message
- **WHEN** `neoment-url-previews` is t and a visible message has the links `https://a.example` and `https://b.example`
- **THEN** only the preview of `https://a.example` is requested

#### Scenario: Scrolling reaches older messages
- **WHEN** `neoment-url-previews` is t and the user scrolls up to messages with links that were far from the window
- **THEN** their previews are requested once the scrolling stops

#### Scenario: Encrypted room
- **WHEN** `neoment-url-previews` is t, `neoment-url-previews-in-encrypted-rooms` is nil and the room is encrypted
- **THEN** no preview request is sent for its messages

### Requirement: URL preview block
With automatic previews, a message whose previewed link has a title or description SHALL show a block under its body: a bar, the bold title, and the description cut to `neoment-url-preview-description-lines` lines, in the `neoment-url-preview` face. The block SHALL be decoration, SHALL belong to its message for navigation and commands at point, and SHALL carry no link of its own.

#### Scenario: Block shown
- **WHEN** the preview of the visible message's link `https://example.org` arrives with title `Example` and a four-line description, and `neoment-url-preview-description-lines` is 2
- **THEN** a block under the message body shows `Example` in bold and the first two lines of the description

#### Scenario: Copy leaves the block out
- **WHEN** the user copies a message that shows a preview block
- **THEN** the kill ring receives only the message text

#### Scenario: Commands from the block
- **WHEN** the cursor is on a preview block and the user presses `r`
- **THEN** the reply targets the message the block belongs to

#### Scenario: Empty preview has no block
- **WHEN** the preview of the message's link is empty
- **THEN** no block is shown

#### Scenario: Not in reply quotes or redacted messages
- **WHEN** a reply quotes a message with a link, or a message with a link was redacted
- **THEN** no block is shown for the quoted link or for the redacted message

### Requirement: URL preview block keeps positions
A preview block appearing or a re-render with cached previews SHALL keep the cursor and window starts on the same message text, as Stable re-render requires. A re-render SHALL show the cached blocks again without a new request. An edit that removes the link SHALL remove the block.

#### Scenario: Block arrives above the cursor
- **WHEN** the cursor is on the reaction line of a message and that message's preview block appears
- **THEN** the cursor stays on the same reaction line and column

#### Scenario: Re-render uses the cache
- **WHEN** a message shows a preview block and the buffer re-renders
- **THEN** the block is shown again and no preview request is sent

#### Scenario: Edit removes the link
- **WHEN** a message with a preview block is edited so it no longer has a link
- **THEN** the block is gone after the re-render

### Requirement: Positions around a preview block
On a re-render, a cursor or window start on the line after a preview block (the reaction, thread or receipt line) SHALL stay after the block, and one on a block line SHALL stay on the same line and column of the block while the message still shows one.

#### Scenario: Cursor at the start of the line after a block
- **WHEN** the cursor is at column 0 of the reaction line under a preview block and the buffer re-renders
- **THEN** the cursor stays at column 0 of the reaction line

#### Scenario: Cursor on a block line
- **WHEN** the cursor is at column 5 of a description line of a preview block and the buffer re-renders
- **THEN** the cursor stays at column 5 of that description line

#### Scenario: Window start after or on a block
- **WHEN** a window starts on the reaction line under a preview block, or on a line of the block, and the buffer re-renders
- **THEN** the window still starts on that line

### Requirement: URL preview options
The `neoment` group SHALL define `neoment-url-previews` (boolean, default nil), `neoment-url-previews-in-encrypted-rooms` (boolean, default nil), `neoment-url-preview-max-per-message` (natural number, default 1) and `neoment-url-preview-description-lines` (natural number, default 2), and the face `neoment-url-preview`.

#### Scenario: Defaults
- **WHEN** no option is customised
- **THEN** no preview is fetched automatically, encrypted rooms get no previews, and the command still works in unencrypted rooms

### Requirement: Links of encrypted messages
A link in a message from an encrypted event, or in an encrypted edit of a message, SHALL be treated as a link in a room known to be encrypted, whatever is known of the room's encryption.

#### Scenario: Room believed to be unencrypted
- **WHEN** `neoment-url-previews` is t, `neoment-url-previews-in-encrypted-rooms` is nil, and a decrypted message with a link is shown in a room known to be unencrypted
- **THEN** no preview is requested for it, and `b` on the link says `URL previews are disabled in encrypted rooms`

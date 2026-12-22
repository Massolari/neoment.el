# Spec Delta

## MODIFIED Requirements

### Requirement: Offer to publish a room made public
When a request that made a room `public` succeeds and its previous rule was not `public`, the client SHALL ask, from the command loop, `Publish <room> in the room directory of <server>? `. Yes SHALL send `PUT /directory/list/room/<r>` with `{"visibility":"public"}` and show `Published <room> in the room directory`, recording that the room is in the directory; no SHALL send nothing. Errors SHALL follow Forbidden responses with the action `publish the room in the room directory`.

#### Scenario: Publish after making public
- **WHEN** `Dev` (`!r:s`) on server `s` becomes public and the user answers yes
- **THEN** `PUT /directory/list/room/!r:s` is sent with `{"visibility":"public"}` and `Published Dev in the room directory` is shown

#### Scenario: Decline publishing
- **WHEN** `Dev` becomes public and the user answers no
- **THEN** no directory request is sent

#### Scenario: Rule other than public
- **WHEN** `Dev` is invite only and the user changes its join rule to `Ask to join (knock)`
- **THEN** no publishing question is asked

#### Scenario: Published state recorded
- **WHEN** the user publishes `Dev` after making it public and the request succeeds
- **THEN** the room info buffer of `Dev` shows `Room directory: Published [V] toggle`

## ADDED Requirements

### Requirement: Local addresses fetch
The client SHALL be able to fetch the local addresses of a joined room with `GET /rooms/<r>/aliases` and record them, sorted. Errors SHALL leave them as they were, silently.

#### Scenario: Fetched local addresses
- **WHEN** the fetch of the local addresses of `Dev` answers `{"aliases":["#dev:s","#a:s"]}`
- **THEN** the room's local addresses are `#a:s` and `#dev:s`

### Requirement: Published addresses fetch
The client SHALL be able to fetch a joined room's `m.room.canonical_alias` with `GET /rooms/<r>/state/m.room.canonical_alias/` and apply it like the sync event, without a timeline message. A `404` SHALL record no main address and no alternatives. Other errors SHALL leave the published addresses as they were.

#### Scenario: Room without canonical alias event
- **WHEN** the fetch of the published addresses of `Dev` answers `404`
- **THEN** `Dev` has no main address and no alternative addresses

### Requirement: Directory visibility fetch
The client SHALL be able to fetch whether a joined room is in the room directory of the user's server with `GET /directory/list/room/<r>` and record its `visibility`. Errors SHALL leave it as it was, silently.

#### Scenario: Room in the directory
- **WHEN** the directory visibility fetch of `Dev` answers `{"visibility":"public"}`
- **THEN** `Dev` is recorded as published in the room directory

### Requirement: Add a local address
Adding an address SHALL read a localpart with the prompt `New address: #` (a leading `#` dropped; blank, `:` or whitespace asked again), then send `PUT /directory/room/#<localpart>:<server>` with `{"room_id":"<r>"}`, `<server>` being the user's server. It needs no power level.

#### Scenario: Add an address
- **WHEN** the user adds the address `dev` to `!r:s`, their server being `s`
- **THEN** `PUT /directory/room/#dev:s` is sent with `{"room_id":"!r:s"}`

#### Scenario: Leading hash
- **WHEN** the user answers `#dev` to `New address: #`
- **THEN** the address `#dev:<server>` is created

#### Scenario: Invalid localpart
- **WHEN** the user answers `dev team`
- **THEN** the localpart is asked again and nothing is sent

### Requirement: Add address result
On success the address SHALL be added to the room's local addresses when they are known, and the local addresses SHALL be fetched when they are unknown; the room info buffer SHALL be re-rendered and `Added <alias>` shown. A `409` answer SHALL show `<alias> is already taken`; other errors SHALL follow Forbidden responses with the action `add the address <alias>`.

#### Scenario: Address taken
- **WHEN** creating `#dev:s` answers `409`
- **THEN** `#dev:s is already taken` is shown as an error

#### Scenario: Unknown local addresses after adding
- **WHEN** the user adds `#dev:s` to `Dev`, whose local addresses are unknown
- **THEN** the local addresses are fetched and the room info buffer shows them, `#dev:s` included

### Requirement: Offer to publish a new address
After an address is added, when the user may send `m.room.canonical_alias`, the client SHALL fetch the current published addresses as before setting them, then ask, from the command loop, `Make <alias> the main address of <room>? ` when they have no main address, and otherwise `Publish <alias> as an alternative address of <room>? `. Yes SHALL send them with the new main address, or with the new address appended to the alternatives.

#### Scenario: First address becomes main
- **WHEN** the user adds `#dev:s` to `Dev`, which has no main address, may send `m.room.canonical_alias`, and answers yes
- **THEN** `m.room.canonical_alias` is sent with `alias` `#dev:s`

#### Scenario: No permission to publish
- **WHEN** the user adds an address to a room where they may not send `m.room.canonical_alias`
- **THEN** no publishing question is asked

### Requirement: Publishing question from fetched addresses
The publishing question after adding an address SHALL be chosen from the freshly fetched published addresses, never from the recorded ones (unknown or stale), so that an existing main address is never replaced.

#### Scenario: Stale record without a main address
- **WHEN** the user adds `#dev:s` to `Dev`, recorded without a main address (or with unknown published addresses), but the fetch answers `{"alias":"#main:s"}`, and the user answers yes
- **THEN** `Publish #dev:s as an alternative address of Dev? ` is asked and `m.room.canonical_alias` is sent with `alias` `#main:s` and `alt_aliases` `["#dev:s"]`

### Requirement: Remove a local address
Removing an address SHALL take the address at point, else read one of the room's local addresses with `completing-read` (fetched first when unknown; `<room> has no local addresses` when there are none). It SHALL confirm with `Remove the address <alias>? ` and send `DELETE /directory/room/<alias>`.

#### Scenario: Remove the address at point
- **WHEN** the user removes `#old:s` from its line and confirms
- **THEN** `DELETE /directory/room/#old:s` is sent

#### Scenario: Declined
- **WHEN** the user answers no to `Remove the address #old:s? `
- **THEN** nothing is sent

### Requirement: Remove address result
On success the address SHALL leave the room's local addresses, the buffer re-render and `Removed <alias>` show. Errors SHALL follow Forbidden responses with the action `remove the address <alias>`; the server decides who may remove it.

#### Scenario: Someone else's address
- **WHEN** deleting `#x:s` fails with `M_FORBIDDEN` and `You don't have permission`
- **THEN** `Not allowed to remove the address #x:s in Dev: You don't have permission` is shown

### Requirement: Removed address unpublished
After an address is removed, the client SHALL fetch `m.room.canonical_alias` and, when it still publishes the address and the user may send that event, send it again without the address.

#### Scenario: Removed main address
- **WHEN** the user removes `#dev:s`, the room's main address, the server leaves it in `m.room.canonical_alias`, and the user may send that event
- **THEN** `m.room.canonical_alias` is sent without `alias`

### Requirement: Published addresses permission
Before prompting to set the main address or the alternatives, the client SHALL check that the user may send `m.room.canonical_alias` (see `room-permissions`), and otherwise show `You need power level <n> to change the published addresses in <room>` and send nothing.

#### Scenario: Regular member
- **WHEN** a user at level 0 in a room with default power levels sets the main address
- **THEN** `You need power level 50 to change the published addresses in <room>` is shown and nothing is fetched

### Requirement: Published addresses fetched before prompting
Before prompting to set the main address or the alternatives, the client SHALL fetch the current `m.room.canonical_alias` and the local addresses, and prompt from the command loop. When the canonical alias fetch fails other than with `404`, it SHALL show `Failed to fetch the addresses of <room>: <error>` and stop.

#### Scenario: Stale published addresses
- **WHEN** the room's recorded main address is `#old:s` but the fetch answers `{"alias":"#new:s"}`
- **THEN** the prompt's default is `#new:s`

### Requirement: Set the main address
The main address SHALL be read with `completing-read` (`Main address of <room>: `) over the local and published addresses, plus `No main address` when one is set, any typed address accepted, the current main address being the default. The address at point SHALL be used without a prompt when the command is run for it.

#### Scenario: Choose the main address
- **WHEN** `Dev` has local addresses `#a:s` and `#dev:s` and main address `#dev:s`
- **THEN** the prompt offers `#a:s`, `#dev:s` and `No main address`, `#dev:s` being the default

#### Scenario: Typed address
- **WHEN** the user types `#dev:other` at the prompt
- **THEN** it is accepted as the main address

#### Scenario: Not an address
- **WHEN** the user types `dev`
- **THEN** `Not a room address: dev` is shown and nothing is sent

### Requirement: Main address request
Setting the main address SHALL send `m.room.canonical_alias` with the chosen `alias` (left out for `No main address`) and the current alternatives, minus the chosen address. An unchanged answer SHALL show `Main address of <room> is unchanged` and send nothing.

#### Scenario: Alternative made main
- **WHEN** `Dev` has main `#a:s` and alternative `#b:s` and the user picks `#b:s`
- **THEN** `{"alias":"#b:s","alt_aliases":[]}` is sent

#### Scenario: Clear the main address
- **WHEN** the user picks `No main address` in a room whose alternatives are `#b:s`
- **THEN** `{"alt_aliases":["#b:s"]}` is sent

### Requirement: Set the alternative addresses
The alternatives SHALL be read with `completing-read-multiple` (`Alternative addresses of <room>: `) over the local and published addresses other than the main address, any typed address accepted, starting with the current alternatives. An empty answer SHALL remove all alternatives.

#### Scenario: Add an alternative
- **WHEN** `Dev` has main `#dev:s`, alternative `#d:s` and local `#x:s`, and the user answers `#d:s,#x:s`
- **THEN** `{"alias":"#dev:s","alt_aliases":["#d:s","#x:s"]}` is sent

#### Scenario: Unchanged alternatives
- **WHEN** the user answers with the current alternatives in another order
- **THEN** `Alternative addresses of <room> are unchanged` is shown and nothing is sent

### Requirement: Publish or unpublish one address
The client SHALL be able to publish one address as an alternative, or unpublish it (dropping it as main or alternative), sending `m.room.canonical_alias` with the rest unchanged, after the permission check and fetch of the published addresses.

#### Scenario: Unpublish the main address
- **WHEN** the user unpublishes `#dev:s`, the main address of a room with alternative `#d:s`
- **THEN** `{"alt_aliases":["#d:s"]}` is sent

### Requirement: Published addresses result
On success the room's published addresses SHALL be updated at once, the room info buffer re-rendered, and `Changed the published addresses of <room>` shown. Errors SHALL follow Forbidden responses with the action `change the published addresses`.

#### Scenario: Address of another room
- **WHEN** the request fails with `M_BAD_ALIAS` and `Room alias #x:s does not point to the room`
- **THEN** `Failed to change the published addresses: Room alias #x:s does not point to the room` is shown

### Requirement: Toggle the room directory
Toggling the room directory SHALL fetch the room's directory visibility, then ask, from the command loop, `Publish <room> in the room directory of <server>? ` when it is not published, or `Remove <room> from the room directory of <server>? ` when it is, and on yes send `PUT /directory/list/room/<r>` with `{"visibility":"public"}` or `{"visibility":"private"}`. A failed fetch SHALL show `Failed to fetch the directory visibility of <room>: <error>`.

#### Scenario: Publish a room
- **WHEN** `Dev` is not in the directory of `s` and the user toggles it and answers yes
- **THEN** `PUT /directory/list/room/!r:s` is sent with `{"visibility":"public"}`

#### Scenario: Remove a room
- **WHEN** `Dev` is in the directory and the user toggles it and answers yes
- **THEN** `{"visibility":"private"}` is sent

### Requirement: Publishing a room that is not public
When the room's join rule is known and is not `public`, the publish question SHALL read `<room> is not public. Publish it in the room directory of <server> anyway? `.

#### Scenario: Invite-only room
- **WHEN** `Dev` is invite only and the user toggles it into the directory
- **THEN** `Dev is not public. Publish it in the room directory of s anyway? ` is asked

### Requirement: Room directory toggle result
On success the room's directory visibility SHALL be updated, the room info buffer re-rendered, and `Published <room> in the room directory` or `Removed <room> from the room directory` shown. Errors SHALL follow Forbidden responses with the action `publish the room in the room directory` or `remove the room from the room directory`; the server decides who may.

#### Scenario: Server refuses
- **WHEN** publishing fails with `M_FORBIDDEN`
- **THEN** `Not allowed to publish the room in the room directory in Dev: <message>` is shown

### Requirement: Address commands need a joined room
The address and directory commands SHALL show `Only available in joined rooms` for a room that is not joined, and send nothing.

#### Scenario: Invite
- **WHEN** the user adds an address to a room they are invited to
- **THEN** `Only available in joined rooms` is shown

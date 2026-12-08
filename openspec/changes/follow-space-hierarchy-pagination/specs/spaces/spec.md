# Spec Delta

## MODIFIED Requirements

### Requirement: Space buffer
Opening a space SHALL show the buffer `*neoment-space: <name>*`, without the space ID, with initial content `Loading space...`. It SHALL then fetch `GET /_matrix/client/v1/rooms/<space>/hierarchy`. On failure of a current load (see "Stale hierarchy loads") it shows `Failed to fetch space hierarchy: <e>`.

#### Scenario: Hierarchy fails
- **WHEN** the hierarchy request of a current load returns 403
- **THEN** `Failed to fetch space hierarchy: <e>` is shown

#### Scenario: Space buffer name
- **WHEN** the user opens space `!sp:s`, named `Neovim Brasil`
- **THEN** the buffer is named `*neoment-space: Neovim Brasil*`

## ADDED Requirements

### Requirement: Hierarchy pagination
Every load of the space buffer SHALL fetch all pages of the hierarchy. While a response has `next_batch`, the next page SHALL be requested with the query `from=<next_batch>`. The `rooms` of all pages, in page order, SHALL be rendered once, after the last page; until then the buffer keeps its content. The last page is defined by "Hierarchy paging end". A failure on any page shows `Failed to fetch space hierarchy: <e>` and leaves the buffer unchanged.

#### Scenario: Two pages
- **WHEN** the first hierarchy response lists `!sp:s` and `!geral:s` with `next_batch` `t1`, and the request with `from=t1` lists `!dev:s` without `next_batch`
- **THEN** exactly two hierarchy requests are sent, the second with `from=t1`, and the tree shows both `geral` and `dev`

#### Scenario: Nothing rendered before the last page
- **WHEN** the first page has `next_batch` and the second page has not arrived
- **THEN** the buffer still shows `Loading space...`

#### Scenario: Rooms of a later page are actionable
- **WHEN** `!dev:s` arrived only on the second page and the user moves point to its line and presses `d`
- **THEN** the remove action targets `!dev:s`

#### Scenario: Later page fails
- **WHEN** a reload's first page has `next_batch` and the request with `from` returns 500
- **THEN** `Failed to fetch space hierarchy: <e>` is shown and the buffer keeps the previous tree

#### Scenario: Single page
- **WHEN** the first response has no `next_batch`
- **THEN** exactly one hierarchy request is sent, without `from`, and the tree is rendered

### Requirement: Hierarchy paging end
A page SHALL be the last page of a load when its `next_batch` is absent, empty, or equal to a `from` already sent in the same load, or when it lists no `rooms`.

#### Scenario: Repeated token
- **WHEN** the request with `from=t1` answers with `next_batch` `t1` again
- **THEN** no further hierarchy request is sent and the accumulated rooms are rendered

#### Scenario: Token cycle
- **WHEN** the request with `from=t1` answers with `next_batch` `t2`, and the request with `from=t2` answers with `next_batch` `t1`
- **THEN** no second request with `from=t1` is sent and the rooms of the three pages are rendered

#### Scenario: Empty next_batch
- **WHEN** the first response has `next_batch` `""`
- **THEN** exactly one hierarchy request is sent and the tree is rendered

#### Scenario: Page without rooms
- **WHEN** the request with `from=t1` answers with no `rooms` and `next_batch` `t2`
- **THEN** no request with `from=t2` is sent and the rooms received so far are rendered

### Requirement: Stale hierarchy loads
A hierarchy load SHALL stop, sending no further page request, rendering nothing and showing no message, when its buffer was killed or a newer load of the same buffer started after it.

#### Scenario: Buffer killed while paging
- **WHEN** the first page has `next_batch` and the buffer is killed before it arrives
- **THEN** no request with `from` is sent and no message is shown

#### Scenario: Buffer killed between pages
- **WHEN** the first page arrived, the buffer is killed, and the second page then arrives with `next_batch`
- **THEN** no error occurs and no further request is sent

#### Scenario: Newer reload started while paging
- **WHEN** a load is waiting for its second page and the user presses `g`, and the older load's page arrives after the newer load started
- **THEN** the older load sends no further request and does not render, and only the newer load renders the tree

#### Scenario: Superseded load fails
- **WHEN** a load waiting for its second page is superseded by a newer load and its page request then returns 500
- **THEN** no `Failed to fetch space hierarchy: <e>` is shown and no further request is sent

#### Scenario: Action reload while paging
- **WHEN** a load is waiting for its second page and toggling a suggested room succeeds, starting a newer load, and the older load's second page then arrives
- **THEN** the older page is dropped: nothing is rendered and no further request is sent

#### Scenario: Older single-page response arrives late
- **WHEN** two reloads are in flight and the older one's response arrives after the newer one rendered
- **THEN** the buffer keeps the newer tree

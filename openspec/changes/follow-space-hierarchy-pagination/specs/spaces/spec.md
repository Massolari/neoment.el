# Spec Delta

## ADDED Requirements

### Requirement: Hierarchy pagination
Every load of the space buffer SHALL fetch all pages of the hierarchy. While a response has `next_batch`, the next page SHALL be requested with the query `from=<next_batch>`. The `rooms` of all pages, in page order, SHALL be rendered once, after the page without `next_batch`; until then the buffer keeps its content. A `next_batch` equal to the `from` just sent ends the paging. A failure on any page shows `Failed to fetch space hierarchy: <e>` and leaves the buffer unchanged.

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

#### Scenario: Repeated token
- **WHEN** the request with `from=t1` answers with `next_batch` `t1` again
- **THEN** no further hierarchy request is sent and the accumulated rooms are rendered

#### Scenario: Single page
- **WHEN** the first response has no `next_batch`
- **THEN** exactly one hierarchy request is sent, without `from`, and the tree is rendered

### Requirement: Stale hierarchy loads
A hierarchy load SHALL stop, sending no further page request, rendering nothing and showing no message, when its buffer was killed or a newer load of the same buffer started after it.

#### Scenario: Buffer killed while paging
- **WHEN** the first page has `next_batch` and the buffer is killed before it arrives
- **THEN** no request with `from` is sent and no message is shown

#### Scenario: Newer reload started while paging
- **WHEN** a load is waiting for its second page and the user presses `g`, and the older load's page arrives after the newer load started
- **THEN** the older load sends no further request and does not render, and only the newer load renders the tree

#### Scenario: Older single-page response arrives late
- **WHEN** two reloads are in flight and the older one's response arrives after the newer one rendered
- **THEN** the buffer keeps the newer tree

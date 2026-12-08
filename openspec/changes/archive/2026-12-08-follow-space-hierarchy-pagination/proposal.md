# Proposal

## Why

The `/_matrix/client/v1/rooms/<space>/hierarchy` endpoint is paginated, but the space buffer sends a single request and renders only its first page. In a large space (or one with many nested sub-spaces) part of the tree is missing, and the rooms of later pages cannot be opened, joined, removed or marked as suggested from the space buffer (issue #157).

## What Changes

- Loading the space buffer (opening it, `g`, or the reload after adding, removing or toggling a suggested room) follows the response's `next_batch`: while it is present, the next page is requested with `from=<next_batch>`, and the `rooms` of every page are accumulated.
- The tree is rendered once, after the last page (the one without `next_batch`). Until then the buffer keeps its current content (`Loading space...` on first open, the previous tree on a reload).
- The paging stops, rendering nothing and showing nothing, when the buffer was killed or a newer load of the same buffer started in the meantime. This also stops an older, slower load from overwriting a newer one, which can happen today with a single request.
- A failure on any page shows `Failed to fetch space hierarchy: <e>` and leaves the buffer unchanged; no partial tree is rendered.
- An empty `next_batch`, a `next_batch` already sent in the same load (including cycles such as `t1` -> `t2` -> `t1`), or a page without `rooms` ends the paging, so a misbehaving server cannot cause an endless loop.
- A failure of a load that was superseded or whose buffer was killed is no longer reported; `Failed to fetch space hierarchy: <e>` is shown only for the current load.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `spaces`: new "Hierarchy pagination", "Hierarchy paging end" and "Stale hierarchy loads" requirements, so the space buffer fetches every page of the hierarchy before rendering and drops loads that were superseded or whose buffer was killed. The existing "Space buffer" requirement is modified so its failure message applies to a current load only.

## Impact

- `neoment-space.el`: `neoment-space-reload` (paging, a per-buffer load counter for staleness) and `neoment-space--tree` (rooms indexed by id, so the tree of a large accumulated hierarchy builds in linear time).
- `test/neoment-space-info-test.el`: new tests for multi-page hierarchies, killed buffers, superseded reloads and later-page errors.
- No new dependencies and no key binding changes; everything stays driven from point and the existing keys.

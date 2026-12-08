# Design

## Context

`neoment-space-reload` (`neoment-space.el`) fetches the power levels of a joined space when unknown, then sends one `GET /_matrix/client/v1/rooms/<space>/hierarchy` through `neoment-api-request`. The callback checks only `buffer-live-p`, stores `rooms` in `neoment-space--hierarchy`, renders with `neoment-space--insert` (which keeps the line of point), and starts the avatar fetch. It is called on open, by `g` (`revert-buffer-function`), and after add / remove / toggle-suggested succeed. `neoment-api-request` already accepts `:query` (an alist, as used by the room timeline's `/messages` paging), so `from` needs no HTTP-layer change. See proposal.md for the motivation.

## Goals / Non-Goals

**Goals:**
- Follow `next_batch` until absent and render the union of all pages once.
- Make every load of a buffer cancel older in-flight loads of the same buffer.

**Non-Goals:**
- Progressive rendering of partial trees, or a progress indicator.
- Changing `limit` / `max_depth` / `suggested_only` (the server defaults stay).
- Paging anything else in the space buffer (power levels, avatar).

## Decisions

### Per-buffer load counter for staleness
Add `neoment-space--load` (buffer-local integer). `neoment-space-reload` increments it and captures the new value; every page callback first checks `(buffer-live-p buffer)` and that the buffer's counter still equals the captured value, and otherwise returns without doing anything (no next request, no render, no message). This mirrors the generation pattern already used in `neoment-sync.el` and `neoment-auth.el`.

Alternative: store the in-flight `next_batch` token and compare it. Rejected: two loads can legitimately hold the same token (the first page has none), so it cannot tell them apart.

Side effect, intended: today an older single-request reload that arrives after a newer one overwrites the newer tree; the counter fixes that too. A failure of a stale or killed load is no longer reported (today a 403 for a killed buffer still shows a message); that is consistent with "stop if the buffer was killed".

### Accumulate, then render once
A local recursive helper (e.g. `neoment-space--fetch-page`, taking the buffer, space id, load value, `from` token and the accumulated rooms) sends one page request, appends the page's `rooms` to the accumulator, and either requests the next page or, when `next_batch` is absent, does what the current callback does with the full list (set `neoment-space--hierarchy`, render via `neoment-space--insert`, compute the avatar, fetch it). Accumulate with `append` in page order, so the root (first entry of page one) stays first, which `neoment-space--avatar-url` and the tree builder already expect. Duplicate room entries across pages are harmless: the tree builder looks rooms up by id (first entry wins) and lists each once. Since every page is accumulated, the tree builder indexes the rooms by id in a hash table once, so building the tree stays linear in the number of rooms.

Alternative: render after each page. Rejected: the tree would grow and reorder while the keyboard-only user is navigating it, point would jump, and actions on a partial tree could run against a stale view.

### Errors on any page
On error, if the load is not stale, show `Failed to fetch space hierarchy: <e>` and stop without rendering. The buffer keeps what it had, so a reload failure never replaces a full tree with a partial one.

### Loop guard
The load keeps the list of `from` tokens it has already sent. A page ends the paging when its `next_batch` is absent, not a string, empty, or one of those tokens (which covers a server returning the same token forever and cycles such as `t1` -> `t2` -> `t1`), or when it lists no `rooms` (a server that keeps handing out new tokens without progress). No page cap is added since the server bounds pages by its own `limit`.

### Power levels unchanged
`neoment-room--fetch-power-levels` stays at the start of `neoment-space-reload`, once per load, not per page.

## Risks / Trade-offs

- [Very large spaces take several round-trips before anything new appears] → The previous content (or `Loading space...`) stays visible and usable meanwhile; acceptable for a severity-low fix.
- [A server that keeps returning new, distinct tokens with rooms on every page would still page on] → Not observed in the spec'd behavior of Synapse/Conduit; repeated tokens, cycles and empty pages are stopped by the loop guard, and the stale-load check stops any load as soon as the user reloads or kills the buffer.
- [Tests mock HTTP by URL] → Page requests are distinguished by the `:query` `from` value in the mock, which `neoment-test-with-http` already records.

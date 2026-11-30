# Proposal

## Why

A temporary failure (network error, timeout, 5xx) while fetching a replied event or a user's display name permanently dropped the reply preview or cached the user id as the name (issue #25). The failure was treated as final, so a later successful fetch never happened.

## What Changes

- Only HTTP 403 and 404 (`M_FORBIDDEN`, `M_NOT_FOUND`) are final for a replied-event fetch: the reply is dropped. Any other failure keeps the reply placeholder, and the next reply to the same event fetches again.
- A display-name fetch that fails for a non-final reason stores no marker, and the fetch is retried after a 60 s cooldown (`profile-retry-at`).
- Client reset also clears the display-name retry table.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: Replies and Display names requirements define final vs. transient fetch failures.
- `session-management`: the reset requirement also clears the display-name retry table.

## Impact

`neoment-events.el` and `test/neoment-events-test.el` (already implemented in PR #64, closes #25).

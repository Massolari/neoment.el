# Design

## Decisions

- `neoment-events--definite-error-p` classifies an error as final only for HTTP 403/404 (`M_FORBIDDEN`/`M_NOT_FOUND`). Everything else, including other 4xx, is transient: a bounded, harmless retry is preferable to a permanent loss.
- Reply fetch: a transient failure sets `:failed` on the shared placeholder entry and keeps its waiting list. The flag is cleared before each refetch, so there are no duplicate in-flight requests, and a successful retry fills every waiting reply. No timer drives it; the retry happens when another reply to the same event is processed.
- Display name: a transient failure removes the in-flight marker and records a retry time in `profile-retry-at`; fetches are gated for 60 s. The `eq client` guard is kept in both callbacks.
- `neoment-events-reset-caches` clears `profile-retry-at` with the other caches.

## Risks

- A failed placeholder with no further reply to the event stays in its loading state (accepted; no timer).
- `profile-retry-at` entries are not removed after a later success (one float per user; cleared on reset).

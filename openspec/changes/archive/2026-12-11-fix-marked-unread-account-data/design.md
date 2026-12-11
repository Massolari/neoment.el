# Design

## Context

See proposal.md - Why. Relevant current code:

- `neoment-api-send-event` (`neoment-http.el`) does `PUT /rooms/<r>/send/<type>/<txn>`. Both marked-unread writers use it: `neoment-room-mark-read` (`neoment-room.el`) with `{unread: :false}` and a callback that ignores the result, and `neoment-rooms-toggle-read` (`neoment-rooms.el`) with `{unread: t}` and a callback that reports errors with `neoment-notify--error`.
- `neoment-api-set-tag` already builds a per-user room path: `/_matrix/client/v3/user/%s/rooms/%s/tags/%s` with `neoment-api-encode` on each segment.
- `neoment-sync--process-joined-room` feeds the room's `account_data.events`, `state.events` and `timeline.events` through the same `neoment-events-handle`, whose `pcase` applies `m.marked_unread` regardless of where the event came from. The state block is already told apart with the dynamic variable `neoment-events--state-block`.
- `neoment-api-set-read-markers` clears the local `unread` flag for every caller, but nothing clears it on the server when `r` marks a room as read from the list.
- The local `unread` flag is saved in the compact room cache (`neoment-storage.el`).

## Goals / Non-Goals

**Goals:**
- One generic helper for per-user room account data, reused by both writers.
- Failures of the flag writes are visible, following the existing `Failed to ... : <e>` convention.
- The flag is read only from account data, with MSC2867's unstable type as a fallback.

**Non-Goals:**
- Writing `com.famedly.marked_unread`. Only the stable type is written.
- Handling failures of the automatic `read_markers` request (its callback also ignores errors; separate concern).
- Restricting other account-data types (`m.fully_read`, `m.tag`) to the account data block. They have the same leak path but no client sends them as timeline events in practice.
- Removing the stray `m.marked_unread` timeline events already sent; they are harmless once ignored.

## Decisions

### Helper `neoment-api-set-room-account-data (room-id type content callback)`
Does `PUT /_matrix/client/v3/user/<enc user>/rooms/<enc room>/account_data/<enc type>` with `:json content` and passes the raw result (`(:ok ...)` or `(:error ...)`) to CALLBACK, like `neoment-api-set-tag`. Placed next to `neoment-api-set-tag`.
- Alternative: a marked-unread specific helper (`neoment-api-set-marked-unread room-id flag cb`). Rejected as the primary API because a generic helper is what the issue asks for and costs nothing extra; call sites pass the content alist themselves (`'((unread . t))` / `'((unread . :false))`, `:false` encoding to JSON `false` as today).
- Alternative: build the path with `neoment-api-room-path`. Not applicable: that helper only builds `/rooms/<r>/...` paths.

### Error handling
- `neoment-rooms-toggle-read` (mark as unread): keep the existing callback; it already reports `Failed to mark room '<n>' as unread: <e>` and sets the local flag only on success.
- `neoment-rooms-toggle-read` (mark as read, room had `unread` = t): send the account data clear in parallel with the private receipt. On error report `Failed to mark room '<n>' as read: <e>`. The local flag is cleared optimistically by `neoment-api-set-read-markers` as today.
- `neoment-room-mark-read`: clear the local flag first (as today, so the UI is responsive and the function is idempotent), then on error call `neoment-notify--error` with `Failed to mark room '<n>' as read: <e>`. Do not restore the flag: `neoment-room-mark-read` runs after every update of a visible buffer, so restoring it would retry and re-report on every sync. The server keeps `unread: true`, so the flag returns on a later fresh sync and the next visit retries. This matches the explicit-action convention (`neoment-notify--error` + `neoment-http-error-message`) used across `neoment-rooms.el`, `neoment-space.el` and `neoment-media.el`.
- Alternative: silent failure (status quo for automatic actions such as read markers). Rejected: the issue explicitly calls out the silent failure, and with account data a failure should be rare (no power-level check), so a message is not noisy.

### Reading: only from account data, stable over unstable
- Add a dynamic variable `neoment-events--account-data`, bound to non-nil by `neoment-sync--process-joined-room` around its `account_data.events` loop, mirroring `neoment-events--state-block`.
- In `neoment-events-handle`, the `"m.marked_unread"` and `"com.famedly.marked_unread"` branches set `unread` only when that variable is non-nil; otherwise they return nil (no change, no re-render). Timeline events of these types still go through the normal duplicate tracking and are otherwise ignored.
- Precedence: before the loop, `neoment-sync--process-joined-room` checks whether the batch contains an `m.marked_unread` event; if so it skips `com.famedly.marked_unread` events of that batch. Across batches the latest write wins, which is what an incremental sync means.
- Alternative: tell account data apart by the missing `event_id`. Rejected: implicit and fragile, and tests build account-data events with ids.
- Alternative: keep a per-room "stable seen" flag so the unstable type is ignored forever once the stable one is seen. Rejected: needs a new room slot and cache field for little gain.

## Risks / Trade-offs

- [Cached `unread` = t set by the old timeline path, or by another member's timeline event] → Self-heals: entering the room clears it with the new account-data write; a fresh sync without the account data leaves the cached value until then. No cache migration.
- [Servers older than Matrix v1.12 or with MSC2867 unsupported] → Room account data of any type is accepted by every spec-compliant server, so the write succeeds; only other clients' reading depends on support.
- [Existing test `neoment-events-account-data-and-state` calls `neoment-events-handle` directly with `m.marked_unread`] → It must bind `neoment-events--account-data` (or go through sync processing); update it and add a negative case.
- [Mark-read failure message on every room entry while the server keeps rejecting] → Only once per visit, because the local flag stays cleared.

## Migration Plan

No data migration. Rollback is reverting the change; the account data written meanwhile is harmless to the old code (which reads it).

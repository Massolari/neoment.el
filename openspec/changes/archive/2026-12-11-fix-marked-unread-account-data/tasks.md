# Tasks

## 1. Room account data helper

- [x] 1.1 Add `neoment-api-set-room-account-data (room-id type content callback)` to `neoment-http.el` next to `neoment-api-set-tag`: `PUT /_matrix/client/v3/user/<enc user>/rooms/<enc room>/account_data/<enc type>` with `:json content`, passing the raw result to CALLBACK. Verify with a new ERT test (e.g. in `test/neoment-rooms-test.el` or `test/neoment-actions-test.el`, using `neoment-test-with-http`) that checks `:method` is `put`, the URL is `https://hs.example/_matrix/client/v3/user/%40me%3As/rooms/%21r%3As/account_data/m.marked_unread`, the `:json` body, and that an `(:error ...)` result reaches the callback unchanged.

## 2. Writers

- [x] 2.1 In `neoment-rooms-toggle-read` (`neoment-rooms.el`), replace the `neoment-api-send-event` mark-as-unread call with `neoment-api-set-room-account-data room-id "m.marked_unread" '((unread . t)) ...`, keeping the existing success and `Failed to mark room '<n>' as unread: <e>` handling. Update `neoment-rooms-direct-read-status` in `test/neoment-rooms-test.el` to assert method `put`, the account data URL and `((unread . t))`, and that no `/send/` URL was requested; add a failure test that asserts the error message and that the room stays read.
- [x] 2.2 In the mark-as-read branch of `neoment-rooms-toggle-read`, when `(neoment-room-unread room)` is `t` before the receipt, also call the helper with `'((unread . :false))` and report `Failed to mark room '<n>' as read: <e>` on error. Verify with a test that a room marked unread (no counts) gets both the `read_markers` request and the account data `PUT` with `((unread . :false))`, and that a room with only counts gets no account data request.
- [x] 2.3 In `neoment-room-mark-read` (`neoment-room.el`), replace the `neoment-api-send-event` call with the helper and `'((unread . :false))`; on error call `neoment-notify--error` with `Failed to mark room '<n>' as read: <e>` (name from `neoment-room-display-name`), without restoring the local flag; on success keep `neoment-rooms-schedule-refresh`. Update `neoment-room-mark-read` in `test/neoment-room-test.el` to assert method `put` and the full account data URL instead of `/send/m.marked_unread/`; add a test where the request fails that asserts the error message and that a second `neoment-room-mark-read` sends no further account data request.

## 3. Reading the flag

- [x] 3.1 Add `defvar neoment-events--account-data` in `neoment-events.el` (documented like `neoment-events--state-block`). In `neoment-events-handle`, apply `"m.marked_unread"` and `"com.famedly.marked_unread"` to `unread` (true only when `content.unread` is `t`) only when it is non-nil; otherwise make no change and return nil. Update `neoment-events-account-data-and-state` in `test/neoment-events-test.el` to bind the variable for the account-data events, and add tests that a timeline `m.marked_unread {unread:true}` leaves `unread` nil and that `com.famedly.marked_unread` sets it under the binding.
- [x] 3.2 In `neoment-sync--process-joined-room` (`neoment-sync.el`), bind `neoment-events--account-data` to `t` around the `account_data.events` loop and skip `com.famedly.marked_unread` events when the same list holds an `m.marked_unread` event. Verify with sync tests in `test/neoment-sync-test.el`: stable-only, unstable-only, both types in either order (stable wins), and an `m.marked_unread` in `timeline.events` that does not mark the room unread.

## 4. Integration check

- [x] 4.1 Confirm no remaining `m.marked_unread` use goes through `neoment-api-send-event` (`grep -n 'marked_unread' *.el`), then run `make test` and the lint target from the `Makefile` and verify both pass.

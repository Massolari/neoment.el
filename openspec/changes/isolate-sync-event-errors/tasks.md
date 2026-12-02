# Tasks

## 1. Per-event isolation in neoment-events.el

- [x] 1.1 In `neoment-events.el`, add `neoment-events-skip-function` (defvar, default a function that shows `[Neoment] Skipped an event in <room-id> that failed to process: <error>` at level `warn` via `neoment-notify--message`) and the macro `neoment-events--guard (room event &rest body)` using `condition-case-unless-debug` on `error`, per design decisions 1 and 5. Verify with `make compile` (no warnings).
- [x] 1.2 In `neoment-events-handle-multiple`, drop non-`consp` entries before sorting (reporting each through the skip function), make the comparator treat a non-number `origin_server_ts` as 0, and wrap each `neoment-events-handle` call and each pending-event release in `neoment-events--guard`, per design decision 2. Verify with new ERT tests in `test/neoment-events-test.el`, each binding `debug-on-error` to nil: (a) a batch with valid message A, an event that signals (stub `neoment-events-handle` via `cl-letf` to signal for one event id), and valid message B applies A and B and calls the skip function once; (b) a batch with `"oops"` and a valid message applies the message; (c) a batch with timestamps `"x"` and `100` applies both. Confirm (b) and (c) fail on the old code.
- [x] 1.3 Add an ERT test in `test/neoment-room-test.el` (next to the `neoment-room-load-history` tests, ~line 977) for the "Bad event in paginated history" scenario: a history page with A, a signaling event, and B adds A and B and produces exactly one `warn` message starting with `[Neoment] Skipped an event in !r:s`.

## 2. Per-event and per-room isolation in neoment-sync.el

- [x] 2.1 Guard each event in the room `account_data` loop of `neoment-sync--process-joined`, the invite-state loop of `--process-invited`, `--process-account-data` and `--process-presence` with `neoment-events--guard`, per design decision 3. Verify with an ERT test in `test/neoment-sync-test.el`: a global `account_data` list with an event that signals followed by a valid `m.push_rules` replaces the push rules (scenario "Bad global account data event").
- [x] 2.2 Guard each room's body in `--process-invited`, `--process-joined` and `--process-left`; a failed joined room still lands in the changed list, per design decision 4. Verify with an ERT test: room `!bad:s` whose processing signals outside its events (for example stub `neoment-notify-room-counts-changed` to signal for `!bad:s`) and room `!good:s` with a new message — `!good:s` has the message, `neoment-sync-process` returns both ids, no `Error syncing` message.
- [x] 2.3 In `neoment-sync-process`, let-bind `neoment-events-skip-function` to a collector and, after processing, show one `warn` `Skipped <n> event(s) that failed to process: <room-id> <event-id>: <error>` when anything was skipped, per design decision 5. Verify with an ERT test: two signaling events in one response give exactly one message starting with `[Neoment] Skipped 2 event(s) that failed to process: `, and a clean response gives none.
- [x] 2.4 In `neoment-sync--handle`, keep the plain `condition-case`, and in its handler store the response's `next_batch` before calling `neoment-sync--error`, per design decision 6. Verify with an ERT test that stubs `neoment-sync-process` to signal on a response with `next_batch` `s2`: an `Error syncing:` message is shown, the client token is `s2`, and a retry is scheduled.
- [x] 2.5 Update `neoment-sync-processing-error-continues` (`test/neoment-sync-test.el:107`): with `debug-on-error` nil, a timeline `[42, <valid message>]` with `next_batch` `s2` now applies the message, shows no `Error syncing:` message, stores token `s2`, and schedules `0` (scenarios "Bad timeline event among good ones" and "Non-object entry in an events array"). Add a test with `debug-on-error` bound to `t` and a stub `debugger` that records its arguments and quits, where a stubbed timeline event signals: the debugger is entered with the error before the per-event guard's handler runs, and nothing is skipped.

## 3. Specs and checks

- [x] 3.1 Update the Commentary of `neoment-sync.el` (lines 22-25) to say failing events and rooms are skipped and reported, and that the token always advances. Verify by reading it against the matrix-sync delta.
- [x] 3.2 Run `make test`, `make compile` and `make lint`; verify all pass with no new warnings.

## 4. Review fixes

- [x] 4.1 Wrap the processing in `neoment-sync--handle` in `unwind-protect` so a non-local exit (such as quitting the debugger opened by `debug-on-error`) schedules a retry after `neoment-sync--retry-delay` when nothing was scheduled and the loop is still running; the token is left alone. Tests: `neoment-sync-debug-on-error-not-skipped`, `neoment-sync-non-local-exit-schedules-retry`, `neoment-sync-non-local-exit-after-stop-no-retry`.
- [x] 4.2 In `neoment-events-handle-multiple`, drop nil entries (`{}`, `null`) silently and report only real non-object values. Test: `neoment-events-batch-drops-nil-silently`.
- [x] 4.3 Show the aggregated skip warning from an `unwind-protect` cleanup in `neoment-sync-process`, so skips before a top-level error are still reported. Test: `neoment-sync-skips-reported-on-top-level-error`.
- [x] 4.4 Store `next_batch` only when it is a string on the success path too. Test: `neoment-sync-non-string-next-batch-ignored`.
- [x] 4.5 Record message levels in the test notifier and assert `warn` for the skip reports; add tests for the invite-state, invited-room, left-room and presence guards and for the guarded pending-event release (each fails when its guard is removed); rename `neoment-sync-processing-error-continues` to `neoment-sync-non-object-timeline-entry-skipped` and assert its skip warning.
- [x] 4.6 Let non-object entries through the type filter of the state refresh in `neoment-rooms.el`, so the event guards skip them. Test: `neoment-rooms-refresh-state-non-object-entries`.
- [x] 4.7 Run `make test`, `make compile` and `make lint`; all pass with no new warnings.

## Workflow follow-up

- PR description must include "Closes #96".
- Archive the change after review and merge.

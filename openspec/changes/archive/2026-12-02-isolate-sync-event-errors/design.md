# Design

## Context

See proposal.md - Why. The relevant structure today:

- `neoment-sync--handle` (`neoment-sync.el:300-322`) wraps `neoment-sync-process` in a plain `condition-case`; on error it calls `neoment-sync--error` (sync error message, retry after 1 s) and does not touch the token.
- `neoment-sync-process` (`neoment-sync.el:236-254`) stores `next_batch` only as its last step, so any error leaves the token at the old `since`. The server answers the same `since` with the same data, so a deterministic failure loops forever (after 3 errors only the `Retrying...` suffix disappears; the 1 s retry never stops).
- Joined rooms route every event list through `neoment-events-handle-multiple` (`neoment-events.el:1174`), except room `account_data`, which calls `neoment-events-handle` directly in a `dolist`. Invited rooms call `neoment-events-handle-invited` per event. Global account data and presence are `dolist` loops inside `neoment-sync.el`.
- `neoment-events-handle-multiple` sorts with `(< (or (alist-get 'origin_server_ts a) 0) ...)`. A non-alist entry makes `alist-get` signal inside `sort`, and a non-number timestamp makes `<` signal, so one bad entry kills the whole list before any event is handled. The existing test `neoment-sync-processing-error-continues` relies on exactly this (`"events":[42]`).
- `neoment-events-handle-multiple` is also used by history pagination (`neoment-room.el:1156-1157`) and state refresh (`neoment-rooms.el:798`).
- User messages go through `neoment-notify--message` with level `info`/`warn`/`error`; there is no separate log buffer. `warn` is already used for non-fatal problems (D-Bus notice in `neoment-notify.el`).

## Goals / Non-Goals

**Goals:**
- Two isolation layers: per event (finest useful unit) and per room (for the non-event code in each room).
- The token always advances after a response has been processed, even partly.
- One user-visible message per sync, not a flood.
- Errors stay visible under `debug-on-error`.

**Non-Goals:**
- Rolling back a partly applied event. An event that signals half-way may leave part of its effect (for example its id is already recorded as seen, since `neoment-events-handle` records the id before dispatching). Skipping means "not retried", not "undone".
- Fixing the parsing bugs that cause the errors; this change only contains them.
- Retrying skipped events later.

## Decisions

1. **Shared guard in `neoment-events.el`.** Add a macro `neoment-events--guard (room event &rest body)` that runs BODY in `condition-case-unless-debug`, and on `error` calls `neoment-events-skip-function` with ROOM (or a room id string), EVENT (may be nil) and the error, then returns nil. Both `neoment-events.el` and `neoment-sync.el` use it, so the rule (what is caught, how it is reported) lives in one place.
   - Alternative: guard only in `neoment-sync.el`, around each call. Rejected: the sync calls `neoment-events-handle-multiple` with a whole list, so the sync cannot isolate below the list without duplicating its sort and pending-event logic.

2. **Per-event guard inside `neoment-events-handle-multiple`.** Wrap each `neoment-events-handle` call and each recursive release of pending events. Before sorting, drop entries that are not `consp`: nil (an empty object or `null`) silently, any other value (number, string, array) reported through the skip function, and make the comparator treat a non-number `origin_server_ts` as 0. History pagination and state refresh get the same protection for free, which is the behavior the matrix-events delta asks for. The state refresh filters the fetched events by type before the call, so its filter lets non-object entries through for `handle-multiple` to skip.

3. **Per-event guards in sync loops that bypass `handle-multiple`.** Room `account_data` (`dolist` over `neoment-events-handle`), invite state (`neoment-events-handle-invited`), global account data (each event in `neoment-sync--process-account-data`) and presence (each event in `neoment-sync--process-presence`).

4. **Per-room guard in the three room loops.** In `--process-invited`, `--process-joined` and `--process-left`, wrap each room's body. For joined rooms, a guarded failure still pushes the room id onto the changed list, since part of its state may already have been applied and open buffers must re-render. Per-event guards are inside, so this layer only catches failures in summary, unread counts, removal/dialog code, or in reading the room's data itself (for example a room value that is not an object).
   - Alternative: per-room only. Rejected: with `timeline.limit` 1 it would often be close to per-event anyway, but on the initial `full_state` sync one bad state event would drop the whole room's state.

5. **Reporting: collect during sync, warn once.** `neoment-events-skip-function` (a `defvar`) defaults to a function that shows `warn` immediately: `Skipped an event in <room-id> that failed to process: <error>` (used by history and state refresh). `neoment-sync-process` let-binds it to a collector that pushes `"<room-id> <event-id>: <error-message-string>"` (event id omitted when unknown) onto a local list, and after processing, if the list is non-empty, shows one `warn` message `Skipped <n> event(s) that failed to process: <first>`. The message is shown from an `unwind-protect` cleanup, so skips collected before a top-level error are still reported next to the sync error. Room-level failures count toward `<n>` too. Not an `error`-level sync error, because the sync did succeed; `neoment-sync--error-count` resets as on any success.
   - Alternative: one message per event. Rejected: an initial sync with a systematic parsing bug could emit hundreds.
   - Alternative: `display-warning`. Rejected: the project routes all user messages through `neoment-notifier` so users and tests can redirect them.

6. **Token advances on a top-level failure.** Keep the plain `condition-case` in `neoment-sync--handle` as the last line of defense (plain, not `-unless-debug`, so the loop can never die from a callback error, matching the existing "Processing error" requirement). In its handler, before `neoment-sync--error`, store the response's `next_batch` in the client when present. The handler runs only on `error`, so a `quit` still leaves the token alone.
   - Alternative: `unwind-protect` in `neoment-sync-process`. Rejected: it would also advance on `quit` and on non-local exits, losing the rest of the response.
   - Non-local exits still keep the loop alive. With `debug-on-error` set, a guard enters the debugger inside the sync callback; quitting it throws to top level past the `condition-case`, after `neoment-sync--handle` already cleared the in-flight flag. So the processing in `neoment-sync--handle` runs inside an `unwind-protect` whose cleanup schedules a retry after the error delay (`neoment-sync--retry-delay`) when nothing was scheduled yet, the loop is still running, nothing is in flight, and the client and loop generation are unchanged. The cleanup never touches the token, so a quit still leaves it alone.
   - The success path also stores `next_batch` only when it is a string, matching the error path.

7. **`condition-case-unless-debug` and ERT.** Emacs 29's ERT binds `debug-on-error` to `t` while a test runs, while Emacs 30 uses `handler-bind` and leaves it alone. Tests that exercise skipping must let-bind `debug-on-error` to nil so they behave the same on both; one test binds it to `t` with a stub debugger and checks the debugger is entered with the error before the guard's handler runs. If the debugger returns, the guard still catches and skips the error; quitting the debugger (as the stub does) leaves nothing skipped.

## Risks / Trade-offs

- [A skipped state event leaves a room with stale or partial state] → It is reported; the next state change or a manual state refresh corrects it. Better than freezing every room.
- [Advancing the token on a top-level failure drops the unprocessed rest of that response] → The alternative is an infinite retry loop that drops everything after it; the failure is still reported as a sync error.
- [Guards hide real bugs during development] → `condition-case-unless-debug` lets `debug-on-error` surface them, and the warn message includes the error text.
- [`condition-case` per event costs a little on large initial syncs] → Negligible next to JSON parsing and rendering; no measurement needed.

## Migration Plan

None. No stored data or API changes; rollback is reverting the commit.

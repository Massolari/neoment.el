# Tasks

## 1. Anchor selection

- [x] 1.1 In `neoment-room.el`, add `neoment-room--unread-anchor (room messages fully-read)` as described in design.md (Decisions): an exact effective-id match first, then the last message in MESSAGES with `(or timestamp 0) <= (neoment-room-event-timestamp room fully-read)`, else nil. Verify with new ERT cases in `test/neoment-room-test.el` that call the helper directly for: exact match, a reaction raw event between two messages, the latest edit id of an edited message, an unknown id, a raw event older than every message, a nil `fully-read`, and a timestamp tie that returns the message.
- [x] 1.2 In `neoment-room-render`, compute the anchor once from the visible messages and replace the `equal` effective-id test with `(eq message anchor)`, keeping the `neoment-room--more-after-p rest` condition. Verify that the existing `neoment-room-render-example` and `neoment-room-render-marker-rules` tests still pass unchanged.

## 2. Render-level tests for the spec scenarios

- [x] 2.1 Add ERT cases to `test/neoment-room-test.el`, using `neoment-room-test`/`neoment-room-test-msg` and `puthash` into `(neoment-room-events room)` for raw events. Each case corresponds to a scenario in `specs/room-timeline/spec.md`: (a) a reaction event at 09:05 between A (09:00) and C (09:10) puts the "New messages" line between A's and C's lines; (b) `fully_read` on the edit id of edited A puts the marker after A; (c) a thread reply T between A and C puts the marker between them in the main buffer, and `fully_read` = T in the thread buffer of its root still works; (d) an unknown id shows no marker; (e) a raw event older than all messages shows no marker; (f) a fallback anchor followed only by state messages shows no marker. Verify with `make test`.

## 3. Checks

- [x] 3.1 Run `make compile` and `make lint` from the worktree. Verify that neither reports new warnings, then run `make test` and verify that the full suite passes.

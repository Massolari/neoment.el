# Tasks

## 1. Keep a tracked room's data when tracked again

- [x] 1.1 In `neoment-room-set-tracked` (`neoment-client.el`), return the room unchanged when TRACKED is non-nil and the room is already tracked (no event id forgetting, no removal hooks, `messages`, `thread-batches`, `prev-batch`, `events`, `gaps` and `history-generation` untouched); update its docstring and the `thread-batches` slot comment (a fresh table only when untracked or tracked from untracked). Verify with a new test in `test/neoment-events-test.el`: a tracked room with messages, a raw event, a thread-batches entry, a `prev-batch` token and a gap keeps all of them (`eq` thread-batches table, same generation) after `(neoment-room-set-tracked room t)`, and `neoment-client-messages-removing-functions` is not run.
- [x] 1.2 Check the existing tests that track a room twice still pass (`neoment-room-history-page-kept-while-tracked`, `neoment-room-late-thread-pages-dropped`, `neoment-compose-new-message-fails`, `neoment-client-set-tracked-forgets-event-ids`) by running `make test`.

## 2. Show kept messages when reopening the room buffer

- [x] 2.1 In `neoment-room-open` (`neoment-room.el`), for a new buffer of a room that is already tracked with a non-nil `prev-batch`: skip history loading, render the buffer, put point and the window point at `point-max`, call ON-READY, and still fetch members and power levels and schedule a room list refresh; otherwise keep the current path. Update the docstring (ON-READY is called at once in that case). Verify with tests in `test/neoment-room-test.el` using `neoment-room-test--open-room-and-thread`-style setup and a real `neoment-room-open`: after killing the room buffer with the thread buffer live and reopening, no `/messages` request is sent, the room buffer shows the kept main messages with point at the end, and the thread buffer still renders the root and reply.
- [x] 2.2 Add a test that a message delivered by sync (`neoment-sync--process-joined-room` or `neoment-events-handle-multiple`) while only the thread buffer was open is shown in the reopened room buffer after the earlier messages.
- [x] 2.3 Add a test with `prev-batch` set to `end`: the reopened buffer shows the kept history and `neoment-room-load-more` reports `No more messages to load` with no request; and one with a token: loading more sends `from=<kept token>`.
- [x] 2.4 Add a test that a gap recorded while only the thread buffer was open (limited sync timeline with `prev_batch`) is still in `neoment-room-gaps` after reopening and its missing messages line is rendered in the room buffer.
- [x] 2.5 Add a test that thread history keeps working across a reopen: a thread with a loaded first page (`neoment-room--fetch-thread`, `next` token) keeps its entry after the room buffer is reopened, and the next thread page is applied and shown in the thread buffer (regression for the #348 note in #329).
- [x] 2.6 Add a test for a thread opened with no room buffer (`neoment-room-open-thread-buffer` on an untracked room, so `prev-batch` is nil): opening the room requests the first `/messages` page from the sync token, the thread-only root and the replies are still stored and shown in the thread buffer, and messages synced meanwhile are kept alongside the page.

## 3. Remove the obsolete first-load case

- [x] 3.1 In `neoment-room--fetch-history`, drop the `hash-table-empty-p` clause and its comment from the `buffers` computation, so the first-load flag is set only when `prev-batch` is nil. Verify the existing first-load tests (`neoment-room--show-room-buffer` "Already loading" tests in `test/neoment-room-test.el` and `test/neoment-search-test.el`) still pass.

## 4. Integration checks

- [x] 4.1 Run `make compile` (no byte-compile warnings), `make lint` and `make test`; all pass.
- [x] 4.2 Validate the change with `openspec validate keep-tracked-room-messages-on-reopen --strict`.

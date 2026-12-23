# Tasks

## 1. Reusable pieces

- [x] 1.1 Add `neoment-api-search` to `neoment-http.el` as in design.md "API wrapper". In the new `test/neoment-search-test.el`, verify the method, path and encoded body for one room and for all rooms, both orders, the limit, no `keys`, and `next_batch` only as a query parameter.
- [x] 1.2 In `neoment-room.el`, give the five pinned-message jump functions of design.md "Jump" the optional WHAT argument, used in every question and message. Verify the existing pinned tests pass unchanged, and add tests that with `"message"` no text (question, found, not found in room, thread or history, unavailable, buffer closed) says "pinned".
- [x] 1.3 Extract `neoment-room--show-event-json` from `neoment-room-show-event`. Verify the existing `V` tests pass unchanged.

## 2. Results model and rendering

- [x] 2.1 Create `neoment-search.el` with the two options and the conversion of a response to results, and add the `neoment-search-match` face to `neoment-faces.el`. Verify with ERT tests every scenario of "Results left out", the sender name fallbacks (with no profile request sent), the context lines, bundled edits, a result from another room, and responses of an unexpected shape.
- [x] 2.2 Add `neoment-search-render`. Verify with ERT tests the scenarios of "Result line", "Match highlighting", "Result context lines", "No results", the first-page scenario of "Pages with nothing to list", and that every line of a result carries its item property.
- [x] 2.3 Add the two options to the README options table and verify `make compile lint` passes.

## 3. Results buffer

- [x] 3.1 Add `neoment-search-mode`, its keymap, header line, buffer lookup and `neoment-search--start`, and the first-page and `+` loads. Verify with ERT tests the scenarios of "Search results buffer", "Search header line" (including `%`), "Search paging", "Pages with nothing to list", "Search loading indicator", "Point across result renders" (with the buffer in a window and with several lines per result), "Stale search responses", "Search errors" and "Server without search".
- [x] 3.2 Add `n`, `p`, `s`, `o`, `g`, `a` and `V`. Verify with ERT tests the scenarios of "Move between results", "Change the search", "Switch the scope", "Show the event of a result" and "No result at point".
- [x] 3.3 Add `RET` (`neoment-search-goto`, or load more on `Load more…`) as in design.md "Jump". Verify with ERT tests the scenarios of "Jump to a result", "Load history to reach a result" and "Result of a room not joined", including a thread reply in an untracked room whose only stored message is the thread root.
- [x] 3.4 Add a README section "Message search" with the key table, the scopes, how a jump loads history, that encrypted messages can't be found, that text only present in an edit isn't found, and that some servers give one page for the relevance order. Add the mode to the README's Evil example. Verify the text matches the specs and the keymap.

## 4. Command and entry points

- [x] 4.1 Add the autoloaded `neoment-search`, require the file in `neoment.el`, bind `/` in `neoment-room-mode-map` and add it to the Navigate group of `neoment-room-menu`, `("g" "Search messages" neoment-search)` to the Rooms column of `neoment-menu`, and `search` to `neoment-subcommands`. Verify with ERT tests the scenarios of "Message search command" and "Message search entry points", and that `neoment-room-menu-covers-room-keys` passes.
- [x] 4.2 Kill the results buffers on quit (`neoment--buffer-modes`) and on `neoment-client-reset-hook`. Verify with ERT tests (`test/neoment-quit-test.el` and the search tests) the scenarios of "Results buffers end with the session".
- [x] 4.3 Add `neoment-search` to the README commands table and `/` to the room buffer keys. Verify both tables match the code.

## 5. Integration

- [x] 5.1 Run `make compile lint test` and `openspec validate add-message-search --strict`; verify all pass.

## Workflow follow-up

- Against a real homeserver, by keyboard only: search a room and all rooms, load more, switch order and scope, and jump to a loaded message, an old message, a thread reply and a message in a room without a buffer.
- Sync the delta spec into `openspec/specs/` and archive the change after review.

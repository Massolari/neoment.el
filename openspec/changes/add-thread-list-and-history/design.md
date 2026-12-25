# Design

## Context

See proposal.md (Why). Current code that shapes the approach:

- `neoment-api-room-path` (`neoment-http.el`) always builds `/_matrix/client/v3/rooms/...`. The existing `v1` endpoints (`neoment-api-timestamp-to-event`, `neoment-api-room-summary`) concatenate the path with `neoment-api-encode`.
- A thread buffer is a `neoment-room-mode` buffer with `neoment--thread-root-id`. `neoment-room--visible-messages` filters the room's `messages` hash. `neoment-room-open-thread-buffer` sends no request. A thread buffer only exists while the room is tracked, because `neoment-room--on-kill` keeps the room tracked while any of its room or thread buffers is live.
- `neoment-room-set-tracked` clears `messages` in both branches. Only the untracking branch resets `prev-batch` and advances `history-generation` (see "Unrelated bugs" below for #329).
- `neoment-events--handle-message` adds 1 to a loaded root's `thread-replies-count` unless the root is in `neoment-events--batch-ids`. Its docstring relies on "the root of a reply from older history is always in its own page or not loaded yet". Old roots fetched for a thread break this assumption.
- `neoment-events-handle` drops known events (`neoment-events-known-p`) before doing anything else.
- `neoment-room--oldest-timestamp` scans every stored message. The pinned-message and search jumps use it to decide whether a message is "within the loaded messages".
- Pinned messages already show the pattern for a keyboard picker of fetched events: `neoment-room--pinned-label`, `neoment-room--pinned-choices` (deduplicated labels) and `neoment-moderation--choice-table` (keeps server order), with `neoment-moderation--ensure-joined` refusing preview buffers.
- The requirement "Room command menu entries" (message-actions) and the test `neoment-room-menu-covers-room-keys` require every direct key of `neoment-room-mode-map` to appear in `neoment-room-menu` under the same key.

## Goals / Non-Goals

**Goals:**
- Fill a thread buffer from the server, page by page, without touching the room timeline's paging state.
- List and open threads whose roots are outside the loaded history, from the keyboard.
- Keep the room buffer, reply counts, unread state and the "loaded history" notion exactly as they are for messages that only came in for a thread.

**Non-Goals:**
- Renaming a thread buffer named `unknown author` after its root arrives.
- Fetching reactions on thread replies that are older than the room history. `/relations/.../m.thread` does not return annotations.
- Changing how the pinned or search jump reaches a root that is not loaded (it still pages the room). Only the in-thread search changes.
- Fixing #329.

## Decisions

### Key: `M-t`, not `v` or `h`

The issue proposed `v`, and its follow-up comment proposed `h`. In the current code both are taken in the keymap and in the menu: `v` lists the pinned messages (pinned-messages spec) and `h` ignores a user (ignored-users spec). The menu must use the same key as the keymap, so the key has to be free in both. Every unmodified letter is taken in one or the other, except `Q`. `T` is free in the keymap but is "Set topic" in the menu, and also `T` in the room info buffer. `Q` means "quit Neoment" in the room list. `M-t` is free in both, reads as "threads" next to `t` (thread at point), and has a precedent: the room list's `M-n`. Alternatives considered:
- Moving "Set topic" off `T`: this breaks muscle memory and consistency with room info.
- A punctuation key: not mnemonic.

This is a user-visible choice. The implementer should confirm it before binding, and it stays a one-line change in the keymap, the menu, the spec and the README.

### API helpers build `v1` paths by hand

`neoment-api-room-threads (room-id include from callback)` and `neoment-api-thread-replies (room-id root-id from callback)` concatenate `/_matrix/client/v1/rooms/<enc room>/threads` and `.../relations/<enc root>/m.thread`, as `neoment-api-timestamp-to-event` does. `limit` comes from `neoment-thread-page-size`, and `dir=b` is always sent for relations. Adding a version argument to `neoment-api-room-path` was rejected: it has many callers, and only these two would use it.

### Thread state: `thread-batches` on `neoment-room`

This is a hash from root id to a plist `(:next TOKEN-or-end :loading BOOL :root-loading BOOL :unsupported BOOL :failed BOOL)`. It lives in memory only. `neoment-room-set-tracked` replaces it with a fresh hash in both branches, wherever it clears `messages`, so the thread state never outlives the messages it describes. Every callback captures the hash object and drops its response unless `(eq client neoment--client)`, the room is still `(neoment-has-room room-id)` and tracked, and `(eq captured (neoment-room-thread-batches room))`. This covers "room untracked", "room untracked and reopened" and "client reset". It does not need to advance `history-generation`, which the tracking branch deliberately leaves alone (see `neoment-room--show-room-buffer`). A `:loading` flag gives `Already loading` for a second `P`.

### Thread-page events: a dynamic flag, then the normal event path

`neoment-room--fetch-thread` binds `neoment-events--thread-page` to t and calls `neoment-events-handle-multiple room chunk t`. In `neoment-events--handle-message`, the flag:
- sets the new `thread-only` slot on the message before `neoment-room-add-message`;
- skips the reply-count increment;
- skips `neoment-room-set-last-activity` and `neoment-room-set-unread-activity`. `is-history` already skips notifications and state.

A root fetched with `/event`, or taken from a `/threads` entry, goes through the same path as a one-event batch. Because it is a normal event, its `unsigned.m.relations.m.thread.count` is read as usual, and its bundled edit is applied by the existing `m.replace` handling.

The count increment also skips a root that is `thread-only` when `is-history` is non-nil. A thread-only root's server count was fetched after any reply `/messages` can still deliver. A live reply still adds one. This replaces the assumption in the docstring, which must be updated. The rule was preferred over seeding `neoment-events--batch-ids`, because the flag also has to cover later `/messages` pages, not only the thread page's own batch.

Alternative considered: a separate `thread-messages` table that the thread buffer merges in. It was rejected because edits, redactions, reactions, receipts, echoes and reply quotes all look messages up in `messages`. A second table would need every lookup duplicated.

### Clearing the flag

In `neoment-events-handle`, when an event is known and `neoment-events--thread-page` is nil, a stored message with that id (`neoment-room-find-message`) that is `thread-only` gets the flag cleared, and the function returns t so the room re-renders. Nothing else is re-applied. A thread page never clears the flag.

### Hiding thread-only messages

`neoment-room--visible-messages` removes thread-only messages when `thread-root-id` is nil. Replies are already hidden there, so in practice this only affects old roots. `neoment-room--oldest-timestamp` ignores thread-only messages, so the pinned and search "older than the loaded messages" checks keep working. Thread-only messages are never persisted. `neoment-storage` writes only the last message, and the slot is not serialised. A reloaded message therefore defaults to nil, which is correct for an untracked room.

### Opening a thread buffer

`neoment-room-open-thread-buffer` gains an optional ROOT-EVENT argument (the raw `/threads` entry) and an optional ON-READY callback. After it sets up or selects the buffer:
- If the root is not loaded, it stores ROOT-EVENT if given. Otherwise it fetches `/event/<root>` (`:root-loading`).
- If the thread has no `thread-batches` entry, it fetches the first page.
- ON-READY runs when both requests have finished, or at once when neither was needed.

`neoment-room-render-room` shows `Loading thread...` or `Could not load the thread` when a thread buffer has no messages, no echoes, and its entry says it is loading or failed. Re-renders go through `neoment-room-refresh`, so the existing threaded-receipt logic, including the `m` hold, runs on the new newest reply with no change.

### `P` in a thread buffer

`neoment-room-load-previous` dispatches on `neoment--thread-root-id`. In a thread buffer whose entry is not `:unsupported`, it calls `neoment-room--load-more-thread`, which handles the messages, `end` and `Already loading`, then renders that buffer. `neoment-room-render-buffer` already keeps point on its message. Otherwise it calls `neoment-room-load-more` as today.

### Unsupported servers

A helper `neoment-room--unsupported-endpoint-p (err)` returns non-nil for `errcode` `M_UNRECOGNIZED` with any status, or for status 404/405 with no errcode. 404 `M_NOT_FOUND` is not treated as unsupported, because that is how a server reports a root it will not show. The thread entry gets `:unsupported t` and the message is shown once. The thread list shows its own message.

### Thread list command

`neoment-room-list-threads (&optional participated)` calls `neoment-moderation--ensure-joined`, fetches one page, and keeps the accumulated `(ROOT-EVENT . LABEL)` choices and the `next_batch`. It reads with `completing-read` over `neoment-moderation--choice-table`, requiring a match. When there is a `next_batch`, a trailing sentinel label `Load more threads...` is added. Picking the sentinel fetches the next page and asks again. Labels reuse `neoment-room--pinned-time` and `neoment-room--first-line` on a message built with `neoment-events--event-message-fields`, without storing it. The `(N)` deduplication follows `neoment-room--pinned-choices`. The chosen root opens with `neoment-room-open-thread-buffer room-id root-id root-event`.

### Pinned and search jumps into a thread

`neoment-room--goto-thread-reply` passes ON-READY to `neoment-room-open-thread-buffer`. When the reply is not shown after the first page, it calls `neoment-room--fetch-thread` repeatedly until the reply is shown, the entry reaches `end`, or a request fails. Only then does it show "not found in its thread". On an unsupported server it reports at once, as today.

## Risks / Trade-offs

- [The `M-t` choice may not match the maintainer's preference] → It is flagged as a decision to confirm, and it is a one-line change.
- [Old thread replies have no reactions] → This is accepted and documented as a non-goal. Live reactions still apply.
- [A huge thread pages 50 replies at a time] → `neoment-thread-page-size` is configurable. `P` stays the only way to page beyond the first page, except for the pinned or search jump, which pages without asking. Threads rarely run to thousands of replies.
- [The flag must be cleared in exactly one place] → The known-event branch of `neoment-events-handle` is the only place that sees duplicates, and tests cover `/messages` and thread pages.
- [Servers that answer 404 `M_NOT_FOUND` for a missing route would show a generic error rather than "not supported"] → This is acceptable. The thread buffer still works from the timeline.

## Unrelated bugs noticed

- #329 (already filed): `neoment-room-set-tracked` with t clears messages but keeps `prev-batch`. This change's `thread-batches` reset does not depend on it.

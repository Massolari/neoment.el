# Design

## Context

`neoment-room--fetch-history` (`neoment-room.el`) sends `GET /rooms/<r>/messages` and, on success, sets `neoment-room-prev-batch`, drops the gaps it covered, applies the page (`neoment-events-handle-history-page`, `neoment-gap-note-history`), starts `neoment-gap-fill`, then calls the caller's callback. Nothing checks that the room is in the state the request was made for.

The room's history state is reset in one place: `neoment-room-set-tracked` with TRACKED nil (`neoment-client.el`), run by `neoment-room--on-kill` when the last room or thread buffer of the room is killed. It sets `prev-batch`, `gaps` and `timeline-end` to nil and keeps only the last message. Setting TRACKED to t (opening a room buffer, also next to an open thread buffer) clears the messages but keeps `prev-batch`, so a page answering that token stays valid across it.

Callers of `neoment-room--fetch-history`:
- `neoment-room-load-more` (open, `P`), which calls ON-READY of `neoment-room-open` after the page; `neoment-room--show-room-buffer` (search and pinned jumps) relies on that ON-READY to report "The room buffer was closed before the … was reached".
- `neoment-room--load-and-find`, which already does nothing once its buffer is dead.
- `neoment-preview` with its own room struct, never in the client's rooms and never tracked or untracked.

Gap requests (`neoment-gap--handle`) already ignore late answers: gaps are dropped on untrack and the handler checks `memq gap`.

## Goals / Non-Goals

**Goals:**
- A page requested before the room last stopped being tracked changes nothing in the room, whether or not the room was opened again meanwhile.
- The callback still runs for such a page.
- A jump does not act in a reopened buffer that is still loading its own first page.

**Non-Goals:**
- Cancelling the HTTP request.
- Changing what happens across `set-tracked t` (opening a room buffer next to a thread buffer): the token is kept, so pages answering it stay valid.
- #329 (a thread buffer kept open), "Messages loaded" shown for a late page of a closed room, or any change to gap loading.

## Decisions

**1. A per-room history generation, advanced on untrack.**
Add a field `(history-generation 0)` to the `neoment-room` struct, in memory only (not written by `neoment-storage`, which builds rooms with explicit keys). `neoment-room-set-tracked` increments it in the TRACKED nil branch, next to the reset of `prev-batch`. `neoment-room--fetch-history` captures the generation when it sends the request; the callback compares it with the room's current value.

The generation is tied exactly to the event that invalidates a page: the reset of the token. That is what makes the reopen-before-answer case work: closing advances it, so the old request is stale, and the new buffer's request captures the new value, so it is not.

Alternatives considered:
- *Remember the room's buffers when sending; drop the page when none is live* (the issue's suggestion). It covers reopen-before-answer too, since every buffer live at send time must be dead for the room to be untracked and the new buffer is not in the list. But it also drops valid pages, for instance when the room buffer that sent the request is killed while a thread buffer of the room keeps it tracked, and it needs a rule for requests sent with no buffer. The generation is exact and simpler.
- *Compare the sent `from` token with the current `prev-batch`*: a first page is sent with `prev-batch` nil, and after close and reopen it is nil again, so the stale page is not detected.
- *Reset `prev-batch` when opening*: does not cover reopen-before-answer, as the issue notes.
- *Advance the generation on every `set-tracked` call*: would also drop pages that answer the kept token after opening the room next to a thread, for no gain.

**2. What a stale answer does.**
The callback still clears `neoment-room--first-load` in the buffers it set it in (they are dead, or would otherwise stay "loading"). Then, when the generation changed:
- On success, nothing is applied: no `prev-batch`, gaps, events, `neoment-gap-note-history` or `neoment-gap-fill`, and no refetch for an empty chunk with an `end`. CALLBACK gets `(:ok nil)`, so existing callers behave as for a closed buffer today: `neoment-room-load-more` renders only live buffers (none of the old ones) and calls ON-READY; `neoment-room--load-and-find` stops as its buffer is dead.
- On error, CALLBACK gets the error unchanged, as today. An error never changed the room's state.

The check sits before `setf prev-batch`, so it covers the recursive fetch of the empty-chunk case too. Preview rooms are never untracked, so their generation never changes.

**3. The jump does not act in a buffer still loading its own page.**
In the reopen-before-answer case, the old ON-READY of `neoment-room--show-room-buffer` runs and finds the new buffer with `neoment-room--find-buffer`, which has no messages yet. Its lambda will treat a found buffer whose `neoment-room--first-load` is non-nil like a missing one and show the "closed before the … was reached" warning. On the normal path `neoment-room--first-load` is already cleared before ON-READY runs, so nothing changes there. If the new buffer's page arrived first, the buffer shows its messages and the old jump proceeds in it, which is correct.

Alternative: tie ON-READY to the buffer `neoment-room-open` returns. That buffer is only known after `neoment-room-open` returns, while tests (and a synchronous answer) can call ON-READY before that, so it would need a change to the ON-READY signature. The `first-load` check uses state that already exists.

## Risks / Trade-offs

- [A future caller resets `prev-batch` somewhere other than untrack] → The field's comment says that whoever resets the history token must advance the generation.
- [Stale success still reports `(:ok nil)`, so `neoment-room-load-more` shows "Messages loaded" for a closed room] → Same as today. Left as it is to keep the change small (Non-Goals).
- [The `first-load` guard in the jump depends on the order of the two answers] → Both orders give a correct outcome: warn while the new buffer is loading, or jump once it shows its messages.

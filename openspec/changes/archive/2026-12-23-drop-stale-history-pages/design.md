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
- A jump does not act once the room buffer it opened was closed, even when the room was opened again meanwhile.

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

**3. A jump whose room buffer was closed does not act.**
In the reopen-before-answer case, the old ON-READY of `neoment-room--show-room-buffer` runs and would find the new buffer with `neoment-room--find-buffer`. Before calling `neoment-room-open`, the `t` branch captures the room's history generation (from `neoment-get-room`, which always returns a room). Opening calls `neoment-room-set-tracked` with t, which does not advance it; killing the buffer opened there untracks the room, which does. ON-READY compares the room's current generation with the captured one: when it changed, this jump is stale, so it shows the "closed before the … was reached" warning and does nothing else. Otherwise it proceeds with the found buffer as before, and still shows the warning when no buffer is found.

This does not depend on the order of the answers. When the room was opened again by a second jump (with its own ON-READY), and the second buffer's page arrives first, the second jump runs; the first jump's late answer then warns instead of jumping too, so there are never two jumps or two concurrent `neoment-room--load-and-find` chains. When the late answer arrives first, it warns while the new buffer is still loading, and the new buffer's own ON-READY (if any) runs when its page arrives.

Alternatives considered:
- *Treat a found buffer whose `neoment-room--first-load` is non-nil like a missing one.* It depends on the order of the answers: if the second jump's page arrives first, the new buffer is no longer loading when the stale answer arrives, and both jumps run, the older winning.
- *Tie ON-READY to the buffer `neoment-room-open` returns.* That buffer is only known after `neoment-room-open` returns, while tests (and a synchronous answer) can call ON-READY before that, so it would need a change to the ON-READY signature.

## Risks / Trade-offs

- [A future caller resets `prev-batch` somewhere other than untrack] → The field's comment says that whoever resets the history token must advance the generation.
- [Stale success still reports `(:ok nil)`, so `neoment-room-load-more` shows "Messages loaded" for a closed room] → Same as today. Left as it is to keep the change small (Non-Goals).
- [A jump whose buffer was closed and whose room was then opened again without a jump no longer acts, even if the new buffer already shows its messages] → The user closed the buffer the jump was for; the warning says so, and `RET` on the result again jumps.

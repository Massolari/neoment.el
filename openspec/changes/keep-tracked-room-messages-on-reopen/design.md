# Design

## Context

See proposal.md - Why. Relevant current state:

- `neoment-room-set-tracked` (`neoment-client.el`). With `nil` it releases everything: keeps only the last message, clears `events`, `pending-events`, `state-ids`, replaces `thread-batches`, resets `prev-batch`, `gaps`, `timeline-end`, and advances `history-generation`. With `t` it forgets the untracked-room recent event ids, runs `neoment-client-messages-removing-functions` on all messages, clears `messages` and replaces `thread-batches`, but keeps everything else. That is right for an untracked room (whose `messages` hold only its last message and whose other data was already released), and wrong for a room that is already tracked.
- The only production callers with `t` are `neoment-room-open` (always, for a new room buffer) and `neoment-room--load-thread` (only when the room is untracked).
- `neoment-room--on-kill` keeps the room tracked while any other room or thread buffer of it lives.
- While a room is tracked, its data stays current with no room buffer open: `neoment-room-add-message` stores every message of a tracked room, `neoment-events` stores raw events of tracked rooms in `neoment-room-events`, and the recent event id ring is used only while untracked. Limited syncs are recorded by `neoment-gap-note-timeline` and filled by `neoment-gap-fill`, both gated on `neoment-gap--open-p`, which tests only that the room is tracked (and still joined), not that a room buffer exists. Gap filling waits for a non-nil `prev-batch`. So the messages kept by a tracked room already include every timeline event synced while the room buffer was closed, and gap lines are kept at their place.
- `neoment-room--fetch-history` sets `neoment-room--first-load` on the room's buffers when `prev-batch` is nil or, with a comment saying so, when the room's messages are empty ("Opening the room buffer next to one of its threads clears the messages but keeps the token").
- `neoment-room-load-more` scrolls to the end only when it loaded the first page (`prev-batch` was nil).

## Goals / Non-Goals

**Goals:**
- Reopening a room buffer next to a live thread buffer shows exactly what the room already holds, current to the last sync, without a request.
- The thread buffer and its paging state are unaffected by opening the room buffer.

**Non-Goals:**
- Changing what happens when the last buffer of a room is killed, or when an untracked room is opened.
- Deduplicating a first-page request that is still in flight from a killed room buffer (see Risks).

## Decisions

### `neoment-room-set-tracked` with `t` is a no-op for a tracked room

Return early when `tracked` is non-nil and the room is already tracked. Nothing is cleared, no removal hooks run, `thread-batches` keeps its identity (so in-flight thread requests from the open thread buffer are still accepted by `neoment-room--thread-request-room`), and `history-generation` is unchanged (so an in-flight room history page is still applied, as today).

Alternative: leave `neoment-room-set-tracked` alone and make `neoment-room-open` skip it when the room is tracked. Rejected: the clearing of a tracked room is wrong for any caller, and keeping the guard in one place protects future callers. Alternative: also clear `events` and reset `prev-batch` when re-tracking (the issue's first option). Rejected by the owner: it would empty the open thread buffer and throw away up-to-date messages only to reload them.

### `neoment-room-open` renders kept messages when the room has a history token

For a new room buffer, when the room is already tracked and `prev-batch` is non-nil (a token string or `end`): do not request history; render the buffer, move point (and the window point) to `point-max` as a first page does, call ON-READY, and still fetch members and power levels and schedule a room list refresh. When the room is not tracked, or is tracked with a nil `prev-batch` (a thread opened from the thread list with no room history yet), keep today's path: track (a no-op if already tracked) and `neoment-room-load-more`, whose first page is fetched from the sync token and merged into the kept messages; `first-page` is true, so it still scrolls to the end, and the gaps recorded meanwhile are covered by it as today.

Using `prev-batch` as the test, rather than "has visible messages", matches what the token means: non-nil means the room's newest history was already loaded from a sync token, and sync has kept it current since. ON-READY called synchronously matches the existing-buffer branch, and `neoment-room--show-room-buffer`'s generation check passes since nothing advanced it.

### Drop the empty-messages first-load clause in `neoment-room--fetch-history`

With no clearing, "tracked, token set, messages empty" no longer arises from reopening. Remove the `hash-table-empty-p` clause and its comment, so `buffers` is computed only when `prev-batch` is nil.

## Risks / Trade-offs

- [The room buffer was killed while its first history page was still in flight, and is reopened before it arrives: `prev-batch` is still nil, so a second first page is requested.] → Both pages are applied (same generation), duplicates are dropped by event id, and the later one sets the token. This is today's behavior too; not addressed here.
- [A kept room with few main-timeline messages (e.g. only thread-only messages plus a short first page) shows a short buffer.] → Same content the room buffer had before it was killed, plus newer sync messages; the user loads more as usual, continuing from the kept token.
- [Tests that call `neoment-room-set-tracked` with `t` twice expecting clearing.] → None found in the suite; the full test run in the tasks confirms it.

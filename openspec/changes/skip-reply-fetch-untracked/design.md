# Design

## Context

See proposal.md (Why). Current state, verified on `main` at a63189f:

- `neoment-events--handle-message` (`neoment-events.el:603-608`) calls `neoment-events--reply-to` for every reply that is not a thread fallback, whatever the room's tracking state. `neoment-events--reply-to` (`neoment-events.el:198-219`) creates a placeholder, stores it in `neoment-events--reply-cache` and calls `neoment-events--fetch-reply`, which sends `GET /rooms/<r>/event/<id>`.
- `neoment-room-add-message` (`neoment-client.el:224-237`) keeps only the newest non-state message of an untracked room.
- `neoment-room-open` (`neoment-room.el:1207-1221`) calls `neoment-room-set-tracked` with t, which clears the room's messages, then `neoment-room-load-more` reloads history. Those history events go through `neoment-events--handle-message` again with the room tracked, so the reply is resolved then.
- Readers of `replying_to`: the room buffer renderer (`neoment-room.el:653`, `:1519`) and compose (`neoment-compose.el:282`). These only work in an open, tracked buffer. The room list preview (`neoment-rooms.el:255-280`) reads only the last message's sender and content. Notifications (`neoment-notify.el`) read content, sender and timestamp. `cache.json` (`neoment-storage.el`) never writes `replying_to`. So nothing outside a tracked buffer uses the fetched reply.

## Goals / Non-Goals

**Goals:**
- No replied-event request and no reply-cache entry for replies processed in an untracked room.
- Reply quotes stay correct when the room is opened later.

**Non-Goals:**
- Evicting reply-cache entries of rooms that become untracked, or bounding the cache for tracked rooms. Both happen today and are separate from this issue.
- Lazily resolving quotes at render time.
- Changing how thread buffers relate to tracking.

## Decisions

1. **Skip at the call site in `neoment-events--handle-message`.** Add `(neoment-room-is-tracked room)` to the condition that sets `replying_to`. This matches how the same function and `neoment-events--add-pending` already branch on tracking, and leaves `neoment-events--reply-to` with a single job.
   - Alternative: return nil from `neoment-events--reply-to` for untracked rooms. Rejected: hides the tracking rule in a helper whose name says it returns the replied message.
   - Alternative: resolve quotes lazily when the buffer renders. Rejected: larger change in the renderer, and unneeded, since opening a buffer already reprocesses history as tracked.

2. **No cache lookup either.** Even when `!r:s $orig` is already cached (from a time the room was tracked), an untracked reply gets no `replying_to`. Reusing the entry would add the message to the entry's `:waiting` list (keeping it alive) and could retry a failed fetch, and the quote is never shown. Simpler to state one rule: untracked rooms never resolve replies.

3. **`replying_to` stays nil, not a placeholder.** A placeholder without a fetch would never be filled. Since the untracked message is cleared when the room is tracked, nil is never visible.

4. **The kept message of a closed buffer keeps its `replying_to`.** When a buffer is closed, `neoment-room-set-tracked` keeps the last message as is, with any quote resolved while tracked. It is never rendered until the buffer is reopened, which clears it. No change needed.

## Risks / Trade-offs

- [A future feature shows reply context outside a room buffer, e.g. in a notification body or the room list] → The new spec requirement makes the rule explicit, so such a feature must change the spec and resolve the reply itself.
- [A thread buffer left open after its main room buffer was killed sees the room untracked] → Pre-existing: that room already keeps only one message. Thread replies usually carry `is_falling_back: true`, which never resolves a reply anyway. Out of scope.
- [Opening a room whose first history page does not include the reply] → No change: the reply is then not shown at all until more history is loaded, which resolves it as tracked.

## Migration Plan

None. No stored data changes; the cache is in memory.

## Spec shape

The delta ADDS "Untracked rooms do not resolve replies" instead of MODIFYING "Replies": the existing Replies text is over the 500-character strict-validation limit, and a MODIFIED copy would have to be split, which is out of scope here. The added requirement says explicitly that Replies applies only to tracked rooms, as "Untracked rooms keep no pending events" already does for edits, reactions and redactions.

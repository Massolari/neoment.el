# Design

## Context

- `neoment-events--reply-cache` (neoment-events.el) maps `"<room-id> <event-id>"` to a plist `(:message QUOTE :waiting MESSAGES [:failed t])`. It is cleared only by `neoment-events-reset-caches`, run from `neoment-client-reset-hook`.
- `neoment-room-set-tracked` (neoment-client.el) runs when a room buffer is opened (tracked `t`) or killed (`nil`, from `neoment-room--on-kill`). Untracking clears messages (except the last), events, pending events, state ids and `prev_batch`.
- `neoment-events.el` requires `neoment-client.el`, so the client cannot require or call into events directly. The existing pattern for this direction is a hook/function variable in the client that events fills in (`neoment-client-reset-hook`, `neoment-client-fetch-display-name-function`, `neoment-client-room-changed-functions`).
- An untracked room never adds reply-cache entries (see the "Untracked rooms do not resolve replies" requirement), and tracking a room clears its messages and reloads history, which recreates any quote it needs.
- An untracked room keeps only its last message. When that message is a reply, its `replying_to` is a cached quote that must keep following edits and redactions ("Reply quotes follow edits and redactions", from #46, including its untracked-room scenarios). It is the only quote an untracked room can still show.
- `neoment-events--fetch-reply`'s callback looks the entry up again by key when the response arrives. It already ignores responses from a previous client, but not from an earlier entry of the same client under the same key.

## Goals / Non-Goals

**Goals:**
- Drop a room's reply-cache entries when it stops being tracked, keeping other rooms' entries and the entry quoted by the room's kept message, so an untracked room holds at most one entry.
- Keep a late fetch from an earlier, dropped entry from corrupting a newer entry with the same key.

**Non-Goals:**
- Bounding the cache for rooms that stay tracked for a long time (an open buffer legitimately uses its quotes).
- Dropping entries when a room is left/forgotten via `neoment-remove-room` (noted separately; see Risks).
- Cancelling in-flight HTTP requests.

## Decisions

1. **New abnormal hook `neoment-client-room-untracked-functions` in neoment-client.el**, run with the room by `neoment-room-set-tracked` when TRACKED is nil, after the room's tables are cleared and `is-tracked` is set to nil, so hook functions see the room as untracked. neoment-events.el adds `neoment-events-forget-room-replies` to it with `add-hook` at load time, next to the existing `(add-hook 'neoment-client-reset-hook ...)`.
   - Alternative: `declare-function` plus a `fboundp` call into neoment-events from the client. Rejected: it hides a dependency inversion and differs from the hook pattern already used for the reset.
   - Alternative: do the cleanup in `neoment-room--on-kill` (neoment-room.el, which loads events). Rejected: the bug is about untracking, which is the client's model operation; tying it to one caller would miss others (and tests call `neoment-room-set-tracked` directly).

2. **`neoment-events-forget-room-replies (room)`** removes every key that starts with `"<room-id> "` (the same prefix test `neoment-events--revert-reply-edit` uses), except the entry whose `:message` is `eq` to the `replying_to` of the room's kept last message (`neoment-room-last-message`, read after the tables are cleared). Matching by the quote object rather than recomputing the key keeps exactly the quote that message shows. It returns early when the cache is empty. Keys are collected during `maphash` and removed after it, to avoid relying on mutation during iteration. The room id plus a space is used as prefix so `!r:s` does not match `!r:s2`. The kept entry's `:waiting` is trimmed to `(list LAST)` when LAST is in it, or nil otherwise: the other waiting replies belong to the closed buffer, and keeping them would hold those messages alive (e.g. several replies waiting on a transiently failed fetch). This stays consistent with the fetch: a fetch in flight still finds the entry (same placeholder), so on success it fills the quote LAST shows, and on a final failure it clears LAST's `replying_to` and drops the entry; a later transient retry (`neoment-events--reply-to` after retracking) adds the new waiters to the trimmed list. It does not mark the room as changed: no buffer shows the dropped quotes any more.
   - Alternative: drop every entry of the room. Rejected: the kept message's quote would stop following edits and redactions, breaking the untracked-room scenarios of "Reply quotes follow edits and redactions" (#46).
   - While untracked, a newer message can replace the kept one; the kept entry then stays until the next untrack or client reset. That is still at most one entry per room, since an untracked room adds none.

3. **Stale-callback guard in `neoment-events--fetch-reply`**: when the response arrives, the entry under KEY is used only if its `:message` is `eq` to this fetch's PLACEHOLDER; otherwise it is treated as absent. With no entry, the callback still fills its own placeholder on success (harmless, nothing references it except replies of the closed buffer), and the final branch (event unavailable) does nothing: its whole body (`remhash`, clearing the waiting replies' `replying_to`) is wrapped in `(when entry ...)`. The callback still calls `neoment-client-mark-room-changed` in every case, as before; the extra room-list refresh for a closed room is cheap (see Risks). This covers both a dropped entry and a new entry created after the room was tracked again. An entry kept for the kept message still holds this fetch's placeholder, so the fetch fills it as usual.
   - Alternative: drop the guard and rely on the room id check alone. Rejected: untrack/retrack within one client reuses the same key, and a late 404 would remove the new entry, a late transient error would mark it failed, and a late success would clear its waiting list.

## Risks / Trade-offs

- [An untracked room keeps one entry for its kept message's quote] → Bounded to one per room, and required so that quote keeps following edits and redactions.
- [The room-changed mark after a late fetch for a closed room causes a needless room-list refresh] → Unchanged from today; cheap.
- [Rooms removed with `neoment-remove-room` while their buffer is not open keep no entries anyway (they were untracked); a room removed while its buffer is open may skip untracking because `neoment-room--on-kill` checks `neoment-has-room`] → Out of scope; reported as a follow-up.

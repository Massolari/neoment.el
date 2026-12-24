# Design

## Context

See proposal.md for the motivation and specs/ for the required behavior. Relevant current state:

- `neoment-sync--process-account-data` (`neoment-sync.el`) handles only `m.direct` and `m.push_rules`.
- `neoment-api-set-room-account-data` (`neoment-http.el`) is the only account data helper.
- `neoment-client-reset` builds a fresh `neoment-client` struct, so any new slot is cleared on logout and login without extra code.
- `cache.json` (`neoment-storage-cache-json` / `neoment-storage-load-cache-json`) saves the sync token, so the next sync after a restart is incremental. Per the client-server spec, an incremental sync carries the global account data events that changed since the token; one that did not change is not sent again.
- Everything a room or thread buffer draws comes from `neoment-room--visible-messages`; read receipts go through `neoment-room--receipt-placement` (used by both the `Read by` lines and `neoment-room--readers-from`, the who-read list); reaction bubbles through `neoment-room--reaction-line`; reply quotes are built in `neoment-room--message-lines`. The room list preview uses `neoment-room-last-message`.
- Notification candidates are added in `neoment-events-handle` through `neoment-notify-add-candidate`; unread activity is set in the same place with `neoment-room-set-unread-activity`.
- `neoment-invited-room` has no inviter; `neoment-events-handle-invited` only records joined members from `invite_state`.
- User prompts and moderation write paths live in `neoment-moderation.el` (`neoment-moderation--read-from`, `--member-candidates`, `--user-id-p`, `neoment-moderation-report-user`, which already acts with no power level and refuses the user's own id).

## Goals / Non-Goals

**Goals:**
- One source of truth for the ignored set (the client), changed through a single setter used by sync, the cache loader, the one-time fetch and the commands.
- Hide at render time, so unignoring needs only a re-render, and nothing is deleted from local storage.

**Non-Goals:**
- Removing an ignored user's events from the room's message table or the saved cache.
- Back-filling history after an unignore beyond what the server's fresh sync and normal `P` back-pagination give.
- A placeholder option for hidden messages (`neoment-ignored-placeholder`): skipped as the issue allows. Only reply quotes get a fixed placeholder, because hiding the quote text is required and an empty quote would look broken.

## Decisions

### Persistence: save the list in `cache.json`, with a one-time GET only for old caches
The ignored list is saved as `ignored_users` (a JSON array of ids) in `cache.json` and loaded with it.
- Why: it works offline and before the first sync answers, needs no request on each start, and fits the existing cache, which already holds the sync token. The issue's worry that a change made on another device while neoment was closed would be missed does not hold: the saved token makes the next sync incremental, and an incremental sync includes the account data events that changed since that token. The two can only drift apart if the cache and the token disagree, and they are written together.
- Gap: a cache written by an older version has a token but no list, and the server will not resend an unchanged list. So when the loaded cache has a sync token and no `ignored_users` key, the slot stays "unknown" and `neoment-login` (after `neoment-storage-restore-session` succeeds, next to `neoment-sync-start`) sends one `GET .../account_data/m.ignored_user_list`. Its answer is applied only while the slot is still unknown, so a list that sync delivered meanwhile wins. `M_NOT_FOUND` counts as an empty list; other errors leave the list unknown without a message (see Risks).
- Initial sync: a sync without a `since` token carries all global account data, so when it has no `m.ignored_user_list` the list becomes known and empty (`neoment-sync-process` knows the sync is initial). Without this, an account that never ignored anyone would stay unknown and repeat the one-time GET on every start.
- Alternative rejected: GET on every start. Adds a request and a race with the first sync for no gain, since incremental sync already delivers changes.

### State: a list slot with an explicit unknown marker
`neoment-client` gets an `ignored-users` slot: `unknown` while unknown (the default), else a list of id strings, possibly empty (nil). An explicit marker is needed because an empty list is a valid known state. The set is small (tens at most), so a list is simpler than a hash table for saving, comparing and building the PUT body; `neoment-user-ignored-p` is a `member` lookup.
- `neoment-ignored-users` returns the list (nil when unknown or empty), and `neoment-ignored-users-known-p` tells whether it is known; `neoment-user-ignored-p (user-id)` tests membership.
- `neoment-client-set-ignored-users (ids)` normalizes (keeps strings that pass the user id check, drops duplicates, sorts), stores, and when the set changed (compared as sorted lists; unknown -> empty counts as no visible change) drops invited rooms whose inviter is now ignored and runs `neoment-client-ignored-users-changed-functions` with the old and new lists.
- The cache saver writes `ignored_users` only when known, as a vector so an empty list encodes as `[]` (`neoment-json-encode` turns nil into `{}`). An unknown list is not written, so it stays unknown across a save and the one-time fetch is retried on the next start. The loader treats the key's presence (`assq`) as known.

### Re-rendering: a hook, not changed room ids from sync
The issue suggests returning every joined room id from `neoment-sync--process-account-data`. Instead, `neoment-room.el` adds `neoment-room-refresh-all` (room buffers, thread buffers and the room list) to the hook, and `neoment-room-info.el` adds a function that re-renders open room info buffers. The command write path uses the same setter, so a change from a command and one from sync refresh the same way, and the sync function does not need to know about buffers. Sync's echo of a change made here finds the set unchanged and does nothing.

### Hiding: filter at the few render choke points
Beyond the timeline, the typing line leaves out ignored users, and navigation never chases a hidden message: `R` on a reply to an ignored user, and going to a pinned message of an ignored user, stop with a message before any history load, since the target would never be shown. The pinned messages list labels such entries `Message from an ignored user`, as reply quotes do, so their content does not leak there either. A live thread reply from an ignored user does not bump the root's local reply count.

- `neoment-room--visible-messages` removes messages whose sender is ignored. This covers room and thread buffers, the unread marker anchor, `n`/`p` navigation (it works on the rendered text), and the who-read list.
- `neoment-room--receipt-placement` skips ignored users' receipts (covers `Read by` lines and the who-read list).
- `neoment-room--reaction-line` drops ignored senders from each reaction's entries and drops a reaction left empty, before counting.
- The reply quote in `neoment-room--message-lines` shows `<bar> Message from an ignored user` when the replied message's sender is ignored.
- The room list preview skips ignored senders: `neoment-rooms--preview-lines` picks the newest non-state message whose sender is not ignored (a small `neoment-room-last-message` variant or optional predicate), so other callers of `neoment-room-last-message` are unchanged.
- State events are applied by the events layer as today; only their timeline lines disappear through the visible-messages filter.
- A thread root sent by an ignored user is hidden in the main timeline like any message, so its thread indicator is not reachable from there; the thread replies of others stay in the room and show if the thread buffer is open. Accepted as rare.

### Notifications and unread activity: skip at the source
In `neoment-events-handle`, a new message from an ignored sender does not call `neoment-notify-add-candidate` and does not set unread activity. `neoment-notify-add-candidate` also returns early for an ignored sender, as a second guard for any other caller. Server-side `unread_notifications` counts are left alone: the server already excludes ignored users' events once the list is set.

### Invites: remember the inviter
`neoment-invited-room` gets an `inviter` slot, set in `neoment-events-handle-invited` from the `sender` of the `m.room.member` event whose `state_key` is the user's own id and whose membership is `invite`. It is saved as `inviter` in `invited_rooms` (null when unknown). `neoment-sync--process-invited` removes the invited room after processing when its inviter is ignored; the setter removes held invites whose inviter becomes ignored (also those loaded from the cache), and the room list refreshes through the hook. Invites with no known inviter (old cache) are kept.

### Commands and write path in `neoment-moderation.el`
The write path sits next to `neoment-moderation-report-user`, which shares the shape (no power level, self check, member prompt, confirmation):
- `neoment-moderation-ignore-user (room-id &optional user-id)`: with no user, reads one with `completing-read` over the room's joined members minus the user and the already ignored (when `room-id` is a joined room; otherwise no candidates), with no required match; validates with `neoment-moderation--user-id-p`; refuses self and already-ignored; asks `yes-or-no-p`; then writes.
- `neoment-moderation-unignore-user (&optional user-id)`: with no user, reads one of `neoment-ignored-users` (required match), annotated with known display names; writes without confirmation.
- `neoment-unignore-user`: the autoloaded global command; it calls the above, so it works from any buffer. When the list is unknown it first fetches it through `neoment-moderation--with-ignored-known`, the same fetch the write path uses, and asks from the command loop (`neoment-moderation--prompt-later`) once it is known; a failed fetch shows `Failed to load the ignored users: <error>`.
- `neoment-ignore-user`: the autoloaded global counterpart, calling `neoment-moderation-ignore-user` with no room, so only a typed id is read; the validation, refusals, confirmation and write are the room command's. Both global commands are `neoment-command` subcommands (`ignore`, `unignore`).
- Both writes go through one function that builds `((ignored_users . (("@b:s") ("@c:s"))))` (string keys, nil values, which `neoment-json-encode` emits as empty objects; an empty set gives `{}`) from `neoment-ignored-users` read at that moment, PUTs it with the new `neoment-api-set-account-data`, and on success calls the setter with the new list and shows `Ignored <member>` / `Unignored <member>`; on error shows `Failed to ignore <member>: <error>` through `neoment-notify--error` (as `neoment-moderation--report-error` formats errors). A module variable marks a write in flight; while set, a new change is refused with `An ignore change is still being sent`. It is cleared in the callback and on `neoment-client-reset-hook`.
- Alternative rejected: optimistic update with rollback. Rendering would flash content away and back on failure, and a sync arriving mid-request would make the rollback target ambiguous. Waiting for the server is simpler; the request is small.
- Alternative rejected: queueing concurrent changes. Refusing is enough for a keyboard user and avoids building a PUT from a list that is about to change.

### Keys
- Room buffer: `h` (free in `neoment-room-mode-map` and in `neoment-room-menu`) runs `neoment-room-ignore-user`, which uses `neoment-room--moderation-target` exactly like `neoment-room-report-user`. In the menu's Moderation column: `("h" "Ignore user" neoment-room-ignore-user)` and `("Y" "Unignore a user" neoment-unignore-user)`, with no `:inapt-if-not` check. `Y` is not bound in the mode map; it is free in the menu, while the obvious `H` is taken there by history visibility.
- Room info: `h` (free) toggles ignore on the member at point (`neoment-room-info--line-member`), or reads a user off a member line. `RET` actions gain `Ignore` or `Unignore` (not on the own line), placed before `Report`. The members hint gains `[h] ignore`.
- `neoment-menu` Settings column: `("I" "Ignore a user" neoment-ignore-user)` and `("i" "Unignore a user" neoment-unignore-user)`; `I` is free there.

### HTTP helpers
`neoment-api-set-account-data (type content callback)` and `neoment-api-get-account-data (type callback)` next to `neoment-api-set-room-account-data`. The GET passes `(:ok nil)` for a 404 `M_NOT_FOUND`, so callers see "no data" rather than an error.

## Risks / Trade-offs

- [Render cost of `neoment-user-ignored-p` per message] → The list is tiny and the check is skipped entirely when the list is empty (a single `null` test before filtering).
- [Old cache: one-time GET fails (offline)] → The list stays unknown and behaves as empty; nothing is written for it, so the fetch is retried on the next start. The server still filters new events in the meantime.
- [Messages held locally from an ignored user stay in `cache.json` as a room's last message] → They are never shown (preview filter) and are replaced as new messages arrive. Acceptable; deleting them would make unignore lossy.
- [Hidden thread root makes a thread unreachable from the main timeline] → Rare; documented above.
- [Thread reply counts may include ignored users] → Only the local increment for live replies skips ignored senders; the count the server sends in `unsigned.m.relations.m.thread.count` may still include their replies, and it replaces the local count when the root is fetched again. Acceptable: recounting would need the whole thread.
- [A sync change arrives while our PUT is in flight] → The PUT body was built from the list at command time and may drop the other device's change. Same window as every Matrix client; the in-flight guard keeps our own changes from racing each other.

## Migration Plan

No migration step. Old caches load with the ignored list unknown and the invites' inviter missing (see the specs); the one-time GET fills the list. Rollback: an older neoment ignores the extra `ignored_users` and `inviter` keys in `cache.json`.

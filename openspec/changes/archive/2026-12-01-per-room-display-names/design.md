# Design

## Context

See proposal.md (Why). Current state (main at `a63189f`):

- `neoment-client` has one `display-names` table, user → `(NAME . TS)` (`neoment-client.el:46`). `TS` = 0 marks a name from `joined_members` or `GET /profile`. History never replaces it, but a live event does.
- Writers: `neoment-events-member-message` (`neoment-events.el:453-457`, only when `displayname` is a string), `neoment-events--history-may-set-name-p` (`neoment-events.el:390`), `neoment-room--fetch-members` (`neoment-room.el:1178`, only when unknown), and the profile fetch callback (`neoment-events.el:71-99`, only when unknown, and it also stores nil on a definite failure).
- Readers: `neoment-display-name` / `neoment-has-display-name` (`neoment-client.el:292-310`) are called without a room at about 30 sites. These are the timeline margin, reply quote, typing line and thread buffer name (`neoment-room.el:174,658,761,1318`), membership/alias/redaction texts (`neoment-events.el:334,410,460,789`), heroes/members room names and other-members (`neoment-client.el:348,388,490`), compose mention links, completion annotation and buffer name (`neoment-compose.el:68,175,217`), notifications (`neoment-notify.el:187`), room-list user line and previews (`neoment-rooms.el:238,273`), room-info members (`neoment-room-info.el:71`) and the reaction popup (`neoment-media.el:652`).
- `neoment-events-member-message` both builds text and stores the name. It is also called from `neoment-sync--process-left` (`neoment-sync.el:195`) *after* `neoment-remove-room`.
- Invited rooms already keep `(ID . NAME)` in `neoment-invited-room-members`.
- Display names are not persisted in the storage cache.

## Goals / Non-Goals

**Goals:**
- Each joined room has its own name table, and member removal of `displayname` clears the name.
- Every room-context lookup passes the room, and no lookup silently uses another room's name.
- Keep the existing ordering rules (newer wins, history never beats current), now applied per room.

**Non-Goals:**
- Disambiguating duplicate display names (Matrix spec "name (mxid)" rule). That is a separate feature.
- Persisting per-room names in the storage cache. After a restart, names come from the profile until the room delivers member events or is opened.
- Re-rendering message text that already has a name baked in (redaction text, membership text) when a name changes later. This is unchanged from today.

## Decisions

1. **Per-room table on `neoment-room`.** Add a `member-names` hash (user → `(NAME . TS)`, with NAME nil meaning "cleared"), separate from `members`. Names are needed for users who left (old senders in history), and `members` only holds current joins.
   *Alternative rejected:* storing the name as the value of `members`, because it would lose names of non-members.
   The table survives `neoment-room-set-tracked` (untracking). It is small, and room-list previews and room names need it.

2. **The global table holds profile names, kept fresh by live events.** `neoment-client-display-names` keeps `(NAME . TS)`. Another user's member events never write a name there, so the profile fetch callback stores unconditionally, without the `unless has-display-name` guard. Because a fetched name is otherwise kept for the whole session, a live (non-history) `join`/`invite` keeps it fresh:
   - For the user's own id, it stores the event's name (or nil) with the newer-wins rule. The room-list header, which reads the global name, then follows a rename made from another client.
   - For another user, a cached profile entry whose name differs from the event's (including a removal) is forgotten (`remhash`). The next room-less lookup, or a lookup in a room whose entry is cleared, fetches the profile again and shows the user id meanwhile. So "Bob removed their display name" is not followed by messages still labelled with the stale `Bob`.
   History events never touch the global table. *Alternative rejected:* storing another user's live name globally. A room-specific name would then leak into rooms without one, which is the bug of #35.
   The newer-wins rule lives in one helper, `neoment--set-name-if-newer`, which takes the target table and is shared by `neoment-set-display-name` and `neoment-room-set-member-name`.

3. **Lookup order.** `(neoment-display-name USER &optional ROOM-ID)` returns: a string room name, then a global profile name, then the user id. It fetches the profile when no global entry exists, exactly as today. A cleared room entry (nil name) falls through to the global name. That matches the issue ("global profile name as fallback"). *Alternative rejected:* showing the user id right after a removal, ignoring the profile. The issue explicitly asks for the profile fallback, and a user who removes a room-specific name usually reverts to the profile name.
   `neoment-has-display-name` takes the same optional ROOM-ID and is true when that lookup yields a real name. With an invited room id, lookup reads the invited room's member alist.

4. **Explicit room argument, not an implicit buffer-local.** Callers pass a room id. Defaulting to `neoment--room-id` is rejected, because sync and notification code runs outside room buffers and would silently get the wrong (or no) room. The argument stays optional so the room-list header (own name) and any other room-less call keep working.

5. **Split name storage from text building.** The `m.room.member` branch of `neoment-events-handle` updates the room's name table first (set or clear, with the history rule), then calls `neoment-events-member-message ROOM-ID EVENT`, which only builds text. The left-room path in `neoment-sync--process-left` builds the message before `neoment-remove-room`, so the moderator's name in that room is still available, and it stores nothing. The setter applies only to `join` and `invite`. `leave`/`ban` events usually omit `displayname`, and clearing on them would hide who left.

6. **Removal ordering.** A clear is stored as `(nil . TS)` under the same rules as a set. This way a removal from a live event is not undone by an older history `join` (spec scenario "Older removal in history"). The history rule (`neoment-events--history-may-set-name-p`) moves to the per-room table: allowed when the stored room entry has TS > 0 and is not newer, or when the room has no entry *and no global profile name is known* for the user. The second guard keeps the old semantics: after a restart `member-names` is empty, and a years-old history name must not hide the current profile name in every message. A history name may still fill the room when the profile is unknown or the fetch failed.

7. **`joined_members` is authoritative for the room.** It overwrites every entry with `(NAME-or-nil . 0)`, instead of filling only unknown users as today. This fixes stale names that a history page stored before the response arrived. The request records its start time (local ms), and the callback skips an entry whose timestamp is newer than that: a live event processed while the request was in flight is at least as new as the response. History events are older than the start, so the response still replaces them. A server clock behind the local one can make an in-flight live rename look older and be overwritten; the next change to the name corrects it. *Alternative rejected:* snapshotting the table and skipping every entry changed in flight, because history pages load at the same time as the request and would then win over the response.

8. **Event-message helpers get the room.** `neoment-events-event-to-message` and `neoment-events--redaction-text` take the room id so the redactor's name is the room name. The canonical-alias text already has the room. `neoment-events--event-message-fields` (reply fetch) passes the room id of the reply being resolved.

9. **Mention names are escaped.** The display name in a mention `<a>` of `formatted_body` goes through `neoment-markdown--escape` (`&`, `<`, `>`), so a name such as `</a><img src=x>` can't inject HTML.

10. **Tests.** Existing tests that `puthash` into `neoment-client-display-names` to fake a member name move to a test helper that sets the per-room name (or the global profile name, where the test is about the fallback). The helper keeps the churn in 9 test files mechanical.

## Risks / Trade-offs

- [A call site is missed and still shows the profile name] → tasks list every caller found by grepping `neoment-display-name` / `neoment-has-display-name`. The final task re-greps and requires each remaining room-less call to be intentional.
- [After restart, untouched rooms show profile names instead of room names until the room syncs member state or is opened] → accepted (non-goal). Today they show whatever room happened to set the global name, which is no better.
- [More profile fetches: users seen only through member events in one room used to supply a name for all rooms] → fetches are already de-duplicated and rate-limited per user (`neoment-events--profile-requests`, retry cooldown). A user is fetched again only after a live member event with a name that differs from the cached profile name.
- [A user with a room-specific name keeps invalidating their profile entry] → only live `join`/`invite` events do it, which are rare, and only when the name differs from the cached one.
- [The own user's room-specific name becomes the header name] → accepted: the header shows the newest name the user set, which is usually the profile rename.
- [Internal API change breaks out-of-tree code calling `neoment-set-display-name`] → keep `neoment-set-display-name` as the profile-table setter with the same signature. Only its callers in member handling change.

## Migration Plan

No data migration: display names are not persisted. Ship as one change; rollback is a revert.

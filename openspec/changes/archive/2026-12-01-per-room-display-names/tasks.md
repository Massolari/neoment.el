# Tasks

Closes #35. See design.md for the decisions referenced below.

## 1. Per-room name model (`neoment-client.el`)

- [x] 1.1 Add a `member-names` hash table (user → `(NAME . TS)`, NAME nil = cleared) to the `neoment-room` struct, and confirm `neoment-room-set-tracked` leaves it alone (design 1). Verify with an ERT case that untracking a room keeps its member names.
- [x] 1.2 Add `neoment-room-set-member-name (room user-id name timestamp)` with the "newer wins" rule, and a history-aware predicate that replaces `neoment-events--history-may-set-name-p` for the per-room table (design 6). Verify with ERT cases: newer replaces older, older is ignored, `(nil . TS)` clear follows the same ordering, history fills only an unknown or older non-zero-TS entry.
- [x] 1.3 Give `neoment-display-name` and `neoment-has-display-name` an optional ROOM-ID: a string room name, then the global profile name, then the user id. Invited rooms read `neoment-invited-room-members`. The profile fetch is unchanged when no global entry exists (design 3). Verify with ERT cases for the spec scenarios "Different names in two rooms", "Global profile name as fallback" and "Another room's name is not used", plus a cleared room name falling back to the profile name.
- [x] 1.4 Pass the room to lookups in `neoment--name-from-heroes`, the members branch of `neoment-room-display-name` and `neoment-room-other-members`. Verify with the spec scenario "Room name from members" as an ERT case.

## 2. Event handling (`neoment-events.el`, `neoment-sync.el`)

- [x] 2.1 Move name storage out of `neoment-events-member-message` into the `m.room.member` branch of `neoment-events-handle`. `join`/`invite` sets or clears the room name, and is subject to the history rule when IS-HISTORY. `leave`/`ban`/`knock` store nothing. Storage happens before the text is built (design 5). Verify with ERT cases for "Display name removed", "Leave keeps the room name", "Older removal in history" and the existing history scenarios ("Older display name in history", "Fetched display name beats history", "Live member event replaces a fetched display name") rewritten per room.
- [x] 2.2 Change `neoment-events-member-message` to take the room id and resolve `<target>` and `<sender>` names in that room, without storing anything. Verify that the existing membership-text tests pass with names set per room.
- [x] 2.3 In `neoment-sync--process-left`, build the member message before `neoment-remove-room`. Verify with the ERT case "Left room message" (moderator's room name in the acknowledgement text).
- [x] 2.4 Pass the room id through `neoment-events-event-to-message`, `neoment-events--redaction-text`, `neoment-events--apply-redaction`, `neoment-events--event-message-fields` (reply fetch) and the canonical-alias text (design 8). Verify with ERT cases: the redactor and alias-setter names come from the event's room.
- [x] 2.5 Make the profile fetch callback write only the global table, storing unconditionally (design 2). Verify that the existing profile-fetch tests (definite failure, transient retry, reset) still pass, and that a fetched name doesn't overwrite a room name.

## 3. Room buffer and room data (`neoment-room.el`, `neoment-media.el`, `neoment-room-info.el`)

- [x] 3.1 Make `neoment-room--fetch-members` overwrite each member's room name with `(NAME-or-nil . 0)` (design 7). Verify with an ERT case for "joined_members replaces a history name".
- [x] 3.2 Pass the room id in the margin sender (`neoment-room--margin-string`), the reply quote, the typing line and the thread buffer name (`neoment-room-open-thread`). Verify with an ERT render test for "Timeline uses the room name" (margin).
- [x] 3.3 Pass the room id in `neoment-media-popup-text` (reaction senders, from `neoment--room-id`) and `neoment-room-info--members`. Verify with ERT cases showing each uses the room name.

## 4. Compose, rooms list and notifications

- [x] 4.1 Pass the room id in `neoment-compose--html-with-mentions` (via `neoment-compose-message-content`, which needs the target room), `neoment-compose-mention-capf` annotation, `neoment-compose--mention-candidates` (through `neoment-room-other-members`) and `neoment-compose-buffer-name`. Verify with ERT cases "Complete by the room's name" and "Mention uses the room's name".
- [x] 4.2 Pass the room id in `neoment-rooms--preview-lines` (last-message sender). Keep `neoment-rooms--user-line` room-less on purpose. Verify with an ERT case for a preview sender with different names in two rooms.
- [x] 4.3 Pass the room id in the notification title (`neoment-notify.el`). Verify with an ERT case that the notification sender is the room name.

## 5. Tests migration and integration checks

- [x] 5.1 Add a test helper that sets a member name in a room, and switch the existing tests that `puthash` into `neoment-client-display-names` or call `neoment-set-display-name` to stand in for member names to use it. Keep the global table only in tests about the profile fallback. Verify with `make test`.
- [x] 5.2 Re-grep `neoment-display-name` and `neoment-has-display-name`. Verify that every remaining call without a room id is room-less on purpose (only the room-list user line), and note it in the PR description.
- [x] 5.3 Run `make compile lint test`. Verify there are no new warnings and all tests pass.

## 6. Review fixes

- [x] 6.1 A live member event for the user's own id stores the name in the global table, newer wins (design 2). Verify with the ERT case "Own rename from another client" (history and older live events don't change it).
- [x] 6.2 A live member event with a name that differs from another user's cached profile name forgets that entry, so it is fetched again (design 2). Verify with ERT cases for "Removal forgets a stale profile name" (profile cached before the removal) and a rename.
- [x] 6.3 History fills an empty room entry only when no global profile name is known (design 6). Update `neoment-events-history-keeps-fetched-display-name` and verify that history still replaces an older event's room name.
- [x] 6.4 `neoment-room--fetch-members` skips entries set by a live event after the request started (design 7). Verify with the ERT case "joined_members keeps a live rename in flight".
- [x] 6.5 Escape the display name in the mention link (design 9). Verify with an ERT case for a name containing `</a><img src=x>`.
- [x] 6.6 Factor the newer-wins rule into `neoment--set-name-if-newer` used by both setters (design 2). Verify with `make test`.

## Workflow follow-up

- The PR description includes "Closes #35".
- Sync the delta specs (`matrix-events`, `message-compose`) and archive the change after review.

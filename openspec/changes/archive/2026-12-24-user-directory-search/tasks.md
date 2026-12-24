# Tasks

## 1. API and name recording

- [x] 1.1 Add `(cl-defun neoment-api-search-users (&key term (limit 20) callback))` to `neoment-http.el` next to `neoment-api-public-rooms`, sending `POST /_matrix/client/v3/user_directory/search` with `((search_term . TERM) (limit . LIMIT))`. Verify with an ERT test (with `neoment-test-with-http`) that a search for `carol` sends that method, path and JSON body `{"search_term": "carol", "limit": 20}` and passes `(:ok ...)`/`(:error ...)` through.
- [x] 1.2 Add a helper in `neoment-client.el` next to `neoment-set-display-name` (e.g. `neoment-remember-display-name (user-id name)`) that stores `(NAME . 0)` in `neoment-client-display-names` only when the id has no entry and NAME is a non-empty string, returning non-nil when it stored. Verify with ERT: stores for an unknown id; keeps a fetched name `Zack` and a cached `(nil . 0)` entry; ignores `""` and non-strings; no-op without a client.

## 2. Shared directory search (`neoment-moderation.el`)

- [x] 2.1 Add `neoment-moderation--directory-candidates (response &optional exclude)` (EXCLUDE a predicate) per design decision 2. Verify in `test/neoment-moderation-test.el`: server order kept; non-string/non-id `user_id`, the user's own id, duplicates and excluded ids dropped; `""`/non-string `display_name` gives a nil name; a non-list `results` gives nil.
- [x] 2.2 Add `neoment-moderation--search-term (text)` (trim, drop one leading `@`, nil when empty) and a `defconst` for the limit 20. Verify with ERT: `carol`, ` @carol `, `@`, `""`.
- [x] 2.3 Add `neoment-moderation-search-user (term label exclude on-pick &optional on-miss on-blank)` per design decision 4: `Searching users for "<term>"...`; `No users found for "<term>"` / `Failed to search users: <e>` (or ON-MISS with that string through `neoment-moderation--prompt-later`); otherwise record names (task 1.2, then `neoment-client-mark-room-changed nil` if any stored) and, from the command loop, `neoment-moderation--read-from` with `LABEL: ` or `LABEL (more matches, refine the search): `, calling ON-PICK with a non-blank answer and ON-BLANK (when given) with a blank one. Verify in `test/neoment-moderation-test.el` with stubbed HTTP and a recorded `completing-read`: prompt and candidates; `limited` prompt; no-results, `500` and `M_LIMIT_EXCEEDED` messages (and ON-MISS receives them); a blank answer calls ON-BLANK when given and nothing (no error) otherwise; `C-g` at the results prompt calls neither ON-PICK nor ON-BLANK and shows no error; `neoment-client-fetch-display-name-function` (recording stub as in the #275 tests) is never called while building or annotating the prompt.

## 3. Invite

- [x] 3.1 In `neoment-moderation-invite`, replace the `Not a user id` branch for a read or passed answer with: search term present -> `neoment-moderation-search-user` with label `Invite user`, exclude `(lambda (id) (neoment-room-is-member-p room-id id))`, ON-PICK re-calling `neoment-moderation-invite room-id id`; no term (lone `@`) -> `Not a user id: @`. When USER-ID is passed (including from ON-PICK), keep `Not a user id` and do not search. Update the docstring and `neoment-moderation--read-user`'s. Verify in `test/neoment-moderation-test.el`: `carol` sends a search then `POST /rooms/<r>/invite` for the pick; `@carol` searches `carol`; a full id sends no search; a joined member in the results is not offered; `dave` at the results prompt gives `Not a user id: dave`; blank answer sends nothing; replace the old "Invalid id" test.
- [x] 3.2 Update the `README.md` description of room invite (the `I` `neoment-room-invite` row of the room buffer keys) to say a name is searched in the user directory. Verify by reading the rendered table row.

## 4. Create room

- [x] 4.1 In `neoment-create.el`, require `neoment-moderation` and make `neoment-create--invite-candidates` return `(sort (mapcar #'car (neoment-moderation--invite-candidates nil)) #'string<)`. Verify in `test/neoment-create-test.el`: the existing candidates test still passes; a member of a 51-member non-direct room is not a candidate; a member of a direct chat is.
- [x] 4.2 Convert `neoment-create--read-invite` to `(callback &optional initial prefix)` and `neoment-create--read-answers` to `(space-p callback)`, and adapt `neoment-create--run`, per design decision 6 (first non-id entry searched with label `Invite`, exclude the other entries; pick replaces the entry and re-asks with `"<entries>, "` initial input; miss re-asks with unchanged entries and `<message>. ` prompt prefix; blank at the results prompt (ON-BLANK) re-asks with unchanged entries and no prefix; lone `@` re-asks with `Not a user id: @. `). Verify in `test/neoment-create-test.el`: update all `read-answers` tests to capture the plist through the callback; `bob, @carol:t` searches `bob`, and after picking `@bob:s` and confirming the filled-in prompt the `createRoom` body has `invite` `["@bob:s", "@carol:t"]`; no `createRoom` while the search is pending; no results re-asks with `No users found for "zzz". Invite (...): ` and `zzz, @carol:t, `; a blank answer at the results prompt for `bob` in `bob, @carol:t` re-asks `Invite (...): ` with `bob, @carol:t, ` and sends no `createRoom` (replace any test expecting blank to cancel); `C-g` at the results prompt sends no `createRoom` and asks nothing more; `neoment-space-create-room` tests still pass.
- [x] 4.3 Update the `neoment-create-room` row of `README.md` (invitees may be typed by name and are looked up in the user directory). Verify by reading the row.

## 5. Direct message command

- [x] 5.1 In `neoment-room.el`, extract `neoment--open-or-create-dm (user-id)` from the `@` branch of `neoment-join` with identical messages and requests, and call it from `neoment-join`. Verify the existing `neoment-join` DM tests in `test/neoment-actions-test.el` still pass unchanged.
- [x] 5.2 Add the autoloaded `neoment-direct-message (&optional target)` per design decision 7 (login check before the prompt; `Direct message (user id or name): ` over `neoment-moderation--invite-candidates nil`; id -> open/create; other text -> search with label `Direct message`, ON-PICK validates then opens/creates; blank does nothing). Verify in `test/neoment-actions-test.el` (next to the `neoment-join` DM tests): a name resolves through the search and opens an existing DM; a name creates a DM with the same `createRoom` body as `neoment-join`; a full id sends no search; logged out shows `Not logged in` and asks nothing.
- [x] 5.3 In `neoment.el`, add `("m" "Direct message" neoment-direct-message)` to the Rooms column of `neoment-menu` and `("direct_message" . neoment-direct-message)` to `neoment-subcommands`; add the `declare-function`/autoload as needed. Verify with tests like the existing ignore ones (`transient-get-suffix 'neoment-menu "m"` runs `neoment-direct-message`; `(assoc "direct_message" neoment-subcommands)`).
- [x] 5.4 Add a `neoment-direct-message` row to the command table in `README.md` (also `direct_message` in `neoment-command` and "Direct message" (`m`) in `neoment-menu`). Verify by reading the row.

## 6. Integration

- [x] 6.1 Run the full test suite and the linter (`make compile`, `make lint`, `make test`) and verify both pass with no new byte-compile warnings.
- [x] 6.2 Run `openspec validate user-directory-search --strict` and verify the change is valid.

## Workflow follow-up

- Archive the change after review and merge.

# Tasks

Run the checks with `make test`, `make compile` (warnings are errors) and `make lint` (checkdoc and package-lint).

## 1. Power levels and permission rules

- [x] 1.1 Extend `neoment-power-levels-from-content` (`neoment-client.el`) with `:invite` (default 0), `:kick`, `:ban`, `:redact` (default 50), and update its docstring and the `equal` expectations in the existing `neoment-power-levels-normalize-*` tests in `test/neoment-events-test.el`; add tests for the `Moderation levels` scenarios (string and malformed values). Verify with `make test`.
- [x] 1.2 Write `neoment-room-member-level` (returns `creator` for recorded creators) and `neoment-room-user-level`, plus a level comparison that puts `creator` above every number; add ERT tests for users entry, `users_default`, 0 and creator. Verify with `make test`.
- [x] 1.3 Write `neoment-room-can-invite-p`, `neoment-room-can-kick-p`, `neoment-room-can-ban-p`, `neoment-room-can-unban-p`, `neoment-room-can-redact-p` and `neoment-room-can-set-level-p`, each returning t or the refusal string from the `room-moderation` spec, with a nil target meaning "user level only" and unknown power levels allowing; add ERT tests for every scenario of `Moderation permission rule`, `Redaction permission rule` and `Power level change rule` in the room-permissions delta. Verify with `make test`.
- [x] 1.4 Update `neoment-storage--power-levels-to-json` to write `invite`, `kick`, `ban`, `redact`, and make loading treat cached power levels without `redact` as unknown (update the comment there); add round-trip and old-cache tests for the `Cached moderation levels` scenarios, and check the existing cache tests still pass. Verify with `make test`.

## 2. Membership tracking and API

- [x] 2.1 Add `neoment-api--membership` and `neoment-api-invite`, `neoment-api-kick`, `neoment-api-ban`, `neoment-api-unban` to `neoment-http.el` (reason only when non-empty, invite without reason), and `neoment-api-room-members` (one `GET .../members?membership=<m>` per membership, one callback); add tests with `neoment-test-with-http` checking method, URL and JSON body for the `Membership requests` scenarios. Verify with `make test`.
- [x] 2.2 Add the `invited` and `banned` hash slots to the `neoment-room` struct with `neoment-room-invited-list` / `neoment-room-banned-list`, and update the `m.room.member` branch of `neoment-events-handle` so live events move the target between members, invited and banned (history changes nothing); add tests for `Live ban`, `Invite accepted`, a history ban and a `leave` from invited. Confirm `neoment-storage` does not write the new slots. Verify with `make test`.

## 3. Shared moderation module

- [x] 3.1 Create `neoment-moderation.el` (header, `lexical-binding`, requires `neoment-client`, `neoment-http`, `neoment-notify`) with `neoment-moderation--member-label`, `neoment-moderation--ensure-joined`, `neoment-moderation--report-error` (`M_FORBIDDEN` vs other), `neoment-moderation--read-member` (completing-read, user id candidates with display-name annotation) and `neoment-moderation--read-user` (known users minus joined members); add `(require 'neoment-moderation)` to `neoment.el`. Add tests for the label format, the forbidden/other error texts and the candidate lists. Verify with `make test` and `make compile`.
- [x] 3.2 Write `neoment-moderation-fetch-members` (asks for invited and banned only, replaces invited/banned except users changed live since the fetch started, leaves joined members alone, stores names at timestamp 0 without overriding newer ones, calls back on success and failure); test with a fake `/members` answer. Verify with `make test`.
- [x] 3.3 Write `neoment-moderation-invite`, `neoment-moderation-kick`, `neoment-moderation-ban` and `neoment-moderation-unban` (permission refusal before prompts, self refusal, `y-or-n-p` confirmation with the revoke wording for invited targets, `Reason (optional): `, success messages, unban prompt over banned users after a members fetch, `No banned users in <room>`); test each scenario of `Invite a user`, `Kick a member`, `Ban a member`, `Unban a user`, `Own account is not a moderation target`, `Permission refused before prompting` and `Forbidden responses`, stubbing `y-or-n-p`, `read-string` and `completing-read` with `cl-letf`. Verify with `make test`.
- [x] 3.4 Write `neoment-moderation-set-power-level` (fetch live content, 404 refusal, checks on the fetched levels, preset `completing-read` and `Custom...` `read-number`, unchanged level, `yes-or-no-p` warnings except for creators, `users` change or removal at `users_default`, `neoment-api-send-state`, store the new parsed levels on success); test the `Power level choice`, `Power level request keeps the other content` (encode the sent body and compare JSON), `Power level limits` and `Irreversible power level warnings` scenarios. Verify with `make test`.
- [x] 3.5 Write `neoment-moderation-set-name` and `neoment-moderation-set-topic` (state permission check, `read-string` with current value as initial input, no request when unchanged, success messages); test the `Room name and topic` scenarios and the `Moderation needs a joined room` refusal. Verify with `make test`.

## 4. Room buffer

- [x] 4.1 In `neoment-room.el`, require `neoment-moderation`, add `neoment-room--moderation-target` and the commands `neoment-room-invite`, `neoment-room-kick`, `neoment-room-ban`, `neoment-room-set-power-level`, `neoment-room-unban`, `neoment-room-set-name`, `neoment-room-set-topic`; bind `I`, `K`, `B`, `+` in `neoment-room-mode-map`. Test the `Room mode moderation keys` scenarios (sender at point, no message, `C-u`) and add the new bindings to the expected list in `test/neoment-actions-test.el`. Verify with `make test`.
- [x] 4.2 Add the `"Moderation"` (`I`, `K`, `B`, `+`, `X`) and `"Room settings"` (`E`, `T`) groups to `neoment-room-menu`, with `:inapt-if-not` predicates (`neoment-room--may-invite-p`, `neoment-room--may-kick-p`, ...) built on the nil-target permission functions; test that `neoment-room-menu-covers-room-keys` still passes, that `X`, `E`, `T` map to their commands via `neoment-actions-test-menu-command`, and that the predicates give the `Regular member's menu` result in a room buffer. Verify with `make test`.
- [x] 4.3 Add the permission check to `neoment-room-redact` before `read-string`; test both `Redact permission check` scenarios and that the existing redact tests still pass. Verify with `make test`.
- [x] 4.4 Document the new room keys and menu groups in `README.md` (room buffer key table) so `neoment-finishing-test` finds the symbols. Verify with `make test`.

## 5. Room info buffer

- [x] 5.1 Add the `neoment-room-info-role` face to `neoment-faces.el`, and change `neoment-room-info-render` to put `neoment-member` and `neoment-membership` text properties on member lines, append role labels, show the hint line and the `Invited`/`Banned` sections; test the `Members list`, `Member role labels` and `Invited and banned sections` scenarios on the rendered string and its properties. Verify with `make test`.
- [x] 5.2 Add `neoment-room-info-kick`, `-ban`, `-unban`, `-set-power-level`, `-invite`, `-set-name`, `-set-topic` and `neoment-room-info-member-actions` (`Open direct message` through `neoment-join`, loaded lazily with `declare-function`; `Copy user id` with `kill-new` and `Copied <id>`), bind `k`, `b`, `u`, `P`, `I`, `E`, `T`, `RET` in `neoment-room-info-mode-map`; test the `Member line actions` and `Member actions with RET` scenarios, including the invited-room refusal. Verify with `make test`.
- [x] 5.3 Make `neoment-room-info-open` fetch the members of joined rooms and re-render when they arrive, and call `neoment-room-info-refresh` from `neoment--after-sync` in `neoment.el`; test that a sync kick re-renders the open info buffer without the member and that point stays on its line. Verify with `make test`.
- [x] 5.4 Add the new room info keys to the room information column of the key table in `README.md`. Verify with `make test`.

## 6. Review fixes

- [x] 6.1 Defer the unban prompt and the power level prompts to the command loop with `neoment--defer`, cancelling on `quit` and showing other errors (`neoment-moderation--prompt-later`); test that nothing is asked from the callback and that `C-g` sends nothing.
- [x] 6.2 Refuse kick and ban on a banned target with `<member> is already banned from <room>; use unban`; make the self-kick refusal key-neutral; test both.
- [x] 6.3 Keep point on the same logical line when the room info buffer re-renders with an avatar image line; test repeated refreshes.
- [x] 6.4 Record live membership change times and skip them when applying a members snapshot; fetch only `membership=invite` and `membership=ban`; test the race, the requests and the single callback.

## 7. Integration checks

- [x] 7.1 Run `make compile`, `make lint` and `make test` together and verify all pass with no warnings.
- [x] 7.2 Run `openspec validate add-room-moderation --strict` and verify it reports the change as valid.

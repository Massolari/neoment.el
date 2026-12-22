# Tasks

Run the checks with `make test`, `make compile` (warnings are errors) and `make lint` (checkdoc and package-lint).

## 1. Level label for creators

- [x] 1.1 In `neoment-moderation-level-label` (`neoment-moderation.el`), add a first clause `((eq level 'creator) "Creator")` and mention it in the docstring. Add `(should (equal (neoment-moderation-level-label 'creator 0) "Creator"))` to `neoment-moderation-level-labels` in `test/neoment-moderation-test.el`. Verify with `make test`.

## 2. Own level line in the room info buffer

- [x] 2.1 In `neoment-room-info--permissions` (`neoment-room-info.el`), in the known-levels branch, put `(concat "Your level: " (neoment-moderation-level-label (neoment-room-user-level room) (plist-get levels :users-default)))` before the permission lines, without any text property; update the docstring. Leave the `Permissions unknown` branch as is. In `test/neoment-space-info-test.el`, add `"Your level: Default (0)"` at the head of the expected list of `neoment-room-info-permissions-default-levels` and check the line has no `neoment-permission` property; extend `neoment-room-info-permissions-unknown` to assert no `Your level:` line; add tests for the `Moderator` (`users` `{"@me:s": 50}`), `Custom level` (75) and `Creator` (user in `neoment-room-creators`, room version `"12"`) scenarios. Check the whole-buffer render test (unknown levels) still passes unchanged. Verify with `make test`.
- [x] 2.2 In `test/neoment-moderation-test.el` (*Permissions in the room info buffer*), add: `S` on the `Your level:` line reads `Change permission: ` (like `neoment-moderation-info-s-off-permission-line`); `RET` on it opens no prompt and shows `No member on this line` (like `neoment-moderation-info-ret-off-member-and-permission`); and after a level change to 50 (set the room's power levels, then `neoment-room-info-render-buffer`) the buffer shows `Your level: Moderator (50)`. Verify with `make test`.
- [x] 2.3 In `README.md`, in the paragraph on the `Permissions` section, add that the section starts with a `Your level:` line showing the user's own level in the same format (`Creator` for a room creator). Verify with `make test`, `make compile`, `make lint` and `openspec validate show-own-power-level --strict`.

# Tasks

## 1. General createRoom helper

- [x] 1.1 Add `neoment-api-create-room (body callback)` to `neoment-http.el` (POST `/_matrix/client/v3/createRoom`, BODY as JSON, callback `(:ok ROOM-ID)` / `(:error ERR)`). Add an ERT test in `test/neoment-http-url-test.el` with `neoment-test-with-http`: it checks the method, URL, body passthrough and both callback shapes.
- [x] 1.2 Make `neoment-api-create-dm` call `neoment-api-create-room` with the same body. Add or extend a test in `test/neoment-actions-test.el`: `neoment-join "@bob:s"` with no existing DM sends exactly `{"invite":["@bob:s"],"is_direct":true,"preset":"trusted_private_chat"}`.

## 2. Space creation (top level)

- [x] 2.1 In `neoment-space.el`, add `neoment-space--read-new-space` (prompts and `user-error` checks per "Space creation prompts" / "Space creation input checks") and the pure `neoment-space--create-body (options &optional parent)`. Add tests: private and public bodies, no `topic` when empty, the `initial_state` parent event, an empty name stopping before the topic prompt, and invalid addresses (`#emacs:s`, `my space`, empty).
- [x] 2.2 Add `neoment-space--create` (shows `Creating space <name>...`, shows `Error creating space: <e>` on failure, calls the continuation with the room id) and the autoloaded command `neoment-create-space` (login check, prompts, `Created space <name>`, `neoment-rooms-open-room id t`). Add tests with stubbed `read-string` / `read-multiple-choice`: logged out (no prompt, no request), success (message, space buffer for `!new:s` fetches its hierarchy), `M_ROOM_IN_USE` error (message, no buffer), and `C-g` at the visibility prompt (no request).
- [x] 2.3 Bind `C` to `neoment-create-space` in `neoment-rooms-mode-map`, with `(declare-function neoment-create-space "neoment-space")` in `neoment-rooms.el`. Add `("C" "Create a space" neoment-create-space)` to the "Rooms" group of `neoment-menu`. Add a keymap test (`keymap-lookup neoment-rooms-mode-map "C"`). Update the README room list table and the `neoment-menu` mention if present, and check that `neoment-finishing-test`'s README symbol test passes.

## 3. Subspace creation

- [x] 3.1 Add `neoment-space-create-subspace`: `neoment-space--ensure-buffer`, the not-a-member message `Join this space to create a subspace in it`, then `neoment-space--may-manage-p` / `neoment-space--no-permission`, all before any prompt. Then it reads the options and creates the space with PARENT set. Add tests: outside a space buffer (`Not in a space buffer`, no prompt), not a member, and no permission (via `neoment-space-test-deny`). None of them prompts or sends a request.
- [x] 3.2 In the subspace continuation, send `m.space.child` on the parent with `{"via":[server]}`. On success: `neoment-room-add-space-child` on the parent if known, `neoment-rooms-schedule-refresh`, `Created space <name> in <parent>`, reload the parent buffer and open the new space. On failure: `Created space <name>, but could not add it to <parent>: <e>`, then open the new space. Add tests: the creation body carries `initial_state` with `m.space.parent` (`canonical` true), the `PUT .../state/m.space.child/%21new%3As` body, the success message plus a second hierarchy fetch of the parent, the child-link 403 message with the new space still opened, and a failed creation sending no child request.
- [x] 3.3 Bind `C` to `neoment-space-create-subspace` in `neoment-space-mode-map`. Add a keymap test. Add `C` to the README space buffer table and a sentence on creating spaces and subspaces in the Spaces section.

## 4. Review fixes

- [x] 4.1 Count a space the user created in this session as joined in the subspace check (`neoment-space--created`, `neoment-space--member-p`), while a previewed unjoined space is still refused. Add tests: `C` in the buffer of a just-created `!new:s` prompts and creates, and an unjoined preview is refused.
- [x] 4.2 Add `("create_space" . neoment-create-space)` to `neoment-subcommands`, with a dispatch test and a README mention.
- [x] 4.3 Add a test where the parent space buffer is killed before the createRoom and `m.space.child` callbacks run.

## 5. Integration checks

- [x] 5.1 Run `make compile` (no byte-compile warnings, including the `declare-function` / autoload), `make lint` and `make test`, and verify all pass.
- [x] 5.2 Run `openspec validate add-create-space-command --strict` and verify it passes.

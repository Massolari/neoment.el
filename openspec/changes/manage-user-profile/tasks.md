# Tasks

## 1. Local name update helper

- [x] 1.1 Add `neoment-apply-own-display-name` (name per design) to `neoment-client.el`: keep the old global timestamp (0 when there is no entry), store the new name (nil for removal) globally, replace the own name in each joined room whose stored name equals the old global name (keeping that room's timestamp), and call `neoment-client-mark-room-changed nil`. Verify with ERT tests in `test/neoment-profile-test.el` for the "Rooms list header and rooms follow the rename" and "Sync still wins" scenarios (the latter by feeding a live member event through `neoment-events--store-member-name`), plus removal to none.

## 2. Profile state and requests

- [x] 2.1 Create `neoment-profile.el` (header, `lexical-binding`, requires) with the profile state variable (displayname, avatar_url, loaded) cleared from `neoment-client-reset-hook`, and a fetch function using `GET /_matrix/client/v3/profile/<encoded user>` guarded by the captured client. Verify with tests: the request path is `/_matrix/client/v3/profile/%40me%3As`, a success fills the state, a failure keeps the previous state and shows `Error loading profile: <e>`, and a response after a client reset changes nothing.
- [x] 2.2 Add the display name setter: trim, `Display name unchanged` short-circuit, empty → `y-or-n-p` `Remove your display name?` (No → `Operation canceled`), `PUT .../displayname`, on success update the state, call the task 1.1 helper and show `Display name set to <name>` / `Display name removed`; on error show `Error setting display name: <e>` and change nothing. Verify with tests for each "Set display name", "Clear display name" and "Profile change errors" scenario, stubbing `neoment-api-request` and the prompts.
- [x] 2.3 Add the avatar setter: `read-file-name` with must-match and an image predicate, `File does not exist: <f>` / `Not an image file: <f>` checks, `neoment-media-upload`, then `PUT .../avatar_url`; messages `Avatar updated`, `Error uploading avatar: <e>`, `Error setting avatar: <e>`. Verify with tests for the "Set avatar" scenarios, including that no PUT is sent when the upload fails.
- [x] 2.4 Add avatar removal: `No avatar to remove` when the loaded profile has none, `Remove your avatar?` confirmation, `PUT .../avatar_url` with `""`, messages `Avatar removed` / `Error removing avatar: <e>`. Verify with tests for the "Remove avatar" scenarios.
- [x] 2.5 Make the three standalone commands (`neoment-profile-set-display-name`, `neoment-profile-set-avatar`, `neoment-profile-remove-avatar`) autoloaded and interactive; show `Not logged in` when there is no session; when the profile is not loaded, fetch it first and continue in the callback. Verify with a test that `neoment-profile-set-display-name` works with no profile buffer open and does not create one.

## 3. Profile buffer

- [x] 3.1 Add `neoment-profile-mode` (derived from `special-mode`, `visual-line-mode`, `revert-buffer-function` refetching) and its keymap: `n a A o z g q ?`, each bound to a named command. Verify with tests that each key maps to the expected command, and add the map to `neoment-help-key-in-every-mode` in `test/neoment-finishing-test.el`.
- [x] 3.2 Add the renderer (title `Profile`, avatar line or `No image`, `User ID:`, `Display name:` or `(none)`, hint lines, `Loading profile…`, `Profile could not be loaded [g] retry`) and the async avatar image display reusing the room info approach (`neoment-media-image-file`, `neoment-media-avatar-size`, GUI only). Verify with tests on the rendered string for the "Profile buffer layout" and "Profile fetch errors" scenarios.
- [x] 3.3 Add `neoment-profile` (autoloaded): `Not logged in` check, create or reuse `*neoment-profile*`, `switch-to-buffer`, render loading state and fetch; successful changes re-render the buffer when it is live. Add `o` (`neoment-media-open-image`, origin `avatar`, named after the display name or user id), `z` zoom and `q` (`quit-window t`). Verify with tests for "Open the profile", "Open twice", "Not logged in", "Open the avatar" and "No avatar to open".

## 4. Entry points and docs

- [x] 4.1 Bind `P` in `neoment-rooms-mode-map` to a rooms-list command that selects `neoment-rooms-target-window` and runs `neoment-profile`. Verify with a test that `P` maps to it and that it opens the profile buffer in the target window.
- [x] 4.2 In `neoment.el`: require `neoment-profile`, add `neoment-profile-mode` to `neoment--buffer-modes`, add `("profile" . neoment-profile)` to `neoment-subcommands`, and `("P" "Profile" neoment-profile)` to the Settings column of `neoment-menu`. Verify with tests: the menu suffix `P` runs `neoment-profile` (same approach as `neoment-menu-knock-key`), the subcommand exists, and `neoment-quit` kills an open profile buffer.
- [x] 4.3 Document in `README.md` the profile buffer and its keys, the three standalone commands, `P` in the rooms list table, and the menu entry. Verify `neoment-readme-symbols-exist` passes.

## 5. Integration checks

- [x] 5.1 Add a test that a sync delivering own `m.room.member` rename events in several joined rooms produces no desktop notification, and at most one `changed display name` line per room.
- [x] 5.2 Run `make compile lint test` and verify it finishes with no warnings or failures.

## 6. Review fixes

- [x] 6.1 Pass the loaded profile name as OLD to `neoment-apply-own-display-name` and compare room entries against it, falling back to the cached global name only when OLD is nil. Verify with tests where the cached global name is a room nickname.
- [x] 6.2 Select `neoment-rooms-target-window` inside `neoment-profile` and reduce `neoment-rooms-show-profile` to calling it. Verify with a test running `neoment-profile` from the rooms list window.
- [x] 6.3 Re-render the profile buffer on client reset to `Not logged in`, and make `g` show `Not logged in` without fetching when there is no session. Verify with a test.
- [x] 6.4 Clear the failed flag and re-render `Loading profile…` before each new fetch (open and `g`). Verify with a test.
- [x] 6.5 Skip a standalone command's deferred prompt when the client was reset meanwhile. Verify with a test.

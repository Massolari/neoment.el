# Tasks

## 1. Own member events keep the global name

- [x] 1.1 In `neoment-events--store-member-name` (`neoment-events.el`), treat the user's own live member events like other users': forget a cached global name that differs from the event's name instead of calling `neoment-set-display-name`. Update `neoment-events-own-rename-updates-profile-name` (`test/neoment-events-test.el`) and any other test relying on the old behaviour; add tests for the "Own rename from another client" (cache forgotten, fetch requested) and "Own room nickname does not become the global name" scenarios. Verify `make test` passes.

## 2. Room profile requests and commands

- [x] 2.1 Add `neoment-apply-own-room-display-name` (ROOM-ID NAME) to `neoment-client.el`: store NAME in that room's member names keeping the existing timestamp (0 when none), then `neoment-client-mark-room-changed ROOM-ID`. Verify with tests in `test/neoment-profile-test.el` for "Timeline and room info follow" (other rooms and global name unchanged) and that a later sync member event still replaces the name.
- [x] 2.2 In `neoment-profile.el`, add a `;;;; Room profile` section with: the target-room resolver (room or room info buffer, `Not in a room buffer`, `Only available in joined rooms`, `Not logged in`); the member-content merge helper (drop nil values, `membership` `join`, set or remove one field); and the send function (GET `.../state/m.room.member/<user>`, `M_NOT_FOUND` falls back to `{"membership":"join"}`, PUT the merged content, client-reset guard, `Error setting display name in <room>: <e>` / `Error setting avatar in <room>: <e>`). Verify with tests for the "Room profile target room", "Room member event update" and "Room profile errors" scenarios, stubbing `neoment-api-request`, including that the PUT path encodes the user id and that a late response after reset changes nothing.
- [x] 2.3 Add autoloaded `neoment-set-room-display-name`: prompt `Display name in <room>: ` pre-filled from the room name or cached global name, trim, `Display name unchanged`, empty answer → `Use your profile name in <room>? ` (no → `Operation canceled`; yes → `neoment-profile--fetch` then send the profile name or remove `displayname`), success message and the 2.1 local update plus `neoment-room-info-refresh`. Docstring mentions that a global profile change overwrites the room name. Verify with tests for the "Set room display name" and "Reset room display name" scenarios.
- [x] 2.4 Add autoloaded `neoment-set-room-avatar` (prefix argument → reset) and `neoment-reset-room-avatar`: `read-file-name` `Avatar image for <room>: ` with `neoment-profile--image-candidate-p`, file and image checks, `neoment-media-upload`, then send `avatar_url`; reset asks `Use your profile avatar in <room>? `, fetches the profile, short-circuits with `Already using your profile avatar`, else sends the profile avatar or removes `avatar_url`. Docstrings mention the global override. Verify with tests for the "Set room avatar" and "Reset room avatar" scenarios, including no PUT after a failed upload and no file prompt with a prefix argument.
- [x] 2.5 Document the three commands in `README.md` (commands table and the profile section, including the global override note). Verify `neoment-readme-symbols-exist` passes.

## 3. Room info buffer

- [x] 3.1 Render the `My name here:` line for joined rooms after the `Guests:` line in `neoment-room-info-render`, with the ` (profile: <global>)` suffix only when a room name is set, a global name is cached and they differ, and the ` [n] change [M] avatar` hint; start the global name fetch when none is cached. Verify with render tests in `test/neoment-space-info-test.el` for the "My name line" scenarios and the two new "Room info layout" scenarios, and update `neoment-room-info-layout` for the new line.
- [x] 3.2 Make `neoment--room-changed` (`neoment.el`) also refresh room info buffers: that room's for a ROOM-ID, every open one for nil. Verify with a test that a profile name fetch landing re-renders an open room info buffer with the profile suffix.
- [x] 3.3 Bind `n` → `neoment-set-room-display-name` and `M` → `neoment-set-room-avatar` in `neoment-room-info-mode-map`. Verify with tests for the "Room profile keys" scenarios (key lookups, `C-u M` asks the reset question without reading a file, invite gives `Only available in joined rooms`) and update the room info keys section of `README.md`.

## 4. Room command menu

- [x] 4.1 Add `neoment-room-my-profile-menu` (transient: `n` set my name here, `a` set my avatar here, `A` reset my avatar here) and the `("@" "My profile here" neoment-room-my-profile-menu)` entry in the *Room* group of `neoment-room-menu` (`neoment-room.el`). Verify with tests in `test/neoment-actions-test.el` that `@` maps to the sub-menu and its suffixes map to the three commands (same `flatten-tree` approach as the addresses menu), and document the entry in `README.md`.

## 5. Integration checks

- [x] 5.1 Run `make compile lint test` and verify it finishes with no warnings or failures.

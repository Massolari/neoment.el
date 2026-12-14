# Tasks

## 1. Room command menu

- [x] 1.1 Before editing, check whether `open-attachment-with` has merged into `main` (`git log main --oneline | grep -i "open the attachment at point"`, or `grep '"O"' neoment-room.el`). If it has, merge `main` first so the menu's `O` suffix matches the map. Verify by reading the current `O` binding in `neoment-room-mode-map`.
- [x] 1.2 In `neoment-room.el`, add `(require 'transient)` and define `neoment-room-menu` with `transient-define-prefix` and an autoload cookie, with one suffix per direct binding of `neoment-room-mode-map`, under the same key and grouped as in design.md, plus `("M" "Audio player menu" neoment-player-menu)` (the `O` suffix, which also runs `neoment-player-menu` today, has the same label). Replace the `declare-function` forms for the five `neoment-media` commands with `(autoload 'CMD "neoment-media" nil t)` so the menu opens before `neoment-media` loads. No suffix uses `:transient t`. Verify with `make compile` (no warnings), and that in batch, after only `(require 'neoment-room)`, `M` in a buffer using `neoment-room-mode-map` does not error.
- [x] 1.3 Bind `"M" #'neoment-room-menu` in `neoment-room-mode-map` and add `("M" . neoment-room-menu)` to `neoment-actions-key-bindings` in `test/neoment-actions-test.el`. Verify that the test passes.
- [x] 1.4 Add `neoment-room-menu-covers-room-keys` to `test/neoment-actions-test.el`: copy the map, drop its parent, `map-keymap` over the copy, skip `M` and non-symbol bindings, and for each key assert that the menu's suffix on the key description runs the bound command. Read the command with a helper, `(cadr (memq :command (flatten-tree (transient-get-suffix 'neoment-room-menu KEY))))`, which handles both suffix shapes (newer transient and 0.4.x in Emacs 29.1) and mutates nothing. Do not look suffixes up by command: that is ambiguous while `O` and `M` both run `neoment-player-menu`. Verify that it passes, and that it fails when one suffix is removed or given a different key (try it once and revert).
- [x] 1.5 Add `neoment-room-menu-player-key`: the helper on `"M"` returns `neoment-player-menu`. Verify that it passes.
- [x] 1.6 Update `README.md`: add a `M` row to the room key table (`neoment-room-menu`: every room command under its usual key; `M M` opens `neoment-player-menu`) and say that the menu shows the default keys even if you rebind them. In the audio player section, replace "From a room buffer, `O` opens `neoment-player-menu`" with `M M` (keep the rest of the sentence). Verify with `grep -n '`M`' README.md` and that no line still says `O` opens the player menu.

## 2. Verification

- [x] 2.1 Run `make compile lint test` and verify that all pass with no new warnings.
- [x] 2.2 By hand, in a room buffer (`emacs -Q` with the package loaded, or the user's session), without the mouse: `M` opens the menu and `C-g` closes it with point unchanged; `M e` on your own message opens the edit compose buffer; `M w` forwards; `M RET` composes; `M ?` runs `describe-mode`; `M q` quits the room; `M r` on a date separator shows `No message under the cursor`; `M M` opens the player menu. Record the results in the PR description.
- [x] 2.3 Run `openspec validate add-room-command-menu --strict` and verify that it passes.

## Workflow follow-up

- Archive the change after review, which adds the three requirements to `openspec/specs/message-actions/spec.md`.
- If `open-attachment-with` merges after this change, its author re-runs the sync test: `M O` must then run `neoment-room-open-attachment-with`.

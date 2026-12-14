# Tasks

## 1. Parameterise the open step (no behavior change)

- [x] 1.1 In `neoment-media.el`, give `neoment-media--open-image-file` and `neoment-media-open-image` an optional `OPENER` argument `(path attachment)` that defaults to `neoment-media--call-handler`. Verify that the existing `neoment-media-open-image`/emoticon/reaction tests in `test/neoment-media-test.el` still pass with `make test`.
- [x] 1.2 Extract the attachment download part of `neoment-room-open-attachment` (the `t` branch: Fetching message, `neoment-media-download`, error message) into a helper that takes `MESSAGE`, `ATTACHMENT` and `OPENER`. Make `neoment-room-open-attachment` call it with the handler, and verify that the existing `neoment-media-open-attachment*` tests still pass with `make test`.

## 2. Open with command

- [x] 2.1 Add `neoment-media--open-with (path attachment)`: guard against an active minibuffer (`Open with cancelled: minibuffer is busy`), `(require 'dired-aux)`, read the command with `dired-guess-shell-command` using the prompt `Open <filename> with: ` (the filename comes from the attachment's `:filename`, falling back to the path's base name), do nothing for an empty result, otherwise show `Opening attachment <f>...` and run `dired-do-async-shell-command` with `(list path)` and `default-directory` bound to the media directory. Add an ERT test that stubs both dired functions and checks the prompt text, the command and file list passed, and that an empty command runs nothing.
- [x] 2.2 Add the interactive command `neoment-room-open-attachment-with`. Spoiler, non-`mxc://` link and location show `No file to open here`. A message without an attachment shows `No attachment on this message`. Emoticons and reactions go to `neoment-media-open-image` with `#'neoment-media--open-with`. File attachments go to the download helper with `#'neoment-media--open-with`. Add ERT tests covering: a PDF attachment that runs the stubbed command and does not call `neoment-on-open-attachment-function`, a custom WebP reaction whose file ends in `.webp`, a download error that shows `Error fetching attachment: boom` with no prompt, and a link and a location that show `No file to open here`. Verify with `make test`.
- [ ] 2.3 Verify by hand in a running Emacs: `O` on a real attachment suggests the same default as `&` on that file in dired, `M-n` cycles the guesses, and the chosen program opens the file.

## 3. Keymap and docs

- [x] 3.1 In `neoment-room.el`, bind `"O"` to `neoment-room-open-attachment-with` (add a `declare-function` next to the existing one for `neoment-room-open-attachment`) and remove the `neoment-player-menu` binding. Update `test/neoment-actions-test.el` (the room key list, about line 1248) and `test/neoment-player-test.el` (the `O` lookup, about line 414: assert that `O` is now the open with command and is no longer the player menu). Verify with `make test`.
- [x] 3.2 Update `README.md`: in the key table, make `O` `neoment-room-open-attachment-with` ("open the attachment, emoticon or custom reaction at point with a program you choose, like dired's `&`"). In the audio player section, replace "From a room buffer, `O` opens `neoment-player-menu`" with `M-x neoment-player-menu` and note that the output goes to `*Async Shell Command*` as in dired. Verify that `grep -n '`O`' README.md` shows only the new meaning.
- [x] 3.3 Run `make all` (compile, lint, test) and verify it finishes with no warnings or failures.

## Workflow follow-up

- Issue #199 (`M` transient menu with all room commands, `M M` = player menu) is the follow-up that gives the player menu a room key again.
- Archive the change after review.

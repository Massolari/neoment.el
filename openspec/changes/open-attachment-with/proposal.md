# Proposal

## Why

`o` opens an attachment with `neoment-on-open-attachment-function`, which by default means the system program (or `mpv` for audio). When that program is not the one the user wants for this particular file, the only way around it is to save the file and open it from somewhere else. Dired solves the same problem with `&`: it asks for a shell command, suggests the usual program for that file type, and runs it. The room buffer should work the same way.

## What Changes

- New command bound to `O` in room buffers: **Open with...**. It fetches the attachment under the cursor in the same way `o` does, then asks `Open <file> with: ` and suggests the same command dired's `&` would suggest for that file. `M-n` shows the other suggestions and the user's earlier `&` commands are in the history. It then runs the chosen command on the downloaded file asynchronously, as dired's `&` does.
- It works on what `o` turns into a file: message attachments (file, image, video, audio) and `mxc://` emoticons and custom reactions. Links, spoilers and location attachments have no file, so `O` on them shows a message and does nothing else.
- **BREAKING**: `O` no longer opens `neoment-player-menu` in room buffers. The menu stays available through `M-x neoment-player-menu` or a key the user binds. Issue #199 tracks a follow-up: an `M` transient menu with every room command, where `M M` opens the player menu.
- README: document `O`, and remove `O` from the player menu section.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `media-attachments`: adds the requirements for opening an attachment, emoticon or reaction with a program the user picks (prompt, suggested default, targets that have no file, and how the command runs).
- `message-actions`: the room key list changes so that `O` means "open with a chosen program" instead of the audio player menu.

## Impact

- `neoment-media.el`: the new interactive command. Target resolution and download are shared with `neoment-room-open-attachment` and `neoment-media-open-image`, so the open step after a download can be swapped out.
- `neoment-room.el`: the `O` binding in `neoment-room-mode-map`.
- Reuses `dired-aux` (built into Emacs): `dired-guess-shell-command` and `dired-do-async-shell-command`. No new package dependency. Both exist on the supported Emacs 29.1, and on Emacs 30+ the guesses come from `shell-command-guess`.
- Tests: `test/neoment-media-test.el` (new command), `test/neoment-actions-test.el` and `test/neoment-player-test.el` (key map assertions for `O`).
- `README.md`: key table and audio player section.

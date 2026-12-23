# Design

## Context

See proposal.md for the motivation. These facts about the code and about Emacs shape the approach. Each Emacs fact was checked with `emacs -Q --batch` on macOS with umask 022.

- All Neoment's writes into its data directories go through two places. `neoment-storage-write-json` (`neoment-storage.el:85`) writes the four JSON files and is the only caller of `make-directory` on `neoment/` and `neoment/cache/`. Into the media directory, `neoment-storage-media-dir` (`neoment-storage.el:47`, the only `make-directory` there) is used by `neoment-media-download` (`neoment-media.el:107`) and `neoment-media--open-image-file` (`neoment-media.el:744`, a `copy-file` at line 761). It is also used as a `default-directory` (lines 987 and 1054). No other code writes into `neoment/`. The clipboard PNG, the avatar upload file and the mpv socket directory use `make-temp-file` in the temporary directory and are out of scope.
- `make-directory` with PARENTS inside `with-file-modes #o700` gives 0700 to the directories it creates, but leaves an existing directory at its mode.
- `write-region` over an existing file keeps that file's mode, even inside `with-file-modes #o600`.
- `copy-file` to a new file gives it the source's mode, limited by the umask. Copying over an existing file keeps the target's mode.
- `rename-file` keeps the mode of the renamed file.
- The download is asynchronous. Both HTTP backends write the output file later in a process callback: `url` in `neoment-http--url-result` (`neoment-http.el:463`) and `plz` through `:as (file ...)`. A `with-file-modes` around the `neoment-api-request` call in `neoment-media-download` would not be in effect when the file is written.
- `locate-user-emacs-file` creates a missing `user-emacs-directory` with mode 0700 by itself, so Neoment never has to create or change that directory.

## Goals / Non-Goals

**Goals:**
- The 0700 directories are the main protection: they also cover files left with looser modes. The 0600 file modes add a second layer, and keep a file private when it is moved out of the directory.
- Tighten existing installs without a separate migration step.
- Never fail a save or a download because a mode can't be set.

**Non-Goals:**
- Walking the media directory to fix every old file at once. Old files are covered by the 0700 directory and get fixed when they are used again.
- Changing the HTTP layer's API.

## Decisions

### Two helpers in `neoment-storage.el`

- `neoment-storage--set-private-modes (file mode)` runs `set-file-modes` and ignores `file-error`. It is used for every mode change, so Windows and file systems without Unix modes never signal an error. We chose to ignore errors over a `system-type` check: it also covers a FAT or network mount on Unix, and on Windows `set-file-modes` only changes the read-only bit, which 0600 and 0700 leave writable.
- `neoment-storage--ensure-private-dir (dir)` creates DIR with `make-directory … t` inside `with-file-modes #o700`. It then sets 0700 on DIR and each of its parents up to and including `neoment-storage-dir`. Changing only DIR would leave `neoment/` at 0755 when the first write after an upgrade is `cache.json`. The walk stops at `neoment-storage-dir`, so `user-emacs-directory` and anything above it are never changed. If DIR is not inside `neoment-storage-dir`, only DIR is changed.

The helper calls `set-file-modes` on every call, without checking the mode first. That is at most three system calls, and it keeps the code simple. Saves happen about once per sync, and `neoment-storage-media-dir` once per image.

### `neoment-storage-write-json` always private

It calls `neoment-storage--ensure-private-dir` on the file's directory. If the file exists, it sets the file to 0600 before writing, so the new content never lands in a readable file. It then writes inside `with-file-modes #o600` and sets 0600 again after the write. The PRIVATE argument is removed and the one caller that passes it (`neoment-storage-save-session`) and the test `neoment-storage-data-file-mode` are updated. Keeping it as an ignored argument was the alternative, but every caller is inside the package.

### `neoment-storage-media-dir`

It uses `neoment-storage--ensure-private-dir` in place of `make-directory`. Its callers are unchanged.

### Media files: set the mode after the file is complete

- `neoment-media-download`: in the success branch of the callback, set `part` to 0600 before `rename-file`, so the final path never has a looser mode. The rename keeps 0600. On a cache hit (`file-exists-p path`), set `path` to 0600 before calling back, so files from older versions are tightened when they are used. We don't create `part` beforehand inside `with-file-modes`: the code deletes any existing `part` before the request, and `plz` writes the output file itself.
- `neoment-media--open-image-file`: wrap `copy-file` in `with-file-modes #o600`, then set `target` to 0600. The second call is needed because copying over an existing target keeps its old mode.

### Saved attachments keep the user's mode

Once the media copy is 0600, `copy-file` in `neoment-room-save-attachment` (`neoment-media.el:1128`) would give a new saved file 0600 too. So the command checks whether the target exists before copying. If it was new, the command sets its mode to `(logand #o666 (default-file-modes))` after the copy. If it existed, `copy-file` keeps its mode. This keeps the save behaviour the issue lists as out of scope as it is today.

## Risks / Trade-offs

- [A file is readable by others between `write-region` and `set-file-modes`] → New files are created inside `with-file-modes #o600`. Existing JSON files are set to 0600 before the write. A media file is complete before it is set to 0600, but it sits in a 0700 directory all along.
- [A user deliberately loosened `neoment/` to share it] → It is tightened again on the next save. This is intended, and the specs say so.
- [Tests could pass for the wrong reason, because the fake HTTP layer in `neoment-media-test` writes the output file synchronously, inside any dynamic binding] → The download test makes its fake write the file as 0644 explicitly and checks that the result is 0600. This proves that the mode is set after the write, as it must be with the real asynchronous backends.
- [Mode assertions fail on Windows] → The new tests skip on `windows-nt` and `ms-dos` with `skip-unless`.

## Migration Plan

No separate step. The first save or media use after upgrading tightens `neoment/`, `neoment/cache/`, `neoment/cache/media/` and the JSON files. Old media files are fixed when they are used, and the 0700 directory protects them until then. To roll back, revert the code. The tighter modes stay and do no harm.

# Tasks

## 1. File-name helper

- [x] 1.1 Add to `neoment-media.el` a stem cap (design decision 4) and `neoment-media--file-name (mxc name)` (decisions 1–3). The helper sanitises NAME, splits off an extension only when it matches `\.[A-Za-z0-9]\{1,15\}`, cuts the stem by whole characters to at most 150 UTF-8 bytes, uses `media` for an empty stem, and returns `<stem>-<first 32 hex of sha256(mxc)><ext>`. Keep the hash length and the stem byte cap in `defconst`s. Verify with ERT tests in `test/neoment-media-test.el`:
  - `report.pdf` gives `report-<hash>.pdf`, and `notes` gives `notes-<hash>`.
  - Two different mxc URLs with the same name give different names.
  - `image` with `mxc://s/img` gives exactly `image-` plus `(substring (secure-hash 'sha256 "mxc://s/img") 0 32)`.
  - A 300-character ASCII stem with `.png`, and 200 `é`/CJK characters with `.jpg`, give names whose `(string-bytes (encode-coding-string (concat name ".part") 'utf-8))` is below 255, ending in `.png`/`.jpg`, and that decode back to the same string.
  - `x.` followed by 20 letters, and `x.a b`, have no extension after the hash.
  - `""` gives a name starting with `media-`.

## 2. Download and cache callers

- [x] 2.1 Make `neoment-media-download` store to `(neoment-media--file-name mxc name)` in the media directory. Keep the mxc guard, reuse of existing files, merging of in-flight requests and the `.part` handling (decision 7). Make `neoment-media-image-file` pass the name `image` (decision 2). Verify with ERT tests in `test/neoment-media-test.el` using the existing request stub (`neoment-media-test`):
  - `neoment-media-download-cache-and-guard` still passes, and its path equals the old `image-<32 hex>` name.
  - `mxc://s/a1` and then `mxc://s/a2` under `General.png` make two requests and return two different paths ending in `.png`.
  - The same mxc under the same name twice makes one request.
  - Check that `test/neoment-quit-test.el` `neoment-quit-forgets-media-downloads` still passes.
- [x] 2.2 Make `neoment-media--attachment-file-name` return just the attachment file name, with no event-id prefix (decision 5), so the attachment callers get `<name>-<hash><ext>` through `neoment-media-download`. Leave `neoment-media-attachment-file-name` and the `s` default name unchanged. Update the path checks in `test/neoment-media-test.el` (`$vclip.mp4`, `$fdoc.pdf`, and any other `$<id><name>` expectation): check that the name starts with the readable stem and ends in the extension. Add a test where a message's attachment is replaced by an edit with a new mxc and the same file name, and `o` passes the new file to the handler.

## 3. Avatar, emoticon and reaction copies

- [x] 3.1 In `neoment-media--open-image-file`, cap the readable base with the same stem cap, copy the cache to `(neoment-media--file-name mxc (concat base ext))`, and keep `:filename` as `<base><ext>` (decision 6). Update `neoment-media-open-image` and the emoticon/reaction tests in `test/neoment-media-test.el` to check `:filename` exactly (`Dev_Room.jpg`, `pic.webp`, `party.gif`, `blob.webp`, `_party_.png`, `_ok_.png`, `image.png`) and the path by prefix and extension. Replace the "same name replaces the copy" assertions with: two different mxc URLs under `Dev` give two different paths, and the first file still holds the first image. Add a 300-character name case: the handler is called, the path name with `.part` is under 255 bytes, and no error is shown.
- [x] 3.2 Update `test/neoment-space-info-test.el` (`Dev_Room.jpg` in room info, `Neovim_Brasil.webp` in the space avatar test) to check `:filename` exactly and the path by prefix and extension.

## 4. Integration checks

- [x] 4.1 Run `make compile lint test` and verify it all passes with no new byte-compile or package-lint warnings.
- [x] 4.2 Run `grep -n 'neoment-media-download\|neoment-media-sanitize' *.el` and confirm that every file stored in the media directory is named through `neoment-media--file-name`, either by `neoment-media-download` or by the avatar copy.

## Workflow follow-up

- Archive `space-avatar` and `detect-avatar-image-type` before archiving this change. The `spaces` and `media-attachments` deltas modify requirements those changes add.
- Close issues #150 and #164 when the fix is merged.

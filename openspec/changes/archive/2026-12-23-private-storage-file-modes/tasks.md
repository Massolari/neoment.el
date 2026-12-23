# Tasks

## 1. Private directories and JSON files (`neoment-storage.el`)

- [x] 1.1 Add `neoment-storage--set-private-modes (file mode)`, which runs `set-file-modes` and ignores `file-error`. Verify with a test in `test/neoment-foundation-test.el` that stubs `set-file-modes` to signal `file-error` and checks that `neoment-storage-save-session` still writes `cache.json` without an error.
- [x] 1.2 Add `neoment-storage--ensure-private-dir (dir)`. It creates DIR inside `with-file-modes #o700` and sets 0700 on DIR and its parents up to and including `neoment-storage-dir`, never above. Verify with a test: after a save, `neoment/` and `neoment/cache/` are 0700; with both pre-created as 0755, a save leaves them 0700; `user-emacs-directory` set to 0755 stays 0755.
- [x] 1.3 Make `neoment-storage-media-dir` use `neoment-storage--ensure-private-dir`. Verify with a test that it returns a 0700 directory and leaves `neoment/` and `neoment/cache/` at 0700.
- [x] 1.4 Make `neoment-storage-write-json` always private. Ensure the private directory, set an existing file to 0600 before writing, write inside `with-file-modes #o600`, and set 0600 after. Remove the PRIVATE argument and its docstring text. Update `neoment-storage-save-session` and the test `neoment-storage-data-file-mode` (`test/neoment-foundation-test.el:566`) to drop the `t`. Verify with tests: after `neoment-storage-save-session`, `data.json` and `cache.json` are 0600; a pre-existing 0644 `cache.json` ends at 0600; `neoment-storage-save-ui-state` and `neoment-storage-set-oauth-client-id` leave their files at 0600. Extend `neoment-auth-save-session-respects-option` (`test/neoment-auth-test.el:356`) to also check `cache.json` is 0600.
- [x] 1.5 Update the file list in the Commentary of `neoment-storage.el` so that it says all files are 0600 and the directories are 0700. Verify by reading the header.

## 2. Media files (`neoment-media.el`)

- [x] 2.1 In `neoment-media-download`, set `part` to 0600 with `neoment-storage--set-private-modes` before `rename-file` in the success branch, and set `path` to 0600 on a cache hit. Verify with tests in `test/neoment-media-test.el`. With a fake HTTP layer that writes the output file and then sets it to 0644, a completed download leaves a 0600 file. A pre-existing 0644 file for the URL is returned without a request and ends at 0600.
- [x] 2.2 In `neoment-media--open-image-file`, wrap `copy-file` in `with-file-modes #o600` and set `target` to 0600 afterwards. Verify with a test based on `neoment-media-open-image` (`test/neoment-media-test.el:1355`). The opened copy is 0600, also when the copy already existed as 0644.
- [x] 2.3 In `neoment-room-save-attachment`, check whether the target exists before `copy-file`. If it was new, set its mode to `(logand #o666 (default-file-modes))` after the copy. Verify by extending `neoment-media-save-attachment` (`test/neoment-media-test.el:1807`): with `default-file-modes` 0644 (bound via `with-file-modes`), the saved file is 0644 and the media copy is 0600; saving over an existing 0640 file keeps 0640.

## 3. Test portability

- [x] 3.1 Guard every new mode assertion with `(skip-unless (not (memq system-type '(windows-nt ms-dos))))`. Verify by reading the new tests.

## 4. Specs and integration

- [x] 4.1 Run `openspec validate private-storage-file-modes --strict` and verify it passes.
- [x] 4.2 Run `make compile`, `make lint` and `make test` and verify all pass with no byte-compile warnings.

## Workflow follow-up

- Archive the change after review. Archiving merges the deltas into `openspec/specs/session-management/spec.md` and `openspec/specs/media-attachments/spec.md`.

# Proposal

## Why

Only `data.json` is written with mode 0600. Neoment writes the room cache (`cache.json`), `ui_state.json`, `oauth_clients.json`, downloaded media and the `neoment/`, `neoment/cache/` and `neoment/cache/media/` directories with the default umask, usually 0644 and 0755. On a computer shared with other accounts, those accounts can read the cache and every downloaded attachment. `cache.json` already holds private data: the last message of every room, member lists, room names and topics, receipts and the sync token. Once end-to-end encryption (#320) can decrypt messages, these files would also hold plaintext. See issue #323.

## What Changes

- Neoment's data directory `neoment/` and its subdirectories `cache/` and `cache/media/` are created with mode 0700. Directories left at a looser mode by older versions are tightened to 0700 the next time Neoment writes into them.
- Every JSON file Neoment writes (`data.json`, `cache.json`, `ui_state.json`, `oauth_clients.json`) gets mode 0600, including a file that already exists with a looser mode. The PRIVATE argument of `neoment-storage-write-json` is removed, because every file is now private.
- Files Neoment stores in the media directory (downloads and the copies made to open mxc images) get mode 0600, including a file that already exists there with a looser mode.
- An attachment the user saves with `s` (`neoment-room-save-attachment`) to a new file still gets the user's default file mode. It does not inherit 0600 from the cached copy.
- When the file system rejects a mode change (for example on Windows or a file system without Unix modes), Neoment still writes the file and doesn't signal an error.
- The `media-attachments` spec gets the real media directory path, `neoment/cache/media/`, in place of `<cache>/neoment/media/`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `session-management`: new requirements "Private data directories" (0700, tightened on upgrade, `<user-emacs-directory>` untouched) and "Private data files" (all four JSON files 0600, tightened on upgrade, mode errors ignored). The existing "Session files" requirement stays as it is.
- `media-attachments`: "Authenticated media download" names the real media directory; new requirements "Private media files" (stored media files 0600) and "Saved attachment file mode" (a saved new file gets the user's default mode, an overwritten file keeps its mode).

## Impact

- `neoment-storage.el`: new private-directory and private-mode helpers, `neoment-storage-write-json` (always 0600, PRIVATE removed), `neoment-storage-media-dir`, `neoment-storage-save-session`.
- `neoment-media.el`: `neoment-media-download`, `neoment-media--open-image-file`, `neoment-room-save-attachment`.
- Tests: `test/neoment-foundation-test.el`, `test/neoment-auth-test.el`, `test/neoment-media-test.el`.
- Specs: `openspec/specs/session-management/spec.md`, `openspec/specs/media-attachments/spec.md`.
- Out of scope: encrypting the cache at rest (#320) and temporary files outside the data directory (clipboard PNGs, mpv sockets).

# Proposal

## Why

Room buffers bind about thirty single keys, and the only way to discover them is `?` (`describe-mode`). The `open-attachment-with` change (branch `worktree-open-attachment-with`) moves `O` from `neoment-player-menu` to an "Open with..." command, which leaves room buffers with no key for the audio player menu. Issue #199 asks for one keyboard menu that lists every room command and brings the player menu back as `M M`.

## What Changes

- Add `neoment-room-menu`, a transient prefix (`transient-define-prefix`) in `neoment-room.el`. It has one suffix for each command bound directly in `neoment-room-mode-map`, under the same key (`M e` edits, `M w` forwards, `M r` replies, `M RET` composes, and so on).
- `M M` in the menu runs `neoment-player-menu`.
- Bind `M` to `neoment-room-menu` in `neoment-room-mode-map`. `M` is free today in both the room map and its parent `special-mode-map`.
- Suffixes run in the room buffer with point unchanged, so `M <key>` acts on the message at point exactly like `<key>`.
- Add a test that walks the room map's own bindings and fails when a command bound there has no suffix under the same key. This keeps the menu in sync with the map when keys are added or changed (for example by the `open-attachment-with` change).
- Document `M` in the README room key table and in the audio player section.
- `O` is not changed by this change. While `O` still runs `neoment-player-menu`, `M O` does too. Once `open-attachment-with` lands, `M O` follows the new binding.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-actions`: adds a requirement for the `M` room command menu (one suffix per room key, under the same key, plus `M M` for the player menu).

## Impact

- `neoment-room.el`: `(require 'transient)`, the new `neoment-room-menu` prefix, and the `M` binding.
- `test/neoment-actions-test.el`: `M` in the key binding test, plus the menu sync test and the `M M` test.
- `README.md`: the `M` row in the room key table and a note in the audio player section.
- `openspec/specs/message-actions/spec.md`: new requirement (on archive).
- No new dependency. `transient` is already required by `neoment.el` and `neoment-player.el`, and it is built into Emacs 29.1, the minimum version.
- Users who bound `M` in `neoment-room-mode-map` themselves keep their binding if they set it after loading `neoment-room`.

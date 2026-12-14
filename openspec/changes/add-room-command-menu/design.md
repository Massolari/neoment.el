# Design

## Context

- `neoment-room-mode-map` (`neoment-room.el`, `defvar-keymap` with parent `special-mode-map`) binds 30 keys directly: `RET r e t n p a A d w R m V P L o s u U z O i N f F l q g ?`. `M` is free in the map and in `special-mode-map`.
- On `main`, `O` still runs `neoment-player-menu`. The unmerged branch `worktree-open-attachment-with` rebinds it to `neoment-room-open-attachment-with`, and its test asserts `(should-not (where-is-internal 'neoment-player-menu neoment-room-mode-map))`.
- The project already has two transients: `neoment-menu` (`neoment.el`) and `neoment-player-menu` (`neoment-player.el`). `neoment-room.el` already requires `neoment-player`. `neoment-player-test.el` checks transient suffixes with `transient-get-suffix` rather than walking `transient--layout`, because the layout format differs between the transient in Emacs 29 and later versions.
- `test/neoment-actions-test.el` has `neoment-actions-key-bindings`, a hand-written key-to-command list for the room map.

## Goals / Non-Goals

**Goals:**
- One keyboard entry point (`M`) that lists every room command, with the same keys as the direct bindings.
- A test that fails when the keymap and the menu drift apart.

**Non-Goals:**
- Changing `O` or any other existing binding. That belongs to `open-attachment-with`.
- Following user rebinds at run time. The menu shows the package's default keys.
- Mouse support. Everything is keyboard driven.

## Decisions

### Static `transient-define-prefix` in `neoment-room.el`
Define `neoment-room-menu` with grouped suffixes and short descriptions, like `neoment-menu`. Suggested groups:
- Message: `RET` Compose, `r` Reply, `e` Edit, `t` Thread, `a`/`A` React (emoji/text), `d` Redact, `w` Forward, `R` Go to replied, `m` Set read marker, `V` Show event.
- Navigate: `n`/`p` Next/previous message, `P` Load previous.
- Attachments: `o` Open, `s` Save, `u` Upload, `U` Upload clipboard image, `z` Toggle image zoom, `O` (whatever the map binds when implemented).
- Room: `i` Info, `N` Notification settings, `L` Leave, `g` Refresh, `q` Quit, `?` Describe mode.
- Rooms: `f` Pick room, `F` Pick open room, `l` Toggle room list.
- Player: `M` Audio player menu (`neoment-player-menu`).

Every suffix exits the menu (no `:transient t`), so `M <key>` behaves the same as `<key>`. Transient runs suffixes in the buffer and window where the prefix was invoked, with point unchanged, so message actions act on the message at point.

Alternative considered: build the suffixes at run time from the keymap (a `:setup-children` function that walks `neoment-room-mode-map`). That would never drift and would follow user rebinds. It was rejected because the descriptions would have to be derived from command names or kept in a separate table anyway, groups would be lost, and the extra code is harder to test across transient versions. The sync test below gives the same guarantee for the package's own bindings.

### Bind `M` in `neoment-room-mode-map`
Add `"M" #'neoment-room-menu` to the `defvar-keymap`, and add `("M" . neoment-room-menu)` to `neoment-actions-key-bindings`. Add an autoload cookie like `neoment-player-menu` has, so the command is known before the file loads.

### Sync test with `transient-get-suffix`
New test in `test/neoment-actions-test.el`:
1. Copy `neoment-room-mode-map`, set the copy's parent to nil, and `map-keymap` over it. This lists only the direct bindings, not those of `special-mode-map`.
2. Skip `M` and bindings that are not command symbols (prefix keymaps, `remap` entries; there are none today).
3. For each `(key . command)`, with `key` the `key-description` of the event, assert that `(transient-get-suffix 'neoment-room-menu key)` and `(transient-get-suffix 'neoment-room-menu command)` both succeed and return the same object (`eq`).

Looking a suffix up both by key and by command and comparing the results checks that the menu binds this key to this command, without reading the `:command` slot from the layout, whose format depends on the transient version. A second test asserts that `(transient-get-suffix 'neoment-room-menu "M")` is the same object as `(transient-get-suffix 'neoment-room-menu 'neoment-player-menu)`.

The test checks one direction: every map key is in the menu. A stale suffix whose command is no longer bound would not be caught. That is acceptable because suffixes are only added together with keys, and checking the other direction would need the version-dependent layout walk.

### `M M` runs `neoment-player-menu` as a sub-prefix
Use `("M" "Audio player" neoment-player-menu)`. Transient opens it as a nested prefix. Quitting the player menu with `C-g` returns to the room menu, and `C-g` again leaves it. This is standard transient behavior.

### Specs: ADDED requirements, not a MODIFIED room keys block
The `M` key, the entries, and `M M` are new ADDED requirements in `message-actions`. `open-attachment-with` modifies "Room mode room keys". Leaving that block alone means the two changes can be archived in any order without one overwriting the other.

## Risks / Trade-offs

- [Suffix keys clash with transient's own keys: `?` is `transient-help` in `transient-map`.] → `transient--make-transient-map` lets suffix keys override `transient-map` unless `transient-detect-key-conflicts` is non-nil (default nil). So `M ?` runs `describe-mode`, as `?` does, and `C-h` still opens transient help. Check `M ?`, `M RET` and `M q` by hand during implementation.
- [Merge order with `open-attachment-with`.] → Both edit the `O` line area of the keymap and `neoment-actions-key-bindings`. Whichever merges second resolves the conflict, and the sync test fails until `M O` matches the map's `O`. Its `where-is-internal` assertion still passes because `M` is bound to `neoment-room-menu`, not to a prefix keymap.
- [Users who rebind room keys see the default keys in the menu.] → Documented in the README; the menu still runs the right commands.
- [Users with their own `M` binding in the room map.] → Their binding wins when set after `neoment-room` loads, which is how `keymap-set` in a config normally runs.

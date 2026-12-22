# Design

## Context

See proposal.md, "Why", for the motivation. Constraints in the code:

- `neoment-menu` is defined in `neoment.el` with `transient-define-prefix`. It has an autoload cookie: `;;;###autoload (autoload 'neoment-menu "neoment" nil t)`.
- `neoment.el` requires `neoment-rooms`, so `neoment-rooms.el` cannot require `neoment` without a circular require.
- `neoment-rooms.el` already reaches commands in other files with top-level `declare-function` forms, for example `(declare-function neoment-quit "neoment")` and `(declare-function neoment-room-directory "neoment-room-directory")`. The keymap then names those commands with `#'`.
- `make compile` byte-compiles with `byte-compile-error-on-warn t`. Without a declaration, `#'neoment-menu` in `neoment-rooms.el` would fail the build with "function not known to be defined".
- `M` is free. `neoment-rooms-mode-map` does not bind it, and neither does its parent `special-mode-map`: `(keymap-lookup special-mode-map "M")` returns nil on `emacs -Q`. `special-mode-map` suppresses self-insertion, so `M` currently does nothing in the room list. `M-n` is a separate key (Meta-n) and stays as it is.

## Goals / Non-Goals

**Goals:**
- `M` opens `neoment-menu` from any line of the room list, using the same declare-function pattern as the other commands bound there.

**Non-Goals:**
- Binding `neoment-menu` in any other mode map (room, space, room info, and so on).
- Changing the contents of `neoment-menu`.
- Shipping Evil bindings.

## Decisions

- **Add `(declare-function neoment-menu "neoment")` near the existing `neoment-quit` declaration.** It follows the established pattern and silences the byte compiler. At runtime the autoload cookie, or `neoment.el` already being loaded, provides the definition. `(require 'neoment)` was rejected because it is circular. An explicit `(autoload 'neoment-menu "neoment" nil t)` in `neoment-rooms.el` was also rejected: it duplicates the cookie, and in practice the room list only exists once `neoment` is loaded.
- **Bind `"M" #'neoment-menu` directly in `neoment-rooms-mode-map`.** A binding in the map, not in a prefix map, keeps it a single key and makes `?` (`describe-mode`) list it. Place it next to `"M-n"` so the related keys sit together.
- **Put the test in `test/neoment-finishing-test.el`.** That file requires `neoment`, so the test can check both that `(keymap-lookup neoment-rooms-mode-map "M")` is `neoment-menu` and that `neoment-menu` is a command (`commandp`). It also sits next to the existing tests for the `/` and `C` room list keys and for `neoment-menu`. `test/neoment-rooms-test.el` only loads `neoment-rooms`, so `commandp` would be nil there.
- **README:** add a row ``| `M` | `neoment-menu` (menu of the Neoment commands) |`` to the room list key table, just after the `M-n` row. The README symbol test (`neoment-readme-symbols-exist`) already accepts `neoment-menu`.

## Risks / Trade-offs

- [`neoment-rooms` loaded on its own, without autoloads or `neoment`: `M` would signal void-function] → This does not happen in normal use: package installs generate the autoload, and `neoment` loads `neoment-rooms`. Other cross-file keys in the same map behave the same way.
- [Users who bound `M` themselves in `neoment-rooms-mode-map`] → Their own `keymap-set` runs after the package loads and still wins.

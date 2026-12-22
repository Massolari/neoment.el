# Tasks

## 1. Bind M to neoment-menu in the room list

- [x] 1.1 In `test/neoment-finishing-test.el`, add `neoment-rooms-list-menu-key`, which checks `(eq (keymap-lookup neoment-rooms-mode-map "M") 'neoment-menu)` and `(commandp (keymap-lookup neoment-rooms-mode-map "M"))`. Run `make test` and confirm the new test fails, because `M` is unbound.
- [x] 1.2 In `neoment-rooms.el`, add `(declare-function neoment-menu "neoment")` next to `(declare-function neoment-quit "neoment")`, and add `"M" #'neoment-menu` to `neoment-rooms-mode-map` just after `"M-n"`. Verify that `make test` passes, including the new test, and that `make compile` reports no warnings (it treats warnings as errors).
- [x] 1.3 In `README.md`, add the row ``| `M` | `neoment-menu` (menu of the Neoment commands) |`` to the "Room list (`neoment-rooms-mode-map`)" key table, after the `M-n` row. Verify that `make test` still passes, including `neoment-readme-symbols-exist`, and that `make lint` is clean.

## 2. Integration check

- [x] 2.1 Run `make all` (compile, lint, test) and confirm it passes.

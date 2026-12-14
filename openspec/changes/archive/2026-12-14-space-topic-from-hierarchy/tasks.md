# Tasks

## 1. Setup

- [x] 1.1 Bring `origin/main` (with PR #205, `neoment-space--display-name`) into the worktree branch and verify `grep -n "neoment-space--display-name" neoment-space.el` finds the helper and `make test` passes before any change

## 2. Topic fallback

- [x] 2.1 Extract `neoment-space--entry (room-id rooms)` from `neoment-space--display-name` in `neoment-space.el` and use it there; verify the existing space-name tests in `test/neoment-space-info-test.el` still pass
- [x] 2.2 In `neoment-space-render`, use the local topic for a joined space and otherwise the string `topic` of `(neoment-space--entry space-id rooms)`, keeping the blank-line filtering; verify with the tests in 2.3
- [x] 2.3 Add ERT tests in `test/neoment-space-info-test.el` covering each "Space topic" scenario (unjoined with topic, unjoined without/empty topic, no own entry while the first entry has a topic, joined keeps local topic, joined with empty local topic shows `No topic`); verify they pass with `make test`
- [x] 2.4 Run `make` (compile, lint, test) and verify it finishes without warnings or failures

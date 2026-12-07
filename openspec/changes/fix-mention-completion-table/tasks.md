# Tasks

## 1. Base

- [x] 1.1 Merge `origin/main` into `worktree-fix-issue-140` so that the emoji capf from #136 and `completion-ignore-case` in `neoment-compose-mode` are present. Verify that `make test` passes before you change anything.

## 2. Mention table, style and capf

- [x] 2.1 Make `neoment-compose--mention-candidates` take no prefix and return one string per member of `neoment-room-other-members`. The string is the id without `@`, then a space and the name in the `completions-annotations` face when the name differs from the id. Verify with an ERT test that `@jane:s` "Jane Smith" gives `jane:s Jane Smith` and that `@bob:s` with no name gives `bob:s`.
- [x] 2.2 Add `neoment-compose--mention-table`, a closure over those candidates. It returns `(metadata (category . neoment-user))` for `metadata` and otherwise `(complete-with-action action candidates string pred)`. Verify with an ERT test that `all-completions "jo"` on the table built at `@smith` returns only John (narrowing), and that `try-completion` behaves like a plain list.
- [x] 2.3 Add the `neoment-mention` style: `neoment-compose--mention-all-completions` delegates to `completion-substring-all-completions`, and `neoment-compose--mention-try-completion` returns nil, t, the sole match, the basic prefix when every match starts with the text, or `(STRING . POINT)` unchanged. Register the style in `completion-styles-alist` and add `(neoment-user (styles neoment-mention))` to `completion-category-defaults`. Verify with ERT tests, using `completion-try-completion` and `completion-all-completions`, that `smith` stays `smith` with two matches, `ja` completes to `jane:s Jane Smith`, `jan` with `@jane:s` and `@janet:s` extends to `jane`, and matching ignores case.
- [x] 2.4 Rewrite `neoment-compose-mention-capf`. The region starts at group 1 after `@` and extends over the `[^[:space:]@]` characters after point. Use the new table with `:affixation-function` (prefix `@`) and an `:exit-function` that, on `finished`, `exact` or `sole`, replaces `@` plus the candidate with `@` plus the id, without text properties (compute the id before `looking-back`). Compute the style matches up front with `completion-all-completions` and return `:exclusive t` when any member matches and `:exclusive 'no` when none match (a plain `'no` makes `completion-at-point` skip the capf when the prefix table finds nothing, as for `@smith`). Drop `:annotation-function`. Verify with ERT tests in a `neoment-compose-mode` buffer: `hi @smith` + `completion-at-point` stays `hi @smith` and lists both members (the capf is not skipped); `hi @ja` becomes `hi @jane:s` with no text properties; choosing a candidate as a UI does (insert, then call the exit function with `finished`) gives `hi @jane:s`; with point inside `@ja|ne`, the whole `@jane` is replaced.
- [x] 2.5 Update the existing mention tests in `test/neoment-compose-test.el` (`neoment-compose-mention-completion`, `neoment-compose-complete-by-room-name`) to the new candidate format and affixation instead of the annotation function, keeping their intent (every member except the user, room-specific name). Verify that `make test` passes.
- [x] 2.6 Check the default UI by hand with `emacs -Q -L .` (or an equivalent batch script that calls `completion-at-point` in a compose buffer): `C-M-i` after `@smith` lists both Smiths with `@` and their names and leaves the text unchanged. Verify that `make compile` and `make lint` pass with no warnings.

## 3. Documentation

- [x] 3.1 Rewrite the mention paragraph in the compose section of `README.md`. Cover typing `@` then a part of the user id or display name, candidates shown as `@id Name`, choosing one inserting the id, the `neoment-compose-mention-capf` function, the `neoment-user` category with its default `neoment-mention` style, and the warning that `substring`/`flex`/`partial-completion` can insert a common part of the names while orderless works. Verify that the README text matches the behavior you tested in 2.4.

## 4. Spec check

- [x] 4.1 Run `openspec validate fix-mention-completion-table --strict` and verify that it passes, and that every scenario of the modified "Mention completion" requirement has a matching ERT test.

## Workflow follow-up

- Archive the change and sync the `message-compose` spec after review.

# Tasks

## 1. Anchor the mention trigger

- [x] 1.1 In `neoment-compose-mention-capf` (`neoment-compose.el`), change the `looking-back` regexp to `\(?:^\|[[:space:]([{"']\)@\([^[:space:]@]*\)`, keeping group 1 as the completion start and the `line-beginning-position` limit, and update the docstring to say where the `@` may appear; verify that `make compile` passes without warnings
- [x] 1.2 Add ERT tests to the "6.4 Mentions" section of `test/neoment-compose-test.el`, using `neoment-compose-test-mentions` with `neoment-compose-test-smiths`: `neoment-compose-mention-capf` returns nil after `foo@ja`, `jo.doe@ja`, `https://example.org/@ja` and `@@ja`, and `completion-at-point` leaves `foo@ja` unchanged; verify with `make test`
- [x] 1.3 Add ERT tests that completion still starts at line start (`@ja`), after a space, after a newline, and after each of `(`, `[`, `{`, `"`, `'`. For example, `completion-at-point` turns `ask (@ja` into `ask (@jane:s`, and the capf start is just after the `@`. Confirm with `make test` that the existing mention tests still pass, including `neoment-compose-mention-point-inside` and `neoment-compose-mention-completion`
- [x] 1.4 Update the mention completion paragraph of `README.md` to say the `@` must start the line or follow whitespace or one of `( [ { " '`, so `foo@bar` and email addresses are not completed; verify the paragraph reads correctly next to the emoji paragraph

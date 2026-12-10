# Tasks

## 1. Emoji capf and style

- [x] 1.1 In `neoment-compose.el`, make `neoment-compose-emoji-capf` compute `(completion-all-completions TEXT #'neoment-compose--emoji-table nil (- (point) start))` on the region text and return `:exclusive t` when the result is a cons, `:exclusive 'no` otherwise (design Decision 1). Update its docstring with the reason, as in `neoment-compose-mention-capf`. Change the `:exclusive 'no` assertion in `neoment-compose-emoji-completion` (`lol :joy`) to `t`, and add an ERT test that `lol :zzqx` gives `:exclusive 'no`. Verify with `make test`.
- [x] 1.2 Change the `neoment-emoji` entry of `completion-category-defaults` to `(styles neoment-mention)` (design Decision 2), so that loading `neoment-compose` replaces the old `substring` entry (`add-to-list` does not replace an existing different entry; use `setf (alist-get ...)` or equivalent). Reword the docstrings of `neoment-compose--emoji-table`, `neoment-compose--mention-try-completion`, `neoment-compose--mention-all-completions` and the `completion-styles-alist` description so they cover both categories. Verify with an ERT test that `(completion-metadata-get ...)` category is `neoment-emoji` and that `(assq 'neoment-emoji completion-category-defaults)` is `(neoment-emoji (styles neoment-mention))`.
- [x] 1.3 Add ERT tests for the new `message-compose` scenarios in a `neoment-compose-mode` buffer with a non-exclusive capf appended after `neoment-compose-emoji-capf` (a local function returning a fixed word list with `:exclusive 'no`, standing in for ispell): `lol :tears_of` + `completion-at-point` keeps `lol :tears_of` and, with `completion-auto-help` on, `*Completions*` lists `face_with_tears_of_joy` and `cat_with_tears_of_joy`; `x :of_joy` stays as typed; `hi :exhal` becomes `hi 😮‍💨`; `lol :zzqx` is completed by the stand-in capf. Run each under the `completion-styles` lists used in `neoment-compose-emoji-completion-at-point`. Verify that these tests fail on the code before 1.1/1.2 and pass after, and that `make test` passes.

## 2. Documentation

- [x] 2.1 In `README.md`, update the emoji completion paragraph: the `neoment-emoji` category uses the `neoment-mention` style by default (matches anywhere in the name, keeps the typed text with several matches, inserts a sole match), and `substring`, `flex` and `partial-completion` set through `completion-category-overrides` can insert the common part of the names, while orderless works. Verify the text matches the behavior tested in 1.3.

## 3. Integration

- [x] 3.1 Run `make all` (compile with warnings as errors, lint, tests) and verify it passes. Run `openspec validate fix-emoji-completion-exclusive --strict` and verify it passes.

## Workflow follow-up

- Archive the change after review. The added requirement sits beside "Emoji completion", which the still unarchived `emoji-completion` change adds to `message-compose`.

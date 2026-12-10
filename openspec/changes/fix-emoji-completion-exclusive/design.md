# Design

## Context

See proposal.md (Why). `neoment-compose-emoji-capf` returns the name after `:` as the region, the prefix table `neoment-compose--emoji-table` (category `neoment-emoji`, default style `substring`) and `:exclusive 'no`. `completion--capf-wrapper` drops a non-exclusive capf when `try-completion` of the plain table on the region text is nil, i.e. when no name starts with it. The emoji capf is the last neoment capf, so the next one in `completion-at-point-functions` (ispell, dabbrev, ...) answers.

`neoment-compose-mention-capf` (#140) already solves this: it runs `completion-all-completions` on the region text and returns `:exclusive (if (consp matches) t 'no)`. Its category uses the `neoment-mention` style (`neoment-compose--mention-try-completion` / `--all-completions`): substring matching that never merges common substrings, keeps the text with several matches unless they all share it as prefix, and completes a sole match. Nothing in that style is specific to mentions.

I prototyped in `emacs -Q --batch` (Emacs 32) with a fake non-exclusive capf after the emoji capf, wrapping the current capf with the up-front check:

| Text | Today | `:exclusive` check, `substring` | Check + `neoment-mention` style |
|---|---|---|---|
| `lol :tears_of` | other capf | `lol :_with_tears_of_joy` | `lol :tears_of`, both offered |
| `x :of_joy` | other capf | `x :_with_tears_of_joy` | `x :of_joy` |
| `hi :exhal` | not completed | `hi 😮‍💨` | `hi 😮‍💨` |
| `lol :joy` | `lol :joy` | `lol :joy` | `lol :joy` |
| `hi :thumbs_u` | `hi 👍` | `hi 👍` | `hi 👍` |
| `lol :zzqx` | other capf | other capf | other capf |

With `completion-auto-help` on, the last column lists `:cat_with_tears_of_joy: 😹` and `:face_with_tears_of_joy: 😂` in `*Completions*`. Every emoji name only holds `a-zA-Z0-9_+-` (checked over all 1701 names), so the region always covers a whole name.

## Goals / Non-Goals

**Goals:**
- Emoji matched inside their name are offered from point with `completion-at-point`, whatever `completion-styles` is, without the typed text being rewritten.

**Non-Goals:**
- Changing the trigger (`neoment-compose--emoji-regexp`), the table, the candidates' display or the exit function.
- Corfu/company specifics: they call the capf the same way and benefit from the same result.

## Decisions

### 1. Exclusive when an emoji matches, as for mentions

`neoment-compose-emoji-capf` computes `(completion-all-completions TEXT table nil (- (point) start))` where TEXT is the region text, and returns `:exclusive t` when the result is a cons, `'no` otherwise. `completion-all-completions` applies the category's styles (and `completion-category-overrides`), so "an emoji matches" means the same as what the UI will show.

Alternative considered: always `:exclusive t`. Rejected: `:zzqx` or a non-emoji word after `:` would never reach ispell or dabbrev.

Alternative considered: make the table itself match substrings (return substring matches for `try-completion`). Rejected: #136 made it a plain prefix table on purpose, so UIs can narrow it and styles such as orderless can filter it.

### 2. `neoment-mention` style for the `neoment-emoji` category

Exclusivity alone makes `substring` (the current default) rewrite `:tears_of` to `:_with_tears_of_joy`, since its `try-completion` merges the common part of the matches (the same bug as `hi @smith` → `hi @j` before #140). Today this never shows because such text has no prefix match and the capf is skipped. So the `neoment-emoji` default in `completion-category-defaults` becomes `(styles neoment-mention)`, the same style mentions use. Its docstring and the description in `completion-styles-alist` are worded for both categories (they already say nothing mention-specific beyond the name).

Alternative considered: register the same functions under a second style name (`neoment-emoji`). Rejected: two names for one behavior; users override per category anyway.

Alternative considered: rename the style to something generic. Rejected: users may already name `neoment-mention` in their configuration.

### 3. Existing behavior kept

`lol :joy` has prefix matches (`joystick`), so today it already works and stays as typed; the existing tests in `neoment-compose-emoji-completion-at-point` keep passing under every style listed there, since the category default applies before `completion-styles`. `neoment-compose-emoji-table`'s `(completion-try-completion "joy" table nil 3)` → `("joy" . 3)` holds with the new style (the matches do not all start with `joy`).

## Risks / Trade-offs

- [A user override of `neoment-emoji` to `substring`/`flex`/`partial-completion` now rewrites the text with several inner matches] → README says so, as it does for mentions; orderless and the default are fine.
- [Computing all matches on every capf call, e.g. corfu auto mode] → 1701 short names, a substring scan per call; the mention capf does the same.

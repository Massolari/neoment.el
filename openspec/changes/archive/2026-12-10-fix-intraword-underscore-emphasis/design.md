# Design

## Context

`neoment-markdown--patterns` handles `_` emphasis with two regexps applied through `neoment-markdown--replace`:

- `\([^_]\)_\([^_]ANY\)_\([^_]\)` -> `%1<em>%2</em>%3`
- `_\([^_]ANY\)_` -> `<em>%1</em>`

The first rule accepts any non-`_` character around the delimiters, letters included, which is what makes `my_var_name` match (`y`, `var`, `n`). It also consumes the characters around the delimiters, so `_a_ _b_` matches `a_ _b` and produces nested tags. Emacs regexps have no lookbehind, so "not preceded by a letter" cannot be expressed without consuming the preceding character.

By the time the patterns run, code, links and mentions are placeholders (`{{INLINECODE3}}`, `{{LINK1}}`, `{{MENTION2}}`) that hold no `_`, and `__` has already become `<strong>`. The same patterns run on link text.

## Goals / Non-Goals

**Goals:**
- `_` emphasis only at word boundaries (letter, digit or `_` test), per the spec delta.
- Linear time in the length of the text, so long messages full of identifiers stay fast.
- Keep every existing test case passing.

**Non-Goals:**
- `__` strong inside words (`snake__case__x` still becomes `<strong>`); CommonMark forbids it too, but it is rare and not part of #172.
- CommonMark flanking rules about whitespace (`_ x _` stays emphasis, as today).
- `*` emphasis: CommonMark allows it inside words, so it is left alone.

## Decisions

- **Replace the two `_` regexps with one small scanning function**, `neoment-markdown--underscore-emphasis`, called from `neoment-markdown--apply-patterns` at the position the two entries held (after `**`/`__`, before `*`). Each step of its loop does two cheap searches from a start position:
  - find the next valid opener with `\(?:\`\|[^[:alnum:]_]\)\(_\)[^_]`: an `_` at the start of the string or after a character that is neither alphanumeric nor `_` (so `a__b_c_` stays as is), followed by a non-`_` character;
  - from two characters after it, find the first valid closer with `_\(?:[^[:alnum:]_]\|\'\)`: an `_` followed by a non-alphanumeric, non-`_` character or the end. Closing candidates followed by a letter are skipped, so `_my_var_` closes at the last `_`;
  - if there is no closer, stop the whole loop: a later opener would search a suffix of the same text and find none either. This keeps the scan linear; retrying from each rejected opener with a lazy regexp to the end of the text was quadratic (about 4 s for 4000 `my_var_x ` words);
  - otherwise emit `<em>…</em>` and resume right after the closing `_`, so the character after it stays available as the "preceding character" of the next opener (fixes `_a_ _b_`). `\`` matches only at index 0, not at the start position, so a resumed search never treats its start as the beginning of the text.
  - Alternative considered: keep regexp entries and capture the surrounding characters. Rejected: consuming the surrounding character is exactly what breaks adjacent emphasis.
- **Use `[:alnum:]`**, not word syntax (`\w`, `\b`): it is independent of the current buffer's syntax table, matching the existing convention for `neoment-markdown-mention-regexp`, and covers non-ASCII letters.
- Content may still span newlines (unchanged from today's `neoment-markdown--any`).

## Risks / Trade-offs

- [Messages that relied on intraword `_` italics change output] -> This is the requested behaviour and matches other Matrix clients (Element uses CommonMark).
- [Placeholder text could contain `_`] -> Current placeholders hold only letters, digits and braces; a test with a mention and code next to `_x_` guards it.

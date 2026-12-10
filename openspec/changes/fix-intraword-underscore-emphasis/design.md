# Design

## Context

`neoment-markdown--patterns` handles `_` emphasis with two regexps applied through `neoment-markdown--replace`:

- `\([^_]\)_\([^_]ANY\)_\([^_]\)` -> `%1<em>%2</em>%3`
- `_\([^_]ANY\)_` -> `<em>%1</em>`

The first rule accepts any non-`_` character around the delimiters, letters included, which is what makes `my_var_name` match (`y`, `var`, `n`). It also consumes the characters around the delimiters, so `_a_ _b_` matches `a_ _b` and produces nested tags. Emacs regexps have no lookbehind, so "not preceded by a letter" cannot be expressed without consuming the preceding character.

By the time the patterns run, code, links and mentions are placeholders (`{{INLINECODE3}}`, `{{LINK1}}`, `{{MENTION2}}`) that hold no `_`, and `__` has already become `<strong>`. The same patterns run on link text.

## Goals / Non-Goals

**Goals:**
- `_` emphasis only at word boundaries (letter or digit test), per the spec delta.
- Keep every existing test case passing.

**Non-Goals:**
- `__` strong inside words (`snake__case__x` still becomes `<strong>`); CommonMark forbids it too, but it is rare and not part of #172.
- CommonMark flanking rules about whitespace (`_ x _` stays emphasis, as today).
- `*` emphasis: CommonMark allows it inside words, so it is left alone.

## Decisions

- **Replace the two `_` regexps with one small scanning function**, e.g. `neoment-markdown--underscore-emphasis`, called from `neoment-markdown--apply-patterns` at the position the two entries held (after `**`/`__`, before `*`). It loops with `string-match` from a start position on `_\([^_]ANY\)_\(?:[^[:alnum:]_]\|\'\)`:
  - the closing delimiter must be followed by a non-alphanumeric, non-`_` character or the end; that character is matched but not replaced, and the next search starts right after the closing `_`, so it stays available as the "preceding character" of the next match (fixes `_a_ _b_`);
  - the lazy content lets a closing candidate followed by a letter be skipped, so `_my_var_` closes at the last `_`;
  - the opening `_` is accepted only if it is at the start of the string or the character before it is not `[:alnum:]` (checked with `aref`); otherwise the search resumes one character further.
  - Alternative considered: keep regexp entries and capture the surrounding characters (`\(\`\|[^[:alnum:]_]\)_...`). Rejected: consuming the surrounding character is exactly what breaks adjacent emphasis.
- **Use `[:alnum:]`**, not word syntax (`\w`, `\b`): it is independent of the current buffer's syntax table, matching the existing convention for `neoment-markdown-mention-regexp`, and covers non-ASCII letters.
- Content may still span newlines (unchanged from today's `neoment-markdown--any`).

## Risks / Trade-offs

- [Messages that relied on intraword `_` italics change output] -> This is the requested behaviour and matches other Matrix clients (Element uses CommonMark).
- [Placeholder text could contain `_`] -> Current placeholders hold only letters, digits and braces; a test with a mention and code next to `_x_` guards it.

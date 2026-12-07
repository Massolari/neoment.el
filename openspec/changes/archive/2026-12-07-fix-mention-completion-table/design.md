# Design

## Context

See proposal.md (Why) for the bug. Today `neoment-compose-mention-capf` matches `@[^[:space:]@]*` before point and uses `@` through point as the region. It calls `neoment-compose--mention-candidates`, which substring-filters `neoment-room-other-members` (an alist of `(ID . NAME)`, where NAME is the id itself when no name is known) by id or name, and it returns a table that always completes against `""`. Display names are shown only through `:annotation-function`.

On `origin/main`, #136 fixed emoji completion the same way this change proposes. The region is the name after `:`, extended over name characters after point. The table is a plain prefix table (`complete-with-action action names string pred`). The `neoment-emoji` category defaults to `substring` in `completion-category-defaults`. An affixation function shows `:name:` with the emoji, and an exit function replaces the text with the emoji. `neoment-compose-mode` sets `completion-ignore-case`. This branch is behind `origin/main`, so it must merge it before implementation.

I prototyped the approach with `emacs -Q --batch` (Emacs 32), using members `@jane:s` "Jane Smith", `@john:s` "John Smith" and `@bob:s` (no name):
- With the new style: `hi @smith` stays, `hi @ja` becomes `hi @jane:s`, `hi @j` stays, `hi @bo` becomes `hi @bob:s`, and querying the table again with `jo` returns only John. `hi @smith` staying did not prove that the members were listed: with `:exclusive 'no`, `completion-at-point` had skipped the mention capf (see Display) and the text stayed because nothing completed it.
- With `basic` forced through `completion-category-overrides`: the same results.
- With `substring`, `partial-completion` or `flex` forced: `hi @j` becomes `hi @j Smith`. Their merge inserts the common part of the display names, space included (see Risks).

## Goals / Non-Goals

**Goals:**
- The table obeys the completion protocol and narrows when a UI queries it again.
- The typed text is never replaced by a shorter or unrelated string.
- Display-name matching works with the default configuration and with orderless.
- Completion works from point with `C-M-i`/TAB, without a mouse.

**Non-Goals:**
- Changing what starts mention completion. Text like `foo@bar` still starts it, as it does today.
- Inserting display names or Matrix "pills" in place of ids.
- Sorting candidates (for example by recent speakers).
- Matching display names that contain spaces by typing the space. The region stops at whitespace, as it does today.

## Decisions

### Region after `@`, extended over mention characters after point
The region starts after `@` (`looking-back "@\\([^[:space:]@]*\\)"`, group 1) and ends after the `[^[:space:]@]` characters that follow point. With the `@` inside the region, substring-style matching of `@smith` against `jane:s Jane Smith` can never succeed. (Orderless 1.x uses `&`, not `@`, as its annotation dispatcher, so the `@` would not change the orderless style, but it would still be a literal that no candidate contains.) This also matches the emoji capf, which leaves the `:` out of its region.
- Alternative: keep `@` in the region and put it in the candidates. Rejected for the reason above.

### Candidates are `ID-without-@ [SPACE NAME]`, kept for the whole completion
`neoment-compose--mention-candidates` returns one string per member of `neoment-room-other-members`. The string is the id without its `@`. When the name differs from the id, a space and the name follow, and the name part has the `completions-annotations` face. A table function (`neoment-compose--mention-table`) is a closure over that list. It answers `metadata` with `(category . neoment-user)` and every other action with `(complete-with-action action candidates string pred)`. That makes it a prefix table, like the emoji table. Prefix semantics run on the id, because the id comes first. Because ids are unique and contain no spaces, the common prefix of two candidates never extends past an id, so `basic` never inserts a space or part of a name.
- Alternative: candidates are ids only, with names matched inside the table (all-completions returns ids whose name contains `string`). Rejected: it breaks prefix semantics (pcm and hilit assume the result matches `string`), and substring and orderless filter the candidate strings themselves, so they would still never see names.
- Alternative: one candidate per id and another per name. Rejected: two members with the same name produce duplicate strings that UIs merge, and they still need a map from name back to id.
- Alternative: keep the pre-filter and make try-completion return `string`. Rejected as the main fix: other styles still ignore names, and the table would still not be a prefix table.

### A `neoment-mention` completion style as the category default
The new entry in `completion-styles-alist` is `(neoment-mention neoment-compose--mention-try-completion neoment-compose--mention-all-completions DOC)`, and `completion-category-defaults` gets `(neoment-user (styles neoment-mention))`, added with `add-to-list` at load time like the emoji entry.
- all-completions delegates to `completion-substring-all-completions`, which gives substring matching on id and name, and highlighting.
- try-completion uses the same match list. No match returns nil. One match returns t when it equals the string, and otherwise `(MATCH . (length MATCH))`. With several matches, when every match starts with the typed text (case-insensitively), it returns `completion-basic-try-completion`'s result. That is the common prefix of the ids, which never passes an id. Otherwise it returns `(STRING . POINT)` unchanged.

Plain `substring` was not used as the default because its try-completion merges common substrings. The prototype showed `@j` becoming `@j Smith`, which inserts a space and ends the mention region.
- Alternative: candidates without spaces (for example `Jane_Smith`). Rejected: the names would look wrong in the UI and would still not match names that users type with spaces.

### Exit function inserts the bare id
On status `finished`, `exact` or `sole`, when `@` plus the candidate text sits just before point (`looking-back` bounded by the line start), the exit function replaces it with `@` plus the id part of the candidate, without text properties. The id is computed before the `looking-back`, so `split-string` or `string-match` cannot change the match data that `replace-match` uses (the prototype hit this). Through the `:exit-function`, the default UI, `completion-in-region` and corfu all run the same path.

### Display
`:affixation-function` gives each candidate the prefix `@` and an empty suffix, so the list shows `@jane:s Jane Smith`. The name already sits in the candidate in the annotation face, so `:annotation-function` is dropped.

### Exclusive only when a member matches
The capf computes the style matches up front (`completion-all-completions` on the region text, the table and the point offset). It returns `:exclusive t` when any member matches, and `:exclusive 'no` when none match, so the emoji capf and others (such as ispell) still run when nothing matches.

A plain `:exclusive 'no` does not work. `completion--capf-wrapper` skips a non-exclusive function when `try-completion` on its table finds nothing for the text. The table is a prefix table on ids, so `smith` has no prefix match, and `@smith` never listed the members: `completion-at-point` moved on to the next capf (ispell in the test setup) instead.
- Alternative: keep `:exclusive 'no` and make the table answer `try-completion` with display-name matches. Rejected: it breaks the prefix table (see the candidates decision).
- Alternative: always `:exclusive t`. Rejected: text after `@` that matches no member (for example an e-mail address) would block every other capf.

## Risks / Trade-offs

- [The user sets `completion-category-defaults` to nil (common in orderless setups) or overrides `neoment-user` to `substring`/`flex`/`partial-completion`] → Orderless still matches names and only completes a single match, so it is safe. The merging styles can insert the common part of names (`@j` → `@j Smith`). That is the behavior of the style the user chose, and README will recommend `neoment-mention` or orderless for this category.
- [The style's try-completion differs from `substring` for users who expect a common-substring merge] → It is scoped to the `neoment-user` category, and users can override it.
- [The candidate string differs from the inserted text] → Only the exit function inserts the id. A UI that does not call the exit function would leave `@jane:s Jane Smith`. All built-in UIs and corfu call it.
- [Room membership changes during one completion session] → The candidates are built when the capf runs, as before. The next `completion-at-point` call picks up the change.

## Migration Plan

No data migration. Users who set `:annotation-function`-dependent tweaks for `neoment-user` see names inside candidates instead. Rollback is reverting the commit.

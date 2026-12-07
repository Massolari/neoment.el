# Proposal

## Why

`neoment-compose-mention-capf` filters the room members once, when it runs, and returns a completion table that ignores its `string` argument (`(complete-with-action action candidates "" pred)`). That breaks the completion protocol (issue #140):

- UIs that keep the table and query it again as the user types (corfu, `completion-in-region-mode`) never narrow the list.
- `try-completion` returns the common prefix of the matching ids, so with members `@jane:s` "Jane Smith" and `@john:s` "John Smith", `hi @smith` + `completion-at-point` leaves `hi @j` and the typed text is lost.
- Styles that match the typed text against the candidate strings (substring, orderless) only see ids, so `@smith` offers nothing even though two members match by display name.

The user is keyboard-only and mentions people by name from point, so mention completion must keep the typed text and narrow correctly.

## What Changes

- The mention table becomes a plain prefix table over all room members (except the user) that matches its `string` like a list, so it obeys the completion protocol and narrows when a UI queries it again. Emoji completion (#136) uses the same approach.
- The completed region becomes the text after `@` and extends over the mention characters after point. Each candidate is the user id without `@`, followed by a space and the display name when the name is known. The display name is shown in a dimmer face, and an affixation function adds the `@`.
- Choosing a candidate replaces the `@` and the candidate text with the bare user id (`@jane:s`), without text properties.
- A completion style, `neoment-mention`, becomes the default for the `neoment-user` category. It matches the typed text anywhere in the candidate, so it finds both the id and the display name, case-insensitively. It never replaces the typed text with a common substring. With several matches the text is kept as typed, unless every match starts with it (then it is extended to their common prefix, as `basic` does). A single match is completed.
- The annotation function goes away, because the display name is now part of the candidate.
- README documents how mention completion works, its category and its style.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: the "Mention completion" requirement now says that the typed text is kept, that the list narrows when the text changes, that the display name is shown next to the id, and that the inserted text is the id.

## Impact

- `neoment-compose.el`: `neoment-compose--mention-candidates`, `neoment-compose-mention-capf`, a new completion table function, the `neoment-mention` style in `completion-styles-alist` and a `neoment-user` entry in `completion-category-defaults`.
- `test/neoment-compose-test.el`: the mention tests that read the old table and annotation function are rewritten, and protocol, style and insertion tests are added.
- `README.md`: the compose section.
- No new dependencies and no network or data changes.
- This builds on `origin/main` after #136 (emoji completion, `completion-ignore-case` in compose). This branch is behind `origin/main`, so it must be updated before implementation.

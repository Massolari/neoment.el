# Proposal

## Why

Emoji completion in the compose buffer does not offer emoji matched by a word inside their name when no emoji name starts with the typed text (issue #142). `neoment-compose-emoji-capf` returns `:exclusive 'no`, and `completion-at-point` skips a non-exclusive function whose table has no prefix match for the text. So `lol :tears_of` never offers `face_with_tears_of_joy`: the next completion function (e.g. `ispell-completion-at-point`) answers instead, with "Complete, but not unique". A sole match inside a name, such as `hi :exhal` (only `face_exhaling`), is not completed either. The README promises that a word inside the name matches. Mention completion had the same problem and was fixed in #140.

## What Changes

- The emoji completion function computes the matches of the typed name up front. It is exclusive when at least one emoji matches, so `completion-at-point` uses it even without a prefix match, and non-exclusive when none does, so other completion functions (such as ispell) still run.
- The `neoment-emoji` completion category uses the `neoment-mention` completion style by default instead of `substring`. Once the function is exclusive, `substring` (like `partial-completion` and `flex`) inserts the common part of the matches: `lol :tears_of` becomes `lol :_with_tears_of_joy`. The `neoment-mention` style matches anywhere and never merges substrings: several matches keep the typed text, and a sole match completes.
- README: the emoji completion paragraph names the new default style and, like the mention paragraph, warns that `substring`, `flex` and `partial-completion` can insert the common part of the names.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: new requirement "Emoji completion with other completion functions": a word inside an emoji name is offered even when no name starts with the typed text, the typed text stays when several emoji match, a sole match is inserted, and other completion functions run when no emoji matches. The existing "Emoji completion" requirement is still only in the unarchived `emoji-completion` change, so this change adds a requirement instead of modifying it.

## Impact

- `neoment-compose.el`: `neoment-compose-emoji-capf` (exclusivity), the `neoment-emoji` entry of `completion-category-defaults`, and the docstrings of `neoment-compose--emoji-table` and of the `neoment-mention` style, which now serves both categories.
- `test/neoment-compose-test.el`: the `:exclusive 'no` assertion of `neoment-compose-emoji-completion` becomes `t`; new tests for `:tears_of`, a sole match inside a name and a non-matching name with another completion function registered.
- `README.md`: emoji completion paragraph.
- No API, data or dependency changes.

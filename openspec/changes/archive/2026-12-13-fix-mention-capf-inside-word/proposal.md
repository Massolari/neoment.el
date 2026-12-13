# Proposal

## Why

Mention completion in the compose buffer starts on any `@` followed by non-space characters before point, even inside a word (issue #141). Typing `foo@bar` or an email address offers room members, and when one member matches, `completion-at-point` (or a completion UI with auto-completion) turns the text into a user id and changes what the user wrote.

## What Changes

- Mention completion SHALL start only when the `@` is at the start of a line, follows whitespace, or follows one of the opening punctuation characters `(`, `[`, `{`, `"` or `'`.
- An `@` after any other character (letters, digits, `.`, `/`, `@`, ...) does not start mention completion. Other completion functions run instead.
- The README paragraph on mention completion states where the `@` may appear.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `message-compose`: a new "Mention completion start" requirement sets which `@` starts mention completion, with scenarios for an `@` inside a word, after a slash, after an opening parenthesis, and at line start or after whitespace. The existing "Mention completion" requirement is unchanged.

## Impact

- `neoment-compose.el`: the trigger regexp of `neoment-compose-mention-capf`.
- `test/neoment-compose-test.el`: new ERT tests in the "6.4 Mentions" section.
- `README.md`: mention completion paragraph.
- No API, dependency or data changes.

## ADDED Requirements

### Requirement: Mention completion start
Mention completion SHALL start only when the `@` is at the start of a line or follows whitespace or one of `(`, `[`, `{`, `"`, `'`. After any other character, mention completion SHALL NOT start, the buffer text SHALL stay unchanged, and the other completion functions SHALL run.

#### Scenario: At sign inside a word
- **WHEN** the room has `@jane:s` "Jane Smith" and the user types `foo@ja` (or `mail jo.doe@ja`) and asks for completion
- **THEN** no member is offered and the buffer text is unchanged

#### Scenario: At sign after a slash
- **WHEN** the room has `@jane:s` "Jane Smith" and the user types `https://example.org/@ja` and asks for completion
- **THEN** no member is offered and the buffer text is unchanged

#### Scenario: At sign after an opening parenthesis
- **WHEN** the room has `@jane:s` "Jane Smith", the user types `ask (@ja` and asks for completion
- **THEN** the buffer text becomes `ask (@jane:s`

#### Scenario: At sign at line start or after whitespace
- **WHEN** the room has `@jane:s` "Jane Smith" and the user types `@ja` at the start of a line, or `hi @ja`, and asks for completion
- **THEN** `@jane:s` is completed

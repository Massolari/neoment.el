# Spec Delta

## ADDED Requirements

### Requirement: Emoji completion with other completion functions
When at least one emoji name contains the typed text, `completion-at-point` SHALL use emoji completion, even when no name starts with that text and other completion functions (such as spell checking) are registered after it. Completion SHALL keep the typed text when several emoji match and SHALL insert the emoji when only one matches. When no emoji matches, the other completion functions SHALL run.

#### Scenario: Word inside the name without a prefix match
- **WHEN** the user types `lol :tears_of`, a spell-checking completion function is registered after emoji completion, and the user asks for completion with the default completion UI
- **THEN** the buffer text stays `lol :tears_of` and `:face_with_tears_of_joy:` and `:cat_with_tears_of_joy:` are offered

#### Scenario: Sole match inside the name
- **WHEN** the user types `hi :exhal` and asks for completion
- **THEN** the buffer text becomes `hi 😮‍💨`

#### Scenario: No emoji matches
- **WHEN** the user types `lol :zzqx` and a completion function registered after emoji completion can complete `zzqx`
- **THEN** that completion function answers

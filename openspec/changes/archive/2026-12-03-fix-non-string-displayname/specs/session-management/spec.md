# Spec Delta

## ADDED Requirements

### Requirement: Cached invited member names
Loading an invited room from `cache.json` SHALL keep a member's saved name only when it is a string. Any other saved name SHALL be replaced by that member's id, so a cache written by an earlier version cannot make the invited room's display name signal an error.

#### Scenario: Stale non-string member name in the cache
- **WHEN** `cache.json` holds an invited room `!i:s` with no name or alias and members `{"@bob:s": 5, "@carol:s": "Carol"}`, and the cache is loaded
- **THEN** the loaded room's display name is `@bob:s, Carol`, and no error is signaled

#### Scenario: Well-formed member names survive a restart
- **WHEN** an invited room with joined member `@bob:s` named `Bob I` is saved and loaded again
- **THEN** the display name of `@bob:s` in that room is still `Bob I`

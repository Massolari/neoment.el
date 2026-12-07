# Spec Delta

## MODIFIED Requirements

### Requirement: Mention completion
After `@`, `completion-at-point` SHALL offer the room's members except the user, matched case-insensitively against user id or display name. Each candidate SHALL show the user id with the display name beside it. Choosing one SHALL insert the user id. The display name SHALL be the member's display name in the compose buffer's room. Completion SHALL keep the typed text when several members match, and the offered list SHALL narrow as the typed text grows.

#### Scenario: Complete by display name
- **WHEN** the user types `@ali` and Alice is `@alice:s`
- **THEN** `@alice:s` is offered, shown with `Alice`

#### Scenario: Complete by the room's name
- **WHEN** `@alice:s` is `Ally` in the compose buffer's room and `Alice` in another room with a newer member event, and the user types `@all`
- **THEN** `@alice:s` is offered, shown with `Ally`

#### Scenario: Several members match by display name
- **WHEN** the room has `@jane:s` "Jane Smith" and `@john:s` "John Smith", the user types `hi @smith` and asks for completion
- **THEN** the buffer text stays `hi @smith` and both members are offered

#### Scenario: Insert the user id
- **WHEN** the user types `hi @jane` and chooses `@jane:s` "Jane Smith"
- **THEN** the buffer text is `hi @jane:s`

#### Scenario: Sole match completes
- **WHEN** only `@jane:s` matches the typed `@ja` and the user asks for completion
- **THEN** the buffer text becomes `@jane:s`

#### Scenario: Narrowing while typing
- **WHEN** a completion UI that keeps the completion table queries it with `@smith` and then with `@jo`
- **THEN** the second query offers only `@john:s`

#### Scenario: Member without a known display name
- **WHEN** `@bob:s` has no display name and the user types `@bo`
- **THEN** `@bob:s` is offered without a name beside it, and choosing it inserts `@bob:s`

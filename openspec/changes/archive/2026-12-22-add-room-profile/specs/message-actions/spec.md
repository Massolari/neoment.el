# Spec Delta

## ADDED Requirements

### Requirement: My profile menu from the room command menu
The *Room* group of the room command menu SHALL have `@` `My profile here`, opening a menu with `n` set my name here, `a` set my avatar here and `A` reset my avatar here, each acting on the room of the room buffer (see `user-profile`). The entries need no power level and are never inapt.

#### Scenario: Set the room name from the menu
- **WHEN** the user presses `M @ n` in the room buffer of the joined room `Dev`
- **THEN** `Display name in Dev: ` is read

#### Scenario: Reset the room avatar from the menu
- **WHEN** the user presses `M @ A` in the room buffer of `Dev`
- **THEN** `Use your profile avatar in Dev? ` is asked

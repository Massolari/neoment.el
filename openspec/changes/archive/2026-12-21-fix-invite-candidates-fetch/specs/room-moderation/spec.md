# Spec Delta

## MODIFIED Requirements

### Requirement: Invite a user
Invite SHALL read a user id with `completing-read` (`Invite user: `), offering the joined members of direct chats and of joined rooms with at most 50 joined members, except members already joined to the room, and accepting any typed id. An id that does not start with `@` or has no `:` SHALL show `Not a user id: <text>` and send nothing. A user already joined SHALL show `<member> is already in <room>`. On success it SHALL show `Invited <member> to <room>`.

#### Scenario: Invite a known user
- **WHEN** the user runs invite in `Dev` and picks `@c:s`
- **THEN** `POST /rooms/<r>/invite` is sent for `@c:s` and `Invited @c:s to Dev` is shown

#### Scenario: Invalid id
- **WHEN** the user types `carol` at the invite prompt
- **THEN** `Not a user id: carol` is shown and no request is sent

#### Scenario: Already a member
- **WHEN** the user types the id of a joined member of the room
- **THEN** `<member> is already in <room>` is shown and no request is sent

#### Scenario: Members of a large room are not offered
- **WHEN** the user runs invite in `Dev` and `@x:s` is only a member of a room with 51 or more joined members
- **THEN** `@x:s` is not offered, and typing `@x:s` still sends the invite

#### Scenario: Members of a direct chat are offered
- **WHEN** the user runs invite in `Dev` and `@d:s` is a member of a direct chat of the user
- **THEN** `@d:s` is offered, whatever the size of the other rooms

#### Scenario: Users known only by profile name are not offered
- **WHEN** `@p:s` has a known profile name but is a member of no direct chat and no small joined room
- **THEN** `@p:s` is not offered at the invite prompt

## ADDED Requirements

### Requirement: User prompts do not fetch profiles
The invite, kick, ban, power level and unban prompts SHALL build, sort and annotate their candidates without sending any request. Each candidate SHALL be named by its display name in the room it was found in, else its already known profile name, else its id.

#### Scenario: Invite prompt sends nothing
- **WHEN** the user runs invite and no candidate has a known display name
- **THEN** the prompt opens with the candidates sorted by id and no profile request is sent

#### Scenario: Candidate named from its own room
- **WHEN** the user runs invite in `Dev` and `@c:s`, a member of `Team`, is named `Carol` in `Team`
- **THEN** `@c:s` is annotated `Carol` and sorted as `Carol`

#### Scenario: Member prompt in a large room
- **WHEN** the user kicks from a room whose members have no known display names
- **THEN** the members are offered sorted by id and no profile request is sent

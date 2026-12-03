# Spec Delta

## ADDED Requirements

### Requirement: Edit of a reply whose replied message is not loaded
When the replied-to message of the reply being edited is not loaded yet, the edit SHALL keep in `m.new_content.m.mentions` the edited version's mentions whose user ids do not appear in the edited version's body text. They go after the new body mentions, without duplicates and never the current user. Being already mentioned, they SHALL NOT be in the top-level `m.mentions`.

#### Scenario: Edit of a reply whose replied message is not loaded
- **WHEN** the user edits their reply `ok`, whose mentions are `["@bob:s"]`, to `fixed` while the replied message is not loaded yet
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `[]`

#### Scenario: Unloaded reply edit keeps the sender after body mentions
- **WHEN** the user edits their reply `ok`, whose mentions are `["@bob:s"]`, to `hi @alice:s` (known display name) while the replied message is not loaded yet
- **THEN** `m.new_content.m.mentions.user_ids` is `["@alice:s", "@bob:s"]` and the top-level `m.mentions.user_ids` is `["@alice:s"]`

#### Scenario: Unloaded reply edit drops a removed body mention
- **WHEN** the user edits their reply `hi @alice:s`, whose mentions are `["@alice:s", "@bob:s"]`, to `hi` while the replied message is not loaded yet
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `[]`

#### Scenario: Unloaded reply edit with no mentions
- **WHEN** the user edits their reply, whose mentions are empty, to `fixed` while the replied message is not loaded yet
- **THEN** `m.new_content.m.mentions.user_ids` is `[]` and the top-level `m.mentions.user_ids` is `[]`

#### Scenario: Later edit after the replied message loads
- **WHEN** the user edits their reply, whose mentions are `["@bob:s"]`, while the replied message from `@bob:s` is not loaded, the server accepts it, the replied message then loads, and the user edits the reply again
- **THEN** the second edit's top-level `m.mentions.user_ids` is `[]` and its `m.new_content.m.mentions.user_ids` is `["@bob:s"]`

# Spec Delta

## ADDED Requirements

### Requirement: Mentions follow the shown version
A message's mentions SHALL be the `m.mentions.user_ids` of the version it shows. For an applied edit (live, embedded in `unsigned["m.relations"]["m.replace"]`, or applied to a reply quote) they are those of `m.new_content`. The edit's top-level `m.mentions` MUST NOT be used. Reverting an edit SHALL restore the mentions of the version shown again.

#### Scenario: Live edit mentions come from m.new_content
- **WHEN** a message with mentions `["@alice:s"]` receives an edit whose top-level `m.mentions.user_ids` is `["@bob:s"]` and whose `m.new_content.m.mentions.user_ids` is `["@alice:s", "@bob:s"]`
- **THEN** the message's mentions are `["@alice:s", "@bob:s"]`

#### Scenario: Bundled edit mentions come from m.new_content
- **WHEN** a fetched event arrives with an `unsigned.m.relations.m.replace` edit whose top-level `m.mentions.user_ids` is `[]` and whose `m.new_content.m.mentions.user_ids` is `["@alice:s"]`
- **THEN** the message's mentions are `["@alice:s"]`

#### Scenario: Edit without mentions clears them
- **WHEN** a message with mentions `["@alice:s"]` receives an edit whose `m.new_content` has no `m.mentions`
- **THEN** the message has no mentions

#### Scenario: Reverted edit restores mentions
- **WHEN** a message with mentions `["@alice:s"]` is edited to mention `["@bob:s"]` and that only edit is then redacted
- **THEN** the message's mentions are `["@alice:s"]` again

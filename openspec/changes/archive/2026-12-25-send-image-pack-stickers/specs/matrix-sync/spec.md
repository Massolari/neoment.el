# Spec Delta

## MODIFIED Requirements

### Requirement: Global account data
`m.direct` SHALL set `is_direct = true` on every listed room that already exists. `m.push_rules` SHALL replace the stored push ruleset. `m.ignored_user_list` SHALL replace the stored ignored users (see `ignored-users`); an initial sync without it SHALL leave nobody ignored. `im.ponies.user_emotes` and `im.ponies.emote_rooms` SHALL replace the stored user image pack data (see `image-packs`); an initial sync without them SHALL leave them known and empty.

#### Scenario: m.direct
- **WHEN** `m.direct` lists room `!a:s` for `@bob:s`
- **THEN** room `!a:s` is direct

#### Scenario: m.ignored_user_list
- **WHEN** the top-level account data of a sync holds `m.ignored_user_list` with `{"ignored_users": {"@b:s": {}}}`
- **THEN** `@b:s` is ignored

#### Scenario: Initial sync without an ignored list
- **WHEN** an initial sync (no `since` token) has no `m.ignored_user_list` in its account data
- **THEN** the ignored list is known and empty

#### Scenario: Image pack account data
- **WHEN** the top-level account data of a sync holds `im.ponies.user_emotes`
- **THEN** the stored user pack holds its content

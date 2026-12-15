## ADDED Requirements

### Requirement: Cached reaction shortcodes
The cached message SHALL keep the reaction shortcodes it records, and loading it SHALL restore them. A cache written without reaction shortcodes SHALL load with none recorded and SHALL NOT signal an error.

#### Scenario: Shortcode survives a restart
- **WHEN** a room whose last message has a reaction keyed `mxc://s/a` with shortcode `:party:` is saved and loaded again
- **THEN** the loaded message records the shortcode `:party:` for `mxc://s/a`

#### Scenario: Older cache without shortcodes
- **WHEN** a `cache.json` written before this change, with a reaction keyed `mxc://s/a` and no shortcodes, is loaded
- **THEN** the message loads with its reaction and no shortcode recorded

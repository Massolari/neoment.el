## ADDED Requirements

### Requirement: Custom reaction shortcodes
When an `m.reaction` is added under a key that counts as an mxc URI, the client SHALL record its shortcode for that key on the target message. The shortcode is the content's `shortcode`, or else `com.beeper.reaction.shortcode`, trimmed. A value that is not a string, is empty, or holds a control character SHALL be ignored. The first shortcode recorded for a key SHALL be kept. Removing a key's last reaction SHALL drop its shortcode.

#### Scenario: Shortcode recorded
- **WHEN** a reaction with key `mxc://s/a` and content `shortcode` `:party:` is added to `$m`
- **THEN** `$m` records the shortcode `:party:` for `mxc://s/a`

#### Scenario: Prefixed field used as fallback
- **WHEN** a reaction with key `mxc://s/a` has no `shortcode` and has `com.beeper.reaction.shortcode` `party`
- **THEN** the recorded shortcode for `mxc://s/a` is `party`

#### Scenario: First shortcode wins
- **WHEN** `mxc://s/a` already has the shortcode `:party:` on `$m` and another reaction with key `mxc://s/a` and shortcode `:fiesta:` is added
- **THEN** the shortcode stays `:party:` and both reactions are listed under `mxc://s/a`

#### Scenario: Later reaction fills a missing shortcode
- **WHEN** the first reaction with key `mxc://s/a` had no shortcode and a later one has shortcode `:party:`
- **THEN** the recorded shortcode for `mxc://s/a` is `:party:`

#### Scenario: Invalid shortcode ignored
- **WHEN** a reaction with key `mxc://s/a` has `shortcode` `"a\nb"`, `"  "` or `42`
- **THEN** no shortcode is recorded for `mxc://s/a` and the reaction is still added

#### Scenario: Non-mxc keys record no shortcode
- **WHEN** a reaction with key `👍` has `shortcode` `:thumbsup:`
- **THEN** no shortcode is recorded for `👍`

#### Scenario: Shortcode dropped with the last reaction
- **WHEN** `$m` has the only reaction `$r` with key `mxc://s/a` and shortcode `:party:`, and `$r` is redacted
- **THEN** `$m` has neither a `mxc://s/a` reaction key nor a shortcode for it

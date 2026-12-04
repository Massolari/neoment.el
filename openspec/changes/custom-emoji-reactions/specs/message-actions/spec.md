## MODIFIED Requirements

### Requirement: Reactions toggle
`a` SHALL prompt `Select reaction: ` over the emoji table (label → character), and `A` SHALL prompt `Enter reaction: ` for free text. If the user already reacted with that key, the client SHALL redact that reaction. Otherwise it SHALL send `m.reaction` with `m.annotation` on the message's effective id. When the key counts as an mxc URI and the message records a shortcode for it, the sent content SHALL also carry that shortcode as `shortcode` and as `com.beeper.reaction.shortcode`.

#### Scenario: Remove own reaction
- **WHEN** the user picks 👍 on a message they already reacted 👍 to
- **THEN** their reaction event is redacted and no new reaction is sent

#### Scenario: Custom reaction sent with its shortcode
- **WHEN** the user reacts with the key `mxc://s/a` on a message that records the shortcode `:party:` for it
- **THEN** the sent content has `key` `mxc://s/a`, `shortcode` `:party:` and `com.beeper.reaction.shortcode` `:party:`

#### Scenario: Emoji reaction carries no shortcode
- **WHEN** the user reacts with 👍
- **THEN** the sent content has neither `shortcode` nor `com.beeper.reaction.shortcode`

## ADDED Requirements

### Requirement: Toggle reaction at point
RET or mouse-1 on a reaction bubble SHALL toggle the user's own reaction with that bubble's key on its message, as the Reactions toggle does. RET anywhere else keeps its usual binding.

#### Scenario: Join a custom reaction
- **WHEN** the cursor is on the bubble of `mxc://s/a` (shortcode `:party:`) that the user has not reacted with, and the user presses RET
- **THEN** an `m.reaction` with key `mxc://s/a` and shortcode `:party:` is sent for that message, and no compose buffer opens

#### Scenario: Leave a reaction
- **WHEN** the cursor is on the 👍 bubble that includes the user's own reaction, and the user presses RET
- **THEN** the user's 👍 reaction is redacted

#### Scenario: RET off a bubble
- **WHEN** the cursor is on message text, not on a reaction bubble, and the user presses RET
- **THEN** the compose buffer opens as before

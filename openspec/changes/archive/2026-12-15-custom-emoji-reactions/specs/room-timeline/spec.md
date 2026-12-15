## MODIFIED Requirements

### Requirement: Reaction line
After the body, a line SHALL show one bubble per reaction key, `<label>` or `<label> <n>` when n > 1, with no spaces between bubbles. The label is the key itself, except for keys that count as mxc URIs, whose label is described in Custom reaction label. Keys the user reacted with SHALL use the active bubble faces.

#### Scenario: Own reaction highlighted
- **WHEN** the user and one other person reacted 👍
- **THEN** the bubble reads `👍 2` in the active faces

#### Scenario: Custom reaction never shows its URL
- **WHEN** two people reacted with the key `mxc://matrix.org/rWyM` and shortcode `:fire_cat:`
- **THEN** the bubble reads `:fire_cat: 2` and no part of `mxc://matrix.org/rWyM` is in the buffer text

## ADDED Requirements

### Requirement: Custom reaction popup
For a reaction key that counts as an mxc URI, the hover popup's bold label (and the echo-area text without popup support) SHALL be the full shortcode with any leading and trailing `:` removed, then wrapped in `:`, or `Custom emoji` when there is no shortcode. The key SHALL NOT be shown. In GUI frames, an animated image in the popup SHALL play while the popup is shown and stop when it closes.

#### Scenario: Custom reaction title
- **WHEN** the cursor rests on a reaction with key `mxc://s/a` and shortcode `party`
- **THEN** the popup (or, in a terminal frame, the echo area) title is `:party:` and no part of `mxc://s/a` is shown

#### Scenario: Custom reaction without shortcode
- **WHEN** the cursor rests on a reaction with key `mxc://s/a` and no shortcode
- **THEN** the title is `Custom emoji`

#### Scenario: Animated image in the popup
- **WHEN** the cursor rests on a custom reaction whose image is an animated GIF, in a GUI frame
- **THEN** the popup image plays, and it stops playing once the cursor moves away and the popup closes

### Requirement: Custom reaction label
The label of a reaction key that counts as an mxc URI SHALL be its recorded shortcode with any leading and trailing `:` removed, then wrapped in `:`. A label longer than 24 characters SHALL be cut to 23 characters plus `…`, with the closing `:` lost. With no shortcode, the label SHALL be the `image` icon. The label text SHALL stay in the buffer when an image is drawn over it, so point, search and the reaction's text properties still work.

#### Scenario: Shortcode without colons
- **WHEN** the shortcode of `mxc://s/a` is `party`
- **THEN** the label is `:party:`

#### Scenario: Shortcode with colons
- **WHEN** the shortcode of `mxc://s/a` is `:party:`
- **THEN** the label is `:party:`

#### Scenario: Long shortcode
- **WHEN** the shortcode of `mxc://s/a` is `this_is_a_very_long_emote_name`
- **THEN** the label is the first 23 characters of `:this_is_a_very_long_emote_name:` followed by `…`

#### Scenario: No shortcode
- **WHEN** a reaction with key `mxc://s/a` has no recorded shortcode, with the default icons
- **THEN** the bubble shows the `image` icon, and with a count of 3 it reads `<image icon> 3`

#### Scenario: Search finds the label
- **WHEN** the bubble of `mxc://s/a` with shortcode `party` shows its image in a GUI frame and the user searches for `party`
- **THEN** the search stops on that bubble

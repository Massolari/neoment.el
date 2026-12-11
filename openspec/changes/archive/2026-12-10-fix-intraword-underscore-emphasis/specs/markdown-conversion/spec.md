# Spec Delta

## ADDED Requirements

### Requirement: Underscore emphasis only at word boundaries
When sending, a single `_` SHALL open emphasis only when it is at the start of the text or preceded by a character that is neither a letter, a digit nor `_`, and is followed by a character other than `_`. It SHALL close emphasis only when it is at the end of the text or followed by a character that is neither a letter, a digit nor `_`. An `_` inside a word SHALL be kept as is. `*` emphasis is not restricted this way.

#### Scenario: Underscores inside a word
- **WHEN** the input is `my_var_name here`
- **THEN** the output is `my_var_name here`

#### Scenario: Underscore emphasis at word boundaries
- **WHEN** the input is `an _italic_ word, (_this_).`
- **THEN** the output is `an <em>italic</em> word, (<em>this</em>).`

#### Scenario: Underscore word inside emphasis
- **WHEN** the input is `_my_var_`
- **THEN** the output is `<em>my_var</em>`

#### Scenario: Adjacent underscore emphasis
- **WHEN** the input is `_a_ _b_`
- **THEN** the output is `<em>a</em> <em>b</em>`

#### Scenario: Underscore after an underscore
- **WHEN** the input is `a__b_c_`
- **THEN** the output is `a__b_c_`

#### Scenario: Asterisk inside a word
- **WHEN** the input is `my*var*name`
- **THEN** the output is `my<em>var</em>name`

# Proposal

## Why

Issue #172: when sending, `neoment-markdown-to-html` turns underscores inside a word into emphasis, so `my_var_name here` goes out as `my<em>var</em>name here`. Identifiers, file names and snake_case words are common in chat and get mangled. CommonMark does not treat `_` inside a word as emphasis; only `_text_` at word boundaries is.

## What Changes

- A single `_` delimiter SHALL only open emphasis when it is not preceded by a letter, digit or `_`, and only close it when it is not followed by a letter, digit or `_`. `my_var_name` is sent unchanged; `_text_`, `(_text_)` and `_text_.` still become `<em>`.
- A closing candidate followed by a letter, digit or `_` is skipped, so `_my_var_` becomes `<em>my_var</em>` (today it becomes `<em>my</em>var_`).
- Side effect of the same fix: adjacent emphasis such as `_a_ _b_` becomes `<em>a</em> <em>b</em>` (today it produces nested, wrong tags: `<em>a<em> </em>b</em>`).
- `*` emphasis (allowed inside words by CommonMark too), `**`/`__` strong, mentions, links and code are unchanged.

## Capabilities

### New Capabilities

### Modified Capabilities
- `markdown-conversion`: adds a requirement that `_` emphasis only opens and closes at word boundaries.

## Impact

- `neoment-markdown.el`: the two `_` entries of `neoment-markdown--patterns`, applied by `neoment-markdown--apply-patterns` (also used for link text).
- `test/neoment-markdown-test.el`: new cases in `neoment-markdown-to-html-cases`; existing cases keep passing.
- No API, dependency or display (HTML -> markdown) change.

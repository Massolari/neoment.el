# Proposal

## Why

A fenced code block typed without a language is sent with the newlines that follow the opening fence and precede the closing fence still inside `<pre><code>` (issue #233): `` ```\nx\n``` `` becomes `<pre><code>\nx\n</code></pre>`, while `` ```r\nx\n``` `` becomes `<pre><code class="language-r">x</code></pre>`. Inside `<pre>` those newlines are content, so other clients show an empty line above and below the code. It also breaks editing: a received `<pre><code>x</code></pre>` is prefilled as `` ```\nx\n``` `` and re-sent with the extra newlines.

## What Changes

- A multi-line fence without a language SHALL be sent as `<pre><code>CONTENT</code></pre>`, with the newline after the opening fence and the newline before the closing fence dropped, exactly as a fence with a language already is.
- The same applies to a fence without a language typed inside a quote.
- A single-line fence (`` ```x``` ``) keeps its current output `<pre><code>x</code></pre>`.
- Editing a message holding `<pre><code>x</code></pre>` and sending it unchanged gives back `<pre><code>x</code></pre>` (round-trip).
- The existing spec scenarios and tests that encode the extra newlines are updated to the corrected output.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `markdown-conversion`: the "Code is preserved when sending" requirement now states that a fence without a language drops the newlines around its content, and its no-language scenarios change their expected output.

## Impact

- `neoment-markdown.el`: the fence conversion in `neoment-markdown-to-html` (and the matching entry of `neoment-markdown--patterns`).
- `test/neoment-markdown-test.el`: expected outputs of the no-language fence cases in the markdown -> HTML test, and a new no-language fence case in `neoment-markdown-editable-round-trip`.
- `openspec/specs/markdown-conversion/spec.md`: updated at archive time through the delta.
- Messages sent with a plain fence lose the leading and trailing empty line in other clients; no API or dependency change.

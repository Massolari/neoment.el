# Proposal

## Why

Issue #235: when sending, a fenced code block's language is recognized only if it is made of letters and digits. A common language such as `c++`, `objective-c` or `shell-session`, or a fence line with more than one word (```` ```py title ````), is not recognized. The fence goes through the no-language pass instead, and the language text ends up as the first line of the code: `(neoment-markdown-to-html "```c++\nx\n```")` gives `<pre><code>c++\nx\n</code></pre>` instead of `<pre><code class="language-c++">x</code></pre>`. Inside a quote it is worse: the quoted-fence pass doesn't match either, so the `> ` prefixes of the code lines are sent as part of the code (`<pre><code>c++\n&gt; x\n&gt; </code></pre>`).

## What Changes

- When sending, the language of a fenced block is the first word of the text after the opening ```` ``` ````, as in CommonMark: any run of characters other than whitespace and backticks. Spaces or tabs between the fence and the language are allowed when the fence starts a line; mid-line, the language must follow the backticks directly. Anything after the first word on that line is ignored, so it is not sent as code.
- The quoted-fence pass (a fence whose lines all start with `> `) accepts the same opening lines, so a quoted ```` ```c++ ```` block is code inside the blockquote, with its `> ` prefixes removed.
- The language is escaped before it goes in the `class` attribute (`&`, `<`, `>`, `"` and `'`), so a language with one of these characters cannot break the HTML.
- When displaying, the language read from `class="language-…"` has its entities decoded and stops at the first whitespace, so a sent `language-a&amp;b` shows as ```` ```a&b ```` and `class="language-py hljs"` shows as ```` ```py ````.
- An opening line whose text after the fence holds a backtick (```` ```a`b ````) is still not a language fence; it keeps its current handling.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `markdown-conversion`: new requirements on top of the existing code ones. They say which fence languages are recognized when sending, how the language is escaped in the `class` attribute, and how it is read back from that attribute for display.

## Impact

- `neoment-markdown.el`: the language regexp of the local `fences` function and of the quoted-fence pass in `neoment-markdown-to-html`; escaping of the language; the `<pre><code class="language-…">` pass of `neoment-markdown-from-html`.
- `test/neoment-markdown-test.el`: new cases for both directions.
- The room buffer's fence styling (`neoment-room--fence-regexp`) already accepts any language text and uses its first word, so it needs no change.

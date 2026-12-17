# Design

## Context

`neoment-markdown-to-html` sets fenced code aside in its local `fences` function, in two passes:

1. `` ```\([[:alnum:]]+\)\n\(ANY\)\n``` `` -> `<pre><code class="language-%1">%2</code></pre>`. The newlines around the content sit outside group 2, so they are dropped.
2. `` ```\(ANY\)``` `` -> `<pre><code>%1</code></pre>`. This is the only path for a fence with no language. Group 1 is everything between the backticks, so the newline after the opening fence and the one before the closing fence end up in the content.

The root cause is that pass 1 requires a language token (`[[:alnum:]]+`, one or more), so a multi-line fence without one falls through to pass 2, which was written for the single-line form `` ```x``` ``. Fences typed inside a quote are stripped of their `> ` prefixes and sent through the same `fences` function, so they show the same bug.

The HTML -> markdown direction already emits `\n```\nCONTENT\n```\n` for `<pre><code>CONTENT</code></pre>`; once sending drops the surrounding newlines, the edit round-trip closes with no change on that side.

## Goals / Non-Goals

**Goals:**
- A multi-line fence without a language gives `<pre><code>CONTENT</code></pre>`, also inside a quote.
- Single-line fences, fences with a language and inline code keep their output.

**Non-Goals:**
- Languages with non-alphanumeric characters (`c++`, `objective-c`): they still fall to pass 2. Tracked separately (see the report of this change).
- Unbalanced forms such as `` ```\nx``` `` (newline on one side only): unchanged.
- The ```` ``` ```` entries of `neoment-markdown--patterns`: they are only reached for link text, and code is already set aside before links are, so they are not on the path of this bug. Left as is.

## Decisions

**Strip the surrounding newlines in pass 2, rather than making the language optional in pass 1.**
In pass 2's replacement, when the captured content starts with a newline and ends with a newline (`\`\n\(ANY\)\n\'`, at least two characters), use the inner part; otherwise use it as is. Content is escaped after stripping, as today.

Alternative considered: change pass 1 to `` ```\([[:alnum:]]*\)\n\(ANY\)\n``` `` and omit the `class` when the language is empty. Rejected because pass 1 runs over the whole text before the single-line pass: in `` ```a```\n```\nx\n``` `` the closing backticks of the single-line fence would be taken as the opening of a no-language block, pairing the wrong fences. Keeping pass order and changing only pass 2's output avoids that.

**Both newlines must be present.** Mirrors pass 1, which also requires a newline on both sides, and keeps `` ```\n``` `` (content `\n`) unchanged.

## Risks / Trade-offs

- [Messages that relied on the leading/trailing empty line] -> That line was never intended; other Matrix clients (Element) do not add it for the same markdown.
- [Content that genuinely starts and ends with an empty line, `` ```\n\nx\n\n``` ``] -> Gives `<pre><code>\nx\n</code></pre>`, the same rule pass 1 applies to a fence with a language.

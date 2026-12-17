# Design

## Context

`neoment-markdown-to-html` sets code aside before any other formatting. Its local `fences` function runs two passes in order:

1. A fence with a language: ```` ```\([[:alnum:]]+\)\n\(…\)\n``` ````. The code is escaped, and the language goes into `class="language-%s"` without escaping.
2. Any other fence: ```` ```\(…\)``` ````. The newlines around the content are stripped.

Before that, a quoted-fence pass (`^[ \t]*>[ \t]+```[[:alnum:]]*\n…`) finds fences whose lines all start with `>`, removes the prefixes and runs `fences` on the result. Because both passes accept only alphanumeric languages, ```` ```c++ ```` goes through pass 2, and a quoted one is not even seen as a quoted fence.

On the receiving side, `neoment-markdown-from-html` reads `<pre><code class=["']language-\([^"']+\)["']>`. That already accepts `c++`. But it does not decode entities in the language, and it keeps anything after a space in the class (`py hljs`). The room buffer's fence styling (`neoment-room--fence-regexp`, `^```[ \t]*\([^`\n]*?\)[ \t]*$`) already accepts any language and uses its first word (`split-string`), so it needs no change.

`neoment-markdown--patterns` also has an alnum fence entry. It cannot be reached, because both callers of `neoment-markdown--apply-patterns` run after `fences` has turned every complete fence into a placeholder. It is left alone (see Non-Goals).

## Goals / Non-Goals

**Goals:**
- Recognize the language as the first word of the fence's info string (CommonMark rules for backtick fences), both at top level and inside a quote.
- Make the `class` attribute safe for any language.
- Make sent languages show and round-trip through edit unchanged.

**Non-Goals:**
- Tilde (`~~~`) fences, fences with more than three backticks, and indented fences. None of these is supported today.
- The unreachable fence entries in `neoment-markdown--patterns`.
- Fences whose opening line holds only spaces after the backticks (```` ```  \nx ````): these stay on the no-language pass, as now.

## Decisions

**Language regexp.** The opening line becomes ```` ```[ \t]*\([^`[:space:]]+\)[^`\n]*\n ````: optional blanks, the language as group 1, then the rest of the line without backticks. The group numbers of the code (group 2) stay the same, so the replacement function only changes in how it escapes. Alternatives considered:
- Keep the whole info string as the language: this sends `class="language-py title"`, which clients read as two classes. CommonMark uses the first word.
- Allow a backtick in the rest of the line: CommonMark says such a line is not a backtick fence opener. Excluding it also keeps single-line fences (```` ```x``` ````) on pass 2.

The quoted-fence opener becomes `^[ \t]*>[ \t]+```[^`\n]*\n`. It only has to find the block. `fences` then decides the language with the regexp above, so the two cannot disagree.

**One shared constant.** The opener regexp is defined once (for example `neoment-markdown--fence-open-regexp`) and used by `fences`. The quoted-fence pass keeps its looser opener, because it only marks the extent of the block.

**Attribute escaping.** A new helper escapes `&`, `<`, `>` (through `neoment-markdown--escape`), plus `"` as `&quot;` and `'` as `&#39;`. Escaping `'` too means the receiving regexp, which stops at either quote character, always reads the whole language. `neoment-markdown--decode-entities` already decodes both entities.

**Receiving side.** The language group becomes `\([^"'[:space:]]+\)[^"']*`, so it stops at the first whitespace, and the language is passed through `neoment-markdown--decode-entities` before it goes on the fence line. The inline `<code class="language-…">` pass is not changed (see Risks).

## Risks / Trade-offs

- [A message whose first code line was meant to be content right after ```` ``` ```` on the same line (for example ```` ```echo hi\n…``` ````) now treats `echo` as the language and drops `hi`] → This is CommonMark behavior and what other Matrix clients do. Before, it only "worked" by accident for multi-word lines, and single-word alphanumeric lines were already treated as a language.
- [Leading blanks before the language (```` ``` py ````) change from code text to a language] → Intended. It matches CommonMark and the room buffer's styling, which already shows `py` as the language.
- [Languages with characters that clients do not expect, for example `a"b`] → Escaped, so the HTML stays valid. How a client then highlights the block is up to the client.

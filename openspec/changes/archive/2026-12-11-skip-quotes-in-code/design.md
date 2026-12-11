# Design

## Context

`neoment-markdown-to-html` already protects code with placeholders: three `neoment-markdown--gsub` calls replace fenced blocks (with and without a language) and inline code by `{{CODEBLOCKn}}` / `{{INLINECODEn}}` placeholders held in `preserved`, which are put back at the end, after every other step. The bug is only the order: `neoment-markdown--quotes-and-spoilers` runs first, on the raw text. It converts quote and spoiler lines and also HTML-escapes every line, which is currently the only place code contents get escaped.

## Goals / Non-Goals

**Goals:**
- Reuse the existing placeholder mechanism; no new helper or placeholder kind.

**Non-Goals:**
- CommonMark-style nesting of fenced blocks inside quotes.
- Other conversion bugs.

## Decisions

- **Set code aside before quotes and spoilers.** Start `html` as MARKDOWN instead of `(neoment-markdown--quotes-and-spoilers markdown)`, run the three existing code `gsub` calls, then `(setq html (neoment-markdown--quotes-and-spoilers html))`, then continue with links, mentions and patterns as today. Placeholders hold only `{`, `}`, letters and digits, so the quote/spoiler regexps and escaping leave them intact, and a quote or spoiler line holding inline code still converts around the placeholder.
- **Escape code contents where they are set aside.** Since `neoment-markdown--quotes-and-spoilers` no longer sees code, wrap the content group in `neoment-markdown--escape` inside each of the three `preserve` lambdas. The language name is `[[:alnum:]]+` and needs no escaping. Output for code without quote/spoiler syntax is unchanged.
- **Set quoted fences aside first.** Without this, the plain fence regexps would match a fence typed inside a quote on the raw text and keep its `> ` prefixes as code. Before the plain fences, a line-anchored regexp matches a fence whose opening line, closing line and every line between start with `>` and a space (or are a bare `>`). Its `> ` prefixes are stripped (one space only, so code indentation is kept), the stripped text goes through the same two fence `gsub` calls (a local `fences` function, so the formats are not duplicated), and the result is put back as `> {{CODEBLOCKn}}`. The quote step then puts the placeholder inside the blockquote. The content is escaped once, by the `preserve` lambda, and never seen by the quote step, so it is not escaped twice and spoiler or backtick syntax inside it stays literal. A fence that is not quoted, even one holding `> x <- 1` lines, does not match this regexp.
- Alternative rejected: let the first pass skip quoted fences and run the fence steps again after the quote step. The quote step would have escaped the content and stripped all leading spaces, and the inline-code pass would pair the fence's backticks first.
- Alternative rejected: teach `neoment-markdown--quotes-and-spoilers` to track fence state and skip backtick spans. It duplicates the code regexps and adds a second notion of "inside code".

## Risks / Trade-offs

- [A fence inside a quote with an unquoted line in between (for example a blank line without `>`) is not a quoted fence, so the plain fence regexp matches it and keeps the `> ` prefixes as code] → Accepted: the quote is broken by that line anyway.
- [Inline code spanning two quote lines (`` > `a `` / `` > b` ``) is set aside before the quote prefixes are stripped, so the code keeps `&gt; b`] → Accepted as a minor trade-off; the previous output in that case was already broken (raw `</blockquote>` inside `<code>`).

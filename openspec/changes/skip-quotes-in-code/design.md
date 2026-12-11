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
- Alternative rejected: teach `neoment-markdown--quotes-and-spoilers` to track fence state and skip backtick spans. It duplicates the code regexps and adds a second notion of "inside code".

## Risks / Trade-offs

- [A fenced block typed inside a quote (`> ```py` / `> x` / `> ```` ``) is now matched by the plain fence regexp on the raw text, so it becomes one code block containing the `> ` prefixes instead of a code block inside a blockquote] → Accepted: the edit round trip (`neoment-markdown-from-html` with EDITABLE) never writes quoted fences (it puts the fence after the quote lines), and typing one is rare in chat. Recorded in the proposal.
- [An unmatched backtick now pairs before quote prefixes are stripped, so pairing across a quote line can differ] → The previous output in that case was already broken (raw `</blockquote>` inside `<code>`); no worse.

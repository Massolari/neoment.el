# Proposal

## Why

When sending, `neoment-markdown-to-html` converts quote and spoiler syntax before it sets code aside, so that syntax is converted inside code (issue #181). A fenced block with an R or Node prompt line such as `> x <- 1` is sent with a `<blockquote>` inside `<pre><code>`, and the `> ` is lost. `` `>!x<!` `` is sent as a spoiler inside `<code>`.

## What Changes

- Text inside inline code and fenced blocks is sent exactly as typed (HTML-escaped only). `> ` lines and `>!…<!` / `>! ` spoiler syntax inside code are no longer converted.
- Quote and spoiler syntax outside code works as before, including when a quote or spoiler line holds inline code.
- A fenced block written inside a quote, with every line prefixed by `> ` (`> ```py` … `> ```` ``), is still sent as code inside the blockquote, and its contents are also sent as typed.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `markdown-conversion`: the "Code is preserved when sending" requirement now states that quote and spoiler syntax is not converted inside code.

## Impact

- `neoment-markdown.el`: `neoment-markdown-to-html` sets code aside before calling `neoment-markdown--quotes-and-spoilers`, and escapes the code contents itself. Quoted fences are set aside first, without their `> ` prefixes, and left as a quote line holding their placeholder.
- `test/neoment-markdown-test.el`: new cases.

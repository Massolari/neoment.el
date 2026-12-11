# Design

## Context

`neoment-markdown-to-html` (in `neoment-markdown.el`) works in this order:

1. Escape the text and convert quote and spoiler lines.
2. Set code blocks and inline code aside as `{{CODEBLOCK…}}` / `{{INLINECODE…}}` placeholders, then links and mentions.
3. Apply the inline and line patterns.
4. `(string-replace "\n" "<br />" html)`: real newlines become `<br />`. Code is still behind placeholders, so code keeps its newlines.
5. Put the code back, join adjacent `<li>`s and wrap them in `<ul>`.
6. `(string-replace "\\n" "<br />" html)`: the two characters `\` `n` become `<br />`. This is the bug: it runs after step 5, so it also changes code.
7. Put the mentions back.

**Where step 6 came from.** `git blame` shows the line has been there since the first converter commit (`1a4ffc5`, "Add room timeline buffer and markdown converters"), the port of the original Neoment converter (the tests still cite `tests/markdown_spec.lua`). Commit `5b27af6` only turned it from the return value into a `setq` so mentions could be put back after it. No commit message, comment or test explains it, and no test checks a literal `\n`. It looks like a ported line, maybe written for a newline that step 4 already handles.

**Does anything produce a literal `\n` on purpose?** No:

- Steps 1 to 5 never write a backslash.
- The only place that writes a literal `\n` is `neoment-markdown--spoiler` in the HTML → markdown direction, for the *display* form `[Spoiler](<…>)` shown in the room buffer. It is not sent.
- The compose buffer's edit prefill (`neoment-markdown-from-html` with EDITABLE) writes a spoiler as `>!TEXT<!` with its newlines folded into spaces, so it holds no `\n` either.
- The only callers, in `neoment-compose.el`, pass the user's text unchanged. `neoment-compose--html-with-mentions` converts the text being sent. `neoment-compose--edit-text` (via `neoment-compose--html-with-mentions`, ~:526) and `neoment-compose--unnamed-mentions` (~:592) re-run the converter on a sent message's stored plain body to compare the result against its stored HTML.

## Goals / Non-Goals

**Goals:**
- A literal backslash followed by `n` is sent as typed, in text, inline code and fenced code.
- Real newlines outside code keep becoming `<br />`, as today.

**Non-Goals:**
- Markdown backslash escapes (`\*`, `\_`, …). The converter does not support them and this change does not add them.
- Other quirks of the converter, such as `<br />` between `<li>`s or quote and spoiler syntax being converted inside code.

## Decisions

**Remove step 6 instead of limiting it to text outside code.** Moving the replacement before the code is restored would fix code but still break `C:\new` in plain text, which the issue says must be kept as typed. Since step 4 already converts every real newline outside code, step 6 has no remaining job, so deleting it is the whole fix.

**Keep step 4 where it is.** It already runs while code is behind placeholders, which is what keeps newlines inside `<pre><code>` and is the behaviour the spec asks for.

## Risks / Trade-offs

- [Someone relied on typing `\n` to get a line break] → Unlikely: the compose buffer takes real newlines, and the behaviour was never documented or tested. The new behaviour matches other Matrix clients.
- [Messages sent before the fix whose body has a literal `\n`] → Their stored HTML has `<br />` there, so re-converting the body no longer matches it. Edit prefill then falls back to `neoment-markdown-from-html` and shows a line break where the `\n` was, which is what other clients displayed for that message. Such messages are rare, so no compatibility shim is worth adding.

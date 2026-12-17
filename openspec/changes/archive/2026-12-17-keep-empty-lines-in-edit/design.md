# Design

## Context

See proposal.md for the problem. The current state:

- `neoment-compose-open` inserts `(string-join (split-string TEXT "\n" t) "\n")`, where TEXT is `neoment-compose--edit-text`. The OMIT-NULLS argument drops every empty line, and as a side effect it also dropped the newlines that `neoment-markdown-from-html` leaves at the edges of code blocks (`"\n```r\nx\n```\n"`) and lists (`"\n- a"`).
- `neoment-compose-send-and-close` splits the buffer without OMIT-NULLS, and `neoment-markdown-to-html` turns each `\n` into `<br />`. So `A\n\nB` is sent as `A<br /><br />B`, and the empty lines survive sending.
- `neoment-markdown-from-html` replaces each `<p>X</p>\n?` with `X\n`, then drops one newline at each edge. `<p>A</p><p>B</p>` gives `A\nB`.
- `neoment-markdown-from-html` has two callers: the edit text (with EDITABLE) and the timeline body (`neoment-room--body-text`).

## Goals / Non-Goals

**Goals:**
- Opening an edit and sending it unchanged gives the same text, empty lines included, for messages written in neoment.
- An edit of a multi-paragraph message from another client keeps the gap between the paragraphs, and a second edit of the result is stable.

**Non-Goals:**
- Paragraph gaps inside blockquotes. The blockquote conversion still splits its content with OMIT-NULLS, so `<blockquote><p>a</p><p>b</p></blockquote>` stays `> a\n> b`. Keeping them would need `>`-only lines, which `neoment-markdown-to-html` does not read as a quote line today.
- Converting `<p>` tags with attributes (`<p dir="auto">`) as paragraphs. They are not converted today, and this change does not convert them; only their `</p>`, when a plain `<p>` follows it, gets the empty line (see below).
- Other round-trip differences of the converter, such as the newlines a plain ```` ``` ```` fence puts inside `<pre><code>`.

## Decisions

### Trim only the edge newlines of the prefill

The prefill becomes `(string-trim TEXT "\n+" "\n+")`: every interior line is kept, and only newlines at the start and end are dropped. Spaces and tabs at the edges are kept, since they may be part of the first or last line (an indented code line, for example).

Alternatives:
- Keep the text exactly as is. A code block or list at the start or end of a formatted message would then open with an empty line before or after it, and sending it unchanged would add a `<br />` there.
- Trim in `neoment-markdown-from-html` instead. The timeline relies on the edge newlines of code blocks to put them on their own lines, and plain `content` can also have edge newlines, so trimming at the prefill covers both cases in one place.

### Separate consecutive paragraphs with an empty line

Before the `<p>` rule, `</p>[ \t\n]*<p>` is replaced with `</p>\n\n<p>`. The existing rule then turns `<p>A</p>\n\n<p>B</p>` into `A\n` + `\nB\n`, that is `A\n\nB`, and the edge trimming removes the final newline. A paragraph that is not directly followed by another one is unchanged, so `<p>Intro</p><ul>…` and `<p>x</p>Text after` keep their current output and their tests.

The rule matches any `</p>`, so the end of a `<p dir="auto">` paragraph followed by a plain `<p>` gets the empty line too. The forwarded notice is the exception: `<p data-mx-forwarded-notice>…</p>` and the whitespace after it are converted to `_↪️ Forwarded:_\n\n` before the paragraph rules run, so its `</p>` is gone by then and `<p data-mx-forwarded-notice>Forwarded</p><p>Text</p>` still gives `_↪️ Forwarded:_\n\nText`, not extra empty lines.

Why an empty line and not a single newline: `neoment-markdown-to-html` sends a single newline as `<br />` and an empty line as `<br /><br />`. Other clients render `<p>A</p><p>B</p>` with a gap between the paragraphs. With a single newline, sending the edit unchanged would send `A<br />B`, which removes the gap: an edit the user did not make. With an empty line it sends `A<br /><br />B`, which keeps it.

Round-trip stability: after that edit the message has body `A\n\nB` and `formatted_body` `A<br /><br />B`, which is what neoment sends for that body. The next edit therefore uses the plain body (see "Edit text"), `A\n\nB`, and every later edit sends the same content again. The first edit of a `<p>` message does change its HTML from paragraphs to line breaks, which is the same for any edit made from markdown.

Alternatives:
- Do it only for EDITABLE. The timeline would then show the paragraphs of other clients run together, unlike those clients, and the two outputs would differ for no reason. One rule for both keeps the spec simple.
- End every paragraph with `\n\n`. That would add a third newline before a list or code block that already starts with one (`<p>Intro</p><pre>…` would give `Intro\n\n\n```…`), and change the output for paragraphs next to plain text.

## Risks / Trade-offs

- [The timeline shows one more line for each multi-paragraph message from other clients] → This matches how those clients render paragraphs. Messages without consecutive paragraphs are not affected.
- [Leading or trailing empty lines of a plain body are dropped on edit, as they were before] → Matrix clients do not show them, and keeping them would bring back the edge newlines of code blocks and lists.
- [Existing tests encode the old behavior] → They are updated in the same change (see tasks.md).

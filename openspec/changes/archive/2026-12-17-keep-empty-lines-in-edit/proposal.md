# Proposal

## Why

Editing a message drops its empty lines (issue #230). `neoment-compose-open` splits the edit text with `split-string`'s OMIT-NULLS set, so `Hello!\n\nHow are you?` opens as `Hello!\nHow are you?`. Sending the edit then changes the message even when the user did not touch those lines. Empty lines inside code blocks are lost the same way. Formatted messages from other clients lose their blank lines too: `neoment-markdown-from-html` joins `<p>` paragraphs with a single newline, so `<p>Hello!</p><p>How are you?</p>` becomes `Hello!\nHow are you?`, and sending that unchanged turns two paragraphs into one paragraph with a line break.

## What Changes

- The edit prefill keeps every line of the edit text, empty lines included, and drops only the newlines at the very start and end. `neoment-markdown-from-html` output can start or end with a newline (code blocks and lists do), and those edge newlines are not part of the message.
- The HTML to markdown conversion separates two consecutive paragraphs with an empty line: `<p>A</p><p>B</p>` becomes `A\n\nB`, not `A\nB`. Sending that unchanged gives `A<br /><br />B`, which keeps the gap between the paragraphs, and the next edit then uses the plain body, so repeated edits are stable. Only a paragraph that is directly followed by another one changes. A paragraph next to plain text, a list or a code block still ends with a single newline.
- The paragraph change also applies to the timeline, which uses the same conversion. Paragraphs from other clients show with an empty line between them, as those clients show them.
- Update the spec scenarios and tests that assume the old behavior: `neoment-compose-edit-prefill-and-cancel`, `neoment-markdown-editable-round-trip`, and the paragraph cases of the HTML to markdown tests.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: "Initial content" prefills the whole edit text, empty lines included, with only the edge newlines removed instead of only its non-empty lines.
- `markdown-conversion`: adds "Paragraph separation in HTML to markdown": consecutive paragraphs are separated by an empty line.

## Impact

- `neoment-compose.el`: `neoment-compose-open` (the prefill).
- `neoment-markdown.el`: `neoment-markdown-from-html` (paragraph handling). Its callers are the edit text (`neoment-compose--edit-text`) and the timeline body (`neoment-room--body-text`).
- `test/neoment-compose-test.el`, `test/neoment-markdown-test.el`.
- `openspec/specs/message-compose/spec.md`, `openspec/specs/markdown-conversion/spec.md`.
- No API, dependency or configuration changes.

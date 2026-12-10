# Proposal

## Why

Issue #173: when sending, every list with more than one item comes out as `<ul><li>one</li><br /><li>two</li></ul>`. A `<br>` directly inside `<ul>` is invalid HTML, and other clients may show extra space between items. Related problem in the same code: two lists separated by text become one `<ul>` that also holds the text between them (`- a\n\ntext\n\n- b` gives `<ul><li>a</li><br /><br />text<br /><br /><li>b</li></ul>`).

## What Changes

- Newlines between list items are no longer turned into `<br />`: `- one\n- two` gives `<ul><li>one</li><li>two</li></ul>`. This also covers `* ` bullets, indented (nested) items and blank lines between items.
- Each run of list items gets its own `<ul>`. Text between two lists stays outside both lists.
- Line breaks between a list and the text before or after it stay as they are (`intro<br /><ul>…</ul><br />after`). The display converter needs the break after `</ul>` to keep the next line separate.
- The existing tests that expect `<br />` between `<li>` items are updated, and regression tests are added.

Out of scope: ordered lists (`1. `), which are still sent as plain text; real nested lists (indented items stay flat items of the same list); and changing how headings or other block elements handle line breaks.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `markdown-conversion`: adds a "List grouping when sending" requirement. List items are grouped into `<ul>` lists with no line breaks between items, separate lists stay separate, and the breaks at list boundaries stay as they are.

## Impact

- `neoment-markdown.el`: `neoment-markdown-to-html`, the list grouping steps only.
- `test/neoment-markdown-test.el`: update the two list cases and add regression cases.
- Sent `formatted_body` for messages with lists. The display side (`neoment-markdown-from-html`) already handles `<ul><li>a</li><li>b</li></ul>`.

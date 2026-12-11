# Design

## Context

`neoment-markdown-to-html` (in `neoment-markdown.el`) runs its steps in this order:

1. Escape the text and convert quotes and spoilers.
2. Replace code with placeholders, then links, then mentions.
3. Apply `neoment-markdown--patterns`. Each line starting with `- ` or `* ` (after optional indentation) becomes `<li>…</li>` on its own line.
4. Put the links back.
5. `(string-replace "\n" "<br />" html)`.
6. Put the code back.
7. Join items: `\(<li>ANY</li>\)[[:space:]]*\(<li>\)` → `%1%2`.
8. Wrap: `\(<li>\(?:.\|\n\)*</li>\)` → `<ul>%1</ul>`.
9. Replace the literal `\n` with `<br />` and put the mentions back.

Root cause: step 5 turns the newline between two items into `<br />` before step 7 runs. Step 7 only skips whitespace, so it never matches `</li><br /><li>` and does nothing. Step 8 is greedy and runs from the first `<li>` to the last `</li>` in the message, so two lists and the text between them end up in a single `<ul>`.

What the code does now (checked in batch Emacs):

| Input | Output now |
|---|---|
| `- one\n- two` | `<ul><li>one</li><br /><li>two</li></ul>` |
| `- a\n\n- b` | `<ul><li>a</li><br /><br /><li>b</li></ul>` |
| `- one\n  - nested\n- two` | `<ul><li>one</li><br /><li>nested</li><br /><li>two</li></ul>` |
| `intro\n- one\n- two\nafter` | `intro<br /><ul><li>one</li><br /><li>two</li></ul><br />after` |
| `- a\n- b\n\ntext\n\n- c\n- d` | `<ul><li>a</li><br /><li>b</li><br /><br />text<br /><br /><li>c</li><br /><li>d</li></ul>` |
| `1. one\n2. two` | `1. one<br />2. two` (there is no ordered list support) |

Constraint: the display converter `neoment-markdown-from-html` turns `<ul><li>a</li></ul>after` into `\n- aafter`, but turns `<ul><li>a</li></ul><br />after` into `\n- a\nafter`. The `<br />` after a list therefore has to stay.

## Goals / Non-Goals

**Goals:**
- No `<br />` between `<li>` items. One `<ul>` per run of items.
- Output stays the same for messages without lists, and for the text around a list.

**Non-Goals:**
- Ordered lists, real nested `<ul>`, and loose or tight list semantics.
- Changing line breaks around headings or other block elements.
- Fixing the display side (`neoment-markdown-from-html`).

## Decisions

**Group list items before newlines become `<br />`.** Replace steps 7 and 8 with one grouping step placed between step 3 and step 4, while links are still placeholders. At that point each item is still a whole line of the form `<li>…</li>`, and code, links and mentions are still placeholders, so their text cannot look like an item or split a run. The step finds each maximal run of lines that match `^<li>.*</li>$` and that are separated only by newlines, including blank and whitespace-only lines. It joins the items of the run with nothing between them and wraps the run in `<ul>…</ul>`. The newlines before and after the run are left alone, so step 5 still turns them into `<br />`.
- A regexp like `^\(?:<li>.*</li>\(?:\n[ \t]*\)*\n\)*<li>.*</li>$`, passed to `neoment-markdown--gsub`, whose function removes the newlines (and the whitespace after them) from the match and wraps it, is enough. Use `.*` (no newline) so a match never goes past the end of a line. Steps 7 and 8 are removed.
- Alternative considered: keep the order and make step 7 also skip `<br />`. Rejected because step 8 would still be greedy and merge separate lists. It would also have to tell a `<br />` from a newline apart from a `<br />` that a user wrote.
- Alternative considered: split the text into lines and build the output in a loop. That works too, but the gsub regexp is smaller and matches how the rest of the file is written.

**Blank lines between items stay inside one list.** `- a\n\n- b` gives one `<ul>` with no breaks. This matches CommonMark, where a blank line between items still makes one (loose) list, and it avoids two `<ul>` blocks one after the other.

**Keep the break at list boundaries.** `intro<br /><ul>` and `</ul><br />after` stay as they are. Removing the break after `</ul>` would make our own sent messages show as `- aafter` in neoment, because of the display constraint above. Removing only the break before the list would make the two ends behave differently, and the issue does not ask for it.

**Mentions are still put back last.** The grouping step runs before the mentions are put back, so HTML returned by `mention-function` is never matched as a list item. The existing test `- @bob:s` with a function that returns `<li>a</li>` → `<ul><li><li>a</li></li></ul>` still passes.

## Risks / Trade-offs

- [The grouping regexp could match a line the user wrote as `<li>x</li>`] → It cannot, because user text has already been escaped to `&lt;li&gt;` by step 1.
- [A link's text that holds item lines, like `[x\n- y](u)`] → The link's text gets the patterns on its own, so its item lines become `<li>`. Grouping the whole message after the links were put back would find those `<li>` inside `<a>` and leave some outside any `<ul>`, or break nesting (`- [a\n- b](u)\n- c`). So the grouping runs while links are placeholders, and each link's processed text is grouped on its own too: `[x\n- y](u)` → `<a href="u">x<br /><ul><li>y</li></ul></a>`. No `<li>` is ever outside a `<ul>`.
- [Indented items are still flattened] → This is the same as today, minus the `<br />`. Real nesting is a separate feature.

## Implementation Notes

- **Item patterns match only spaces and tabs.** The list item lines in `neoment-markdown--patterns` used `[[:space:]]`, which depends on the buffer's syntax table. In `text-mode` (and so `neoment-compose-mode`), newline counts as whitespace, so the item pattern swallowed a blank line before an item. Both item patterns now use `[ \t]`. Without this, the "two lists separated by text" scenario loses one `<br />` in compose buffers.
- **Heading patterns match only spaces and tabs too.** For the same reason, the heading patterns used `[[:space:]]` and, in `text-mode`, `x\n\n# h` gave `x<br /><h1>h</h1>`. They now use `[ \t]`, giving `x<br /><br /><h1>h</h1>`.
- **Grouping regexp.** In Emacs regexps a `^` after `\)*` is literal, so the step uses `^\(?:<li>.*</li>\(?:\n[ \t]*\)*\n\)*<li>.*</li>$`. The `\n[ \t]*` part lets whitespace-only lines between items count as blank lines.
- **Grouping helper.** The step lives in `neoment-markdown--group-items`. It runs on the message while links are placeholders, then on each link's processed text, before the links are put back.

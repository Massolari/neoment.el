# Tasks

## 1. Regression tests (written first, expected to fail)

- [x] 1.1 In `test/neoment-markdown-test.el`, change the expected output of the `- Item 1\n- Item 2\n- Item 3` and `* Item 1\n* Item 2\n* Item 3` cases in `neoment-markdown-to-html-cases` to `<ul><li>Item 1</li><li>Item 2</li><li>Item 3</li></ul>`. Verify with `make test` that they fail before the fix.
- [x] 1.2 Add a test `neoment-markdown-to-html-lists` that covers every scenario added to the `markdown-conversion` delta spec: two items, blank line between items, indented item, list between text, two lists separated by text, and ordered list lines staying text. Also check that a single item `- one` still gives `<ul><li>one</li></ul>`, that `- \`a\`\n- b` gives `<ul><li><code>a</code></li><li>b</li></ul>`, and that the output has no `</li><br />` anywhere. Verify with `make test` that the new cases fail before the fix and that the ordered list and single item cases pass.

## 2. Fix list grouping in `neoment-markdown-to-html`

- [x] 2.1 In `neoment-markdown.el`, add a grouping step after the links are put back and before `(string-replace "\n" "<br />" html)`. Use `neoment-markdown--gsub` with a regexp that matches a maximal run of whole `<li>…</li>` lines separated only by newlines. The function removes the newlines in the match and wraps it in `<ul>…</ul>` (see design.md). Verify that the tests from 1.1 and 1.2 pass.
- [x] 2.2 Remove the old join step (`\(<li>ANY</li>\)[[:space:]]*\(<li>\)`) and the greedy `<ul>` wrap step that run after the code is put back. Verify with `make test` that the whole suite passes, including `neoment-markdown-to-html-mention-result-kept` (`<ul><li><li>a</li></li></ul>`).
- [x] 2.3 Run `make compile lint` and verify that there are no warnings.

## 3. Integration check

- [x] 3.1 Check the round trip in batch Emacs. `neoment-markdown-from-html` of `(neoment-markdown-to-html "intro\n- one\n- two\nafter")` should give `intro\n\n- one\n- two\nafter`. The blank line before the list comes from the display converter, which already does this today. `after` must be on its own line, with no `- twoafter`. Verify by running the expression with `emacs -Q --batch -L . -l neoment-markdown.el --eval …`.

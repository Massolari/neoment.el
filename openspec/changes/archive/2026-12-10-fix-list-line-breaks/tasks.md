# Tasks

## 1. Regression tests (written first, expected to fail)

- [x] 1.1 In `test/neoment-markdown-test.el`, change the expected output of the `- Item 1\n- Item 2\n- Item 3` and `* Item 1\n* Item 2\n* Item 3` cases in `neoment-markdown-to-html-cases` to `<ul><li>Item 1</li><li>Item 2</li><li>Item 3</li></ul>`. Verify with `make test` that they fail before the fix.
- [x] 1.2 Add a test `neoment-markdown-to-html-lists` that covers every scenario added to the `markdown-conversion` delta spec: two items, blank line between items, indented item, list between text, two lists separated by text, and ordered list lines staying text. Also check that a single item `- one` still gives `<ul><li>one</li></ul>`, that `- \`a\`\n- b` gives `<ul><li><code>a</code></li><li>b</li></ul>`, and that the output has no `</li><br />` anywhere. Verify with `make test` that the new cases fail before the fix and that the ordered list and single item cases pass.

## 2. Fix list grouping in `neoment-markdown-to-html`

- [x] 2.1 In `neoment-markdown.el`, add a grouping step after the links are put back and before `(string-replace "\n" "<br />" html)`. Use `neoment-markdown--gsub` with a regexp that matches a maximal run of whole `<li>…</li>` lines separated only by newlines. The function removes the newlines in the match and wraps it in `<ul>…</ul>` (see design.md). Verify that the tests from 1.1 and 1.2 pass.
- [x] 2.2 Remove the old join step (`\(<li>ANY</li>\)[[:space:]]*\(<li>\)`) and the greedy `<ul>` wrap step that run after the code is put back. Verify with `make test` that the whole suite passes, including `neoment-markdown-to-html-mention-result-kept` (`<ul><li><li>a</li></li></ul>`).
- [x] 2.3 Run `make compile lint` and verify that there are no warnings.

## 3. Review fixes

- [x] 3.1 Move the grouping step before the links are put back, into `neoment-markdown--group-items`, and also group each link's processed text, so `[x\n- y](u)` and `- [a\n- b](u)\n- c` give well-formed HTML with no `<li>` outside a `<ul>`. Add tests that check the output and its nesting.
- [x] 3.2 Let whitespace-only lines between items count as blank lines (`\(?:\n[ \t]*\)*\n` between items). Add tests for `- a\n  \n- b` and `- a\n\t\n- b`.
- [x] 3.3 Change the heading patterns from `[[:space:]]` to `[ \t]`. Add a `text-mode` test that `x\n\n# h` gives `x<br /><br /><h1>h</h1>`.
- [x] 3.4 Add tests: in `text-mode`, `- a\n\n- b` gives `<ul><li>a</li><li>b</li></ul>`; `- a\n- b\n` gives `<ul><li>a</li><li>b</li></ul><br />`.
- [x] 3.5 Run `make test` and `make compile lint` and verify that they pass.

## 4. Integration check

- [x] 4.1 Check the round trip in batch Emacs. `neoment-markdown-from-html` of `(neoment-markdown-to-html "intro\n- one\n- two\nafter")` should give `intro\n\n- one\n- two\nafter`. The blank line before the list comes from the display converter, which already does this today. `after` must be on its own line, with no `- twoafter`. Verify by running the expression with `emacs -Q --batch -L . -l neoment-markdown.el --eval …`.

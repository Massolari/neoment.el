# Tasks

## 1. Keep empty lines in the edit prefill

- [x] 1.1 In `neoment-compose-open` (`neoment-compose.el`), replace the `split-string`/`string-join` with OMIT-NULLS by `(string-trim TEXT "\n+" "\n+")`, and update the docstring to say the edit text is inserted with only its edge newlines removed. Verify with `make compile`.
- [x] 1.2 In `test/neoment-compose-test.el`, change `neoment-compose-edit-prefill-and-cancel` to expect `"hello\n\nworld"` for content `"hello\n\nworld"`, and add cases (in `neoment-compose-edit-prefill-formatted` or a new test using `neoment-compose-test-edit-prefill`) for the new "Initial content" scenarios: an empty line inside a code block in the plain content, and `<pre><code class="language-r">x</code></pre>` prefilling ```` ```r\nx\n``` ```` with no edge newlines. Verify with `make test`.
- [x] 1.3 In `test/neoment-markdown-test.el`, change `neoment-markdown-editable-round-trip` to trim only the edge newlines (`string-trim ... "\n+" "\n+"`) instead of dropping empty lines, update its comment, and add an HTML case with an empty line inside a code block (such as `<pre><code class="language-r">a\n\nb</code></pre>`). Verify with `make test`.

## 2. Separate consecutive paragraphs with an empty line

- [x] 2.1 In `neoment-markdown-from-html` (`neoment-markdown.el`), before the `<p>` rule, replace `</p>[ \t\n]*<p>` with `</p>\n\n<p>`, and update the comment there. Verify with `make compile`.
- [x] 2.2 In `neoment-markdown-from-html-cases`, update the paragraph cases: `<p>Paragraph 1</p><p>Paragraph 2</p>`, `<p>\nParagraph 1</p><p>Paragraph 2</p>` and `<p>Paragraph</p>\n<p>Another paragraph</p>\n` now give an empty line between the paragraphs; keep `Text before\n<p>Paragraph 2</p>` and `<p>Paragraph 1</p>Text after` unchanged. Add the spec scenario `<p>Hello!</p><p>How <b>are</b> you?</p>` → `Hello!\n\nHow **are** you?`. Verify with `make test`.
- [x] 2.3 Add `<p>A</p><p>B</p>` to `neoment-markdown-editable-round-trip` as a separate assertion: its editable markdown, edge-trimmed, converts to `A<br /><br />B`, and the markdown of that HTML is `A\n\nB`. Add a compose test that editing body `Hello!\n\nHow are you?` with `formatted_body` `<p>Hello!</p><p>How <b>are</b> you?</p>` prefills `Hello!\n\nHow **are** you?`. Verify with `make test`.
- [x] 2.4 Run the full suite and check that no timeline test in `test/neoment-room-test.el` depended on paragraphs joined by a single newline; fix any that did to the new expected output. Verify with `make test` and `make lint` passing.

## Workflow follow-up

- Archive the change after review, which syncs the deltas into `openspec/specs/message-compose/spec.md` and `openspec/specs/markdown-conversion/spec.md`.

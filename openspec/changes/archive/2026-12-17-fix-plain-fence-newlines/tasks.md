# Tasks

## 1. Drop the newlines around a fence without a language

- [x] 1.1 In `neoment-markdown-to-html` (`neoment-markdown.el`, local function `fences`), make the no-language pass strip one leading and one trailing newline from the captured content when both are present, before escaping it; verify `(neoment-markdown-to-html "```\nx\n```")` returns `"<pre><code>x</code></pre>"` and `(neoment-markdown-to-html "```x```")` still returns `"<pre><code>x</code></pre>"`
- [x] 1.2 In `test/neoment-markdown-test.el`, update the expected outputs of the no-language multi-line fence cases in the markdown -> HTML test (`"```\nThis is a line...```"`, `"```\nThis_is_a_test\n```"`, `"```\n> x <- 1\n```"`, `"```\n>! s\n```"`, `"> ```\n> code\n> ```"`, `"> hi\n> ```\n> a `b` ...```"`, `"```\na & b\n```"`, `"```\nprintf(\"a\\n\");\n```"`) to drop the newline after `<code>` and before `</code>`, and add cases for `"```\nx\n```"` and `"```\na\n\nb\n```"`; verify they pass with `make test`
- [x] 1.3 Add `"<pre><code>x</code></pre>"` (a fence without a language) to the HTML list of `neoment-markdown-editable-round-trip`; verify it fails before 1.1 and passes after
- [x] 1.4 Run the full suite with `make test` (and the byte-compile/lint targets the Makefile provides) and verify everything passes with no new warnings

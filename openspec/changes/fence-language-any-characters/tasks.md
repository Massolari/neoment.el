# Tasks

## 1. Sending: recognize and escape the fence language

- [x] 1.1 In `neoment-markdown.el`, add an attribute-escaping helper that applies `neoment-markdown--escape` and also writes `"` as `&quot;` and `'` as `&#39;`. Verify with the new test case ```` ```a"&b\nx\n``` ```` → `<pre><code class="language-a&quot;&amp;b">x</code></pre>`.
- [x] 1.2 Define the fence opener regexp once (```` ```[ \t]*\([^`[:space:]]+\)[^`\n]*\n ````) and use it in the language pass of the local `fences` function of `neoment-markdown-to-html`, escaping group 1 with the new helper. Verify by adding test cases to `neoment-markdown-to-html` in `test/neoment-markdown-test.el` for ```` ```c++ ````, ```` ```objective-c ````, ```` ```shell-session ````, ```` ```py title ```` and ```` ``` py ```` (each giving the language class and code `x`), and checking that the existing cases ```` ```inline code``` ````, ```` ```\nx\n``` ```` and ```` ```lua\n… ```` still pass.
- [x] 1.3 Relax the quoted-fence opener to `^[ \t]*>[ \t]+```[^`\n]*\n`. Verify with the test case ```` > ```c++\n> x\n> ``` ```` → `<blockquote><pre><code class="language-c++">x</code></pre></blockquote>`, and check that the existing quoted cases still pass.

## 2. Display: read the language back

- [x] 2.1 In `neoment-markdown-from-html`, change the `<pre><code class="language-…">` regexp so the language stops at the first whitespace (`\([^"'[:space:]]+\)[^"']*`), and decode its entities with `neoment-markdown--decode-entities`. Verify with `neoment-markdown-from-html` test cases: `language-c++` → ```` ```c++ ````, `language-a&amp;b` → ```` ```a&b ````, `language-py hljs` → ```` ```py ````.
- [x] 2.2 Add `<pre><code class="language-c++">x</code></pre>` to the editable round-trip test (`neoment-markdown-editable-round-trip`) and verify that it comes back unchanged.

## 3. Integration

- [x] 3.1 Run the full suite with `make test` and the linter with `make lint`, plus `make compile`, and verify both pass with no new warnings.

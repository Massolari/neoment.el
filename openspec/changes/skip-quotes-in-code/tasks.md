# Tasks

## 1. Set code aside before quotes and spoilers

- [x] 1.1 In `neoment-markdown-to-html` (`neoment-markdown.el`), bind `html` to MARKDOWN, run the three existing code-preserving `neoment-markdown--gsub` calls first, then apply `neoment-markdown--quotes-and-spoilers` to the result before the links step; verify from the diff that no new helper or placeholder kind was added.
- [x] 1.2 In the three code `preserve` lambdas, pass the code content through `neoment-markdown--escape`; verify the existing `neoment-markdown-to-html-cases` test (including the code cases with `<`, `"` and `%2 %1`) still passes with `make test`.
- [x] 1.3 Add ERT cases to `test/neoment-markdown-test.el` for each new scenario of the modified "Code is preserved when sending" requirement: a quote line in a plain and in an `r` fenced block, `` `>!x<!` ``, `>! s` in a fenced block, `` > see `a<b` `` and `` >!run `ls`<! ``; verify they fail before 1.1–1.2 and pass after with `make test`.
- [x] 1.4 Run `make compile`, `make lint` and `make test` and verify all pass with no new warnings.

## 2. Keep fences typed inside a quote

- [x] 2.1 In `neoment-markdown-to-html`, move the two fence `gsub` calls into a local `fences` function and, before them, match fences whose every line starts with `> `; convert them through `fences` without their prefixes and put them back as a `> ` line holding the placeholder; verify `> ```py` / `> code` / `> ```` `` gives `<blockquote><pre><code class="language-py">code</code></pre></blockquote>` and the #181 cases still pass.
- [x] 2.2 Add ERT cases for quoted fences with and without a language, `&` in inline and fenced code (escaped once), `` >!a `x\ny` b<! ``, and an edit round trip of `<pre><code class="language-r">&gt; x &lt;- 1</code></pre>` and `<code>&gt;!x&lt;!</code>`; run `make compile`, `make lint` and `make test`.

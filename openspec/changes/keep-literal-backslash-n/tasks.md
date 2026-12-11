# Tasks

## 1. Keep a literal backslash-n when sending

- [x] 1.1 In `test/neoment-markdown-test.el`, add cases to `neoment-markdown-to-html-cases` for the new scenarios of the `markdown-conversion` delta: `"C:\\new"` → `"C:\\new"`, `` "`printf(\"hi\\n\")`" `` → `"<code>printf(\"hi\\n\")</code>"`, `"```py\n\"\\n\".join(xs)\n```"` → `"<pre><code class=\"language-py\">\"\\n\".join(xs)</code></pre>"` and `"a\nb"` → `"a<br />b"`; verify with `make test` that the first three fail before the fix (they produce `<br />`)
- [x] 1.2 In `neoment-markdown-to-html` (`neoment-markdown.el`), delete `(setq html (string-replace "\\n" "<br />" html))`, keeping the real-newline replacement that runs while code is set aside; verify `make test` passes, including the new cases and the existing `<br />` cases
- [x] 1.3 Verify `make compile` and `make lint` pass

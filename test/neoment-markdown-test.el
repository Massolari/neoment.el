;;; neoment-markdown-test.el --- Tests for markdown conversion  -*- lexical-binding: t; -*-

;;; Commentary:

;; Tasks 6.1 and 6.2 of the port.  The cases come from the original
;; tests/markdown_spec.lua plus the markdown-conversion spec scenarios.

;;; Code:

(require 'test-helper)
(require 'neoment-markdown)

(defmacro neoment-markdown-test-cases (function &rest cases)
  "Check that FUNCTION maps each (INPUT EXPECTED) of CASES."
  (declare (indent 1))
  `(progn
     ,@(mapcar (lambda (c) `(should (equal (,function ,(car c)) ,(cadr c)))) cases)))

(ert-deftest neoment-markdown-to-html-cases ()
  (neoment-markdown-test-cases neoment-markdown-to-html
    ("**bold** __text__" "<strong>bold</strong> <strong>text</strong>")
    ("this is an *italic* _text_" "this is an <em>italic</em> <em>text</em>")
    ("_↪️ Forwarded:_\n\n[@r_neovim](https://with_underline.com)"
     "<em>↪️ Forwarded:</em><br /><br /><a href=\"https://with_underline.com\">@r_neovim</a>")
    ("this is an *italic123* _text_" "this is an <em>italic123</em> <em>text</em>")
    ("[this is a_link](https://an_link.com)" "<a href=\"https://an_link.com\">this is a_link</a>")
    ("[this is a _link_](https://an_link.com)"
     "<a href=\"https://an_link.com\">this is a <em>link</em></a>")
    ("`inline code`" "<code>inline code</code>")
    ("```inline code```" "<pre><code>inline code</code></pre>")
    ("```lua\nprint('Hello, World!')\n```"
     "<pre><code class=\"language-lua\">print('Hello, World!')</code></pre>")
    ("- Item 1\n- Item 2\n- Item 3"
     "<ul><li>Item 1</li><li>Item 2</li><li>Item 3</li></ul>")
    ("* Item 1\n* Item 2\n* Item 3"
     "<ul><li>Item 1</li><li>Item 2</li><li>Item 3</li></ul>")
    ("[Matrix](https://matrix.org)" "<a href=\"https://matrix.org\">Matrix</a>")
    ("# Header 1\n## Header 2\n### Header 3"
     "<h1>Header 1</h1><br /><h2>Header 2</h2><br /><h3>Header 3</h3>")
    (">! This is a spoiler <! >! Another spoiler <!"
     "<span data-mx-spoiler>This is a spoiler </span> <span data-mx-spoiler>Another spoiler </span>")
    ("This is a line.\n\nThis is another line." "This is a line.<br /><br />This is another line.")
    ("```\nThis is a line.\n\nThis is another line.\n```"
     "<pre><code>This is a line.\n\nThis is another line.</code></pre>")
    ("```\nThis_is_a_test\n```" "<pre><code>This_is_a_test</code></pre>")
    ("this is_: `print('a_test')`" "this is_: <code>print('a_test')</code>")
    ("@user_name:server.com how are_you?" "@user_name:server.com how are_you?")
    ("```lua\n:luado return line:gsub(\"(%a+), (%a+)\", \"%2 %1\")\n```"
     "<pre><code class=\"language-lua\">:luado return line:gsub(\"(%a+), (%a+)\", \"%2 %1\")</code></pre>")
    ;; Spec scenarios
    ("`**x**`" "<code>**x**</code>")
    ("hi @foo_bar_baz:s" "hi @foo_bar_baz:s")
    ("> a\n> b" "<blockquote>a<br />b</blockquote>")
    (">! secret" "<span data-mx-spoiler>secret</span>")
    ("a < b & c > d" "a &lt; b &amp; c &gt; d")
    ("[x](https://matrix.to/#/@bob:s)" "<a href=\"https://matrix.to/#/@bob:s\">x</a>")
    ("hi @foo_bar:s, *there*" "hi @foo_bar:s, <em>there</em>")
    ;; Quote and spoiler syntax is not converted inside code (#181)
    ("```\n> x <- 1\n```" "<pre><code>&gt; x &lt;- 1</code></pre>")
    ("```r\n> x <- 1\n```" "<pre><code class=\"language-r\">&gt; x &lt;- 1</code></pre>")
    ("`>!x<!`" "<code>&gt;!x&lt;!</code>")
    ("```\n>! s\n```" "<pre><code>&gt;! s</code></pre>")
    ("> see `a<b`" "<blockquote>see <code>a&lt;b</code></blockquote>")
    (">!run `ls`<!" "<span data-mx-spoiler>run <code>ls</code></span>")
    (">!a `x\ny` b<!" "<span data-mx-spoiler>a <code>x\ny</code> b</span>")
    ;; A fence typed inside a quote is code inside the blockquote
    ("> ```py\n> code\n> ```"
     "<blockquote><pre><code class=\"language-py\">code</code></pre></blockquote>")
    ("> ```\n> code\n> ```" "<blockquote><pre><code>code</code></pre></blockquote>")
    ("> hi\n> ```\n> a `b` >! c\n>   d\n> ```"
     "<blockquote>hi<br /><pre><code>a `b` &gt;! c\n  d</code></pre></blockquote>")
    ;; Code contents are escaped exactly once
    ("`a & b`" "<code>a &amp; b</code>")
    ("```\na & b\n```" "<pre><code>a &amp; b</code></pre>")
    ;; Underscore emphasis only at word boundaries (#172)
    ("my_var_name here" "my_var_name here")
    ("an _italic_ word, (_this_)." "an <em>italic</em> word, (<em>this</em>).")
    ("_my_var_" "<em>my_var</em>")
    ("_a_ _b_" "<em>a</em> <em>b</em>")
    ("my*var*name" "my<em>var</em>name")
    ("[a_b_c](u)" "<a href=\"u\">a_b_c</a>")
    ("`x` _y_ @a_b:s" "<code>x</code> <em>y</em> @a_b:s")
    ("café_x_ y" "café_x_ y")
    ("1_000_000" "1_000_000")
    ("a__b_c_" "a__b_c_")
    ("my_var\n_name here" "my_var<br />_name here")
    ;; Literal backslash-n kept as typed (#177)
    ("C:\\new" "C:\\new")
    ("`printf(\"hi\\n\")`" "<code>printf(\"hi\\n\")</code>")
    ("```py\n\"\\n\".join(xs)\n```"
     "<pre><code class=\"language-py\">\"\\n\".join(xs)</code></pre>")
    ("```\nprintf(\"a\\n\");\n```"
     "<pre><code>printf(\"a\\n\");</code></pre>")
    ;; A fence without a language drops the newlines around its content (#233)
    ("```\nx\n```" "<pre><code>x</code></pre>")
    ("```\na\n\nb\n```" "<pre><code>a\n\nb</code></pre>")
    ("> ```\n> a\n>\n> b\n> ```"
     "<blockquote><pre><code>a\n\nb</code></pre></blockquote>")
    ;; Both newlines must be present to be stripped
    ("```\n```" "<pre><code>\n</code></pre>")
    ;; Any first word after the fence is the language (#235)
    ("```c++\nx\n```" "<pre><code class=\"language-c++\">x</code></pre>")
    ("```objective-c\nx\n```" "<pre><code class=\"language-objective-c\">x</code></pre>")
    ("```shell-session\nx\n```" "<pre><code class=\"language-shell-session\">x</code></pre>")
    ("```py title\nx\n```" "<pre><code class=\"language-py\">x</code></pre>")
    ("``` py\nx\n```" "<pre><code class=\"language-py\">x</code></pre>")
    ("> ```c++\n> x\n> ```"
     "<blockquote><pre><code class=\"language-c++\">x</code></pre></blockquote>")
    ;; The language is escaped in the attribute
    ("```a\"&b\nx\n```" "<pre><code class=\"language-a&quot;&amp;b\">x</code></pre>")
    ;; Blanks before the language only when the fence starts a line:
    ;; the closing backticks of a single-line fence are not an opener
    ("x ```a``` y\n```\nz\n```"
     "x <pre><code>a</code></pre> y<br /><pre><code>z</code></pre>")
    ("Use ```foo``` or\nmaybe\n```bar```"
     "Use <pre><code>foo</code></pre> or<br />maybe<br /><pre><code>bar</code></pre>")
    ("a ```c++\nx\n``` b" "a <pre><code class=\"language-c++\">x</code></pre> b")
    ("  ``` py\nx\n```" "  <pre><code class=\"language-py\">x</code></pre>")
    ("[x](C:\\new)" "<a href=\"C:\\new\">x</a>")
    ("a\nb" "a<br />b")
    ("" "")))

;; Fence regexps must not depend on the buffer's syntax table: in
;; `emacs-lisp-mode' a newline is not whitespace.
(ert-deftest neoment-markdown-fence-language-syntax-table-independent ()
  (with-temp-buffer
    (emacs-lisp-mode)
    (should (equal (neoment-markdown-to-html "```py\nx\n```\n```\ny\n```")
                   (concat "<pre><code class=\"language-py\">x</code></pre>"
                           "<br /><pre><code>y</code></pre>")))
    (should (equal (neoment-markdown-from-html
                    "<pre><code class=\"language-py\nhljs\">x</code></pre>")
                   "\n```py\nx\n```\n"))))

(defun neoment-markdown-test-well-formed-p (html)
  "Return non-nil if the tags of HTML nest and each <li> is in a <ul>."
  (let ((stack nil) (start 0) (ok t))
    (while (and ok (string-match "<\\(/?\\)\\([a-z0-9]+\\)[^>]*?\\(/?\\)>" html start))
      (setq start (match-end 0))
      (let ((closing (not (string-empty-p (match-string 1 html))))
            (tag (match-string 2 html))
            (empty (not (string-empty-p (match-string 3 html)))))
        (cond
         (empty)
         (closing (if (equal (car stack) tag) (pop stack) (setq ok nil)))
         (t (when (and (equal tag "li") (not (equal (car stack) "ul")))
              (setq ok nil))
            (push tag stack)))))
    (and ok (null stack))))

(ert-deftest neoment-markdown-to-html-list-in-link ()
  ;; Items in a link's text are grouped in the link, never left bare.
  (neoment-markdown-test-cases neoment-markdown-to-html
    ("[x\n- y](u)" "<a href=\"u\">x<br /><ul><li>y</li></ul></a>")
    ("- [a\n- b](u)\n- c"
     "<ul><li><a href=\"u\">a<br /><ul><li>b</li></ul></a></li><li>c</li></ul>"))
  (dolist (input '("[x\n- y](u)" "- [a\n- b](u)\n- c"))
    (should (neoment-markdown-test-well-formed-p (neoment-markdown-to-html input)))))

(ert-deftest neoment-markdown-to-html-lists ()
  ;; Issue #173: no line breaks between items, one <ul> per run of items.
  (neoment-markdown-test-cases neoment-markdown-to-html
    ("- one\n- two" "<ul><li>one</li><li>two</li></ul>")
    ("- a\n\n- b" "<ul><li>a</li><li>b</li></ul>")
    ("- one\n  - nested\n- two" "<ul><li>one</li><li>nested</li><li>two</li></ul>")
    ("intro\n- one\n- two\nafter" "intro<br /><ul><li>one</li><li>two</li></ul><br />after")
    ("- a\n- b\n\ntext\n\n- c\n- d"
     "<ul><li>a</li><li>b</li></ul><br /><br />text<br /><br /><ul><li>c</li><li>d</li></ul>")
    ("1. one\n2. two" "1. one<br />2. two")
    ("- one" "<ul><li>one</li></ul>")
    ("- `a`\n- b" "<ul><li><code>a</code></li><li>b</li></ul>")
    ("- a\n  \n- b" "<ul><li>a</li><li>b</li></ul>")
    ("- a\n\t\n- b" "<ul><li>a</li><li>b</li></ul>")
    ("- a\n- b\n" "<ul><li>a</li><li>b</li></ul><br />"))
  (dolist (input '("- one\n- two" "- a\n\n- b" "- one\n  - nested\n- two"
                   "intro\n- one\n- two\nafter" "- a\n- b\n\ntext\n\n- c\n- d"
                   "* Item 1\n* Item 2\n* Item 3" "- `a`\n- b"))
    (should-not (string-search "</li><br />" (neoment-markdown-to-html input))))
  ;; The compose buffer is in `text-mode', where a newline is whitespace;
  ;; an item line must not take the blank line before it.
  (with-temp-buffer
    (text-mode)
    (should (equal (neoment-markdown-to-html "- a\n- b\n\ntext\n\n- c\n- d")
                   (concat "<ul><li>a</li><li>b</li></ul><br /><br />text<br /><br />"
                           "<ul><li>c</li><li>d</li></ul>")))
    (should (equal (neoment-markdown-to-html "- a\n\n- b")
                   "<ul><li>a</li><li>b</li></ul>"))
    ;; Headings must not take the blank line before them either.
    (should (equal (neoment-markdown-to-html "x\n\n# h")
                   "x<br /><br /><h1>h</h1>"))))

(ert-deftest neoment-markdown-to-html-underscore-linear ()
  "Many intraword underscores convert fast and unchanged (#172)."
  (let* ((text (apply #'concat (make-list 4000 "my_var_x ")))
         (start (float-time))
         (html (neoment-markdown-to-html text)))
    (should (< (- (float-time) start) 1.0))
    (should (equal html text))))

(defun neoment-markdown-test-mention (text)
  "Return the first match of `neoment-markdown-mention-regexp' in TEXT."
  (and (string-match neoment-markdown-mention-regexp text)
       (match-string 0 text)))

(ert-deftest neoment-markdown-mention-regexp-extent ()
  (dolist (punctuation '("," "." "!" "?" ")" ":" ";"))
    (should (equal (neoment-markdown-test-mention (format "hi @bob:s%s there" punctuation))
                   "@bob:s")))
  (dolist (c '(("@bob:matrix.org." "@bob:matrix.org")
               ("@first.last:matrix.org." "@first.last:matrix.org")
               ("@a=b+c:s" "@a=b+c:s")
               ("@bob:host:8448." "@bob:host:8448")
               ("@bob:[::1]:8448)" "@bob:[::1]:8448")))
    (should (equal (neoment-markdown-test-mention (car c)) (cadr c))))
  ;; Newline is not whitespace in the standard syntax table.
  (with-temp-buffer
    (set-syntax-table (standard-syntax-table))
    (should (equal (neoment-markdown-test-mention "@bob:s\nok") "@bob:s"))))

(ert-deftest neoment-markdown-to-html-mention-function ()
  (let ((wrap (lambda (user) (format "<b>%s</b>" user))))
    (should (equal (neoment-markdown-to-html "hi @bob:s, x" wrap) "hi <b>@bob:s</b>, x"))
    (should (equal (neoment-markdown-to-html "`@bob:s`" wrap) "<code>@bob:s</code>"))))

(ert-deftest neoment-markdown-to-html-link-after-mention-prefix ()
  ;; The link placeholder is not taken into a user id's server name.
  (let ((wrap (lambda (user) (format "<b>%s</b>" user))))
    (should (equal (neoment-markdown-to-html "cc @team:[notes](https://x.org)" wrap)
                   "cc @team:<a href=\"https://x.org\">notes</a>"))
    (should (equal (neoment-markdown-to-html "@bob:s[x](u)" wrap)
                   "<b>@bob:s</b><a href=\"u\">x</a>"))))

(ert-deftest neoment-markdown-to-html-mention-result-kept ()
  ;; The MENTION-FUNCTION result is not rewritten by later steps.
  (should (equal (neoment-markdown-to-html
                  "hi @bob:s and `x`" (lambda (_) "C:\\new"))
                 "hi C:\\new and <code>x</code>"))
  (should (equal (neoment-markdown-to-html
                  "`x` hi @bob:s" (lambda (_) "N{{INLINECODE1}}"))
                 "<code>x</code> hi N{{INLINECODE1}}"))
  (should (equal (neoment-markdown-to-html
                  "- @bob:s" (lambda (_) "<li>a</li>"))
                 "<ul><li><li>a</li></li></ul>"))
  ;; It is still called in the order of the text.
  (let ((seen nil))
    (neoment-markdown-to-html "@a:s `@c:s` @b:s" (lambda (u) (push u seen) u))
    (should (equal (nreverse seen) '("@a:s" "@b:s")))))

(ert-deftest neoment-markdown-from-html-cases ()
  (neoment-markdown-test-cases neoment-markdown-from-html
    ("<strong>bold text</strong> and <b>more bold</b>" "**bold text** and **more bold**")
    ("<em>italic text</em> and <i>more italic</i>" "*italic text* and *more italic*")
    ("<em>italic123 text</em> and <i>more italic456</i>" "*italic123 text* and *more italic456*")
    ("<del>old</del> new" "~~old~~ new")
    ("<s>old</s> new" "~~old~~ new")
    ("<strike>old</strike> new" "~~old~~ new")
    ("<code>inline code</code>" "`inline code`")
    ("<pre><code>code block</code></pre>" "\n```\ncode block\n```\n")
    ("<pre><code class=\"language-lua\">print(\"Hello\")</code></pre>"
     "\n```lua\nprint(\"Hello\")\n```\n")
    ("<pre><code class=\"language-lua\">print(\"<div>bold</div>\")</code></pre>"
     "\n```lua\nprint(\"<div>bold</div>\")\n```\n")
    ("<h1>Header 1</h1><h2>Header 2</h2><h3>Header 3</h3>" "# Header 1## Header 2### Header 3")
    ("<a href=\"https://matrix.org\">Matrix</a>" "[Matrix](https://matrix.org)")
    ("<ul><li>Item 1</li><li>Item 2</li><li>Item 3</li></ul>" "\n- Item 1\n- Item 2\n- Item 3")
    ("<ul>\n<li>Item 1</li>\n<li>Item 2</li>\n<li>Item 3</li>\n</ul>"
     "\n- Item 1\n- Item 2\n- Item 3\n")
    ("Line 1<br>Line 2<br/>Line 3<br />Line 4" "Line 1\nLine 2\nLine 3\nLine 4")
    ("Text before\n<p>Paragraph 2</p>" "Text before\nParagraph 2")
    ("<p>Paragraph 1</p>Text after" "Paragraph 1\nText after")
    ("<p>Paragraph 1</p><p>Paragraph 2</p>" "Paragraph 1\n\nParagraph 2")
    ("<p>Hello!</p><p>How <b>are</b> you?</p>" "Hello!\n\nHow **are** you?")
    ("<p>\nParagraph 1</p><p>Paragraph 2</p>" "Paragraph 1\n\nParagraph 2")
    ("&lt;tag&gt; &amp; &quot;quotes&quot;" "<tag> & \"quotes\"")
    ("<span data-mx-spoiler>This is a spoiler</span>" "[Spoiler](<This is a spoiler>)")
    ("<span data-mx-spoiler=\"ending\">The character dies</span>"
     "[Spoiler for ending](<The character dies>)")
    ("<blockquote>This is a quote\nWith multiple lines</blockquote>"
     "┃ This is a quote\n┃ With multiple lines\n")
    ("<mx-reply><blockquote>Original message</blockquote></mx-reply>Reply content" "Reply content")
    ("<em data-md=\"_\">italic text</em>" "_italic text_")
    ("<span data-md=\"\\\"\">quoted text</span>" "\"quoted text\"")
    ("" "")
    (nil "")
    ("<div>content</div><span>more content</span>" "contentmore content")
    ("<p>This is <strong>bold</strong> and <em>italic</em> text with <code>code</code> and a <a href=\"https://example.com\">link</a>.</p>"
     "This is **bold** and *italic* text with `code` and a [link](https://example.com).")
    ("Line 1\n\n\nLine 2\n\n\n\nLine 3" "Line 1\n\n\nLine 2\n\n\n\nLine 3")
    ("Line 1<br /><br /><br />Line 2<br /><br /><br /><br />Line 3"
     "Line 1\n\n\nLine 2\n\n\n\nLine 3")
    ("<pre><code class=\"language-lua\">:luado return line:gsub(\"(%a+), (%a+)\", \"%2 %1\")</code></pre>"
     "\n```lua\n:luado return line:gsub(\"(%a+), (%a+)\", \"%2 %1\")\n```\n")
    ("<img data-mx-emoticon height=\"24\" src=\"mxc://example.com/image\" alt=\"\" title=\"My Emoji\">"
     "[img: My Emoji](mxc://example.com/image)")
    ("<ul><li><img data-mx-emoticon height=\"24\" src=\"mxc://server.com/img\" alt=\"\" title=\"Guild\"> Devs (<code>123</code>)</li></ul>"
     "\n- [img: Guild](mxc://server.com/img) Devs (`123`)")
    ("This is a test with a slash &#47; in the text." "This is a test with a slash / in the text.")
    ("This is a &lt;message&gt;&lt;/message&gt; with &quot;quotes&quot; outside code and inside <pre><code>{ title = &quot;Code&quot;}</code></pre>"
     "This is a <message></message> with \"quotes\" outside code and inside\n```\n{ title = \"Code\"}\n```\n")
    ("Test <code>-&gt;</code>" "Test `->`")
    ("<p>Paragraph</p>\n<p>Another paragraph</p>\n" "Paragraph\n\nAnother paragraph")
    ;; Spec scenarios
    ("<img data-mx-emoticon src=\"mxc://s/a\" title=\":party:\">" "[img: :party:](mxc://s/a)")
    ("<span data-mx-spoiler>a b</span>" "[Spoiler](<a b>)")
    ("<p data-mx-forwarded-notice>Forwarded message</p>hello" "_↪️ Forwarded:_\n\nhello")
    ("<p dir=\"auto\">A</p><p>B</p>" "A\n\nB")
    ;; The notice's `</p>' does not start a paragraph gap.
    ("<p data-mx-forwarded-notice>Forwarded</p><p>Text</p>" "_↪️ Forwarded:_\n\nText")
    ("<p data-mx-forwarded-notice>Forwarded</p>\n<p>A</p><p>B</p>" "_↪️ Forwarded:_\n\nA\n\nB")
    ("<mx-reply><blockquote><a href=\"x\">In reply to</a> <a href=\"y\">@a:s</a><br>quoted</blockquote></mx-reply>answer"
     "answer")
    ;; Fence languages (#235)
    ("<pre><code class=\"language-c++\">x</code></pre>" "\n```c++\nx\n```\n")
    ("<pre><code class=\"language-a&amp;b\">x</code></pre>" "\n```a&b\nx\n```\n")
    ("<pre><code class=\"language-py hljs\">x</code></pre>" "\n```py\nx\n```\n")))

;; Mention pills

(ert-deftest neoment-markdown-unlink-mentions-cases ()
  (dolist (case '(("hi [Alice](https://matrix.to/#/@alice:s), x" "hi @alice:s, x")
                  ("[A](https://matrix.to/#/%40alice%3As)" "@alice:s")
                  ("[here](https://matrix.to/#/#room:s)" "[here](https://matrix.to/#/#room:s)")
                  ("[e](https://matrix.to/#/!r:s/$e)" "[e](https://matrix.to/#/!r:s/$e)")
                  ("[x](https://example.com/@alice:s)" "[x](https://example.com/@alice:s)")
                  ("[A](https://matrix.to/#/@alice:s) and [B](https://matrix.to/#/@bob:s)"
                   "@alice:s and @bob:s")
                  ("no links" "no links")
                  ;; A display name with brackets, as bridges set.
                  ("hi [[Discord] Carol](https://matrix.to/#/@carol:s)!" "hi @carol:s!")
                  ("[[a] b [c]](https://matrix.to/#/@c:s) [x]" "@c:s [x]")))
    (should (equal (neoment-markdown-unlink-mentions (car case)) (cadr case)))))

;; Editable markdown: the compose syntax of blockquotes, spoilers and
;; custom emoticons, which reads back to the same HTML.

(ert-deftest neoment-markdown-from-html-editable ()
  (dolist (case '(("<blockquote>a\nb</blockquote>reply" "> a\n> b\nreply")
                  ("<blockquote><p>q</p></blockquote>" "> q\n")
                  ("<span data-mx-spoiler>secret</span>" ">!secret<!")
                  ("<span data-mx-spoiler=\"why\">a <b>b</b>\nc &amp; d</span>"
                   ">!a b c & d<!")
                  ("x <span data-mx-spoiler><code>run</code></span>" "x >!run<!")
                  ("<img data-mx-emoticon src=\"mxc://s/a\" title=\":party:\">" ":party:")
                  ("<img data-mx-emoticon src=\"mxc://s/a\" alt=\":cat:\">!" ":cat:!")
                  ("<img src=\"mxc://s/a\">" "<img src=\"mxc://s/a\">")
                  ("<strong>b</strong>" "**b**")))
    (should (equal (neoment-markdown-from-html (car case) t) (cadr case))))
  ;; Display output is not editable.
  (should (equal (neoment-markdown-from-html "<blockquote>q</blockquote>")
                 "┃ q\n")))

(ert-deftest neoment-markdown-editable-round-trip ()
  (dolist (html '("<blockquote>quoted</blockquote>"
                  "<span data-mx-spoiler>secret</span>"
                  "see <span data-mx-spoiler>secret</span> now"
                  ;; Quote and spoiler syntax inside code survives (#181)
                  "<pre><code class=\"language-r\">&gt; x &lt;- 1</code></pre>"
                  "<code>&gt;!x&lt;!</code>"
                  ;; A fence without a language keeps no extra newlines (#233)
                  "<pre><code>x</code></pre>"
                  ;; Empty lines inside code survive (#230)
                  "<pre><code class=\"language-r\">a\n\nb</code></pre>"
                  ;; A non-alphanumeric language survives (#235)
                  "<pre><code class=\"language-c++\">x</code></pre>"))
    ;; The compose buffer drops only the edge newlines, as the edit
    ;; prefill does.
    (should (equal (neoment-markdown-to-html
                    (string-trim (neoment-markdown-from-html html t) "\n+" "\n+"))
                   html)))
  ;; Consecutive paragraphs come back as line breaks with an empty line
  ;; between them, which converts to the same markdown (#230).
  (let ((html (neoment-markdown-to-html
               (string-trim (neoment-markdown-from-html "<p>A</p><p>B</p>" t)
                            "\n+" "\n+"))))
    (should (equal html "A<br /><br />B"))
    (should (equal (neoment-markdown-from-html html t) "A\n\nB"))))

(provide 'neoment-markdown-test)
;;; neoment-markdown-test.el ends here

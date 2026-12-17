# markdown-conversion Specification

## Purpose

Converts between the user's lightweight markdown and Matrix `org.matrix.custom.html`: markdown to HTML when sending, HTML to readable markdown when displaying. Behaviour matches the original Neoment converter rather than full CommonMark.

## Requirements

### Requirement: Code is preserved when sending
Fenced blocks ```` ```lang ```` SHALL become `<pre><code class="language-lang">`, fences without a language `<pre><code>`, and inline `` `x` `` `<code>x</code>`. Their contents are HTML-escaped and not processed further: quote (`> `) and spoiler (`>!text<!`, `>! line`) syntax inside code SHALL be sent as typed. With or without a language, the newline after the opening fence line and the newline before the closing fence are not part of the content.

#### Scenario: Bold inside code
- **WHEN** the input is `` `**x**` ``
- **THEN** the output is `<code>**x**</code>`

#### Scenario: Fenced block without a language
- **WHEN** the input is ```` ```\nx\n``` ````
- **THEN** the output is `<pre><code>x</code></pre>`, with no newline before or after `x`

#### Scenario: Multi-line fenced block without a language
- **WHEN** the input is ```` ```\na\n\nb\n``` ````
- **THEN** the output is `<pre><code>a\n\nb</code></pre>`, keeping the newlines between the lines of the content

#### Scenario: Single-line fence
- **WHEN** the input is ```` ```x``` ````
- **THEN** the output is `<pre><code>x</code></pre>`

#### Scenario: Plain fenced block survives an edit
- **WHEN** a received `<pre><code>x</code></pre>` is turned into edit text and that text is sent unchanged
- **THEN** the output is `<pre><code>x</code></pre>`

#### Scenario: Quote line inside a fenced block
- **WHEN** the input is ```` ```\n> x <- 1\n``` ````
- **THEN** the output is `<pre><code>&gt; x &lt;- 1</code></pre>`

#### Scenario: Quote line inside a fenced block with a language
- **WHEN** the input is ```` ```r\n> x <- 1\n``` ````
- **THEN** the output is `<pre><code class="language-r">&gt; x &lt;- 1</code></pre>`

#### Scenario: Spoiler syntax inside inline code
- **WHEN** the input is `` `>!x<!` ``
- **THEN** the output is `<code>&gt;!x&lt;!</code>`

#### Scenario: Spoiler line inside a fenced block
- **WHEN** the input is ```` ```\n>! s\n``` ````
- **THEN** the output is `<pre><code>&gt;! s</code></pre>`

#### Scenario: Fenced block inside a quote
- **WHEN** the input is ```` > ```py\n> code\n> ``` ````
- **THEN** the output is `<blockquote><pre><code class="language-py">code</code></pre></blockquote>`

#### Scenario: Fenced block without a language inside a quote
- **WHEN** the input is ```` > ```\n> code\n> ``` ````
- **THEN** the output is `<blockquote><pre><code>code</code></pre></blockquote>`

#### Scenario: Inline code inside a quote
- **WHEN** the input is `` > see `a<b` ``
- **THEN** the output is `<blockquote>see <code>a&lt;b</code></blockquote>`

#### Scenario: Inline code inside a spoiler
- **WHEN** the input is `` >!run `ls`<! ``
- **THEN** the output is `<span data-mx-spoiler>run <code>ls</code></span>`

### Requirement: Block and inline formatting when sending
When sending, the converter SHALL:
- escape `& < >`
- turn consecutive `> ` lines into one `<blockquote>`
- turn `>!text<!` and `>! line` into `<span data-mx-spoiler>`
- turn `[t](url)` into `<a href>`
- turn `**`/`__` into `<strong>`, and `*`/`_` into `<em>`
- turn `#`, `##`, `###` into `<h1..3>`
- turn `- ` and `* ` into `<li>` grouped in `<ul>`
- turn newlines outside code into `<br />`

`@local:server` mentions MUST NOT be formatted.

#### Scenario: Underscore in mention
- **WHEN** the input is `hi @foo_bar_baz:s`
- **THEN** no `<em>` is produced inside the mention

#### Scenario: Blockquote
- **WHEN** the input is `> a\n> b`
- **THEN** one `<blockquote>` containing both lines is produced

### Requirement: HTML to markdown structure
For display, the converter SHALL turn:
- `<p>` into lines, and `<br>` variants into `\n`
- `<pre><code class="language-x">` into a ```` ```x ```` block, `<pre><code>` into a plain fence, and `<code>` into backticks, decoding entities inside code
- `<blockquote>` lines into lines prefixed with `┃ `
- `<li>` into `- `
- `<h1..3>` into `#`

It SHALL remove `<mx-reply>…</mx-reply>` entirely.

#### Scenario: Reply fallback stripped
- **WHEN** `formatted_body` begins with an `<mx-reply>` block
- **THEN** the rendered markdown does not contain the quoted fallback

### Requirement: HTML to markdown inline elements
For display, the converter SHALL turn:
- `<strong>`/`<b>` into `**`, `<em>`/`<i>` into `*`, `<del>`/`<s>`/`<strike>` into `~~`, `<a href>` into `[t](url)`
- tags with `data-md="x"` into `x content x`
- `<img data-mx-emoticon>` into `[img: title](src)`

Unknown tags SHALL be dropped but their content kept. Entities SHALL be decoded at the end.

#### Scenario: Emoticon
- **WHEN** the HTML is `<img data-mx-emoticon src="mxc://s/a" title=":party:">`
- **THEN** the markdown is `[img: :party:](mxc://s/a)`

#### Scenario: Strikethrough
- **WHEN** the HTML is `<del>old</del> new`
- **THEN** the markdown is `~~old~~ new`

### Requirement: HTML to markdown forwarded notices and spoilers
For display, the converter SHALL turn:
- `<p data-mx-forwarded-notice>` into `_↪️ Forwarded:_` plus an empty line
- spoilers into `[Spoiler](content)` or `[Spoiler for <desc>](content)`, with content always in `<…>` (tags dropped, entities decoded, `\`, `<` and `>` escaped by a backslash and newlines written as `\n`)

#### Scenario: Spoiler with spaces
- **WHEN** the HTML is `<span data-mx-spoiler>a b</span>`
- **THEN** the markdown is `[Spoiler](<a b>)`

### Requirement: Mention extent when sending
When sending, a `@local:server` mention SHALL end at the end of its server name (with an optional `:port`), and punctuation right after it SHALL be formatted as ordinary text. A user id inside a markdown link's text or URL SHALL NOT be set aside as a mention, so the link is converted.

#### Scenario: Punctuation after a mention
- **WHEN** the input is `hi @foo_bar:s, *there*`
- **THEN** the output is `hi @foo_bar:s, <em>there</em>`

#### Scenario: User id inside a link URL
- **WHEN** the input is `[x](https://matrix.to/#/@bob:s)`
- **THEN** the output is `<a href="https://matrix.to/#/@bob:s">x</a>`

### Requirement: List grouping when sending
When sending, each run of `- ` or `* ` item lines separated only by newlines (blank and whitespace-only lines included) SHALL become one `<ul>` with no `<br />` between its `<li>` items. Text between two runs SHALL stay outside both lists. The newlines between a list and the text before or after it SHALL still become `<br />`.

#### Scenario: List items without line breaks
- **WHEN** the input is `- one\n- two`
- **THEN** the output is `<ul><li>one</li><li>two</li></ul>`

#### Scenario: Blank line between items
- **WHEN** the input is `- a\n\n- b`
- **THEN** the output is `<ul><li>a</li><li>b</li></ul>`

#### Scenario: Whitespace-only line between items
- **WHEN** the input is `- a\n  \n- b` or `- a\n\t\n- b`
- **THEN** the output is `<ul><li>a</li><li>b</li></ul>`

#### Scenario: Items in a link's text
- **WHEN** the input is `[x\n- y](u)`
- **THEN** the output is `<a href="u">x<br /><ul><li>y</li></ul></a>`, with no `<li>` outside a `<ul>`

#### Scenario: Indented item
- **WHEN** the input is `- one\n  - nested\n- two`
- **THEN** the output is `<ul><li>one</li><li>nested</li><li>two</li></ul>`

#### Scenario: List between text
- **WHEN** the input is `intro\n- one\n- two\nafter`
- **THEN** the output is `intro<br /><ul><li>one</li><li>two</li></ul><br />after`

#### Scenario: Two lists separated by text
- **WHEN** the input is `- a\n- b\n\ntext\n\n- c\n- d`
- **THEN** the output is `<ul><li>a</li><li>b</li></ul><br /><br />text<br /><br /><ul><li>c</li><li>d</li></ul>`

#### Scenario: Ordered list lines stay text
- **WHEN** the input is `1. one\n2. two`
- **THEN** the output is `1. one<br />2. two`

### Requirement: Underscore emphasis only at word boundaries
When sending, a single `_` SHALL open emphasis only when it is at the start of the text or preceded by a character that is neither a letter, a digit nor `_`, and is followed by a character other than `_`. It SHALL close emphasis only when it is at the end of the text or followed by a character that is neither a letter, a digit nor `_`. An `_` inside a word SHALL be kept as is. `*` emphasis is not restricted this way.

#### Scenario: Underscores inside a word
- **WHEN** the input is `my_var_name here`
- **THEN** the output is `my_var_name here`

#### Scenario: Underscore emphasis at word boundaries
- **WHEN** the input is `an _italic_ word, (_this_).`
- **THEN** the output is `an <em>italic</em> word, (<em>this</em>).`

#### Scenario: Underscore word inside emphasis
- **WHEN** the input is `_my_var_`
- **THEN** the output is `<em>my_var</em>`

#### Scenario: Adjacent underscore emphasis
- **WHEN** the input is `_a_ _b_`
- **THEN** the output is `<em>a</em> <em>b</em>`

#### Scenario: Underscore after an underscore
- **WHEN** the input is `a__b_c_`
- **THEN** the output is `a__b_c_`

#### Scenario: Asterisk inside a word
- **WHEN** the input is `my*var*name`
- **THEN** the output is `my<em>var</em>name`

### Requirement: Literal backslash-n kept when sending
When sending, a backslash followed by `n` SHALL be kept as typed, in text, inline code and fenced code. It is text, not a line break: only real newline characters become `<br />`.

#### Scenario: Literal backslash-n in text
- **WHEN** the input is the text `C:\new`, whose `\` is a backslash character
- **THEN** the output is `C:\new`

#### Scenario: Literal backslash-n in inline code
- **WHEN** the input is `` `printf("hi\n")` ``, whose `\` is a backslash character
- **THEN** the output is `<code>printf("hi\n")</code>`, with the backslash and `n` kept

#### Scenario: Literal backslash-n in a fenced block
- **WHEN** the input is a ```` ```py ```` fenced block whose only line is `"\n".join(xs)`, whose `\` is a backslash character
- **THEN** the output is `<pre><code class="language-py">"\n".join(xs)</code></pre>`, with the backslash and `n` kept

#### Scenario: Real newline outside code
- **WHEN** the input is `a`, a newline character and `b`
- **THEN** the output is `a<br />b`

### Requirement: Paragraph separation in HTML to markdown
When converting HTML to markdown, for display and for editing, a `</p>` (of a `<p>` with or without attributes) directly followed by a plain `<p>`, with only whitespace between them, SHALL be separated from it by an empty line. The `</p>` of the `<p data-mx-forwarded-notice>` notice is excluded. A plain `<p>` paragraph followed by anything else SHALL still end with a single newline.

#### Scenario: Consecutive paragraphs
- **WHEN** the HTML is `<p>Hello!</p><p>How <b>are</b> you?</p>`
- **THEN** the markdown is `Hello!\n\nHow **are** you?`

#### Scenario: Paragraphs separated by a newline
- **WHEN** the HTML is `<p>A</p>\n<p>B</p>\n`
- **THEN** the markdown is `A\n\nB`

#### Scenario: Paragraph next to other content
- **WHEN** the HTML is `<p>Paragraph 1</p>Text after`
- **THEN** the markdown is `Paragraph 1\nText after`

#### Scenario: Paragraph with attributes followed by a paragraph
- **WHEN** the HTML is `<p dir="auto">A</p><p>B</p>`
- **THEN** the markdown is `A\n\nB`

#### Scenario: Paragraphs round-trip through an edit
- **WHEN** the editable markdown of `<p>A</p><p>B</p>` is converted back to HTML
- **THEN** the HTML is `A<br /><br />B`, and the markdown of that HTML is `A\n\nB` again

#### Scenario: Paragraph after a forwarded notice
- **WHEN** the HTML is `<p data-mx-forwarded-notice>Forwarded</p><p>Text</p>`
- **THEN** the markdown is `_↪️ Forwarded:_\n\nText`

### Requirement: Fence language recognition when sending
When sending, the language of a fenced block SHALL be the first word of its opening line after the ```` ``` ````: a run of characters that are neither whitespace nor backticks. Recognition SHALL NOT depend on the current buffer's syntax table. The rest of the opening line SHALL be dropped, not sent as code. An opening line holding a backtick SHALL NOT give a language. The same SHALL hold for a fenced block inside a quote.

#### Scenario: Language with plus signs
- **WHEN** the input is ```` ```c++\nx\n``` ````
- **THEN** the output is `<pre><code class="language-c++">x</code></pre>`

#### Scenario: Language with a hyphen
- **WHEN** the input is ```` ```objective-c\nx\n``` ````
- **THEN** the output is `<pre><code class="language-objective-c">x</code></pre>`

#### Scenario: Extra words after the language
- **WHEN** the input is ```` ```py title\nx\n``` ````
- **THEN** the output is `<pre><code class="language-py">x</code></pre>`

#### Scenario: Quoted fence with a non-alphanumeric language
- **WHEN** the input is ```` > ```c++\n> x\n> ``` ````
- **THEN** the output is `<blockquote><pre><code class="language-c++">x</code></pre></blockquote>`

#### Scenario: Single-line fence is unchanged
- **WHEN** the input is ```` ```inline code``` ````
- **THEN** the output is `<pre><code>inline code</code></pre>`

#### Scenario: Closing backticks followed by words are not an opener
- **WHEN** the input is ```` x ```a``` y\n```\nz\n``` ````
- **THEN** the output is `x <pre><code>a</code></pre> y<br /><pre><code>z</code></pre>`

#### Scenario: Single-line fences on separate lines
- **WHEN** the input is ```` Use ```foo``` or\nmaybe\n```bar``` ````
- **THEN** the output is `Use <pre><code>foo</code></pre> or<br />maybe<br /><pre><code>bar</code></pre>`

#### Scenario: Same result in an Emacs Lisp buffer
- **WHEN** the input ```` ```py\nx\n```\n```\ny\n``` ```` is converted while the current buffer is in `emacs-lisp-mode`
- **THEN** the output is `<pre><code class="language-py">x</code></pre><br /><pre><code>y</code></pre>`

### Requirement: Fence language position when sending
When sending, spaces or tabs MAY come before the fence language only when the fence starts a line (after optional spaces or tabs); in a fence that starts mid-line the language SHALL follow the backticks directly.

#### Scenario: Space between the fence and the language
- **WHEN** the input is ```` ``` py\nx\n``` ````
- **THEN** the output is `<pre><code class="language-py">x</code></pre>`

#### Scenario: Mid-line fence with a language
- **WHEN** the input is ```` a ```c++\nx\n``` b ````
- **THEN** the output is `a <pre><code class="language-c++">x</code></pre> b`

### Requirement: Fence language escaped when sending
When sending, the fence language SHALL be HTML-escaped before it goes in the `class` attribute: `&`, `<`, `>`, `"` and `'` SHALL be written as entities, so no language can end the attribute or the tag.

#### Scenario: Language with a quote and an ampersand
- **WHEN** the input is ```` ```a"&b\nx\n``` ````
- **THEN** the output is `<pre><code class="language-a&quot;&amp;b">x</code></pre>`

### Requirement: Fence language read back for display
When turning `<pre><code class="language-…">` into a fenced block, the language SHALL be the text after `language-` up to the first whitespace or the end of the attribute, with its HTML entities decoded.

#### Scenario: Non-alphanumeric language shown
- **WHEN** the HTML is `<pre><code class="language-c++">x</code></pre>`
- **THEN** the markdown is a ```` ```c++ ```` fenced block holding `x`

#### Scenario: Escaped language decoded
- **WHEN** the HTML is `<pre><code class="language-a&amp;b">x</code></pre>`
- **THEN** the markdown is a ```` ```a&b ```` fenced block holding `x`

#### Scenario: Other classes after the language
- **WHEN** the HTML is `<pre><code class="language-py hljs">x</code></pre>`
- **THEN** the markdown is a ```` ```py ```` fenced block holding `x`

#### Scenario: Non-alphanumeric language survives an edit
- **WHEN** a received `<pre><code class="language-c++">x</code></pre>` is turned into edit text and that text is sent unchanged
- **THEN** the output is `<pre><code class="language-c++">x</code></pre>`

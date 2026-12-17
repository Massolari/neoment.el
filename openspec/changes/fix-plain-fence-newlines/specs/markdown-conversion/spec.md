## MODIFIED Requirements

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

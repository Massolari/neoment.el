## MODIFIED Requirements

### Requirement: Code is preserved when sending
Fenced blocks ```` ```lang ```` SHALL become `<pre><code class="language-lang">`, fences without a language `<pre><code>`, and inline `` `x` `` `<code>x</code>`. Their contents are HTML-escaped and not processed further: quote (`> `) and spoiler (`>!text<!`, `>! line`) syntax inside code SHALL be sent as typed.

#### Scenario: Bold inside code
- **WHEN** the input is `` `**x**` ``
- **THEN** the output is `<code>**x**</code>`

#### Scenario: Quote line inside a fenced block
- **WHEN** the input is ```` ```\n> x <- 1\n``` ````
- **THEN** the output is `<pre><code>\n&gt; x &lt;- 1\n</code></pre>`

#### Scenario: Quote line inside a fenced block with a language
- **WHEN** the input is ```` ```r\n> x <- 1\n``` ````
- **THEN** the output is `<pre><code class="language-r">&gt; x &lt;- 1</code></pre>`

#### Scenario: Spoiler syntax inside inline code
- **WHEN** the input is `` `>!x<!` ``
- **THEN** the output is `<code>&gt;!x&lt;!</code>`

#### Scenario: Spoiler line inside a fenced block
- **WHEN** the input is ```` ```\n>! s\n``` ````
- **THEN** the output is `<pre><code>\n&gt;! s\n</code></pre>`

#### Scenario: Fenced block inside a quote
- **WHEN** the input is ```` > ```py\n> code\n> ``` ````
- **THEN** the output is `<blockquote><pre><code class="language-py">code</code></pre></blockquote>`

#### Scenario: Fenced block without a language inside a quote
- **WHEN** the input is ```` > ```\n> code\n> ``` ````
- **THEN** the output is `<blockquote><pre><code>\ncode\n</code></pre></blockquote>`

#### Scenario: Inline code inside a quote
- **WHEN** the input is `` > see `a<b` ``
- **THEN** the output is `<blockquote>see <code>a&lt;b</code></blockquote>`

#### Scenario: Inline code inside a spoiler
- **WHEN** the input is `` >!run `ls`<! ``
- **THEN** the output is `<span data-mx-spoiler>run <code>ls</code></span>`

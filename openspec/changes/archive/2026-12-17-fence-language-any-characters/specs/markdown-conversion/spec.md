# Spec Delta

## ADDED Requirements

### Requirement: Fence language recognition when sending
When sending, the language of a fenced block SHALL be the first word of its opening line after the ```` ``` ````: a run of characters that are neither whitespace nor backticks. Spaces or tabs MAY come before it only when the fence starts a line (after optional spaces or tabs); in a fence that starts mid-line the language SHALL follow the backticks directly. Recognition SHALL NOT depend on the current buffer's syntax table. The rest of the opening line SHALL be dropped, not sent as code. An opening line holding a backtick SHALL NOT give a language. The same SHALL hold for a fenced block inside a quote.

#### Scenario: Language with plus signs
- **WHEN** the input is ```` ```c++\nx\n``` ````
- **THEN** the output is `<pre><code class="language-c++">x</code></pre>`

#### Scenario: Language with a hyphen
- **WHEN** the input is ```` ```objective-c\nx\n``` ````
- **THEN** the output is `<pre><code class="language-objective-c">x</code></pre>`

#### Scenario: Extra words after the language
- **WHEN** the input is ```` ```py title\nx\n``` ````
- **THEN** the output is `<pre><code class="language-py">x</code></pre>`

#### Scenario: Space between the fence and the language
- **WHEN** the input is ```` ``` py\nx\n``` ````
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

#### Scenario: Mid-line fence with a language
- **WHEN** the input is ```` a ```c++\nx\n``` b ````
- **THEN** the output is `a <pre><code class="language-c++">x</code></pre> b`

#### Scenario: Same result in an Emacs Lisp buffer
- **WHEN** the input ```` ```py\nx\n```\n```\ny\n``` ```` is converted while the current buffer is in `emacs-lisp-mode`
- **THEN** the output is `<pre><code class="language-py">x</code></pre><br /><pre><code>y</code></pre>`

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

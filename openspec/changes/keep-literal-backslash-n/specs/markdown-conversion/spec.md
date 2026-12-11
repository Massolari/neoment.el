# Spec Delta

## MODIFIED Requirements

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

## ADDED Requirements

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

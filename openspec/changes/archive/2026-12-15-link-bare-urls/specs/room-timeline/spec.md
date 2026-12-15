## ADDED Requirements

### Requirement: Bare URLs in message bodies
In message bodies and reply quotes of room and thread buffers, a bare URL starting with `http://` or `https://` SHALL be a link to itself. The whole URL SHALL stay visible, use `neoment-link`, and show the URL as its tooltip and in the echo area at point, as a markdown link does. A scheme counts only at the start of the body or after a character that is not a letter or digit. Other schemes and a URL with nothing after `//` SHALL NOT be linked.

#### Scenario: Plain URL
- **WHEN** the body is `see https://example.com now`
- **THEN** the buffer shows `see https://example.com now`, `https://example.com` in `neoment-link` with the tooltip `https://example.com`, and `see ` and ` now` are not links

#### Scenario: URL alone in a thread buffer
- **WHEN** a thread reply's body is `https://example.com/a?b=1&c=2#d`
- **THEN** the whole body is a link to `https://example.com/a?b=1&c=2#d` in the thread buffer

#### Scenario: Cursor on a bare URL
- **WHEN** the cursor rests on `https://example.com` of `see https://example.com now` for 0.5 s
- **THEN** the echo area shows `https://example.com`

#### Scenario: Scheme inside a word
- **WHEN** the body is `xhttps://example.com`
- **THEN** no part of it is a link

#### Scenario: Other schemes
- **WHEN** the body is `mail mailto:a@b.c or www.example.com`
- **THEN** no part of it is a link

### Requirement: Bare URL boundaries
A bare URL SHALL end before whitespace (including newlines and Unicode spaces, whatever the syntax table), `<`, `>`, `"` or a backtick. Trailing `.,;:!?'*_~` and closing quotes or full-width punctuation (`”’»›…。、，．！？：；`) SHALL NOT be part of it. A trailing `)`, `]` or `}` SHALL NOT be part of it when the URL has more of that closing character than of its opening one.

#### Scenario: URL followed by punctuation
- **WHEN** the body is `see https://example.com.`
- **THEN** the link is `https://example.com` and the final `.` is not a link

#### Scenario: URL in parentheses
- **WHEN** the body is `(https://example.com)`
- **THEN** the link is `https://example.com` and neither parenthesis is a link

#### Scenario: Balanced parentheses kept
- **WHEN** the body is `see https://en.wikipedia.org/wiki/Foo_(bar).`
- **THEN** the link is `https://en.wikipedia.org/wiki/Foo_(bar)`

#### Scenario: URL in typographic quotes
- **WHEN** the body is `“https://example.com”`
- **THEN** the link is `https://example.com` and neither quote is a link

#### Scenario: URL before a newline
- **WHEN** the body is `see https://x.com` followed by a newline and `next line`
- **THEN** the link is `https://x.com` and `next` is not a link

#### Scenario: URL in angle brackets
- **WHEN** the body is `<https://example.com>`
- **THEN** the link is `https://example.com` and the brackets are not links

### Requirement: Bare URLs left in code and links
A bare URL inside inline code, a code block, or the text or destination of a markdown link SHALL NOT be linked again. A markdown link whose text is its own URL, as converted from an HTML `<a>`, SHALL keep its single link to the destination.

#### Scenario: URL in inline code
- **WHEN** the body is ``run `curl https://example.com` now``
- **THEN** no part of it is a link and `curl https://example.com` has the face `neoment-code`

#### Scenario: URL in a code block
- **WHEN** the body is a fenced code block containing `https://example.com`
- **THEN** no part of the block is a link

#### Scenario: URL inside a markdown link
- **WHEN** the body is `[https://a.example](https://b.example)`
- **THEN** the buffer shows `https://a.example`, a single link to `https://b.example`, and `https://b.example` is not visible

#### Scenario: HTML link to itself
- **WHEN** the formatted body is `<a href="https://example.com">https://example.com</a>`
- **THEN** the buffer shows `https://example.com` once, as a link to `https://example.com`

### Requirement: No emphasis inside bare URLs
Emphasis markers inside a bare URL SHALL NOT style any part of it. Emphasis around a bare URL SHALL still apply.

#### Scenario: Underscores in a URL
- **WHEN** the body is `https://example.com/_a_/b`
- **THEN** no part of the URL has the face `neoment-italic` and the link is `https://example.com/_a_/b`

#### Scenario: Bold URL
- **WHEN** the body is `**https://example.com**`
- **THEN** the buffer shows `https://example.com` in `neoment-bold` and `neoment-link`, linked to `https://example.com`

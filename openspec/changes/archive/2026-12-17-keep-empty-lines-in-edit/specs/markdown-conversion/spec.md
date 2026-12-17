# Spec Delta

## ADDED Requirements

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

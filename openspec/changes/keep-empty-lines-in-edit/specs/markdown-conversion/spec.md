# Spec Delta

## ADDED Requirements

### Requirement: Paragraph separation in HTML to markdown
When converting HTML to markdown, for display and for editing, a `<p>` paragraph directly followed by another `<p>` paragraph, with only whitespace between them, SHALL be separated from it by an empty line. A paragraph followed by anything else SHALL still end with a single newline.

#### Scenario: Consecutive paragraphs
- **WHEN** the HTML is `<p>Hello!</p><p>How <b>are</b> you?</p>`
- **THEN** the markdown is `Hello!\n\nHow **are** you?`

#### Scenario: Paragraphs separated by a newline
- **WHEN** the HTML is `<p>A</p>\n<p>B</p>\n`
- **THEN** the markdown is `A\n\nB`

#### Scenario: Paragraph next to other content
- **WHEN** the HTML is `<p>Paragraph 1</p>Text after`
- **THEN** the markdown is `Paragraph 1\nText after`

#### Scenario: Paragraphs round-trip through an edit
- **WHEN** the editable markdown of `<p>A</p><p>B</p>` is converted back to HTML
- **THEN** the HTML is `A<br /><br />B`, and the markdown of that HTML is `A\n\nB` again

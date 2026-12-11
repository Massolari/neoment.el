# Spec Delta

## ADDED Requirements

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

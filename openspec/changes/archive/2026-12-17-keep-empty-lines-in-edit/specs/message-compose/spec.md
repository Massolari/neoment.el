# Spec Delta

## MODIFIED Requirements

### Requirement: Initial content
Edit mode SHALL prefill the message's edit text (see "Edit text") with all its lines, empty lines included, removing only the newlines at its start and end, with point at the end. When the edit carries an attachment whose filename equals the message's plain `content`, the content is not a caption and the buffer SHALL start empty. Other modes start empty and focused. The buffer SHALL have markdown highlighting.

#### Scenario: Edit prefill
- **WHEN** the user edits a message with content `hello\nworld`
- **THEN** the compose buffer contains those two lines and point is at the end

#### Scenario: Edit prefill keeps empty lines
- **WHEN** the user edits a message with content `Hello!\n\nHow are you?`
- **THEN** the compose buffer contains `Hello!\n\nHow are you?`
- **AND** sending it unchanged sends `body` `Hello!\n\nHow are you?` in `m.new_content`

#### Scenario: Empty lines inside a code block
- **WHEN** the user edits a message with content ```` ```\na\n\nb\n``` ````
- **THEN** the compose buffer contains ```` ```\na\n\nb\n``` ````

#### Scenario: Newlines at the edges are removed
- **WHEN** the user edits their message whose `formatted_body` is `<pre><code class="language-r">x</code></pre>`, from another client
- **THEN** the compose buffer contains ```` ```r\nx\n``` ````, with no empty line before or after it

#### Scenario: Paragraphs from another client
- **WHEN** the user edits their message with body `Hello!\n\nHow are you?` and `formatted_body` `<p>Hello!</p><p>How <b>are</b> you?</p>`
- **THEN** the compose buffer contains `Hello!\n\nHow **are** you?`

#### Scenario: Edit of an attachment with a caption
- **WHEN** the user edits an attachment message with filename `a.png` and content `nice view`
- **THEN** the compose buffer contains `nice view`

#### Scenario: Edit of an attachment without a caption
- **WHEN** the user edits an attachment message with filename `a.png` and content `a.png`
- **THEN** the compose buffer is empty

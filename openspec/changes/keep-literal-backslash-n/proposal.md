# Proposal

## Why

When sending, `neoment-markdown-to-html` ends with `(string-replace "\\n" "<br />" html)`. It replaces the two characters `\` and `n` with `<br />`, and it runs after code spans and fenced blocks are put back, so code is changed too. `C:\new` is sent as `C:<br />ew`, and `` `printf("hi\n")` `` as `<code>printf("hi<br />")</code>` (issue #177). Code with `\n` and Windows paths are common in technical chats, and other clients show the message broken.

## What Changes

- Remove the final literal `\n` → `<br />` replacement from `neoment-markdown-to-html`. Real newlines outside code already become `<br />` in an earlier step, so the replacement is not needed. Nothing earlier in the converter, and nothing that fills the compose buffer, turns a newline into a literal `\n`.
- A literal backslash followed by `n` is sent as typed, inside and outside code.
- Add regression tests for plain text, inline code and fenced code containing `\n`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `markdown-conversion`: the requirement "Block and inline formatting when sending" now says that only newlines outside code become `<br />`; a new requirement says a literal backslash followed by `n` is kept as typed, inside and outside code.

## Impact

- `neoment-markdown.el`: one line removed from `neoment-markdown-to-html`.
- `test/neoment-markdown-test.el`: new cases.
- Sent `formatted_body` changes only for messages that contain a literal `\n`, which were sent wrongly before.

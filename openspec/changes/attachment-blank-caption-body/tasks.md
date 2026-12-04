# Tasks

## 1. Blank-caption attachment content

- [x] 1.1 In `neoment-compose-message-content` (neoment-compose.el), when ATTACHMENT is non-nil and BODY is `string-blank-p`, use the attachment's `:filename` (if a non-blank string, else `"attachment"`) as the body, omit `format`/`formatted_body`, and do not derive mentions from it; keep reply-sender/kept-mentions handling. Use the same effective body for an edit's outer `"* "` fallback. Update the docstring. Verify with `make compile` (no warnings) and `make lint`.
- [x] 1.2 Add ERT tests in test/neoment-compose-test.el: empty caption → `body` is the filename and no `format`/`formatted_body`; whitespace/newline-only caption → same; non-blank caption unchanged (`format` and `formatted_body` present); attachment with no filename → `body` `attachment`; edit with blank caption → `m.new_content.body` is the filename with no `format`/`formatted_body` and outer `body` `* <filename>`; a reply with a blank caption still mentions the replied sender; every case serializes with `neoment-json-encode`. Verify with `make test`.
- [x] 1.3 Add an ERT test that runs `neoment-compose-send-and-close` in a compose buffer with an attachment and an empty buffer (stubbing `neoment-api-send-event`) and checks the sent content's `body` is the filename. Verify with `make test`.

## 2. Integration check

- [x] 2.1 Run `make all` (compile, lint, test) and confirm it passes.

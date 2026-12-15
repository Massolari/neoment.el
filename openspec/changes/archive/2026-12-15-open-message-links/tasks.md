# Tasks

## 1. Rendering support (`neoment-room.el`)

- [x] 1.1 Move the mention URL regexp inlined in `neoment-room--style-links` to a `defconst` `neoment-room--mention-url-regexp` and use it there. Verify with `make test` that the mention face tests in `test/neoment-room-test.el` still pass.
- [x] 1.2 In `neoment-room--message-lines`, add `neoment-reply-quote t` to the text of each reply quote line (the `quote-lines` strings, not the PROPERTIES plist). Add an ERT test in `test/neoment-room-test.el` that renders a reply and checks the quote lines have the property and the reply's own body line does not. Verify with `make test`.

## 2. Link collection and choice (`neoment-media.el`)

- [x] 2.1 Add `neoment-media--message-links` returning `(URL . TEXT)` pairs for the message at point, as in design.md (contiguous lines with the same `neoment-message` key; `neoment-link` runs; skip spoiler, emoticon, reply quote, `mxc://` and mention runs; TEXT = characters not `invisible neoment-markup`, trimmed, no properties; first occurrence of each URL wins). Add ERT tests in `test/neoment-media-test.el` using `neoment-media-test-buffer`: no links; one link with point on another word; links on two lines with point on the first line; two links in order; a duplicate URL; a mention, an `img:` emoticon and a `[Spoiler](<…>)` left out (and the spoiler content appears nowhere in the result); a reply quote link left out. Verify with `make test`.
- [x] 2.2 Add `neoment-media--choose-link (links)`: nil for none, the URL for one without prompting, else `completing-read` `Open link: ` (require match) over `URL` / `TEXT — URL` candidates with `identity` display and cycle sort metadata, mapped back to the URL; with an active minibuffer show `Open link cancelled: minibuffer is busy` and return nil. Add ERT tests that stub `completing-read` to record the collection (checking candidate strings, order, and that the metadata's `display-sort-function` is `identity`) and return a chosen candidate; that one link asks nothing; and the busy minibuffer case. Verify with `make test`.

## 3. `o` uses the message links

- [x] 3.1 In `neoment-room-open-attachment`, when the message has no attachment, choose a link with 2.1/2.2 and `browse-url` it; with no link show `No link or attachment on this message`. Update `neoment-media-open-special-cases` (expects the new message). Add ERT tests with `browse-url` stubbed: one link off point opens it; two links ask and open the chosen one; quitting (stubbed `completing-read` signals `quit`) opens nothing; link at point still opens without asking; a message with an attachment and a caption link opens the attachment; a message with only a mention shows the new message; a thread buffer (`neoment-room--setup-buffer` with a thread root id) opens the reply's link off point. Verify with `make test`.
- [x] 3.2 Update the `o` row of the room key table in `README.md` to say that off a link, on a message without attachment, `o` opens its only link or asks which link to open. Verify by reading the row.

## 4. `O` on links

- [x] 4.1 Add `neoment-media--open-url-with (url)` sharing the body of `neoment-media--open-with` (minibuffer guard, `dired-guess-shell-command` with prompt `Open <URL> with: ` and `(list url)`, empty command runs nothing, `Opening URL...`, `dired-do-async-shell-command` with `(list url)` in the media directory). Add a test like `neoment-media-open-with-shell-command-line` (only `shell-command` stubbed) checking the command line is `firefox <quoted URL>` for a URL with `?` and `&` in its query. Verify with `make test`.
- [x] 4.2 In `neoment-room-open-attachment-with`: a non-`mxc://` link at point (not a spoiler) goes to `neoment-media--open-url-with`; a message without attachment chooses a link as `o` does and runs it; no link shows `No link or attachment on this message`. Spoiler and location keep `No file to open here`. Update `neoment-media-open-with-no-file` (the link case now prompts with `Open https://example.org with: ` and downloads nothing; the no-attachment case expects the new message) and add tests for the chosen-link case and for a message with an attachment plus caption link (prompt names the file). Verify with `make test`.
- [x] 4.3 Update the `O` row of the room key table in `README.md` to include links (at point or chosen from the message). Verify by reading the row.

## 5. Integration

- [x] 5.1 Run `make all` (compile, lint, test) and verify it finishes with no warnings or failures.
- [ ] 5.2 Verify by hand in a running Emacs, keyboard only: on a message with two links and point on the sender line, `o` prompts in message order and opens the chosen one; `O` on the same message runs the chosen program on the URL; a spoiler's content never shows in the prompt; the same works in a thread buffer.

## Workflow follow-up

- Archive `open-attachment-with` before archiving this change: this change modifies its `Open with on targets without a file` requirement, which is not yet in `openspec/specs/media-attachments/spec.md`.
- Issue #214 (bare URL detection): once bare URLs carry `neoment-link`, they become candidates with no change here; add a test then.

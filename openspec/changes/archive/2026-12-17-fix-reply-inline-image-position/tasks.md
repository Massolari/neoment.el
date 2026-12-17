# Tasks

## 1. Tests first

- [x] 1.1 In `test/neoment-media-test.el`, next to `neoment-media-image-reply-quote-has-no-image`, add tests for the `Inline image placement in replies` scenarios of `specs/media-attachments/spec.md`, using `neoment-media-test-gui` and `neoment-media-test-buffer`: a reply that is an image to a text message (assert the exact line order `┃ Alice:`, `┃ hi`, the bubble line, then the image line, and that no line with `neoment-reply-quote` text follows the image line within the message), the same with a caption (image line before the caption line), and a reply image to an image (the quote has no image, the reply's image is right after its own bubble). Verify with `make test` that they fail before task 2.1.
- [x] 1.2 In the same file, add a test that `z` on the bubble line of a reply that is an image toggles that image (fraction 1.0, then back to the default), and that `z` on its header line (`┃ Alice:`) still does. Verify with `make test`.

## 2. Anchor the image to the bubble line

- [x] 2.1 In `neoment-room--message-lines` (`neoment-room.el`), when the message has an attachment, add the line property `neoment-image-anchor t` to the bubble line (the first body line) through its PROPERTIES, the same way `neoment-header` is added to the first line. Verify with a test in `test/neoment-room-test.el` that the bubble line of a plain image message and of a reply image carries it, a quoted bubble does not, and a message without attachment has none.
- [x] 2.2 In `neoment-media-add-images` (`neoment-media.el`), scan for `neoment-image-anchor` instead of `neoment-header` (keep the line-by-line stepping and its comment, reworded). Update the docstring of `neoment-media--place-image` ("below the line at MARKER"). Verify that the tests of 1.1 now pass and `neoment-media-image-line`, `neoment-media-image-async-order` and `neoment-media-image-stale-callbacks` still pass.
- [x] 2.3 In `neoment-media--image-key-at-point`, with HEADER also accept a line whose bol has `neoment-image-anchor`; update its docstring and `neoment-room-toggle-image-zoom`'s. Verify that the test of 1.2 and `neoment-media-image-zoom` pass.
- [x] 2.4 Reword the "header" wording in the docstrings of `neoment-media--start-above`, `neoment-media--show-image` and `neoment-media--reserved-lines` to "the line above the image (its attachment bubble line)", with no behavior change. Verify with `make compile` (no docstring warnings) and that `neoment-media-show-image` and the `neoment-media-start-above-*` tests still pass.

- [x] 2.5 Add `neoment-media--image-start` (and `neoment-media--message-header-start`): `neoment-media--show-image` starts the window at the message header line when header through image fits between the scroll margins, else at the bubble line, or at point's line when point is above the bubble. Verify with `neoment-media-image-reply-start` (start choice for each line of a reply, fitting and not, and `z` on the header line keeps point and starts at the header) and the existing `neoment-media-show-image*` tests.

## 3. Integration checks

- [x] 3.1 Run `make compile`, `make lint` and `make test`; verify all are clean, in particular the existing reply, attachment and inline image tests, and `openspec validate fix-reply-inline-image-position --strict`.

## Workflow follow-up

- Archive the change after review, syncing the `media-attachments` delta into the main specs.

# Tasks

## 1. Quote the attachment

- [x] 1.1 In the reply quote part of `neoment-room--message-lines` (`neoment-room.el`), when the replied message has an attachment, call `neoment-room--attachment-bubble` with it and the replied body text, push the bar, a space and the bubble after the `<sender>:` line, and feed the returned caption (or `""`) instead of the body to the existing line loop. Verify that the tests of 1.2 fail before this change and pass after it.
- [x] 1.2 In `test/neoment-room-test.el`, next to the emote quote tests, add tests for the scenarios of `specs/room-timeline/spec.md`: audio with an empty body (exact lines, the bubble has `neoment-decoration` and its bubble face), audio with a `Voice message` caption, audio with `filename` equal to the body (no extra line), an image with a caption, a redacted audio message, copying the quoted bubble line, and the empty-body case in a thread buffer render. Cover the not-loaded case with a stubbed event fetch that fills the `┃ …` placeholder. Verify with `make test`.
- [x] 1.3 In `neoment-room--attachment-bubble`, show each run of newlines in the file name as one space, keeping the comparison of `filename` and body on the original values. Verify with a test of the message bubble and its quote that fails before this change.

## 2. Integration checks

- [x] 2.1 Run `make compile`, `make lint` and `make test`; verify all are clean, in particular the existing reply, emote, notice and attachment tests.

## Workflow follow-up

- Archive the change after review, syncing the `room-timeline` delta into the main specs.

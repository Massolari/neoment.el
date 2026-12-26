# Tasks

## 1. Encryption check and send guard

- [x] 1.1 Move `neoment-media--with-room-encryption`, its two tables and `neoment-media--call-all` to `neoment-http.el` as `neoment-api-with-room-encryption` and friends, as in design decision 2 (room-changed hook, `eq` in-flight entry, 60 s timeout, tables cleared on client reset and HTTP shutdown). Update `neoment-media.el` and its tests. Verify that the URL preview tests pass, with new tests for: a late answer after a reset is dropped, a 404 without `M_NOT_FOUND` leaves the value unknown.
- [x] 1.2 Add the shared texts to `neoment-client.el` and `neoment-api-check-can-send` to `neoment-http.el`, and make `neoment-api-send-event` use it. Mark the rooms of existing send tests as unencrypted. Verify with ERT tests: encrypted sends no request and gives the error; unencrypted sends one request synchronously; unknown fetches first, then sends on `404 M_NOT_FOUND`, and refuses on 200, 500, 403 and a network error; two waiting sends share one fetch and go out in order; a room left during the fetch gets nothing. Check that `grep -n '"send"' neoment*.el` shows only `neoment-api-send-event`.
- [x] 1.3 Test the exempt paths in an encrypted room: a redaction, removing a reaction, a state event, a receipt, read markers and typing each send their request. Verify with one ERT test per path.

## 2. Commands and compose

- [x] 2.1 Add the known-encrypted test to `neoment-room--ensure-can-post`, `neoment-room--ensure-can-react`, `neoment-room-react`, `neoment-room-poll-vote` and `neoment-room--poll-end-refusal`. Verify with ERT tests that each of `RET`, `r`, `e`, `t`, `S`, `u`, `U`, `a`, `A`, `Q`, a new reaction from its bubble and ending a poll shows the refusal, prompts for nothing, opens nothing and sends nothing; that `t` on a thread still opens it; and that removing an own reaction works.
- [x] 2.2 Refuse in `neoment-compose-send-and-close` before any echo or sending state. Verify with ERT tests for a new message and an edit whose room became encrypted while composing: refusal shown, buffer and text kept, no echo, no request.
- [x] 2.3 Test the unknown case end to end: a new message shows one echo being sent, is sent once with the echo's transaction id after the 404, and becomes not sent with its reason on 200 and on failure; `y` then fetches again after a failure and is refused once encrypted; `y` and `C-c C-c` during the fetch send nothing; an edit's buffer becomes editable with its text after a refusal; a logout during the fetch puts the text in `*neoment-unsent*`. Fix what the tests show.
- [x] 2.4 Check in `neoment-media--upload-and-compose` before `neoment-media-upload`. Verify with ERT tests for `u` and `U`: no `/upload` request in an encrypted room, nor in an unknown room whose fetch answers 200 or fails; one upload after a 404.
- [x] 2.5 Refuse forwarding to a known encrypted room after the choice, without the `Message forwarded` text or opening the room. Verify with an ERT test, and one for a room of unknown encryption that turns out encrypted (failed echo in the target room).

## 3. Placeholders

- [x] 3.1 Add the `undecryptable` slot, the face `neoment-undecryptable`, the conversion in `neoment-events-event-to-message`, and the `m.room.encrypted` branch of `neoment-events-handle` through `neoment-events--handle-message`, with the relation and `state_key` rules. Verify with ERT tests: id, sender, time and text from sync, history, a gap page, `/context`, a thread page and a room preview; the same event twice gives one message; a stray `body` is never shown; encrypted `m.replace`, `m.annotation` and `m.reference` add nothing but keep their raw event; activity, unread state and thread counts.
- [x] 3.2 Ignore plaintext edits of placeholders (live, bundled, quote), copy the flag in `neoment-events--fill-message`, handle redaction (live, arrived redacted, untracked room) and extend `neoment-room--relation-target`. Verify with an ERT test for each, plus: a plaintext reaction attaches to a placeholder, a reply to an unloaded encrypted event shows its quote, and an encrypted reference in a dropped window is handled again when the window is reloaded.
- [x] 3.3 Save and load `is_undecryptable`. Verify with ERT tests: round trip, and an older cache loads false.
- [x] 3.4 Render the face in the body and in quotes. Verify with ERT tests of the rendered text, including a thread buffer and an expanded quote.
- [x] 3.5 Refuse editing and forwarding a placeholder, and leave its text out of the report confirmation. Verify with ERT tests for `e` on an own placeholder in a room of unknown encryption, `w`, and `!`, and that `V`, `d` and `x` work on one.

## 4. Room list, notifications and indicators

- [x] 4.1 Show `Encrypted message` in `neoment-rooms--preview-lines` and in the notification body. Verify with ERT tests: the three preview styles, a restored room, a candidate, the stored-message fallback, and that an event with a plaintext `body` does not leak it.
- [x] 4.2 Add the `Encryption:` line and its fetch on open to the room info buffer, and ` [encrypted]` to the room and thread header lines. Verify with ERT tests for the three values, an invite (no line), a re-render after the fetch, and the header with a call and a topic.

## 5. Documentation and pantalaimon

- [x] 5.1 Test password login through a local pantalaimon (`http://localhost:8009`) as described in design decision 7, with containers, throwaway users and no real account, and a separate Emacs profile (`emacs -Q` with its own `user-emacs-directory`). Remove the containers afterwards. Verify by listing, in the PR description, the version and the result of each item: login, live messages, history, permalink, thread, media, and the refused send. If it cannot be run, say so there.
- [x] 5.2 Update the README: "Not supported"; a short "Encrypted rooms" section (placeholders, refused sending, what stays allowed, the unknown case, the indicators, pantalaimon as an unsupported and archived project that needs deprecated libolm, has no verification and only reads); the notes on encrypted calls and polls. State only results from 5.1, and say "not tested" for the rest. Verify by reading each claim against 5.1 and the tests.

## 6. Integration checks

- [x] 6.1 Run `make compile lint test` and verify that all pass with no warnings.
- [x] 6.2 Run `openspec validate --all --strict` and verify that it passes.

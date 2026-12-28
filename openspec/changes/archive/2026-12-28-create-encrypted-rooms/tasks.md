# Tasks

"ERT" means tests run with `make test`. `make compile` and `make lint` must pass after each group. The tests run without a helper by default (`test-helper.el`); tests with one bind `neoment-crypto-program` to a program that exists, such as `sh`.

## 1. Direct messages

- [x] 1.1 Add the constant `neoment-api-encryption-event` and the argument ENCRYPTED of `neoment-api-create-dm` to `neoment-http.el`, and pass `(neoment-encryption-installed-p)` in `neoment--open-or-create-dm` (design decisions 1 and 5). Verify with ERT: with the helper, `neoment-join`, `neoment-direct-message` and "Open direct message" send the exact JSON with the event, also when `neoment-crypto-status` is `starting` or `off`; without it, and with `neoment-crypto-program` nil, the body is the same as before; an existing DM opens without a request.
- [x] 1.2 Update the docstrings of `neoment--open-or-create-dm` and `neoment-direct-message`, and the README entries of `neoment-join` and `neoment-direct-message`: new DMs are encrypted when the helper is installed. Verify by reading them against the room-membership delta.

## 2. Rooms

- [x] 2.1 Append the event in `neoment-create--room-body` when `:encrypted` is non-nil (design decision 5). Replace the test `neoment-create-body-unencrypted`. Verify with ERT: the exact JSON of an encrypted invite-only room outside and inside a space and of a room for space members; no `m.room.encryption` without `:encrypted`.
- [x] 2.2 Add `neoment-create--read-encrypted` and call it in `neoment-create--read-answers` after the join choice, except for public rooms (design decisions 2 to 4). Let `neoment-create-test-answers` answer the question, taking the default when the test gives no answer. Verify with ERT: the prompt and default with the helper ready, starting, off, missing and disabled; `yes`, `no` and the default; the warning with and without the install hint, `y`, `n` followed by the second question, and `C-g` at both questions with no request; no question for a public room; the question for `i` and `s` in a space.
- [x] 2.3 Verify with ERT that `neoment-create-space` and `neoment-space-create-subspace` with an installed helper ask nothing about encryption and send no `m.room.encryption`, for each visibility.
- [x] 2.4 Update the docstrings of `neoment-create-room`, `neoment-create--read-answers` and the commentary of `neoment-create.el`. In the README, correct the entry of `neoment-create-room` ("Created rooms are not encrypted") and say in "Encrypted rooms" which new rooms and DMs are encrypted, that this cannot be turned off later, that public rooms, spaces and existing DMs are left as they are, and that `neoment-crypto-program` set to `nil` gives unencrypted DMs. Verify that `grep -n "not encrypted" README.md` finds nothing about created rooms.

## 3. Integration

- [x] 3.1 Check the key sequence in an interactive Emacs with the requests stubbed: `n RET` gives `no`, `RET` the default, `C-g` cancels. Verify that each gives the expected request, or none.

## Workflow follow-up

- Manual check by the user: a DM and a room created from Neoment show as encrypted in Element, and a message sent from Neoment is readable there.

# Tasks

## 1. Encoder: serialize decoded arrays

- [x] 1.1 Add failing ERT tests to `test/neoment-foundation-test.el` (JSON section). Each test round-trips decoded JSON through `neoment-json-encode` and checks the exact output: an array of objects (`{"c":{"m.url_previews":[{"matched_url":"https://t.me/iv?rhash=x&url=y"}]}}`), arrays of strings, numbers and booleans (`["@a:s","@b:s"]`, `[1,2]`, `[true,false]`), and nested arrays of objects holding arrays of objects. Verify they fail today with `make test`.
- [x] 1.2 Rewrite `neoment-json--normalize` in `neoment-http.el` as Decision 2 of design.md describes. A non-empty list is an object only when every element is a cons whose `car` is a string or a non-nil symbol: intern string keys and normalize values. Any other non-empty list becomes a vector with its elements normalized. Vectors are still normalized element by element, and `nil` stays the empty object. Update the docstrings of `neoment-json--normalize` and `neoment-json-encode` to say that lists which are not alists are arrays. Verify that the 1.1 tests and the existing `neoment-json-false-versus-empty-array` test pass with `make test`.
- [x] 1.3 Add an ERT test showing that hand-built input keeps its output: an alist with string keys and `t`/`:false` values, and a vector of alists (as in notification settings `conditions`). Verify it passes with `make test`.

## 2. Show event (`V`) regression

- [x] 2.1 Extend `neoment-actions-show-event` in `test/neoment-actions-test.el`, or add a test next to it. Store an event whose content holds `m.url_previews` `[{"matched_url": ...}]` (decoded form: a list of alists) and `m.mentions.user_ids` as a list of strings. Press `V` (`neoment-room-show-event`). Assert that no error is signaled, that the `Event: <id>` buffer contains `"matched_url": "https://t.me/iv?rhash=x&url=y"` inside an array, and that it contains the `user_ids` array. Verify with `make test`.

## 3. Integration checks

- [x] 3.1 Run `make compile` and `make lint` and verify they finish with no warnings or errors.
- [x] 3.2 Run the full `make test` suite and verify all tests pass, including the compose, actions and storage tests that encode hand-built JSON.

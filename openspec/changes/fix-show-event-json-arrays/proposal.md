# Proposal

## Why

Pressing `V` (show event) fails with `Wrong type argument: symbolp, (matched_url . "...")` on some messages (issue #135). Events are decoded with JSON arrays as Lisp lists (`neoment-json-decode`), but `neoment-json-encode` only knows vectors as arrays. When it re-encodes a stored event, `neoment-json--normalize` treats any list whose first element is a cons as an alist. `json-serialize` then reads the list as a plist and fails. This affects every event that holds a JSON array of objects (like `m.url_previews` with `matched_url`). It also affects arrays of strings, numbers or booleans (like `m.mentions.user_ids`). The raw-event view must work for any event shape.

## What Changes

- `neoment-json-encode` serializes decoded JSON faithfully: a list is a JSON object only when it is an alist (every element is a cons whose key is a string or a symbol). Any other non-empty list is a JSON array, and its elements are normalized recursively. Today these lists either fail or come out with the wrong shape.
- `V` (`neoment-room-show-event`) works for events with arrays of objects, strings, numbers, booleans and nested arrays and objects.
- Regression tests cover the encoder round-trip and the `V` command for the event shape in issue #135.
- No special case for `matched_url` or any other key.

## Capabilities

### New Capabilities

### Modified Capabilities
- `message-actions`: the "Show raw event" requirement gains the guarantee that any stored event can be shown, including events with JSON arrays (of objects or of scalars). It adds scenarios for these shapes.

## Impact

- `neoment-http.el`: `neoment-json--normalize` (used by `neoment-json-encode`).
- `neoment-room.el`: `neoment-room-show-event` (behavior fixed, code probably unchanged).
- Every other caller of `neoment-json-encode` (HTTP request bodies, `neoment-storage-write-json`) builds arrays as vectors and objects as alists. Their output does not change. Lists that used to make serialization fail now serialize as arrays.
- Tests: `test/neoment-foundation-test.el` (JSON) and `test/neoment-actions-test.el` (show event).

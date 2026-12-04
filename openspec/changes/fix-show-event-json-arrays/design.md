# Design

## Context

See proposal.md (Why) for the motivation.

- `neoment-json-decode` (`neoment-http.el:55-62`) parses with `:object-type 'alist :array-type 'list :null-object nil :false-object :false`. Objects become alists with **symbol** keys. Arrays become **lists**. `[]`, `{}` and `null` all become `nil`.
- `neoment-json-encode` (`neoment-http.el:75-80`) runs `neoment-json--normalize` (`neoment-http.el:64-73`) and then `json-serialize`. Normalize recurses into vectors. A list whose `car` is a cons counts as an alist: each element's `car` is the key, and a string key is interned. Any other list is returned unchanged.
- `json-serialize` treats a list whose first element is a cons as an alist and any other list as a plist. Its keys must be symbols.
- Failure path for issue #135: `"m.url_previews": [{"matched_url": "..."}]` decodes to `(m.url_previews ((matched_url . "...")))`, so the value is a list holding one alist. Normalize sees a list whose `car` is a cons and maps over it as an alist. The element `((matched_url . "..."))` keeps its non-string `car` `(matched_url . "...")` as the "key". `json-serialize` then signals `wrong-type-argument symbolp (matched_url . "...")`. The error comes from `neoment-room-show-event` (`neoment-room.el:1660`).
- Reproduced in batch Emacs (`emacs -Q --batch -L .`, `(neoment-json-encode (neoment-json-decode ...))`):
  - `[{"matched_url":"..."}]` gives `(wrong-type-argument symbolp (matched_url . "..."))`, the exact error from the issue.
  - `["x","y"]` gives `(wrong-type-argument symbolp "x")`. `[1,2]` and `[[1,2]]` give `(wrong-type-argument symbolp 1)`. `[true]` gives `(wrong-type-argument consp nil)`.
  So `V` fails on **any** event that holds a non-empty array, not only on URL previews.
- Code that builds JSON by hand already uses vectors for arrays (compose, notification settings, storage `vconcat`) and alists for objects, with symbol keys and sometimes string keys (UI state uses folder names as keys).

## Goals / Non-Goals

**Goals:**
- `neoment-json-encode` accepts anything `neoment-json-decode` returns and serializes it with the same array and object structure.
- Code that builds JSON by hand (vectors and alists) gives byte-for-byte the same output as today.

**Non-Goals:**
- Changing how events are decoded (for example switching to `:array-type 'array`). That would affect every `alist-get`/`dolist`/`mapcar` over event data across the code base.
- Keeping the raw JSON string of each event just for display, which would double memory per event.
- Telling `[]`, `{}` and `null` apart. The decoder already turns all three into `nil`, so `V` keeps showing them as `{}`. This is a known limitation and does not throw.

## Decisions

1. **Fix it in `neoment-json--normalize`, not in `neoment-room-show-event`.** The encoder is shared with storage and HTTP bodies, so any caller that passes decoded data back in has the same bug. One fix covers all of them. Alternative considered: a converter used only by show-event. Rejected because it leaves the encoder broken for other decoded input.

2. **Classify lists with an explicit alist test.** A non-empty proper list is an object only when **every** element is a cons whose `car` is a string or a symbol. `nil` is accepted as a key because the decoder turns the JSON key `"nil"` into the symbol `nil` (`{"nil":1}` decodes to `((nil . 1))`). Any other non-empty proper list is an array: convert it to a vector and normalize each element recursively. An improper list that is not an alist (for example `(1 2 . 3)`) signals `(error "Cannot encode %S as JSON" object)` instead of failing inside `mapcar` with an obscure error. `nil` stays `nil` (the empty object, as today). Inside objects, string keys are still interned and values are normalized recursively.
   - Arrays of objects: the elements' `car`s are conses, so the list is an array. This fixes #135.
   - Arrays of scalars (strings, numbers, `t`, `:false`, `nil` inside): at least one element is not a cons, so the list is an array.
   - Rejected alternative: checking only the first element (today's approach). It cannot tell arrays of objects from objects.

3. **Accept a narrow ambiguity.** A decoded array whose elements are all arrays starting with a string or symbol (for example `[["a","b"]]`, which decodes to `(("a" "b"))`, or `[[true,1]]`) looks exactly like an alist. Because `nil` keys are accepted (Decision 2), this also covers inner arrays that start with `null`: `[[null,1]]` decodes to `((nil 1))` and is serialized as `{"nil":[1]}`. It is serialized as an object (`{"a":["b"]}`) instead of an array of arrays. It does not error. Matrix event schemas do not use arrays of arrays with leading strings, and the decoded form carries no information to tell the two apart. Fixing it would need a different decoding (see Non-Goals).

## Risks / Trade-offs

- [Some hand-built caller passes a plist or a list meaning something else to `neoment-json-encode`] → The audit found none. Arrays are built with vectors, objects with alists, and plists go through `neoment-storage--plist-to-alist` first. Plists are a behavior change: before this change `json-serialize` accepted a plist such as `(:a 1 :b 2)` and wrote it as an object; now it is not an alist, so it becomes an array and `json-serialize` rejects its keyword elements. No current caller passes a plist, and the `neoment-json-encode` docstring now says plists are not accepted. Other lists that are not alists (arrays of scalars or of objects) errored before this change, so turning them into arrays cannot break a working path. The existing test `neoment-json-false-versus-empty-array` and the compose/actions JSON tests guard the hand-built paths.
- [Every element of every list is scanned, so encoding costs a bit more] → Events are small. The cost is linear and dominated by `json-serialize` and `json-pretty-print-buffer`.
- [Array-of-arrays ambiguity (Decision 3)] → Documented. It shows a slightly wrong shape and never errors.

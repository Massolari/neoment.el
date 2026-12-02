# Tasks

## 1. Validate attachment info in event parsing

- [x] 1.1 In `neoment-events.el`, add field validators next to the helpers (for example `neoment-events--positive-int` for `natnump` and `> 0`, and `neoment-events--natnum` for `natnump`). Refactor `neoment-events--thumbnail` to use the positive-int validator for `w`/`h`. Verify the existing `neoment-events-attachment-thumbnails` test still passes (`make test`).
- [x] 1.2 Rewrite `neoment-events--attachment` so it no longer binds `info` with `alist-get`. Read every field through `(neoment-events--get content 'info <field>)` and keep `mimetype` only when `stringp`, `w`/`h` only when positive integers, and `size`/`duration` only when `natnump`. Update its docstring to state these rules. Verify `neoment-events-attachments` still passes unchanged.
- [x] 1.3 Add an ERT test `neoment-events-attachment-malformed-info` to `test/neoment-events-test.el`, written in the style of `neoment-events-attachments`, covering the spec scenarios: `info` of `"x"`, `5`, `t` and `("a")` for m.image, m.file, m.audio and m.video (attachment present with the mxc url, every info field nil, and no error); an m.sticker with `info` `"x"`; `info` of `:false`; `w`/`h` of `"10"`, `:false`, nil, `0`, `-5` and `1.5` giving nil; `size`/`duration` of `"1"`, `-1`, `1.5` and `:false` giving nil, while `0` is kept (also for m.file `size`); and `mimetype` `3` or `:false` giving nil. Verify with `make test`.
- [x] 1.4 Add a test to `test/neoment-events-test.el`: an edit (`m.new_content`) whose `info` is `"x"` and whose mxc `url` is valid applies without error and gives an attachment with nil info fields. Verify with `make test`.

## 2. Sync batch keeps going

- [x] 2.1 Add an ERT test to `test/neoment-sync-test.el` that uses `neoment-sync-test` and `neoment-sync-test-state-sync` to call `neoment-sync-process` on one response whose timeline has an `m.image` with `"info":"x"` followed by an `m.text` message. Assert that it signals no error and that `neoment-room-get-message` finds both events in `!r:s`. Verify that it fails before task 1.2 (if run in that order) and passes with `make test`.

## 3. Defensive inline image sizing

- [x] 3.1 In `neoment-media.el`, change `neoment-media-image-size` so that `image-width`/`image-height` cap the size only when `(and (numberp x) (>= x 1))`. Otherwise use the window limit. Update the docstring. Verify by the test in 3.2.
- [x] 3.2 Extend the `neoment-media-image-size` test in `test/neoment-media-test.el` (same `cl-letf` stubs: 960x200 limits at fraction 0.2) with `"300"`/`"100"` and `0`/`-5` giving `(960 . 200)` and `:false` and `0.5` giving the window limit, while `300`/`100` still gives `(300 . 100)`. Verify with `make test`.

## 4. Stale values when forwarding

- [x] 4.1 In `neoment-compose.el`, make `neoment-compose-msgtype` treat a mimetype that is not a string as nil (`m.file`). In `neoment-room-forward`, pass on `:mimetype` only when it is a string and `:size` only when it is a natnum. Add tests in `test/neoment-compose-test.el` and `test/neoment-actions-test.el` for a saved attachment with a malformed mimetype and size. Verify with `make test`.

## 5. Integration checks

- [x] 5.1 Run the full suite and the linter (`make compile`, `make lint` and `make test`) and verify all three pass with no new warnings.

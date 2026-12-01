## 1. Shared mxc parsing

- [ ] 1.1 In `neoment-events.el`, add `neoment-events--mxc-regexp` (`\`mxc://\([^/?#]+\)/\([^/?#]+\)\'`) and make `neoment-events-mxc-p` and `neoment-events-mxc-to-url` both use it, per design decision 1-2. Verify with new ERT cases in `test/neoment-events-test.el`: `mxc://s/abc` is accepted and maps to `<hs>/_matrix/client/v1/media/download/s/abc`; `mxc://s/`, `mxc://s/?x`, `mxc://s/#a`, `mxc://s/abc?x`, `mxc://s/a/b`, `mxc:///abc`, `https://s/abc`, `nil` and `5` are rejected by both helpers (mxc-p nil, mxc-to-url nil with an explicit homeserver).
- [ ] 1.2 Add an ERT case for the "Thumbnail with a malformed mxc URL" scenario: an `m.video` with valid `url`, `thumbnail_info` and `thumbnail_url` `mxc://s/?x` yields an attachment whose `:thumbnail` is nil. Verify it fails on the old code and passes on the new one.
- [ ] 1.3 Add an ERT case for "Attachment with a malformed mxc URL": an `m.image` with `url` `mxc://s/#a` has no attachment.

## 2. Checks

- [ ] 2.1 Run `make test` and verify all existing tests still pass (existing fixtures use `mxc://s/<id>`, which stays valid).
- [ ] 2.2 Run the byte-compile and lint targets from the `Makefile`; verify no new warnings.

## Workflow follow-up

- PR description must include "Closes #33".
- Archive the change after review and merge.

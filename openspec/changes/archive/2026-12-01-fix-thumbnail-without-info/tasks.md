# Tasks

## 1. Thumbnail without thumbnail_info

- [x] 1.1 Change `neoment-events--thumbnail` in `neoment-events.el` to require only an mxc `info.thumbnail_url`, reading `info` and `thumbnail_info` through `neoment-events--get` (so a non-object gives no thumbnail or no size) and keeping `w`/`h` only when positive integers and `mimetype` only when a string; verify with the "Video thumbnail without thumbnail_info" and "Location thumbnail without thumbnail_info" tests in `test/neoment-events-test.el`
- [x] 1.2 Extend the existing video attachment test to check width 1, height 2 and mimetype `image/jpeg`, and add tests for a string `thumbnail_info`, for `w` `"1"` / `h` nil (no error, no size), and for a missing or non-mxc `thumbnail_url` (no thumbnail); verify they pass with `make test`
- [x] 1.3 Add a `test/neoment-media-test.el` case where a video thumbnail without size is picked by `neoment-media--image-attachment` and sized by `neoment-media-image-size` with the window limits; verify it passes

## 2. Wrap up

- [x] 2.1 Run `make` (compile, lint, test) and verify it passes with no new warnings
- [x] 2.2 Run `openspec validate fix-thumbnail-without-info --strict` and verify it passes

## Workflow follow-up

- Reference the issue in the PR body: "Closes #34".
- Archive the change after review and sync the `matrix-events` spec.

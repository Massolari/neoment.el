# Tasks

## 1. Preview fallback

- [x] 1.1 In `neoment-rooms.el`, add `neoment-rooms--attachment-label (message attachment)` before `neoment-rooms--preview-lines`, returning `Sticker` when `neoment-message-is-sticker` is non-nil, else `Image`/`File`/`Audio`/`Video`/`Location` by `:type` and `File` for any other type (design.md, decision 1). Verify with `make compile`.
- [x] 1.2 In `neoment-rooms--preview-lines`, replace the `:filename` branch with an attachment branch: `<icon of :type, or file> <filename>` when `:filename` is a non-empty string, else `<icon> <label>` from 1.1. Leave truncation, faces and the display styles unchanged. Verify with `make compile lint`.

## 2. Tests

- [x] 2.1 In `test/neoment-rooms-test.el`, add a test next to `neoment-rooms-previews` (e.g. `neoment-rooms-preview-attachment-label`, comment `;; ... (#274).`): with the last message's content `""`, check that a sticker (`is-sticker` t, attachment `(:type image :mimetype "image/webp")`) gives `"    │ " + (neoment-icon 'image) + " Sticker"`; an attachment with no filename of each type `file`, `audio`, `video`, `location` gives its icon and `File`/`Audio`/`Video`/`Location`; an `image` that is not a sticker gives `Image`; an attachment with `:filename ""` gives the label. Keep the existing `cat.png` assertion passing. Verify with `make test`.

## 3. Integration

- [x] 3.1 Run `make compile lint test`; all pass.

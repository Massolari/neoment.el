# Tasks

## 1. Emoji table from Emacs's emoji data

- [x] 1.1 Rewrite `neoment-emoji-list` to build `(LABEL . EMOJI)` from `emoji--all-bases` after a guarded `(require 'emoji nil t)` + `emoji--init`, in hash insertion (CLDR) order, keeping graphic-frame entries whose first character is displayable; verify with `make test` that a new test finds 😀 first and 😮‍💨 present
- [x] 1.2 Change `neoment-emoji-label-for` to take the emoji as a string and keep the name normalization; verify tests for `😄 :grinning_face_with_smiling_eyes:`, `🇧🇷 :flag_brazil:` and nil for `custom`
- [x] 1.3 Add the fallback that builds the table from `ucs-names` filtered by `char-script-table` = `emoji` when `emoji.el` data is unavailable, and remove `neoment-emoji-ranges` / `neoment-emoji--in-ranges-p`; verify with a test that stubs the emoji data away and gets more than 500 entries including 👍
- [x] 1.4 Add the heart tests: the table key for `❤️ :red_heart:` is U+2764 U+FE0F, `neoment-emoji-label` of U+2764 U+FE0F is `❤️ :red_heart:`, and reacting with `a` on a message holding another user's ❤️ sends that key and renders one ❤️ bubble with count 2; verify they pass with `make test`
- [x] 1.5 Update `neoment-actions-emoji-table` and the `neoment-room-react-emoji` test in `test/neoment-actions-test.el` to the new labels, and update the commentary of `neoment-emoji.el`; verify `make test` and `make compile` pass

## 2. Emoji completion in the compose buffer

- [x] 2.1 Add `neoment-compose-emoji-capf` (trigger regexp per design, substring candidates `:<name>:`, emoji annotation, `neoment-emoji` category, `:exclusive 'no`) and register it in `neoment-compose-mode` next to the mention capf; verify tests in `test/neoment-compose-test.el` that `lol :joy` offers `:face_with_tears_of_joy:` and `:cat_with_tears_of_joy:` with 😂/😹 annotations and that `:smi` at line start offers candidates
- [x] 2.2 Add the `:exit-function` that replaces `:name` / `:name:` with the emoji key; verify tests that `nice :thumbs` + `:thumbs_up:` yields `nice 👍` and `:red_he` + `:red_heart:` inserts U+2764 U+FE0F
- [x] 2.3 Add trigger tests showing the capf returns nil after `10:30`, `https://ex`, `:D` and `:)`, and that the mention capf still completes `@ali`; verify with `make test`
- [x] 2.4 Document `:` emoji completion next to `@` mention completion in `README.md`; verify the README describes the trigger and that the emoji itself is inserted

## 3. Integration

- [x] 3.1 Run `make all` (compile, lint, test) and verify it finishes with no warnings or failures
- [ ] 3.2 In a GUI Emacs, open a compose buffer, type `:joy`, complete with `C-M-i`, and react with `a` picking `❤️ :red_heart:`; verify 😂 is inserted and the heart joins an existing Element ❤️ bubble

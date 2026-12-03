# Tasks

## 1. Record and persist shortcodes

- [ ] 1.1 Add the `reaction-shortcodes` slot (alist KEY -> SHORTCODE) to `neoment-message` in `neoment-client.el`, and verify `make compile` has no warnings
- [ ] 1.2 In the `m.reaction` branch of `neoment-events.el`, record the shortcode for mxc keys (`shortcode`, else `com.beeper.reaction.shortcode`; trimmed; reject non-strings, empty values and control characters; first one wins; fill when missing). Verify with new tests in `test/neoment-events-test.el` covering every scenario of matrix-events "Custom reaction shortcodes" except the redaction one
- [ ] 1.3 Make `neoment-events--remove-reaction` drop the key's shortcode when it removes the key. Verify with the "Shortcode dropped with the last reaction" test, for both a tracked room and an untracked kept message
- [ ] 1.4 Save and load `reaction_shortcodes` in `neoment-storage.el` (a missing field loads as nil). Verify with tests for the session-management scenarios "Shortcode survives a restart" and "Older cache without shortcodes"

## 2. Labels in the reaction line

- [ ] 2.1 Add `neoment-room--reaction-label` (design decision 3) and use it in `neoment-room--reaction-line`. Add `:shortcode` to the `neoment-reaction` plist, and put `neoment-reaction-image` (value: key) on the label characters of mxc bubbles only. Verify with `test/neoment-room-test.el` tests for every room-timeline "Custom reaction label" scenario and "Custom reaction never shows its URL", and confirm the existing 👍 bubble tests still pass
- [ ] 2.2 Update `neoment-media-popup-text` to use the normalised full shortcode or `Custom emoji` for mxc keys. Verify with `test/neoment-media-test.el` tests for "Custom reaction title" and "Custom reaction without shortcode", in both the popup and echo-area paths
- [ ] 2.3 Make `neoment-media--mxc-at-point` use the shortcode without colons as the reaction title. Verify with tests for both media-attachments "Custom reaction file name" scenarios (`party.png`, and the sanitised key without a shortcode)

## 3. Inline images

- [ ] 3.1 Add the `neoment-reaction-images` defcustom (boolean, default t) to `neoment-config.el`, and verify `make compile` and `make lint` pass
- [ ] 3.2 Add `neoment-media--reaction-image` (sizing per design decision 5, `image-supported-file-p` check, buffer-local cache keyed by `(key . frame-char-height)`). Verify with a test that a cached PNG gives an image with `:height` equal to `frame-char-height` and `:ascent center`, and that an unsupported file gives nil
- [ ] 3.3 Add `neoment-media--add-reaction-images` and `neoment-media--apply-reaction-image` (design decisions 4 and 6), and call it from `neoment-media-add-images`, gated by the option, a graphical frame and `display-images-p`. Verify with tests that stub `neoment-media-image-file` and `display-graphic-p`: a cache hit puts `display` on the label run of every bubble with that key, and not on the count; one request per distinct key; a stale tick changes nothing; point and `window-start` don't move
- [ ] 3.4 Cover the fallbacks: a download error or nil image leaves the label with no `display` and calls no `message`; terminal frames and the option nil make no `neoment-media-image-file` call. Verify with tests for the "Download fails", "Unsupported format", "Terminal frame" and "Option off" scenarios

## 4. Popup animation

- [ ] 4.1 In the posframe path of `neoment-media--show-popup`, animate multi-frame images with `image-animate`, keep a reference to the image, and stop it in `neoment-media--hide-popup` and `neoment-media-shutdown`. Verify with a test that stubs `image-multi-frame-p` and `image-animate`, checking that hiding the popup stops the animation, and confirm by hand in a GUI frame with an animated custom reaction

## 5. Toggle at point and sending shortcodes

- [ ] 5.1 Add `neoment-room-reaction-map` (RET and `<mouse-1>` bound to `neoment-room-toggle-reaction-at-point`) as the `keymap` property of each bubble. Verify with `test/neoment-actions-test.el` tests for "Join a custom reaction", "Leave a reaction" and "RET off a bubble"
- [ ] 5.2 In `neoment-room-react`, add `shortcode` and `com.beeper.reaction.shortcode` to the sent content when the key is mxc and the message records a shortcode. Verify with tests for "Custom reaction sent with its shortcode" and "Emoji reaction carries no shortcode"
- [ ] 5.3 Document RET on a reaction bubble in the room keys table of `README.md`, the shortcode/image behaviour next to the existing reaction popup paragraph, and `neoment-reaction-images` in the options table. Verify that the README describes exactly the behaviour the tests check

## 6. Integration

- [ ] 6.1 Run `make all` (compile, lint, test) and verify that it passes with no new byte-compile warnings
- [ ] 6.2 Check by hand in a GUI Emacs, on a room with custom-emoji reactions, that the bubbles show images one line tall with no flash for cached images, that `n`/`p`, isearch, the popup, `o` and RET work from the keyboard, and that `emacs -nw` shows `:shortcode:` labels or the image icon and never an `mxc://` URL

## Workflow follow-up

- Archive the change after review, which syncs the deltas into the main specs.

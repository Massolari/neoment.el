# Design

## Context

See proposal.md for the motivation. Relevant current state:

- `neoment-message-reactions` is an alist `KEY -> ((EVENT-ID . SENDER) ...)`. Many places read `(cdr entry)` as the sender (rendering, toggling, redaction, storage, tests). The `m.reaction` handler (`neoment-events.el`, the `"m.reaction"` branch) reads only `m.relates_to` and drops the rest of the content.
- `neoment-room--reaction-line` builds each bubble with `neoment-faces-bubble` and adds the text property `neoment-reaction (:key :senders)`. The hover popup, `o` (`neoment-media--mxc-at-point`) and tests all rely on that property.
- `neoment-room.el` does not depend on `neoment-media.el`. After every render it calls `neoment-room-image-function`, which `neoment-media.el` sets to `neoment-media-add-images`. That function places inline attachment images, using `neoment-media--render-tick` to drop images that finish downloading after a newer render.
- `neoment-media-image-file` downloads an mxc URL to a content-addressed file (`image-<sha256 prefix>`) in the media directory. It returns at once when the file exists and merges concurrent downloads of the same file. The popup already uses it for custom reactions.

## Goals / Non-Goals

**Goals:**
- The bubble never shows a raw `mxc://` URL, in any frame.
- In GUI frames the emoji image appears without the layout jumping: one line tall, and patched in place without moving point.
- Every keyboard path keeps working on the bubble: point, `n`/`p`, isearch, the popup, `o`, and the new RET toggle.

**Non-Goals:**
- Animating inline images.
- Reading image packs (MSC2545) or offering custom emoji in the `a` prompt.
- Changing how `m.sticker` events are shown.
- Fixing the `.png` extension that `o` uses for every emoticon and reaction.

## Decisions

### 1. Shortcodes live in a separate message slot

Add `reaction-shortcodes` to `neoment-message`: an alist `KEY -> SHORTCODE`, containing only mxc keys. It is persisted as `reaction_shortcodes` (a JSON object) next to `reactions`, and a missing field loads as nil.

*Alternatives:* storing the shortcode in each reaction entry (`(EVENT-ID SENDER . SHORTCODE)`) would break every `(cdr entry)` reader. A client-wide hash table keyed by mxc URL would need its own persistence and lifetime rules. Per-message storage follows the reactions themselves: redaction cleans it up, and the existing compact cache saves it with the last message.

The value is stored as received (trimmed), and colons are normalised only when the label is built. That way the sent `shortcode` echoes what other clients use.

`neoment-events--remove-reaction` drops the shortcode when it deletes the key. That covers both the tracked and untracked redaction paths, since both go through it.

### 2. The label is real text; the image is a `display` property on it

`neoment-room--reaction-line` builds the label (decision 3) and gives the label substring a `neoment-reaction-image` property whose value is the key. The label sits inside the bubble's content span, and the count stays outside it. `neoment-media` later sets `display` to the image on exactly those characters.

*Alternatives:* inserting an image string with no text behind it would break isearch, make the bubble's width depend on the download, and leave terminal frames with nothing. An overlay would not survive `buffer-substring`, and the room buffer is rebuilt by `erase-buffer` and `insert` on every render anyway, so overlays bring no benefit.

The bubble keeps the `neoment-reaction` property on every character, so the popup, `o` and `n`/`p` don't change.

### 3. Label rules

The pure function `neoment-room--reaction-label (key shortcodes)` works like this:
- a non-mxc key returns the key;
- with a shortcode: `string-trim` of `:`, wrap in `:`, and if longer than 24 characters, `(concat (substring s 0 23) "…")`;
- with no shortcode: `(neoment-icon 'image)`.

`neoment-media-popup-text` uses the same normalisation without the cut, and falls back to `Custom emoji`. `neoment-media--mxc-at-point` uses the shortcode without colons as the title.

### 4. Images are placed from the existing render hook

`neoment-media-add-images` gains a second pass, `neoment-media--add-reaction-images`. It runs only when `neoment-reaction-images` is non-nil, the window's frame is graphical, and `display-images-p` is true. It collects the distinct keys from `neoment-reaction-image` runs. For each key it calls `neoment-media-image-file` (asynchronous on a cache miss, immediate on a hit). On success it calls `neoment-media--apply-reaction-image buffer tick key file`. That function:
- returns when the buffer is dead or `neoment-media--render-tick` changed (decision 6);
- builds the image once per key (decision 5); returns when `create-image` fails or the type is not available (the fallback requirement);
- walks the buffer for `neoment-reaction-image` runs equal to the key, and puts `display` on each run with `with-silent-modifications`.

Setting a `display` property does not change the buffer text, so point and window start don't move. A cache hit is placed in the same call as the render, before `neoment-room--anchor-position` runs, so it causes no visible flash.

*Alternative:* calling `neoment-room-refresh` when a download finishes re-renders the whole buffer once for each emoji. That is wasteful, and fast downloads would make the buffer flicker.

Errors are kept quiet: download errors are ignored for reaction images, and the whole pass sits inside the existing `with-demoted-errors` wrapper.

### 5. Image sizing

`(create-image file nil nil :height (frame-char-height) :max-width (* 4 (frame-char-width)) :ascent 'center)`. The frame is the one from `neoment-media--image-window`. Using `:height` rather than `:max-height` gives every emoji the same visual size: small emotes are scaled up, and large ones scaled down. `:max-width` limits wide images while keeping the aspect ratio, because Emacs applies both and keeps proportions. A multi-frame image gets no `image-animate` call, so only its first frame shows.

The sized image is cached in a buffer-local hash table keyed by `(key . frame-char-height)`. Images reused across re-renders are then `eq`, and Emacs keeps them in its image cache instead of decoding again. The table is cleared when the char height changes, for example after `text-scale-adjust`.

### 6. Stale callbacks

Reaction images reuse `neoment-media--render-tick`, which `neoment-media-add-images` already increments once per render. A callback compares the tick it captured with the current one and does nothing when they differ. The newer render already requested the same file, which will either come from the cache or merge into the download in flight. No markers are needed, because the callback searches by property rather than by position.

### 7. Popup title and animation

`neoment-media-popup-text` uses a reaction's shortcode when its key is mxc. That needs the message's shortcodes, so the bubble's `neoment-reaction` plist gains `:shortcode`. Putting the shortcode in the property means the popup doesn't need to look the message up.

For animation: after the popup image is created, `(when (image-multi-frame-p image) (image-animate image 0 t))` runs, and the image is kept in a variable. `neoment-media--hide-popup` cancels it with `(image-animate image 0 0)`, or by cancelling `(image-animate-timer image)` when that timer is live. That way no timer keeps running after the popup closes.

### 8. RET on a bubble

Bubbles get a `keymap` text property: `neoment-room-reaction-map`, which binds RET and `<mouse-1>` to `neoment-room-toggle-reaction-at-point`. This follows `neoment-room-link-map` on links. The command reads `:key` from `neoment-reaction` and the message from `neoment-room-message-at-point`, then calls `neoment-room-react`. `neoment-room-react` looks up the message's shortcode for mxc keys and adds both `shortcode` and `com.beeper.reaction.shortcode` to the content when sending.

*Alternative:* making `a` context-sensitive (toggling the bubble at point, prompting elsewhere) would change a key people already know. RET-to-activate matches links and buttons across Emacs.

### 9. Option

The new option is `(defcustom neoment-reaction-images t ...)` in `neoment-config.el`, of type boolean. Changing it takes effect on the next render.

## Risks / Trade-offs

- [`:height` scaling distorts tiny pixel-art emotes] → Accepted. Pixel-art emotes scale cleanly by whole multiples, and the alternative (mixed sizes) looks worse on a reaction line.
- [Unsupported formats such as WebP or AVIF are downloaded but never shown] → `image-supported-file-p` is checked before `create-image`. The download is still cached and serves `o` and the popup.
- [A busy room with many distinct custom emoji triggers many downloads on first open] → Downloads are per distinct key, merged, and cached on disk across sessions. They happen in the background and only in GUI frames. Users who want none can set the option to nil.
- [A bubble is wider after its image arrives, shifting text after it on the same line] → The image is at most 4 columns wide, and labels are usually wider (`:party:` is 7 columns), so the line normally gets shorter, never taller. Nothing that comes after the reaction line moves.
- [A malicious shortcode is used to spoof text] → Control characters are rejected and labels are cut to 24 characters. The label only ever appears inside a bubble, in bubble faces.
- [Existing tests that assume the bubble text equals the key] → Only mxc keys change. Tests that use emoji or free text keys such as `"custom"` keep their behaviour.

## Migration Plan

No migration step is needed. Older caches load with no shortcodes, and labels then fall back to the icon until a reaction with a shortcode arrives through sync or pagination. Rolling back to an older neoment ignores the extra `reaction_shortcodes` field.

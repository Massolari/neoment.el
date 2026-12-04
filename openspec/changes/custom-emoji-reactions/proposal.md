# Proposal

## Why

Reactions made with a custom emoji (an image-pack emote) carry an `mxc://` URL as their key. The reaction line shows that raw key, e.g. `mxc://matrix.org/rWyMLKmOCZxWHKouvBqpGikf 2`. That is long, says nothing to the reader and makes the reaction line hard to scan. The image is already downloadable and shown in the hover popup. Only the bubble itself is bad. Most clients that send these reactions also send a shortcode (MSC4027), which neoment currently drops.

## What Changes

- Parse the reaction shortcode (`shortcode`, or `com.beeper.reaction.shortcode`) of `m.reaction` events whose key is an `mxc://` URI. Keep the first one seen per key on the message, and persist it in the room cache.
- Show a text label in place of the raw key: the shortcode (wrapped in `:` when it has none and shortened when long), or the image icon when there is no shortcode. The raw `mxc://` URL is never shown in the reaction line.
- In GUI frames, draw the emoji image over that label, sized to the text line, with the label still in the buffer. Point, search, hover popups and `o` keep working on it. Images come from the media cache at once when present. Otherwise they are downloaded, and the bubble is updated in place when the download finishes. The label stays when the download fails or the format cannot be shown. Animated images show their first frame inline.
- The hover popup uses the shortcode (or `Custom emoji`) as its title, and animates animated images while the popup is shown.
- `o` on a custom reaction saves the file under the shortcode, not the URL.
- RET (and mouse-1) on any reaction bubble toggles the user's own reaction with that key. This is the way to add a custom emoji someone else used. When the key is `mxc://` and a shortcode is known, the sent reaction carries it.
- A new option, `neoment-reaction-images` (default on), lets users keep text labels only.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: reactions record the shortcode of `mxc://` keys, and the shortcode goes away with the key's last reaction.
- `room-timeline`: the reaction line shows labels and inline images for `mxc://` keys, and the hover popup title and animation change for them.
- `media-attachments`: inline custom-reaction images (cache, async update, fallback), and the saved file name used by `o` on a custom reaction.
- `message-actions`: RET on a reaction bubble toggles it, and sent custom reactions carry the shortcode.
- `session-management`: the room cache persists reaction shortcodes, and older caches without them still load.

## Impact

- `neoment-client.el`: new `reaction-shortcodes` slot on `neoment-message`.
- `neoment-events.el`: shortcode parsing in the `m.reaction` handler, and cleanup in `neoment-events--remove-reaction`.
- `neoment-storage.el`: persist and load `reaction_shortcodes`.
- `neoment-room.el`: reaction label, bubble keymap, toggle at point, and shortcode in the sent content.
- `neoment-media.el`: reaction images placed from the existing `neoment-room-image-function` hook, popup title and animation, and the `o` file name.
- `neoment-config.el`: `neoment-reaction-images` option.
- Tests in `test/neoment-events-test.el`, `test/neoment-room-test.el`, `test/neoment-media-test.el`, `test/neoment-actions-test.el`, and storage tests.
- No new dependencies. Out of scope: picking custom emoji from image packs (MSC2545) to send new custom reactions, and showing images for `m.sticker` events.

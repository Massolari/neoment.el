# Proposal

## Why

In GUI frames the rounded caps of a reaction bubble do not line up with its middle (issue #281). An emoji label like ❤️ is drawn with the color emoji font, which is taller than the default and icon fonts, so the line gets taller. The middle's background fills the whole line, but each cap is a glyph from the icon font, and its shape only covers that font's box. The bubble then looks like two blobs with a step between the caps and the middle, not one pill.

## What Changes

- In GUI frames that can display SVG images, the caps of reaction bubbles are drawn as images sized to the reaction line's real ascent and descent. The line height is measured from the fonts that draw the line's characters. The caps then cover the same rows as the content background.
- The cap images keep the current shapes: rounded half-ellipses in place of the Nerd Font glyphs U+E0B6/U+E0B4, and half blocks in place of the `▐`/`▌` fallback. Each image is one column wide and takes its colours from the border face, so it follows theme changes as the glyphs do.
- The buffer text does not change: the cap characters stay in the text, under a `display` property. Columns, copying, keymaps, point motion and the existing tests that read the text are unaffected.
- Terminal frames, GUI frames without SVG support, and cases where the line cannot be measured keep the current glyph caps.
- Other bubbles (thread indicator, attachment, room list, space and room info) are not changed. Their content uses the default and icon fonts, and the issue reports they look right.

## Capabilities

### New Capabilities
<!-- none -->

### Modified Capabilities
- `room-timeline`: adds a requirement that in GUI frames the left cap, content background and right cap of every reaction bubble cover the same rows of the line, whatever glyphs the line contains.

## Impact

- `neoment-faces.el`: `neoment-faces-bubble` takes optional line metrics. New helpers measure a string's line metrics with `font-at`/`query-font`, and build the SVG cap images.
- `neoment-room.el`: `neoment-room--reaction-line` measures the whole line once and passes the result to each bubble.
- Tests: new ERT tests in `test/neoment-foundation-test.el` (faces) and the room rendering tests.
- No new dependencies: SVG support comes from the Emacs build and is checked at runtime. The minimum Emacs version (29.1) is unchanged.

# Design

## Context

`neoment-faces-bubble` builds a bubble from three pieces of text: the left edge in `neoment-bubble-border`, the content in `neoment-bubble-content`, and the right edge. The border face has the bubble colour as its foreground and the default background as its background, so the cap's ink is what draws the rounded end. The edges are U+E0B6/U+E0B4, which `neoment-faces-setup-icon-font` routes to "Symbols Nerd Font Mono", or `▐`/`▌` when the Nerd glyph cannot be displayed. `neoment-room--reaction-line` concatenates one bubble per reaction key on its own line. For mxc keys, `neoment-media` later lays an image over the label. That image is `window-default-font-height` tall, uses `:ascent center`, and fits inside the default font's box.

### Why the caps and the content cover different rows

The issue suggests that each glyph's background covers only its own font's ascent and descent. The Emacs source shows otherwise; the following was read in `emacs-mirror/emacs` master, the code this Emacs 32 build comes from:

- `init_glyph_string` (xdisp.c) sets `s->height = row->height` and `s->ybase = s->y + row->ascent` for every glyph string. A row's height is the largest ascent plus the largest descent of all glyphs on it.
- `ns_maybe_dumpglyphs_background` (nsterm.m, the macOS port this user runs) fills the rectangle `s->y … s->y + s->height` with the face background whenever `FONT_HEIGHT (font) < s->height`. It also fills it for composite glyphs, such as ❤️, which is U+2764 U+FE0F. Otherwise `macfont_draw` fills `FONT_HEIGHT` at the baseline, and that is the whole row when this font is the tallest on it. `x_draw_glyph_string_background` on X does the same.

So a face background always fills the whole row. Background is not what mismatches. The mismatch is ink: a cap is a font glyph, so its shape is set by the icon font's outline at the shared baseline. No face attribute can stretch a glyph's ink to fit the row. When the emoji font makes the row taller, the content background grows with the row but the caps do not. The caps can also sit off-centre, because the Nerd powerline outline is placed relative to the icon font's own metrics; that would explain the caps reaching lower in the screenshot. Text-only bubbles look right because there the row is the default or icon font box, which the cap outline was designed to fill.

## Goals / Non-Goals

**Goals:**
- In GUI frames, the caps of reaction bubbles cover exactly the rows of the reaction line, whatever the labels contain: emoji, CJK, icons, or custom images.
- Keep the buffer text, column widths, faces, keymaps and point behaviour the same, so keyboard navigation and the existing tests are unaffected.
- Follow theme changes without a re-render, as the glyph caps do today.

**Non-Goals:**
- Changing other bubbles (thread, attachment, rooms list, space, room info). The helper is generic, so they can opt in later.
- Changing terminal rendering. Terminal rows are uniform cells, so the bug does not occur there.
- Resizing the emoji.

## Decisions

### D1. Draw the caps as images sized to the line, not as font glyphs

When the line can be measured (D2) and the frame can show SVG, each edge character in the bubble gets a `display` property holding an SVG image:

- width: `window-font-width`, one column, so layout is unchanged;
- height: `A + D`, the line's measured ascent plus descent;
- `:ascent`: the smallest percentage, starting at `ceil (100 * A / (A + D))`, for which `image_ascent`'s `(int) (height * (pct / 100.0))` reaches `A`. The float division can land one pixel short (height 50 and ascent 29 give 58 %, which yields 28 px), so the percentage is raised until the formula gives `A`. For heights up to 100 px this gives exactly `A` pixels above the baseline, so the image's top and bottom are the row's top and bottom. The two exceptions are a 100 px line with ascent 29 or 58, where no integer percentage gives `A` (29 % yields 28 px, 30 % yields 30 px). There the image is made 1 px taller at the top, with `A + 1` above the baseline and `D` below. The cap then sets a row 1 px taller, which the content background still fills. An ERT test checks every height from 1 to 100 and every ascent;
- `:scale 1`, so `image-scaling-factor` cannot resize it, and no margins.

The shape is drawn in `fill="currentColor"` on a transparent background:

| Edge in use | Left image | Right image |
|---|---|---|
| Nerd (U+E0B6/U+E0B4) | half-ellipse arc `M W 0 A W H/2 0 0 0 W H Z` | `M 0 0 A W H/2 0 0 1 0 H Z` |
| Fallback (`▐`/`▌`) | rect `x=W/2 width=W/2 height=H` | rect `x=0 width=W/2 height=H` |

The image sits on the edge character, which keeps the `neoment-bubble-border` (or active border) face. librsvg's wrapper in `svg_load_image` (image.c) sets the SVG `color` from the face foreground and paints a full rectangle in the face background. `lookup_image` caches by face foreground and background. So the cap is drawn in the bubble colour on the default background, exactly as the glyph is now, and it is redrawn when `neoment-faces--update` changes the border faces after a theme switch.

The images set the row height themselves: they are at least as tall as every glyph on the line (D2), and the content background fills the row (Context). All three pieces therefore share one top and one bottom.

*Alternatives rejected:*
- **`:height` or `raise` on the emoji**: `raise` moves the glyph and makes the row taller; it does not change how tall the cap is. Shrinking the emoji with `:height` until it fits the default box needs the same font measurement, makes reactions smaller than the text, and still relies on the Nerd outline matching the row.
- **`line-height` / `line-spacing`**: these only add space to the row. The background already fills the row (line spacing included, since `row->height` counts it), but the glyph's ink does not grow, so the step remains or gets worse.
- **Scaling the edge glyph with a `display` `(height …)` spec**: this scales the font size, so the glyph gets wider as well, and its vertical placement still comes from the icon font's ascent and descent at the baseline. Matching an arbitrary row would need a non-uniform scale, and fonts cannot do that.
- **`(space :height …)` or `(space :width …)` edges**: a stretch glyph fills the full row with the face background, but it is always a rectangle. It could stand in for the fallback half blocks, but it cannot draw a rounded cap and would need a second mechanism for the Nerd case. Using one SVG mechanism for both shapes is simpler.
- **Inverting the glyph** (bubble colour as the cap background, the default colour as ink): the background then fills the row, but the outside corners are only inked within the icon font's box, so rectangular stripes show above and below. Nerd Fonts also has no glyph for the exact complement.
- **Measuring the row after redisplay** (`window-line-height`, `line-pixel-height`): this needs a render pass, then a second render, which makes the line flicker. It also fails for buffers that are not displayed.
- **XBM/PBM images**: these are available everywhere but not antialiased, so they look jagged at 15–30 px. SVG is checked with `image-type-available-p`, and this build has RSVG. Without SVG we keep the glyph caps.

### D2. Measure the line from the fonts Emacs will use

`neoment-faces-row-metrics (string &optional window)` returns `(ASCENT . DESCENT)` in pixels, or nil. It returns nil when the frame is not graphic or no window/frame can be found. Otherwise it takes the maximum of these:
- the default font of WINDOW's buffer: `font-at` on `(propertize " " 'face 'default)` in WINDOW. `window-default-font-height` is also used, as an upper bound for mxc images;
- for each distinct character of STRING, except the edge characters and characters under a `display` property: `font-at i window string`, with the content face (`neoment-bubble-content` by default, an optional FACE argument) appended to STRING's faces, then `query-font`, then elements 4 and 5 (ascent and descent). These come from the same `font->ascent` / `font->descent` that `gui_produce_glyphs` uses for normal fonts;
- if STRING holds U+FE0F or a character whose `char-script-table` entry is `emoji`: the font of a representative emoji (`font-at 0 window "😀"`, also carrying the content face). Emoji presentation sequences are composed, and the composition takes its font from the `emoji` script of the fontset, which can differ from the font `font-at` picks for the base character.

Every probe runs with WINDOW's buffer current (the current buffer when WINDOW is nil) and on a string that carries a `face`. `font-at` on a string without a face uses the frame's base default face and ignores face remapping, so in a buffer scaled with `text-scale-mode` it would return the unscaled font: in a GUI frame at text scale 3, `(font-at 0 nil " ")` stays at 11/3 px while the faced probe with the room buffer current gives 19/5.

A character for which `font-at` returns nil is skipped; Emacs shows a hex box, which fits inside the default box. Results are cached in a hash keyed by `(font-object)` → extents, which `neoment-faces--update` clears.

Overestimating is safe: if a measured extent is larger than the real glyph, the cap image becomes the tallest glyph, so it sets the row height, and the content background still fills that row. Only underestimating can leave a gap, for example a font whose individual glyphs exceed its declared metrics (`FONT_TOO_HIGH`, where xdisp uses per-glyph metrics). Fonts like that are rare and were already misaligned.

*Alternative rejected:* `buffer-text-pixel-size` measures the height exactly, but it does not split it into ascent and descent, and the split is needed for `:ascent`.

### D3. Measure per line, not per bubble

The row height is set by the tallest glyph on the whole line, so a `:party:` bubble next to a ❤️ bubble needs caps as tall as the ❤️. `neoment-room--reaction-line` first builds every content string, measures their concatenation once, and then wraps each one with `(neoment-faces-bubble content active metrics)`. The window is the one `neoment-room--bubble-edges` finds (the first window showing the buffer). If none is found, the selected window's frame is used for the font lookup, with the rendered buffer current, so its `text-scale` still counts. The same window is passed to `neoment-faces-bubble`, which uses its frame for `display-graphic-p` and `window-font-width` for the cap width.

A `text-scale-mode` change does not re-render by itself, so the caps would keep the old size. `neoment-room--text-scaled`, on the buffer's `text-scale-mode-hook`, fits the margin at once, as before. When a graphic window shows the buffer and the buffer holds a reaction bubble, it also schedules `neoment-room--render-function` with `neoment-ui-schedule`. Repeated scale steps then cause one render once Emacs is idle, and `neoment-room--rerender` keeps point and the window starts on the same message text.

### D4. `neoment-faces-bubble` API

`(neoment-faces-bubble CONTENT &optional ACTIVE METRICS WINDOW)`. When METRICS is nil, which is what every other caller passes, the result is identical to today's. When METRICS is non-nil, SVG is available and the frame is graphic, the two edge characters also get `display` cap images that match the current `neoment--bubble-edges` (Nerd or fallback). WINDOW is the window the line was measured in: its frame is checked with `display-graphic-p` and `window-font-width` gives the cap width. Without WINDOW the selected frame and `default-font-width` are used. The text and faces are unchanged. A pure helper, `neoment-faces--cap-image (side edges width ascent descent)`, builds the image spec, so tests can check it without a GUI. Specs are memoised by their arguments, so a large timeline does not create thousands of identical images; Emacs's image cache shares them in any case, because it compares specs with `equal`.

## Risks / Trade-offs

- **The fix cannot be verified in batch mode.** `font-at` needs a live GUI frame. Batch tests stub `font-at`/`query-font` and `display-graphic-p` and check the computed metrics and the properties on the string; they do not check pixels. The claims about Emacs drawing come from reading xdisp.c, nsterm.m, macfont.m and image.c, not from a screenshot. → A manual check in a GUI frame is part of the tasks: a ❤️ reaction, a mixed line, the fallback edges, and a theme switch.
- **Rounding for very large fonts:** for lines taller than 100 px, the integer `:ascent` percentage can be off by 1 px. For a 100 px line with ascent 29 or 58 the cap is 1 px taller (D1). → Accepted.
- **A text-scale change re-renders the buffer** when it shows reactions in a graphic frame. → It is scheduled on idle, so a run of scale steps costs one render, and point stays where it was.
- **Measurement cost per render:** one `font-at` call per distinct character per reaction line. → Font extents are cached, and labels are short.
- **The rounded cap shape changes slightly:** a half-ellipse fills the whole cell, which can differ a little from the Nerd glyph's padding, and it looks different from the thread and attachment caps, which stay glyphs. → Acceptable; those bubbles can opt in later with the same API.
- **A GUI frame without SVG** keeps the misalignment. → The behaviour is the same as today; the fallback is documented in the spec.

## Migration Plan

No data or configuration changes. Rollback is a revert.

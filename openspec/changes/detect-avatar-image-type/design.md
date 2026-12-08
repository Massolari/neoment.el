# Design

## Context

Three call sites have near-identical copies of the same download-and-open code, each with a hard-coded `".png"` name and `:mimetype "image/png"`:

- `neoment-room-info-open-avatar` (`neoment-room-info.el`)
- `neoment-space-open-avatar` (`neoment-space.el`)
- the `mxc` branch of `neoment-room-open-attachment` (`neoment-media.el`, for emoticons and reactions)

Each one calls `neoment-media-download mxc "<sanitised name>.png"`. `neoment-media-download` reuses any file already at that path, so the cache key is the display name rather than the media. Inline avatars, emoticons, reactions and hover popups use a different function, `neoment-media-image-file`, which caches by `image-<sha256(mxc)[0:32]>` with no extension.

The HTTP layer (`neoment-http--plz` with `:as (file ...)`, and the `url.el` fallback `neoment-http--url-result`) returns only the output path for a file download. It does not return the response headers.

`neoment-media-mimetype` looks at the file name first (`mailcap-file-name-to-mime-type`), then at `file --mime-type`, then falls back to `application/octet-stream`. A name-first lookup would just echo a wrong extension back, so it cannot sniff these files on its own. `neoment-media--mimetype-extension` already maps `image/jpeg|png|gif|webp` to `.jpg|.png|.gif|.webp`. The package needs Emacs 29.1.

## Goals / Non-Goals

**Goals:**
- One helper owns "open an mxc image outside a message". The three call sites only work out the mxc URL, the name and the origin.
- The detected type works the same with both HTTP backends and on every platform, without needing image display support.

**Non-Goals:**
- Changing message attachments. They already get their type from the event's `mimetype`.
- Exposing response headers from the HTTP layer.
- Cleaning up old `<name>.png` files in the media directory.
- Changing how inline or zoomed images are shown.

## Decisions

1. **Shared helper `neoment-media-open-image (mxc name origin)` in `neoment-media.el`.** It downloads, detects the type, builds the named copy and calls `neoment-on-open-attachment-function` through `neoment-media--call-handler`. On a download error it shows `Error fetching attachment: <msg>`, the same as today. The attachment plist keeps today's keys (`:type 'image :mimetype :url :mxc-url :filename :origin`); only `:mimetype` and `:filename` change. The three call sites keep their own "No avatar image to open" checks and their own name choice: room display name, space display name, or emoticon/reaction title. *Alternative:* fixing each site on its own. Rejected because the issue asks for one place, and three copies would drift apart again.

2. **Download through `neoment-media-image-file` (mxc-keyed cache).** Inline rendering has usually already fetched the file, so opening it is instant. Because the key is the media rather than the name, a changed avatar or two rooms with the same name can no longer open a stale image. *Alternative:* keep downloading to `<name>.png` and rename the file afterwards. Rejected because it keeps the stale-cache bug, and renaming a file that `neoment-media-download` may reuse later is error-prone.

3. **Detect the type from the file content, not the response Content-Type.** A new `neoment-media--image-mimetype (file)` reads the first 16 bytes with `insert-file-contents-literally` and checks these signatures:
   - PNG: `\x89PNG\r\n\x1a\n`
   - JPEG: `\xff\xd8\xff`
   - GIF: `GIF87a` / `GIF89a`
   - WebP: `RIFF....WEBP`

   If none match, it tries `file --mime-type -b` when that tool exists (through `neoment-media--file-tool-mimetype`, shared with `neoment-media-mimetype`, which discards stderr and keeps the first output line), and accepts the result only if it starts with `image/`. Otherwise it returns nil, and the helper uses `image/png`. *Alternatives:*
   - Content-Type from the response. This needs header plumbing through both the `plz` and `url.el` backends. Servers also often send `application/octet-stream` for media, and a cached file has no header at all.
   - `neoment-media-mimetype` as-is. It looks at the name first and falls back to `application/octet-stream`.
   - `image-type-from-file-header`. Its results depend on the Emacs build and image-type tables.

   A small built-in table can be tested without any of these dependencies.

4. **Hand the handler a named copy: `<sanitised name><ext>` in the media directory.** `ext` comes from `neoment-media--mimetype-extension`; the table gains SVG, AVIF, HEIC, BMP, TIFF and ICO. If the detected type has no known extension, the pair `image/png` + `.png` is used, so the handler never gets a type that disagrees with the extension. Detection runs inside the same `condition-case` as the copy. An empty sanitised name becomes `image`. The cached file has no extension, and system openers (`open`, `xdg-open`, `start`) and many custom handlers decide what to do from the extension. The helper runs `copy-file cache target t` each time, so the named file always matches the current media. Avatars and emoticons are small, so copying costs little. A failed copy shows `Error fetching attachment: <error message>`. *Alternatives:*
   - A hard link or symlink. Not portable to Windows, and a link to a later-overwritten name can confuse handlers.
   - Passing the cache path with no extension. This breaks system openers.

5. **Name sanitising stays as today.** Use `neoment-media-sanitize` on the display name or title, then append the extension. Test expectations such as `Neovim_Brasil` stay the same apart from the extension.

## Risks / Trade-offs

- [Two rooms with the same name, opened at once, write the same named copy] → The copy happens just before the handler is called, so each handler is called right after its own copy. The race is only a problem if a handler reads the file lazily much later. That is acceptable for a manual `o` action.
- [Formats outside the PNG/JPEG/GIF/WebP signatures on systems without `file`, or types with no known extension] → These fall back to `image/png`/`.png`, which is the same as today. The table can grow later.
- [Old `<name>.png` files stay in the media directory] → They are harmless and never read again. Cleanup is left out of scope.
- [The `spaces` delta modifies `Space avatar actions`, which only exists in the unarchived `space-avatar` change] → Archive `space-avatar` before this change. `openspec validate` already reports that archive would refuse the delta otherwise.

## Migration Plan

No data migration. Rollback means reverting the commit. Old `.png` files keep working, because the old code reused them.

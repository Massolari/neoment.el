# Design

## Context

- `neoment-rooms-refresh-room-state` (`neoment-rooms.el`) does `GET /rooms/<r>/state`, keeps only the events whose type is in `neoment-rooms--refreshed-state-types`, and feeds them to `neoment-events-handle-multiple` with `neoment-events--state-block` bound, so no timeline messages are added. It compares `neoment-rooms--state-snapshot` before and after to pick `State updated` vs `No new state`, and on change calls `neoment-rooms-refresh` and `neoment-room-refresh`.
- `neoment-events-handle` already handles `m.room.avatar`: it sets `neoment-room-avatar-url` to `(alist-get 'url content)`, so empty content (removed or redacted avatar) stores nil. Nothing new is needed on the event side.
- The avatar is only displayed in the room info buffer (`neoment-room-info.el`): `neoment-room-info-render` shows `No image` unless the URL is `mxc://`, and `neoment-room-info-render-buffer` downloads the image via `neoment-media-image-file`, whose cache file name is a hash of the mxc URL. A changed URL therefore fetches a fresh image; a stale cached file cannot be shown for a new URL.
- The room info buffer is not re-rendered on sync or on `u`; it only re-renders on open, `g`, and its own toggles.
- `neoment-room-info.el` requires `neoment-rooms`, so `neoment-rooms.el` cannot require it back.

## Goals / Non-Goals

**Goals:**
- `u` applies `m.room.avatar` and counts an avatar change as new state.
- An open room info buffer of the refreshed room reflects the change right away.

**Non-Goals:**
- Clearing the avatar when the fetched state has no `m.room.avatar` event at all. Name and topic are not cleared in that case either; full `/state` always carries the event once an avatar was ever set (with empty content after removal), so absence means the room never had one.
- Using the per-type `GET /state/m.room.avatar/` endpoint (and its 404). The full `/state` response already contains it.
- Re-rendering room info buffers on sync-driven state changes.
- Showing avatars in the rooms list.

## Decisions

- **Add `"m.room.avatar"` to `neoment-rooms--refreshed-state-types`** and add `(neoment-room-avatar-url room)` to `neoment-rooms--state-snapshot`. This reuses the existing handler and state-block machinery. Alternative: set the avatar directly in the refresh callback — rejected, it would duplicate the event handler logic.
- **Re-render an open info buffer via a new `neoment-room-info-refresh (room-id)`** in `neoment-room-info.el`, which finds the `neoment-room-info-mode` buffer whose `neoment--room-id` is ROOM-ID (same lookup as `neoment-room-info-open`) and calls `neoment-room-info-render-buffer` in it. `neoment-rooms-refresh-room-state` calls it under `fboundp` with a `declare-function`, the same pattern used for `neoment-room-refresh`, avoiding a circular require. It is only called when the snapshot changed. Alternative: re-render all info buffers — rejected, unnecessary work.
- The lookup is shared by extracting a small helper (e.g. `neoment-room-info--buffer (room-id)`) used by both `neoment-room-info-open` and `neoment-room-info-refresh`.

## Risks / Trade-offs

- [The snapshot holds the avatar URL string, compared with `equal`] → fine; strings compare by value, nil vs nil is equal.
- [Re-rendering the info buffer moves point] → `u` runs from the rooms list, so the info window is not selected. `neoment-room-info-render-buffer` restores the buffer's point, not the window's point, and `erase-buffer` moves the window point to the top. `neoment-room-info-refresh` therefore renders with the buffer's window selected when it is displayed, so the window keeps its line. A hidden buffer is rendered with `with-current-buffer`, as before.
- [Re-render in a non-graphic or hidden window] → `render-buffer` already skips the image download when there is no window or the frame is not graphic; the text `No image` / open hint is still updated.

# Tasks

## 1. 1:1 call events in the timeline

- [x] 1.1 Add the in-memory slot `calls` (hash table, `call_id` -> plist `(:caller :invite-ts :answer-ts)`) to `neoment-room` in `neoment-client.el`, with a comment saying it is never written by `neoment-storage`. Clear it from a function on `neoment-client-room-untracked-functions` in `neoment-events.el`. Verify with an ERT test: the table is empty after `neoment-room-set-tracked` to nil.
- [x] 1.2 Add `m.call.invite`, `m.call.hangup` and `m.call.reject` to `neoment-events--redactable-state-types`, and update its docstring. Verify that the existing redaction tests still pass (`make test`).
- [x] 1.3 Implement `neoment-events--call-text (room event)` and the call duration formatter in `neoment-events.el`, as described in the matrix-events delta: redaction text first, then the `call_id` check, invite voice/video by `^m=video` in `offer.sdp`, the hangup order, `<n> sec` / half-up `<n> min`, and reject. Verify with ERT tests for every scenario of "Call invite timeline text", "Call hangup timeline text", "Call duration format" and "Call reject timeline text" in `test/neoment-events-test.el`.
- [x] 1.4 Add a `(or "m.call.invite" "m.call.answer" "m.call.hangup" "m.call.reject")` branch to `neoment-events-handle`. In tracked rooms only, invite and answer record into `calls`, and hangup and reject drop the entry after building their line. Each line except the answer's is added with `neoment-events--add-state-message`. Return non-nil only when a line was added. Signalling types stay in `(_ nil)`. Verify with ERT tests: answer adds nothing, `m.call.candidates` adds nothing and reports no change, a missing `call_id` adds nothing, an untracked room keeps nothing, and the table is cleared on untrack (scenarios of "Per-room call table" and "Call events follow state message rules").
- [x] 1.5 Verify the interaction with existing behaviour through ERT tests: an invite and its timeout hangup in one history page `chunk` both render (via `neoment-events-handle-history-page`). A synced call invite is not a desktop notification candidate (`neoment-notify--candidates` stays empty). A call event that arrived redacted shows `[Redacted]`. A loaded invite redacted live becomes `[Redacted]`.

## 2. Group call member state

- [x] 2.1 Add the slot `call-members` (hash table, state key -> expiry ms) to `neoment-room` and `neoment-room-call-active-p (room)` to `neoment-client.el`. The predicate takes an optional NOW-MS, is true when some expiry is greater than it (default `(neoment--now-ms)`), and is read-only; `neoment-room-prune-call-members` drops expired entries. Verify with ERT tests on an active entry, an expired entry and an empty table.
- [x] 2.2 Implement `neoment-events--call-member-expiry (event)` for the session and legacy formats (`created_ts` else `origin_server_ts` else now, `expires` default 4 hours, legacy `expires_ts` or relative `expires`, latest membership wins, nil for `{}`, empty `memberships` or a non-`m.call` `application`). Verify with ERT tests for each "Call member content formats" scenario.
- [x] 2.3 Add an `(or "org.matrix.msc3401.call.member" "m.rtc.member")` branch to `neoment-events-handle`. It skips history and non-string state keys, stores or removes the key, adds no message, and returns non-nil only when `neoment-room-call-active-p` changed. It must also run inside state blocks, and the rooms list `u` refresh must apply both types and count a change in call activity as new state. Verify with ERT tests for "Call member state", "Leaving and expiry of call members" and "History pages keep call members", including a sync `state.events` entry, a refresh that reports no change, and a history page that changes nothing.

## 3. Saving call members

- [x] 3.1 Write `call_members` (an object of state key -> expiry, `{}` when empty) in the room JSON of `neoment-storage.el`, and read it back while dropping expired and non-number entries. A missing key or a value that is not an object gives no members. Verify with ERT tests for the "Cached call members" scenarios. Add `call_members` to the exact cached field list test (the "Saved room fields" scenario, in `test/neoment-events-test.el` or wherever that list is asserted, found with `grep -n image_packs test/*.el`).

## 4. Showing the call

- [x] 4.1 Add `call` to `neoment-default-icons` (Nerd Font phone, U+F03F2) and to `neoment-plain-icons` (`☎`) in `neoment-config.el`, and add the face `neoment-room-call` (inherits `success`) in `neoment-faces.el`. Verify with an ERT test that `(neoment-icon 'call)` returns `☎` when `neoment-icons` is `neoment-plain-icons`.
- [x] 4.2 In `neoment-rooms--room-lines` (`neoment-rooms.el`), insert ` <call icon>` in `neoment-room-call` right after the name while `neoment-room-call-active-p` is true at the render's `now` in ms, passed down from `neoment-rooms-render` (never for invited rooms). Verify with ERT tests in `test/neoment-rooms-test.el`: an active call shows the icon between the name and the time, and no icon shows after the member leaves and the list re-renders.
- [x] 4.3 In `neoment-room--header-line` (`neoment-room.el`), add ` [call in progress]` after the name, before ` - <topic>`, and after `🧵 Thread in <name>` in thread buffers. Verify with ERT tests in `test/neoment-room-test.el` for the room-timeline scenarios (with topic, thread, call ended).
- [x] 4.4 Document the call lines, the rooms-list icon and the header marker in `README.md`, including the `call` icon in the icons section and the limit that calls in encrypted rooms are not shown. Verify by reading the rendered sections.

## 5. Opening the call

- [x] 5.1 Add the `defcustom` `neoment-call-url-format` (string, default `"https://app.element.io/#/room/%s"`, in the `neoment` group) to `neoment-config.el`, and add the interactive command `neoment-room-open-call` to `neoment-room.el`. The command calls `browse-url` on `neoment-call-url-format` with each `%s` replaced (`string-replace`) by `(url-hexify-string neoment--room-id)` and does not move point. Bind it to `Z` in `neoment-room-mode-map`, and add `("Z" "Open call in browser" neoment-room-open-call)` to the "Room" group of `neoment-room-menu`. Verify with ERT tests that stub `browse-url`: the default URL `https://app.element.io/#/room/%21abc%3As`, a custom format, a thread buffer, point unchanged, and `M Z` running the same command. Also verify that `neoment-room-menu-covers-room-keys` still passes.
- [x] 5.2 Add `neoment-rooms-open-call` to `neoment-rooms.el`, acting on `neoment-rooms--room-at-point` and showing the standard "No room found on this line…" message when there is none, and bind it to `Z` in `neoment-rooms-mode-map`. Verify with ERT tests that stub `browse-url`, on a room line and on a section header line.
- [x] 5.3 Document `Z` in the README room key table, the room command menu description ("Room" group), the rooms list key table and the options table (`neoment-call-url-format`). Verify that each table lists the key once and that no other `Z` binding conflicts (`grep -n '"Z"' *.el`).

## 6. Integration checks

- [x] 6.1 Run `make compile lint test` and verify everything passes with no byte-compiler warnings.
- [x] 6.2 Run `openspec validate show-call-events --strict` and verify it passes.

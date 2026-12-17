# Tasks

## 1. Per-server buffers and the server picker

- [x] 1.1 Add `neoment-room-directory-servers` (defcustom, `(repeat string)`, default `("matrix.org")`, group `neoment`) and the session state `neoment-room-directory--session-servers`, `neoment-room-directory--save-offered` and `neoment-room-directory--server-history` in `neoment-room-directory.el`; verify with a test that the default is `("matrix.org")`
- [x] 1.2 Give `neoment-room-directory` an optional SERVER argument (own server name normalized to nil), find the buffer by `equal` on `--server`, and set `--server` after `neoment-room-directory-mode` in a new buffer; verify with tests that the directories of `a.org` and `b.org` are separate buffers named `*neoment: room directory <server>*`, that a search in one leaves the other's header, rooms and load untouched, that a response of `a.org` only changes its buffer, that opening an existing server buffer sends no request, and that `S` on the own server name shows the same buffer as `/`
- [x] 1.3 Add `neoment-room-directory--validate-server` (trim; `user-error` for empty, `://`, `/`, whitespace inside and a leading `#` or `@` with the messages in design.md); verify with tests for `  other.org  `, `other.org:8448`, blank, `https://other.org` and `other.org/rooms`, and that a rejected name sends no request and creates no buffer
- [x] 1.4 Add `neoment-room-directory--server-candidates` and `neoment-room-directory-select-server` (`completing-read` keeping candidate order, own history, any name allowed, default the first candidate that is not the current buffer's server shown with `format-prompt`; non-candidate appended to the session list; opens the server's directory); bind it to `S`; verify with tests for the candidate order (own, option, session), duplicates removed, a typed server added to the session list once, a configured server not added, and `S` in `neoment-room-directory-keys`
- [x] 1.5 Verify that every `/publicRooms` request of another server's directory (first page, search, following page) has `server=<server>` and that the own directory's have none; add a test driving the buffer, not only the API function

## 2. Hidden and unreachable directories

- [x] 2.1 Let `--failed` hold a string line: `neoment-room-directory-render` shows it when FAILED is a string and the existing retry line when it is t; verify the existing `neoment-room-directory-render-states` test still passes and add a case for a string
- [x] 2.2 In `neoment-room-directory--handle`, for another server's first page, when no search is active, treat `M_FORBIDDEN`, 401 (except `M_UNKNOWN_TOKEN`/`M_MISSING_TOKEN`), 403, 404 and an empty popular-rooms `chunk` as hidden: buffer line and error notification `<server> does not share its room directory with other servers`; verify with tests for each case, that a search with no matches on another server still shows `No rooms found`, and that `M_FORBIDDEN` on the own server still shows `Failed to load the room directory: Forbidden`
- [x] 2.3 Verify with a test that a connection error (no status) on another server's first page shows `Could not load rooms; press g to try again` and that `g` sends the request again with `server=<server>`

## 3. Save offer

- [x] 3.1 Add `neoment-room-directory--maybe-offer-save`, called after a successful, not hidden first page: only for session servers not in the option and not yet offered; mark the server offered before deferring the question with `neoment--defer`; on yes `customize-save-variable` with the server appended, a failure shown as `Could not save <server>: <error>`; `quit` counts as no. Verify with tests (stubbing `y-or-n-p` and `customize-save-variable`, running the deferred function) that yes saves the appended list, the question is asked once per server across reloads, searches and reopening, it is not asked after a failed or hidden load but is after a later success, and not for servers already in the option

## 4. Joining and knocking through the directory's server

- [x] 4.1 Give `neoment-room--knock`, `neoment-room--knock-prompt` and `neoment-room--offer-knock` an optional VIA forwarded to `neoment-api-knock` and `neoment-api-room-summary`; verify the existing knock and join tests in `test/` still pass unchanged
- [x] 4.2 Add `neoment-room-directory--via` and pass it from `neoment-room-directory-enter` to both `neoment-rooms-join-or-open` calls, to `neoment-room-directory--knock` and to `neoment-room--offer-knock`; verify with tests that a join from `other.org`'s directory has `via` `s`, `matrix.org`, `other.org`, a join from the own directory has `s`, `matrix.org`, a `knock` from `other.org` has `other.org` in `via`, and a `knock_restricted` join from `other.org` has `other.org` in `via`

## 5. Documentation and checks

- [x] 5.1 Update `README.md` (command table entry, directory section, key table with `S`, the option, the hidden-directory message) and the commentary of `neoment-room-directory.el`; verify the README key table matches `neoment-room-directory-mode-map`
- [x] 5.2 Run `make compile lint test` and verify it succeeds with no byte-compile warnings
- [x] 5.3 Run `openspec validate browse-other-server-directories --strict` and verify it passes

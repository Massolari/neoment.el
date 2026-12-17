# Proposal

## Why

The room directory (#213) only lists the public rooms of the user's own homeserver, so rooms published on other servers' directories (for example `matrix.org`, `gitter.im` or `mozilla.org`) cannot be discovered from neoment. Element offers a server picker in its Explore rooms dialog; issue #215 asks for the same from the keyboard.

## What Changes

- New key `S` in `neoment-room-directory-mode` that picks a server with `completing-read`: the user's own server, then `neoment-room-directory-servers`, then the servers added during this Emacs session. Any server name can be typed.
- New user option `neoment-room-directory-servers` (list of strings, default `("matrix.org")`).
- Server names are trimmed and checked: empty input, a scheme (`https://`) or a path is rejected with a clear message; `host` and `host:port` are accepted.
- A typed server that is not a candidate is added to the session list. After its first successful load, neoment asks once `Save <server> to neoment-room-directory-servers?`; yes saves it with `customize-save-variable`.
- One directory buffer per server, `*neoment: room directory <server>*`, each with its own search, page token and load counter. `S` shows the buffer of the chosen server (creating and loading it when missing) and leaves the previous buffer as it was. Picking the user's own server shows the same buffer as `/`.
- Requests for another server's directory send the `server` query parameter.
- Joining a room (and knocking on one) from another server's directory goes through that server (`via`), in addition to the user's server and `matrix.org`.
- A server that does not share its directory over federation (the popular rooms request fails with `M_FORBIDDEN`, 401, 403 or 404 — not an expired session — or comes back empty) shows `<server> does not share its room directory with other servers` in the buffer and as a notification, instead of a raw HTTP error.
- An unreachable server or a timeout leaves the existing error line in the buffer, and `g` retries.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-directory`: the directory command can show the directory of any server, the public rooms request sends `server` for another server, the directory keys gain `S`, joins and knocks from another server's directory pass that server as `via`, and new requirements cover picking a server, validating its name, the session list, the save offer, one buffer per server and the hidden-directory message.

## Impact

- `neoment-room-directory.el`: server picker, name validation, session list, save offer, per-server buffer lookup, hidden-directory handling, `via` for join and knock, `S` key.
- The new `neoment-room-directory-servers` defcustom lives in `neoment-room-directory.el`.
- `neoment-room.el`: `neoment-room--knock` and `neoment-room--offer-knock` take an optional `via` passed to the knock and room summary requests (existing callers unchanged).
- `test/neoment-room-directory-test.el`: tests listed in the issue.
- `README.md`: the room directory section and key table.
- No new dependencies; no stored data changes besides the option the user chooses to save.

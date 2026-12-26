# Design

## Context

See proposal.md for the motivation. Facts that shape the approach, checked in the code, in the crates' published sources and in Emacs:

- `neoment-sync-start` runs after a login (`neoment-auth-handle-login-result`), after a restore (`neoment-login`), and when the user starts sync by hand. `neoment-quit` keeps the client in memory, so `neoment` afterwards only shows the room list.
- `neoment-client-reset-hook` runs on login, restore, logout and expiry. `neoment-http-shutdown-hook` runs on quit. Every end of a session goes through `neoment-auth-end-local-session` (logout, deactivation, expiry).
- Neoment does not use `auth-source` anywhere yet.
- The device id defaults to the constant `emacs-matrix-client`, so two accounts can have the same one. The login response's `device_id` is ignored today.
- `SqliteCryptoStore::open(path, passphrase)` takes a **directory**. It creates `matrix-sdk-crypto.sqlite3` in it, in WAL mode, so `-wal` and `-shm` files appear too. An `OlmMachine` is built with `OlmMachineBuilder::new(user, device).with_crypto_store(store).build()`; there is no `OlmMachine::with_store` in 0.21, although a doc comment still shows it.
- `OlmMachine` caches state, so two processes must not use one store. Neoment supports two Emacs instances sharing a session (`neoment-token--adopt-saved`).
- The Matrix spec says that after `M_UNKNOWN_TOKEN` without `soft_logout: true` the client must discard its encryption keys, and with it may keep them.

## Goals / Non-Goals

**Goals:**
- A protocol that #358 to #360 extend by adding commands only.
- No key, passphrase or plaintext in a log, an argument list, the environment or a Lisp variable that outlives its use.
- Neoment works as today whenever the helper is missing or fails.

**Non-Goals:**
- Changing how device ids are chosen (see Risks).
- Concurrent commands in the helper, or notifications from it.
- Moving or migrating stores.

## Decisions

### 1. Wire protocol: every exchange is a request and a reply

One JSON object per line, UTF-8, ended by `\n`. JSON escapes newlines inside strings, so a line is always a whole message.

```
-> {"id":1,"command":"hello","args":{}}
<- {"id":1,"result":{"protocol":1,"version":"0.1.0"}}
-> {"id":2,"command":"init","args":{"user_id":"@me:s","device_id":"ABC","store_path":"/…","passphrase":"…"}}
<- {"id":2,"result":{}}
-> {"id":3,"command":"nope","args":{}}
<- {"id":3,"error":{"code":"unknown_command","message":"Unknown command"}}
```

- **Direction.** Emacs sends `hello` first and the helper replies with its version. An unprompted greeting was considered, but it needs a second message shape and a separate timeout. With a request, a wrong program is caught by the ordinary timeout. The shape of `hello` never changes between versions; Emacs decides whether it accepts the version. `neoment-crypto-protocol-version` and the Rust constant are both `1`.
- **Commands here:** `hello`, `generate_passphrase` (reply `{"passphrase": 64 hex digits}` from 32 random bytes), `init`, `shutdown` (reply `{}`, then exit with status 0). EOF on stdin also exits with status 0. `generate_passphrase` is in the helper because Emacs' `random` is not meant for secrets, and it avoids a second random source per platform.
- **Error codes:** `bad_request` (not JSON, or wrong or missing fields; `id` is null when it could not be read), `unknown_command`, `hello_required` (any other command before `hello`), `already_initialized`, `store_locked`, `store_passphrase` (`OpenStoreError::InitCipher`), `store_error`, `random_error` (no random bytes for `generate_passphrase`). Emacs adds `timeout`, `exited` and `not_running`.
- **Fixed text for `bad_request`.** serde errors quote the offending value, which could be the passphrase, so they are never sent or logged.
- **Order.** The helper handles one command at a time on the main thread, with `block_on` on a tokio current-thread runtime with `enable_all`. Blocking SQLite work runs on tokio's own pool.
- **stdout purity.** One function writes replies and flushes. `#![deny(clippy::print_stdout)]` guards the rest. No tracing subscriber is installed, so the libraries log nothing. A panic hook writes only the location to stderr, then the process aborts, which Emacs handles as a crash.
- **Size.** No maximum line length: a sync batch can be megabytes, and both ends trust each other. The helper reads with `read_until`.

### 2. Emacs process I/O

- `make-process` with `:connection-type 'pipe` (a pty echoes and limits line length), `:coding 'binary`, `:noquery t`, the absolute program path, and a local `default-directory`. `:stderr` is a separate hidden buffer, since otherwise stderr is mixed into stdout; its own process is also marked as not querying on exit. The buffer stays after a crash, so the place of a panic can be read.
- The filter works on bytes. It keeps a list of chunks without a newline and joins them only when a newline arrives, so a large line costs linear time and a UTF-8 character split between two calls is decoded correctly. Each complete line is decoded as UTF-8 and parsed with `neoment-json-decode`.
- A line that is not a JSON object with a known id is dropped, with a message that does not include it.
- `(neoment-crypto-request COMMAND ARGS CALLBACK &optional TIMEOUT)` gives `(:ok RESULT)` or `(:error (:error MESSAGE :code CODE))`, so `neoment-http-error-message` works on it. The callback is registered before the line is sent, because sending can run the filter. The default timeout is 30 s; a late reply is ignored. A public request made before `init` succeeded, or with no helper, gets `not_running` at once.
- Callbacks run through `neoment-http--safe-call`.

### 3. One state object per process

`neoment-crypto--state` holds the process, chunks, pending requests, the client, and whether it is ready. The filter, the sentinel, the timers and every continuation of the start sequence hold their own state object and do nothing unless it is still the current one. This one check covers stale sentinels, replies after an account switch, and a logout made while a prompt was open. `neoment-player.el` uses the same pattern.

### 4. Lifecycle

| Event | Helper | Store |
| --- | --- | --- |
| Login, restore, manual sync start | started unless running | opened or created |
| Token refresh, sync stop | unchanged | kept |
| Quit (`neoment-http-shutdown`) | stopped | kept |
| Client reset (account switch, new login) | stopped | kept |
| Logout, deactivation | stopped | deleted |
| Expiry, server destroyed the session | stopped | deleted |
| Expiry, soft logout or unclear answer | stopped | kept |
| Emacs exit or crash | ends on EOF | kept |

- **Start** is called from `neoment-sync-start`, unless it is silent. All the ways to begin a session pass there, #358 ties the helper to sync anyway, and `neoment-sync-start` then doubles as the way to try again after a failure. A separate restart command is not needed.
- **Stop** drops the pending callbacks, as `neoment-http-shutdown` does for HTTP, cancels the timers, closes stdin, waits up to 2 s for the process to exit, then kills it. An idle helper exits in milliseconds. Waiting is needed because quit promises that no process remains, and because the store must not be deleted under a live process. SQLite in WAL mode survives a kill.
- **Which expiry deletes.** `neoment-auth-end-local-session` gets an argument to keep the keys. Keys are deleted on `M_UNKNOWN_TOKEN` without soft logout, and on the OAuth refresh answer `invalid_grant`. Any other 4xx refresh failure (for example a proxy's 403) ends the session as today but keeps the store, since deleting keys cannot be undone.
- **Removing the current device.** `neoment-devices.el` refuses to remove the current session, so nothing changes there. A removal from another client or the account page reaches Neoment as `M_UNKNOWN_TOKEN`.
- **Crash** (an exit nobody asked for): pending callbacks get `exited`, and the helper starts again after 1, 2, 4, 8 and 16 s. One message is shown for the series, and one when Neoment gives up after the fifth restart. The count starts again when the crashed helper had been ready for at least 60 s. A wrong protocol version, a failed `init`, a `hello` timeout or a program that cannot be run (also exit status 126 or 127, how Emacs reports a failed exec) are not crashes: they are reported once and not retried.

### 5. Key store: one directory per user and device

The issue suggests `crypto/<device-id>.sqlite3`. That does not fit: the library wants a directory, device ids come from the server and can hold `/` or `..`, and two accounts can share a device id. The store is instead:

```
neoment/crypto/<sha256 of "USER-ID\nDEVICE-ID" in UTF-8, hex>/
  lock
  matrix-sdk-crypto.sqlite3, -wal, -shm
```

- A hash is always a safe file name, on case-insensitive file systems too. Replacing unsafe characters was rejected since two ids could then collide. Media cache names are hashed for the same reason.
- **Modes.** The directory is made with `neoment-storage--ensure-private-dir` (0700). The process is started inside `(with-file-modes #o700 …)`; the child inherits umask 077 (checked on Emacs 32), so every file SQLite creates, temporary ones included, is 0600 from the start.
- **Lock.** `init` takes `File::try_lock` (in std) on `lock` for as long as it runs and answers `store_locked` otherwise. A second Emacs then works without encryption instead of corrupting the keys. The system releases the lock when the process dies. A failed `init` releases the lock and the store, so `init` can be sent again.
- **Deletion** removes the whole directory after the helper is gone, and also happens when the program is no longer installed. If it fails, an error names the directory and the logout goes on.
- `neoment-save-session` does not affect the store: throwing keys away at each exit would break the device for others. The README says so.

### 6. Passphrase in `auth-source`

One entry per user, `machine neoment-crypto login @me:example.org password …`. Per user rather than per device, because most backends cannot delete entries, so each logout would leave another dead line. The store has its own random cipher key, so using the passphrase again for a new store is safe. A user id with whitespace or control characters is refused, as it could break the line format.

Sequence after `hello`:

1. **Wait for a good moment.** A timer checks every 0.5 s, and the step runs once Emacs has been idle for 0.5 s with no minibuffer active. An idle timer does not work here: after a question asked from a timer, Emacs counts as not idle until the next key. For the same reason the step also runs when four checks in a row find no idle time at all. It never runs in a network callback, a process filter or a sync callback, and those keep running while a prompt is open. Prompts are possible here: `auth-source` asks before saving, and a `.gpg` file may ask for its passphrase.
2. **Look up** the entry with `auth-source-pick-first-password`. An error or `C-g` turns encryption off for now. It is not treated as "no entry".
3. **Entry found:** `init`.
4. **No entry and no database file:** ask the helper for a passphrase, create the entry with `:create t` and the secret in `auth-source-creation-defaults` (so there is no prompt for it and it is not part of the search spec that `auth-source` can log), and call its `:save-function`. Then forget the cached search and **read the entry back**. Only an equal passphrase leads to `init`. This one check covers a declined question, `auth-source-save-behavior` nil, a backend that cannot save (macOS Keychain signals an error, others return no save function), and a write error. No store is ever created whose passphrase was not saved.
5. **No entry but a database file, or `store_passphrase` from `init`:** the keys cannot be read. Ask with `yes-or-no-p` whether to delete them and start with new ones. Anything but `yes` keeps them and leaves encryption off, as the entry may only be temporarily out of reach.

Since Emacs 31, `auth-source` skips files that do not exist, so a user with no `~/.authinfo` has nothing to save to. When step 4 yields no save function, it is tried once more with `auth-source-ignore-non-existing-file` bound to nil, which lets `auth-source` offer to create the first configured file. It is not the first try, because an existing `~/.authinfo.gpg` must win over a missing `~/.authinfo`.

By default the entry goes to a plain text file with mode 0600, like the access token in `data.json`. The question names the file. Refusing plain files was rejected: it would leave most users without encryption, and the README recommends `~/.authinfo.gpg`. The passphrase goes to the helper only on stdin and is kept in no global variable.

The store is opened with `passphrase`, not `high_entropy_passphrase`, since the user may write their own entry.

### 7. Placeholder text

`neoment-undecryptable-text` changes from a constant to a function in `neoment-client.el`. It returns the "not installed" text when `(executable-find neoment-crypto-program)` is nil, else the current text, also when the helper failed. The text is stored in the message as today. Loading a cached placeholder replaces its stored text, so a cache does not keep claiming the wrong thing after an install. Messages already in a buffer change when they are loaded again; #359 replaces them live.

### 8. Crate and CI

- `matrix-sdk-crypto = "=0.21.0"` and `matrix-sdk-sqlite = "=0.21.0"` without default features, with `crypto-store` and `bundled` (SQLite compiled in, so no system library). 0.21.0 is the newest release on crates.io (2026-12-17), and no published advisory affects it. Other direct dependencies: `ruma` 0.18, `tokio`, `serde`, `serde_json`, `getrandom`, and `tempfile` for tests. `rust-version = "1.96"`, the minimum of the SDK. License GPL-3.0-or-later.
- `src/main.rs` holds the I/O loop, `src/protocol.rs` parsing and dispatch, so tests call the dispatcher without a process.
- A separate workflow, `crypto.yml`, with `paths: [crypto/**, neoment-crypto.el, test/neoment-crypto-test.el, .github/workflows/crypto.yml]`, because GitHub filters paths per workflow and not per job. The elisp files are in the filter since both ends of the protocol are checked there. One job on Rust 1.101.0 with cached dependencies runs fmt, clippy with warnings as errors, and tests with `--locked`. It then builds the debug binary, installs Emacs and the test dependencies the same way `test.yml` does (`purcell/setup-emacs` and `install-deps`, latest stable release only), and runs `test/neoment-crypto-test.el`.
- One ERT test runs the real helper when `crypto/target/debug/neoment-crypto` exists and is skipped otherwise, so `make test` does not need Rust. `crypto.yml` sets `NEOMENT_TEST_CRYPTO_HELPER=1`, which makes a missing binary a failure instead of a skip, so CI cannot pass without having checked both ends together.

## Risks / Trade-offs

- [The device id `emacs-matrix-client` is used again after a logout, with new keys. Once keys are uploaded, other clients may reject the changed identity, and the Matrix spec asks for a new device id.] → No effect here, since nothing is uploaded. #358 must give a new device id to a login that starts with a new store, before the first upload.
- [A prompt appears shortly after login, not directly from a command] → Only on first use or for a locked `.gpg` file, only when Emacs is idle and the minibuffer is free, and `C-g` always leaves Neoment usable.
- [Stopping can block Emacs for up to 2 s] → Only when the helper is busy; it exits at once when idle.
- [The passphrase sits in a plain file next to the token by default] → Documented, with the encrypted alternative.
- [A soft-logged-out store is left behind if the user never logs in again] → It is encrypted and small; the README says where it is.
- [0.21.0 is nine days old] → Pinned with `Cargo.lock`; changing the version is a one-line change with tests.
- [Windows is untested] → The code uses only portable APIs. File modes do not apply there.

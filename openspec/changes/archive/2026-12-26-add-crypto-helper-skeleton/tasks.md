# Tasks

## 1. Helper crate

- [x] 1.1 Create `crypto/` with `Cargo.toml` (dependencies, exact pins and `rust-version` as in design decision 8), `Cargo.lock` and a `main.rs`, and add `/crypto/target/` to `.gitignore`. Verify that `cargo build --locked` works and `cargo tree` shows matrix-sdk-crypto and matrix-sdk-sqlite 0.21.0 and bundled SQLite.
- [x] 1.2 Implement the message parsing, the dispatcher and the I/O loop with `hello`, `generate_passphrase` and `shutdown`, the panic hook and the `print_stdout` lint. Verify with Rust tests: each message parses, unknown command, malformed line with a null id, wrong field types, a command before `hello`, two passphrases differ and have 64 hex digits, and no error reply repeats a given value. Verify by running the binary: EOF and `shutdown` exit with status 0, and stdout holds only replies.
- [x] 1.3 Implement `init` with the lock, the store and the `OlmMachine`. Verify with Rust tests in a temporary directory: create and reopen give the same identity keys, a wrong passphrase gives `store_passphrase` and a retry with the right one works, a store held by another handle gives `store_locked`, a second `init` gives `already_initialized`, and an unusable path gives `store_error`.
- [x] 1.4 Add `.github/workflows/crypto.yml` with the cargo checks, as in design decision 8. Verify that `cargo fmt --check`, `cargo clippy --all-targets --locked -- -D warnings` and `cargo test --locked` pass (locally or in GitHub Actions), and read the path filter against the spec scenarios.

## 2. Elisp process and protocol

- [x] 2.1 Add `neoment-crypto-program` to `neoment-config.el` and to the README options table. Create `neoment-crypto.el` with the state object, `make-process` call, filter and `neoment-crypto-request`, and require it in `neoment.el`. Verify with ERT tests against a fake helper: replies in reverse order, a line split inside a UTF-8 character, two lines in one chunk, junk lines, an error reply, a timeout followed by a late reply, and `not_running`.
- [x] 2.2 Implement start with `hello`, the version check, and stop (close stdin, wait up to 2 s, kill), on `neoment-http-shutdown-hook` and `neoment-client-reset-hook`. Verify with ERT tests: a wrong version shows both numbers and sends nothing more, a missing program starts nothing and shows nothing, a program that cannot run shows one error, a helper that ignores EOF is killed, and events of an old process change nothing.
- [x] 2.3 Implement the crash restarts. Verify with ERT tests with stubbed timers and clock: pending callbacks get an error, the delays are 1, 2, 4, 8 and 16 s, two messages in a crash loop, the count starts again after 60 s ready, and a stop during the delay cancels the restart.

## 3. Key store and passphrase

- [x] 3.1 Implement the store directory, its creation and its deletion. Verify with ERT tests: `../../x`, `/`, an empty and a non-ASCII device id all give a directory directly inside `crypto/`; two users with one device id differ; the directory has mode 0700 and a child process inherits umask 077; a failed deletion shows an error naming the directory.
- [x] 3.2 Implement the passphrase steps of design decision 6, up to `init`. Verify with ERT tests using a temporary netrc file and no real `auth-sources`: an existing entry, first use, a declined question, `auth-source-save-behavior` nil, `auth-sources` nil, a missing file on Emacs 31 or later, a source that signals an error, `C-g`, a missing and a wrong passphrase for an existing store with `yes` and `no`, waiting while the minibuffer is active, and a session that ends while a question is open. Check that the passphrase is in neither `*Messages*` nor the process command.
- [x] 3.3 Add an ERT test that runs `crypto/target/debug/neoment-crypto` when it exists and is skipped otherwise. Verify that, with the binary built (locally or in GitHub Actions), it creates a store, stops, reopens it, finds mode 0600 on every file, and gets `store_locked` from a second helper.
- [x] 3.4 Extend `crypto.yml` to build the debug binary, install Emacs as `test.yml` does, and run `test/neoment-crypto-test.el` with `NEOMENT_TEST_CRYPTO_HELPER=1`, and make the test of 3.3 fail instead of skip when that variable is set and the binary is missing. Verify in GitHub Actions that the test ran and was not skipped, and that it fails with the variable set and no binary.

## 4. Session lifecycle

- [x] 4.1 Use the `device_id` of the login and `whoami` responses. Verify with ERT tests for password, SSO and OAuth, with and without the field.
- [x] 4.2 Start the helper from `neoment-sync-start` unless silent, delete the store in `neoment-auth-end-local-session`, and pass from `neoment-token.el` whether the keys are kept. Verify with ERT tests: login, restore, sync stop and start, logout, refused logout, deactivation, `M_UNKNOWN_TOKEN` with and without soft logout, `invalid_grant`, a bare 403 on refresh, a successful refresh, account switch, quit, logout without the program installed, and `d` on another session.

## 5. Placeholders and documentation

- [x] 5.1 Turn `neoment-undecryptable-text` into a function and use it for new and cached placeholders. Verify with ERT tests: both texts, a cached placeholder loaded after an install, and the existing tests of `neoment-encryption-test.el` with an isolated `exec-path`.
- [x] 5.2 Update the README: the "Encrypted rooms" section (building the helper with cargo, that nothing is decrypted yet, the `auth-source` entry and how to write one by hand, `~/.authinfo.gpg`, one Emacs at a time, how to try again), "Files" (`neoment/crypto/`, when it is deleted, not affected by `neoment-save-session`), "Troubleshooting", "Not supported" and "Development" (cargo commands and CI). Verify each claim against the code and run each command as written.

## 6. Integration checks

- [x] 6.1 Run `make compile lint test` and the three cargo checks (cargo locally or in GitHub Actions), and verify that all pass with no warnings, with the helper built and again with it hidden from the tests.
- [x] 6.2 Run `openspec validate --all --strict` and verify that it passes.
- [x] 6.3 Try the real helper in `emacs -Q` with a temporary `user-emacs-directory` and `auth-sources`, and a fake or local homeserver, not a real account (locally or in GitHub Actions). Verify by checking: first login with its question, restart with the same keys, `kill -9` of the helper followed by a restart, quit leaving no process, and logout deleting the directory.

## 7. Review findings

- [x] 7.1 Refresh before a refused token ends the session, without repeating, and adopt only tokens of the same device. Verify with ERT tests: an expired token without `soft_logout`, a refresh refused for good, a new token refused as well, and saved tokens of another device.
- [x] 7.2 Replace keys in the helper with `replace`, and keep keys another Emacs uses when the session expires. Verify with Rust tests (locked, replaced, no passphrase) and ERT tests (locked during the question, no question for used keys, expiry and logout).
- [x] 7.3 Ask before saving with a full `yes`, and only when the user is free. Verify with ERT tests and in a terminal `emacs -Q -nw` with temporary directories: `query-replace`, `C-x`, `C-u`, Isearch, a blocking command, typing, `M-x`, stray keys, and a crash right after a question.
- [x] 7.4 Run no timer while stopping, exit instead of aborting on a panic, and report `store_passphrase` only for a failed decryption. Verify with ERT and Rust tests.

## Workflow follow-up

- When archiving, update the Purpose of `openspec/specs/matrix-encryption/spec.md` to mention the helper and its key store.
- Before #358, check the device id of a restored session with `whoami`: sessions saved before this change hold the id that was asked for, which the server may have replaced.
- Before #358 uploads keys, decide how a login with a new key store gets a new device id (see Risks in design.md).

# Proposal

## Why

Reading encrypted rooms needs the helper `neoment-crypto`, and today the only way to get it is to build it with Rust and a C compiler. This change (issue #361, step 1e of #353, the last one of E2EE phase 1) publishes built helpers and adds a command that installs the right one.

## What Changes

- **Releases:** pushing a tag `crypto-v0.<protocol>.<n>` builds the helper for Linux (x86_64, aarch64), macOS (x86_64, aarch64) and Windows (x86_64) in GitHub Actions, and publishes the five programs with a `SHA256SUMS` file. Pull requests that touch the helper or this workflow run the same builds without publishing.
- **Version rule:** the crate's version is `0.<protocol>.<n>`, as it has been so far by habit. A test now enforces it, so Neoment knows from a tag alone whether a release speaks its protocol.
- **`neoment-crypto-install`:** finds the newest release for the protocol Neoment speaks, asks for confirmation naming the URL, downloads the program for the computer, checks its SHA-256, and installs it in `~/.emacs.d/neoment/bin/`. While sync runs, the new helper is started at once.
- **Lookup:** with the default `neoment-crypto-program`, the installed helper is used, else the one in `exec-path`. The option itself is never changed, so nothing is written to the user's configuration and a customized value always wins.
- **Hints:** when the helper is missing or too old, the message names the command. When the helper is too new, it says to update Neoment.
- **README:** installing with the command, by hand, with `cargo install` or by building; what the checksum protects against; how to release the helper.

Differences from the issue, explained in design.md:

- `neoment-crypto-program` is not set by the install, the lookup finds the program (decision 5).
- There is no option `neoment-crypto-install-directory` (decision 5).

Out of scope: distribution packages (as in the issue), updating the helper automatically or checking for updates, signatures or attestations, and other platforms (they can build with cargo).

## Capabilities

### New Capabilities

None. `matrix-encryption` owns the helper and `continuous-integration` the workflows.

### Modified Capabilities

- `matrix-encryption`: the install command, the hints to it, and the versions of the helper.
- `client-configuration`: where the helper is looked up with the default option.
- `media-attachments`: the text for an encrypted file without a helper gets the same hint.
- `continuous-integration`: the release workflow and its run without publishing.

## Impact

- New: `neoment-crypto-install.el`, `test/neoment-crypto-install-test.el`, `.github/workflows/crypto-release.yml`.
- Elisp: `neoment-client.el` (lookup, text), `neoment-crypto.el` (lookup, message), `neoment-config.el` (docstring), `neoment.el` (menu and subcommand).
- Rust: `crypto/Cargo.toml` (strip symbols), a test in `crypto/src/protocol.rs`. No change of the protocol or the version.
- `README.md`.
- Network: `api.github.com`, `github.com` and the download host it redirects to, only when the user runs the command. No Matrix credentials are sent there.
- Repository: the owner pushes the first tag, `crypto-v0.4.0`, after the merge. Until then the command says that there is no release.

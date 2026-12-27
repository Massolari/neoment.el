# Tasks

Rust is verified in GitHub Actions only, as in #358 to #360: install no toolchain on the development machine. "ERT" means tests run with `make test`; `make compile` and `make lint` must pass after each group. Tests make no real request, except in 4.1.

## 1. Release workflow

- [x] 1.1 Add the Rust test that the crate's version starts with `0.<PROTOCOL_VERSION>.`, and `strip = true` in the release profile (design decisions 1 and 6). Verify in GitHub Actions that `cargo test --locked` passes, and that it fails in a temporary commit with another `PROTOCOL_VERSION`.
- [x] 1.2 Add `.github/workflows/crypto-release.yml` with the jobs `build`, `checksums` and `publish` (design decisions 6 and 7). Verify on the pull request: the five builds pass with their tests and the `hello` check, `publish` is skipped, the uploaded files are the five programs and a `SHA256SUMS` that `shasum -a 256 -c` accepts, `ldd` calls the Linux programs static, and no job but `publish` has more than `contents: read`.
- [x] 1.3 Verify the checks for a tag without publishing: run the script lines of the tag check locally with a right tag, a wrong tag and one with shell characters in its name, and read `gh release create --help` against the options used. Verify that the job is skipped for `pull_request` by its `if`.
- [x] 1.4 Verify the README's cargo command (5.1) once in GitHub Actions, in a temporary step with `--branch fix/issue-361` instead of `--tag`: it finds the crate in the subdirectory and the program answers `hello`. Remove the step.

## 2. Lookup and messages

- [x] 2.1 Add `neoment-crypto-program-file` and use it in `neoment-encryption-installed-p` and `neoment-crypto--launch`; update the docstring of `neoment-crypto-program` (design decision 5). Verify with ERT all scenarios of the `client-configuration` delta, that a file in `neoment/bin/` that is not executable is not used, and the name with `.exe` when `system-type` is `windows-nt`.
- [x] 2.2 Add the hints to `neoment-undecryptable-text` and `neoment-crypto--check-version` (design decision 8), and update the existing tests that compare these texts. Verify with ERT the scenarios of "Hints to the install command" and of the `media-attachments` delta, that a version that is not a number gets the message without a hint, and that a placeholder loaded from the cache after an install has no hint.
- [x] 2.3 Update the README tables and texts that quote these messages ("Encrypted rooms", "Encryption helper", "Options"). Verify with `grep -n 'not installed\|speaks protocol\|neoment-crypto-program' README.md` against the code.

## 3. Install command

- [x] 3.1 Add `neoment-crypto-install.el` with the table of targets, the choice of the release and the three refusals (design decisions 1, 2 and 6). Verify with ERT: each row of the table, also `arm64` for `aarch64`; FreeBSD, 32-bit x86, ARM Windows and Android are refused; the scenarios of "finds the release" and "Install refused", each with the number of requests made; releases without the expected fields; and the comparison of the table with the workflow file.
- [x] 3.2 Add the question, the downloads, the check and the cleaning up (design decisions 2 to 4). Verify with ERT and stubbed requests that write files: the scenarios of "only after confirmation" and "checked and private", among them no `Authorization` header, no directory in `neoment/` after a no, and the URL in the question; HTTP errors in each of the three requests; a checksum in upper case, one of the wrong length, and a name that only begins like the one of the program; mode 0700 with the umask 022; quit during the question and during each download, followed by a second installation.
- [x] 3.3 Replace the running helper (design decision 4). Verify with ERT and the fake helper: the scenarios of "Install replaces the running helper", with a `rename-file` that signals for Windows; the store and its passphrase are used again; waiting sync responses reach the new helper; no crash message.
- [x] 3.4 Autoload the command and add it to `neoment-subcommands` and `neoment-menu`. Verify with ERT the subcommand and the key, and with `emacs -Q --batch` that the generated autoloads have the command.

## 4. Real requests

- [x] 4.1 With a temporary `user-emacs-directory`, run the downloading code against a small file of a public release that has checksums, once with `plz` and once with `url.el`. Verify that redirects are followed, the SHA-256 matches, and on macOS that the file has no `com.apple.quarantine` attribute. Verify that the command itself says that there is no release yet.
- [x] 4.2 Run the program for this computer from the artifacts of the pull request, put in `neoment/bin/` of a temporary `user-emacs-directory`: it answers `hello` through `neoment-crypto-start` with a fake homeserver, as in the tests of the real helper.

## 5. Documentation

- [x] 5.1 Rewrite the start of "Encryption helper" in the README and update "Installation", "Files" (`neoment/bin/`, mode, kept at logout), "Commands", "Troubleshooting" and "Development" (tests of the release, how to release, tag on `main`) as in design decision 9. Verify each command by running it as written, except those that need the first release, and each claim about the checksum against design decision 3.
- [x] 5.2 Update the commentary of `neoment-crypto.el` and the module comment of `neoment-crypto-install.el`, and add the install command to the Purpose of the `matrix-encryption` spec and the helper releases to that of `continuous-integration`. Verify with `openspec validate --all --strict`.

## 6. Integration checks

- [x] 6.1 Run `make compile lint test`, and verify that `test.yml`, `crypto.yml` and `crypto-release.yml` pass on the pull request and that the repository still has no release and no tag.

## Workflow follow-up

- After the merge the owner pushes `crypto-v0.4.0` on a commit of `main`, checks the six files of the release, and runs `M-x neoment-crypto-install` from the keyboard in a normal Emacs, once without a helper and once with one in use.
- The owner may turn on immutable releases in the repository's settings before that.
- Then #361 and #353 can be closed.

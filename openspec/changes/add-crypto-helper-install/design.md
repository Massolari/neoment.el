# Design

## Context

See proposal.md for the motivation. Facts, checked on 2026-12-27 in the code, in the published sources of the tools, or by running them:

**This repository**
- The crate had the versions 0.1.0 to 0.4.0 for the protocols 1 to 4. Nothing states or checks that rule.
- The repository is public, has no tag and no release, and gives workflows a read-only token by default. Immutable releases are off.
- `neoment-encryption-installed-p` and `neoment-crypto--launch` both call `executable-find` on `neoment-crypto-program`. Nothing else looks for the helper.
- `neoment-http-request` adds no credentials (`neoment-api-request` does). It follows redirects with both backends. With `plz` it refuses to write a file that exists; with `url.el` it writes the file with the umask's mode.
- `neoment-http-shutdown` (quit) drops the callbacks of running requests; logout does not.
- `neoment-crypto-start` does nothing while a helper is used. `neoment-crypto-stop` waits for the exit, keeps the waiting sync responses for the next helper, and is not taken for a crash.
- The helper has no code for a particular system. CI only builds and runs it on Linux x86_64 with glibc.

**MELPA**
- `package-build-version-regexp` is ``\`\(?:\|[vVrR]\|\(?:release\|%p\)[-/]v?\)?\(?1:[0-9]+\(\.[0-9]+\)*\)\'``, with `%p` the package name, and `package-build-tag-version` skips tags that do not match. Run on examples with the package name `neoment`: `crypto-v0.1.0` and `crypto-0.1.0` do not match; `v0.1.0`, `0.1.0` and `neoment-0.1.0` do. MELPA Stable uses this function only.
- Neoment has no MELPA recipe yet. A recipe must not set a `:version-regexp` that accepts `crypto-v`.
- `use-package :vc` and `package-vc` find a release by the last change of the `Version:` header, not by tags.

**GitHub**
- `releases/latest` returns one release for the whole repository, chosen by the date of its commit. It says nothing about the protocol, and a later release of the Emacs package would take its place.
- `GET /repos/<repo>/releases?per_page=100` works without an account, 60 times an hour per address. It leaves out drafts.
- `gh release create` with files makes a draft, uploads, then publishes, and deletes the draft when an upload fails.
- The workflow's own token cannot create a release for a commit that changes files in `.github/workflows/` compared with the default branch.
- Standard runners are free for public repositories and exist for the five targets.

**Systems**
- Apple Silicon only runs signed programs. The linker of Xcode adds an ad-hoc signature (`flags=adhoc,linker-signed` on a test program).
- macOS checks the notarization of files with the `com.apple.quarantine` attribute, which browsers set. `Emacs.app` does not ask for it (`LSFileQuarantineEnabled` is not in its `Info.plist`), and a file downloaded with `neoment-http-request` did not have it.
- Renaming a new program over one that runs works on macOS: the old process went on and the next start ran the new one. It is the same on Linux. Windows refuses it while the program runs.
- `cc`, which compiles SQLite, looks for `aarch64-linux-musl-gcc` when it builds for ARM with musl. Ubuntu's `musl-tools` only has `musl-gcc`.

## Goals / Non-Goals

**Goals:**
- One keyboard command from "not installed" to readable messages.
- No request, download or change of the configuration that the user did not ask for.
- A release that is broken on a platform is not published.

**Non-Goals:**
- Protection against someone who controls the repository or its releases (decision 3).
- Looking for updates. The protocol check says when a new helper is needed.

## Decisions

### 1. The version names the protocol

The crate's version is `0.<protocol>.<n>` and the tag `crypto-v<version>`. A Rust test compares `CARGO_PKG_VERSION` with `PROTOCOL_VERSION`, and the release workflow asks the built program with `hello`. So Emacs compares protocols by the tag alone, before anything is downloaded, and the README can name the right tag for `cargo install`.

The elisp side takes the tags that match `\`crypto-v0\.<neoment-crypto-protocol-version>\.[0-9]+\'`, without pre-releases, and the highest by `version<`.

Alternatives:
- The protocol in the name of each file, or a manifest file per release: more to publish and read, for the same information.
- One tag per protocol that moves with each fix: a published file would change under its URL, and immutable releases forbid it.
- The exact release and checksums written in `neoment-crypto-install.el`. That would need no request before the question and protect better, but the checksums exist only after the release was built from a commit that would have to contain them, and each fix of the helper would need a change of the package. The issue asks for the latest release.

Only the first 100 releases are read. This is far beyond what is expected; an older protocol than those would get "no release".

### 2. One request, one question, then the download

`neoment-crypto-install` is in its own file, `neoment-crypto-install.el`:

1. Refuse, with `user-error` and without a request, when the option is customized, the platform is unknown or an installation runs.
2. Show `Looking for the encryption helper on GitHub…` and request the list of releases.
3. Ask `Download the encryption helper 0.4.0 from <URL>? `, with the URL of the program. The URL is built from the repository, the tag and the file name, all known to Neoment, and not taken from the answer.
4. After `yes`, request `SHA256SUMS`, then the program.
5. Check, stop the helper, move the program into place, start the helper when sync runs, and show `Encryption helper 0.4.0 installed`.

**The list is requested before the question.** The question has to name the URL, and the URL depends on the list. This request downloads no program, writes nothing to disk, and is made only because the user ran the command; GitHub sees the address of the computer and the name of the HTTP client. A question before it would be one more prompt that says less. Nothing in the start, sync or messages of Neoment calls GitHub.

Everything is asynchronous, as all requests of Neoment. The question is asked from a timer, not in the callback of the request, with `inhibit-quit` nil, and by `neoment-crypto--ask`, which wants a full `yes`: the user may be typing by then. When a minibuffer is active, the installation is cancelled with a message, as in `neoment-media.el`.

One variable marks a running installation. Every end clears it and deletes the temporary directory; `neoment-http-shutdown-hook` does it on quit, when callbacks never come. The steps check that their installation is still the current one, since the question may be answered after a quit.

Timeouts: 30 seconds for the two small requests, 10 minutes for the program.

### 3. What the checksum is for

It finds a download that was cut short or damaged, an error page saved as a program, a proxy that changed the file, and files that were mixed up between the build and the release.

It does **not** protect against someone who can publish releases or change the repository or its workflow: the checksums come from the same place. What is left there is HTTPS, and the build in GitHub Actions from a public commit with a committed `Cargo.lock`. The README says this in these words, and that building the helper oneself avoids trusting the release.

Alternatives: the `digest` field that GitHub's API gives for each file would save a request, but protects against nothing more, is not part of the release, and cannot be used by someone who installs by hand. Signatures and attestations need a program to check them (`gh`, `cosign`), or a key in elisp.

### 4. Installing without a half-written program

- `neoment/bin/` is created with `neoment-storage--ensure-private-dir`, after the `yes`.
- The files are downloaded to a new directory in it, made with `make-temp-file` (mode 0700). A new directory rather than a file, since `plz` refuses a file that exists. It is on the same file system, so the last step is a rename.
- The SHA-256 is computed by `secure-hash` on the bytes of the file. The line of the program in `SHA256SUMS` is found by its full name.
- After the check: mode 0700, `neoment-crypto-stop`, `rename-file` over the old program, `neoment-crypto-start` when sync runs. The helper is stopped on every system, since it would have to be started again anyway to be of use. If the rename fails, the error is shown and the helper, which is still the old one, is started.
- On macOS, a rename also avoids writing into a signed program, for which the system can kill it.
- Another Emacs that uses the installed helper keeps the old one until it starts it again on macOS and Linux. On Windows it makes the rename fail.

The name is `neoment-crypto`, or `neoment-crypto.exe` when `system-type` is `windows-nt`. It is not in `neoment/crypto/`, which holds only key stores.

### 5. The lookup finds the installed helper, the option stays as it is

A new `neoment-crypto-program-file` in `neoment-client.el` returns the file to run, or nil:

- The option is `"neoment-crypto"`, its default: the installed program when it is executable, else `executable-find`.
- Another string: `executable-find`, as now.
- nil: nil.

`neoment-encryption-installed-p` and `neoment-crypto--launch` use it. So the installed helper is found after a restart with nothing saved.

The issue says that the command "points `neoment-crypto-program` at it". Alternatives for doing that literally:
- `setq` alone is lost at the next start of Emacs.
- `customize-save-variable` writes to the user's init file or `custom-file`, fails in `emacs -Q`, and a `setq` in the init file silently wins over it at the next start.

A customized option always wins, so an installed program would not be used. The command therefore refuses in that case and names the option, instead of downloading something without effect or overriding the user's choice.

The installed program goes before `exec-path`, so the command also helps someone whose `exec-path` has a helper that is too old. In return, a newer one put in `exec-path` later is not used while the installed one is there. The README says to delete `neoment/bin/` then.

`neoment-crypto-install-directory` from the issue is left out: the program is found without configuration because its place is fixed, and someone who wants it elsewhere can put it in `exec-path` or name it with the existing option.

### 6. Five targets, static on Linux

| Emacs | Target | Runner |
| --- | --- | --- |
| `gnu/linux`, x86_64 | `x86_64-unknown-linux-musl` | `ubuntu-24.04` |
| `gnu/linux`, aarch64 | `aarch64-unknown-linux-musl` | `ubuntu-24.04-arm` |
| `darwin`, x86_64 | `x86_64-apple-darwin` | `macos-26-intel` |
| `darwin`, aarch64 or arm64 | `aarch64-apple-darwin` | `macos-26` |
| `windows-nt`, x86_64 | `x86_64-pc-windows-msvc` | `windows-2025` |

The files are named `neoment-crypto-<target>`, with `.exe` for Windows. They are programs and not archives, so Emacs has nothing to unpack.

- **Platform:** `system-type` and the first part of `system-configuration`, which describe the Emacs that runs. An x86_64 Emacs under Rosetta gets the x86_64 program, which runs there. A 32-bit Emacs is refused.
- **Linux:** musl instead of glibc. A program linked to glibc needs at least the version of the build machine, and does not start on Alpine or NixOS. The helper uses no network, names or locales, where musl differs, and is not limited by its slower memory allocation. The workflow installs `musl-tools` and sets `CC_<target>=musl-gcc`.
- **macOS:** no notarization, which needs a paid account. The ad-hoc signature is enough for a file without the quarantine attribute, so the command works. Someone who downloads with a browser has to remove the attribute with `xattr -d com.apple.quarantine`; the README says so. The oldest supported macOS is Rust's default.
- **Windows:** linked with the static C runtime (`+crt-static`), so that no Visual C++ package is needed.
- `strip = true` in the release profile makes the download smaller. The place of a panic, the only thing the helper reports, stays.

Each target is built on its own system, so its tests and the `hello` check run the real program. This finds a missing signature, a missing library, and problems with files and locks on systems where CI never ran the helper.

### 7. The release workflow

`.github/workflows/crypto-release.yml` runs for `push` with the tags `crypto-v*`, and for `pull_request` with changes in `crypto/**` or in itself. One workflow for both, so that what is tried is what releases.

| Job | Runs for | Access | Does |
| --- | --- | --- | --- |
| `build` (five) | both | `contents: read` | for a tag, compares it with the version; `cargo test` and `cargo build` with `--release --locked --target`; `hello`; on Linux, checks that the program is static; uploads it |
| `checksums` | both | `contents: read` | collects the five, fails unless they are five, writes and checks `SHA256SUMS`, uploads the six files |
| `publish` | `if` a tag was pushed | `contents: write` | downloads the six files and runs `gh release create --verify-tag --latest=false` |

- The workflow has `contents: read`, and only `publish` asks for more. That job checks out nothing and runs no code of the repository or of a crate. `pull_request` (not `pull_request_target`) gives pull requests from forks a read-only token too.
- A pull request runs everything but `publish`. That job is the part that is not tried: it has two steps, and when it fails nothing is published and it can be run again.
- `checkout` with `persist-credentials: false`, as in the other workflows. Only actions of GitHub are used. No cache: a pull request or another run could put something into it that ends in a release. The builds take longer for it, which only matters for changes in `crypto/`.
- The tag reaches the shell through an environment variable and in quotes, never through `${{ }}` in a script.
- `--latest=false` keeps the "Latest" mark for releases of the Emacs package.
- Tests share the dependencies with the build, since they use the same profile and target. Time limit 30 minutes, as Windows without a cache is slow; `crypto.yml` keeps its 15.

An ERT test reads the targets from the workflow file and compares them with the table in elisp, in both directions.

### 8. Messages

`neoment-undecryptable-text` and `neoment-crypto--check-version` add the hints of the spec. A default option is tested with `equal`, so `(setq neoment-crypto-program "neoment-crypto")` counts as default, as it means the same.

A helper that is too new is not solved by the command alone: a newer helper may have changed the key store. So the message asks to update Neoment.

There is still no message at login when the helper is missing: encryption is optional.

### 9. README

"Encryption helper" starts with the command, followed by: other ways to install (a release by hand with `sha256sum -c` or `shasum -a 256 -c` and `chmod`, cargo, building), updating, removing, and what the checksum does and does not protect against, with the pinned version of matrix-sdk-crypto.

The cargo command is `cargo install --locked --git https://github.com/Massolari/neoment.el --tag crypto-v0.4.0 neoment-crypto`. The issue's command has neither option. Without `--tag` it builds `main`, whose protocol may be newer than that of the installed Neoment. Without `--locked`, older versions of cargo ignore `Cargo.lock` and with it the pinned dependencies. The README also says that `~/.cargo/bin` has to be in `exec-path`, which it often is not in Emacs started from the desktop.

"Development" gets the steps of a release: set the version, merge, and push `crypto-v<version>` on a commit of `main` (elsewhere GitHub may refuse the release, see Context). After a change of the protocol this should follow at once, since those who install from `main` need the new helper.

## Risks / Trade-offs

- [A change of the protocol on `main` without a release leaves the command without a program] → The error says so and points to the README for building. The release steps say to tag at once. Not automated: a release stays a decision of the owner.
- [CI never ran the helper on Windows and macOS, so the first run may show failures in it] → The tests run there in the pull request of this change. A failure is corrected in it when it is small; otherwise the target is taken out of the table and the workflow, with an issue, and the user is told.
- [Neoment itself is not tested on Windows] → Only the choice of the file and its name are, by ERT with other values of `system-type`. The README does not promise more.
- [A stolen account or a malicious dependency can publish a bad helper] → See decision 3. Read-only builds, no cache, a committed lock file and pinned matrix-sdk-crypto make it harder. The owner can turn on immutable releases in the settings of the repository, so that published files and their tags cannot change; the workflow works with them.
- [GitHub limits requests without an account to 60 an hour per address] → One request per use. The error shows `HTTP 403`.
- [Emacs killed during the download leaves a temporary directory in `neoment/bin/`] → It is never run, and can be deleted. No code for it.
- [Runner names get old] → The workflow then fails without publishing.

## Migration Plan

1. Merge. Existing setups go on: a customized option or a helper in `exec-path` is used as before.
2. The owner pushes `crypto-v0.4.0` on the merge commit and tries the command.
3. Rollback: revert the elisp; the option was never changed, so the old lookup works. A bad release is deleted, or replaced by the next `<n>`.

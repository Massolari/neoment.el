# Spec Delta

## MODIFIED Requirements

### Requirement: Encrypted message placeholder
An `m.room.encrypted` event SHALL add a timeline message with the event's id, sender and timestamp and a placeholder text, whether it comes from sync, a history page, a missing messages page, the events around another event, a thread page or a room preview. The text SHALL be as in "Placeholder text before decryption" and "Reasons for failed decryption". An event received more than once SHALL add one message.

#### Scenario: Live event
- **WHEN** sync delivers the encrypted event `$e` from `@bob:s` in an open room
- **THEN** the timeline shows one message `$e` from `@bob:s` at the event's time with the placeholder text

#### Scenario: History event
- **WHEN** a history page holds an encrypted event
- **THEN** its placeholder is shown at its place in the timeline

#### Scenario: Seen twice
- **WHEN** the same encrypted event arrives from sync and then in a history page
- **THEN** it is shown once

#### Scenario: Helper not installed
- **WHEN** the helper program is not found, `neoment-crypto-program` has its default value, and an encrypted event arrives
- **THEN** its text is `Unable to decrypt: encryption support is not installed (M-x neoment-crypto-install)`

#### Scenario: Helper installed
- **WHEN** the helper is ready and an encrypted event arrives
- **THEN** its text is `Decrypting…` until the helper answers

### Requirement: Placeholder text before decryption
Until an encrypted message was tried, its text SHALL be `Unable to decrypt: encryption support is not installed`, with the hint of "Hints to the install command", when the helper is not found, `Decrypting…` while it is ready, `Unable to decrypt yet: encryption is starting` while it starts, restarts or waits for the user, and `Unable to decrypt: encryption is off` otherwise. The text SHALL follow each change. `Decrypting…` SHALL end when the helper did not answer within 30 seconds.

#### Scenario: Passphrase question open
- **WHEN** a room is opened while the question about the passphrase is open
- **THEN** its encrypted messages say `Unable to decrypt yet: encryption is starting`, and are decrypted after the key store opens

#### Scenario: Encryption turned off
- **WHEN** the user declines that question
- **THEN** the same messages say `Unable to decrypt: encryption is off`

#### Scenario: Helper hangs
- **WHEN** the helper never answers a `decrypt` request
- **THEN** the message stops saying `Decrypting…` after 30 seconds

### Requirement: Protocol version check
The first request SHALL be `hello`, and the helper SHALL answer it with its protocol version and refuse any earlier command. When the version is not the one the client needs, the client SHALL stop the helper, not start it again by itself, and show `The encryption helper speaks protocol <theirs>, but Neoment needs <ours>`, followed by what to do as in "Hints to the install command".

#### Scenario: Different version
- **WHEN** the helper answers `hello` with protocol 3 and the client needs 4
- **THEN** the message names 3 and 4, the helper is stopped, no passphrase is sent to it, and Neoment works without encryption

#### Scenario: Command before hello
- **WHEN** the helper receives `init` before `hello`
- **THEN** it replies with the error code `hello_required`

## ADDED Requirements

### Requirement: Hints to the install command
While `neoment-crypto-program` has its default value, the text for a helper that is not found SHALL end with ` (M-x neoment-crypto-install)`, and the message for a helper with an older protocol with `: run M-x neoment-crypto-install`. With another value, neither SHALL name the command. The message for a helper with a newer protocol SHALL end with `: update Neoment`.

#### Scenario: Too old
- **WHEN** a helper found through the default value speaks protocol 3 and the client needs 4
- **THEN** `The encryption helper speaks protocol 3, but Neoment needs 4: run M-x neoment-crypto-install` is shown

#### Scenario: Too new
- **WHEN** the helper speaks protocol 5 and the client needs 4
- **THEN** `The encryption helper speaks protocol 5, but Neoment needs 4: update Neoment` is shown

#### Scenario: Own program
- **WHEN** `neoment-crypto-program` is the file name of a helper the user built, which speaks protocol 3
- **THEN** the message names 3 and 4 and not the command

#### Scenario: Disabled
- **WHEN** `neoment-crypto-program` is nil
- **THEN** encrypted messages say `Unable to decrypt: encryption support is not installed`

### Requirement: Helper versions name the protocol
The version of the helper SHALL be `0.<protocol>.<n>`, where `<protocol>` is the protocol version it answers to `hello`, and `<n>` grows with each release for that protocol. The release tag SHALL be `crypto-v` followed by the version.

#### Scenario: Protocol raised without the version
- **WHEN** a change raises the protocol version of the helper to 5 and leaves the version at 0.4.0
- **THEN** a test of the helper fails

#### Scenario: Package archives
- **WHEN** a package archive that takes versions from tags such as `v1.2.0` or `1.2.0` reads the repository's tags
- **THEN** `crypto-v0.4.0` is not a version of the Emacs package

### Requirement: Install command finds the release
`neoment-crypto-install` SHALL choose, among the published releases of the repository, the highest version for the protocol the client speaks, compared as numbers, and in it the program for the operating system and architecture Emacs was built for. Releases for other protocols, pre-releases and other releases SHALL be ignored. When there is none, or the request fails, an error SHALL say so and nothing SHALL be downloaded.

#### Scenario: Newer protocol released
- **WHEN** the releases are `crypto-v0.5.0`, `crypto-v0.4.10`, `crypto-v0.4.9` and `v2.0.0`, and the client speaks protocol 4
- **THEN** `crypto-v0.4.10` is chosen

#### Scenario: No release yet
- **WHEN** no release has the protocol of the client
- **THEN** the error says that there is no release for that protocol, and nothing is asked

#### Scenario: Emacs for x86_64 on an Apple Silicon Mac
- **WHEN** the running Emacs was built for x86_64 macOS
- **THEN** the program for x86_64 macOS is chosen

#### Scenario: GitHub unreachable
- **WHEN** the request for the releases fails
- **THEN** one error with the reason is shown and nothing changes on disk

### Requirement: Install only after confirmation
Neoment SHALL contact GitHub only when the user runs `neoment-crypto-install`, never by itself. Before the confirmation the command SHALL only request the list of releases. It SHALL then ask, naming the full URL of the program, and accept only a full `yes`. Without it, or when the minibuffer is in use by then, nothing SHALL be downloaded or changed. No request to GitHub SHALL carry data of the Matrix session.

#### Scenario: Declined
- **WHEN** the user answers no or quits the question
- **THEN** neither the program nor its checksums are requested, and no file or directory is created

#### Scenario: Helper missing at login
- **WHEN** the user logs in without a helper and opens an encrypted room
- **THEN** no request goes to GitHub

#### Scenario: Minibuffer in use
- **WHEN** the user opened another minibuffer prompt before the list of releases arrived
- **THEN** that prompt is not disturbed, a message says that the installation was cancelled, and nothing is downloaded

#### Scenario: Request without credentials
- **WHEN** the command runs in a logged-in session
- **THEN** none of its requests has the access token

### Requirement: Installed helper is checked and private
The downloaded program SHALL be installed only when its SHA-256 is the one the release's checksums name for it. It SHALL be installed as `neoment-crypto`, on Windows `neoment-crypto.exe`, in `<user-emacs-directory>/neoment/bin/`, with mode 0700 for the file and the directory. Until it was checked, it SHALL have no place where Neoment would run it. After any failure, the downloaded files SHALL be deleted and an installed helper SHALL be left as it was.

#### Scenario: Wrong checksum
- **WHEN** the SHA-256 of the downloaded program differs from the one in the checksums
- **THEN** an error says so, the download is deleted, and the helper installed before is still used

#### Scenario: No checksum
- **WHEN** the checksums cannot be fetched or do not name the program
- **THEN** nothing is installed

#### Scenario: Installed
- **WHEN** the checksum is right
- **THEN** the program is in `neoment/bin/` with mode 0700, no other file is left there, and a message names its version

#### Scenario: Quit during the download
- **WHEN** the user runs `neoment-quit` during the download
- **THEN** nothing is installed, no partial file is left, and the command can be run again

### Requirement: Install replaces the running helper
Before the new program takes its place, the helper of this Emacs SHALL be stopped. When sync runs, a helper SHALL be started afterwards, also when putting the new program in place failed. When sync does not run, none SHALL be started. The keys SHALL be kept.

#### Scenario: Update while in use
- **WHEN** the helper runs and the user installs a newer one
- **THEN** the old one ends, the new one is started with the same keys, and no crash is reported

#### Scenario: First install with a room open
- **WHEN** sync runs without a helper, an encrypted room is open, and the user installs the helper
- **THEN** it starts without restarting sync or Emacs, and the messages are tried again

#### Scenario: Not logged in
- **WHEN** the user installs the helper before logging in
- **THEN** it is installed, no process is started, and it starts with the sync of the next login

#### Scenario: File in use on Windows
- **WHEN** another Emacs runs the installed helper on Windows, so it cannot be replaced
- **THEN** an error with the reason is shown and the old helper is started again

### Requirement: Install refused
`neoment-crypto-install` SHALL make no request and explain why when it cannot help: when `neoment-crypto-program` does not have its default value, since the installed program would not be used; when there is no program for the platform, naming the platform and pointing to the README; and when an installation is already running.

#### Scenario: Customized program
- **WHEN** `neoment-crypto-program` is `~/bin/my-helper`
- **THEN** the error names the option and its value, the option keeps it, and no request is made

#### Scenario: Unsupported platform
- **WHEN** Emacs was built for FreeBSD, or for 32-bit x86
- **THEN** the error names the platform and says how to get the helper, and no request is made

#### Scenario: Run twice
- **WHEN** the command is run again while the program is downloaded
- **THEN** an error says that it is being installed, and the first installation goes on

### Requirement: Install command is reachable
`neoment-crypto-install` SHALL be autoloaded and reachable as `M-x neoment-crypto-install`, as the subcommand `install_encryption_helper` of `neoment-command`, and as `e`, labelled `Install the encryption helper`, in the Settings column of `neoment-menu`.

#### Scenario: From the menu
- **WHEN** the user opens `neoment-menu` and presses `e`
- **THEN** the install command runs

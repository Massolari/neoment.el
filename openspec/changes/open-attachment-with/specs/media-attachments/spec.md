# Spec Delta

## ADDED Requirements

### Requirement: Open with a chosen program
`O` SHALL fetch the file at point just as `o` does: a message attachment (see Open message attachment) or an `mxc://` emoticon or reaction (see Open mxc image). It SHALL then ask for a shell command and run it on that file instead of calling `neoment-on-open-attachment-function`. Download errors SHALL be shown as they are for `o`.

#### Scenario: Open a PDF with a chosen program
- **WHEN** the user presses `O` on a message whose attachment is `report.pdf` and enters `zathura`
- **THEN** the attachment is downloaded to the media directory, `zathura` runs with that file and `neoment-on-open-attachment-function` is not called

#### Scenario: Open a custom reaction with a chosen program
- **WHEN** the user presses `O` on a custom reaction `:blob:` whose media is a WebP image and enters `gimp`
- **THEN** `gimp` runs with the downloaded file ending in `.webp`

#### Scenario: Download fails
- **WHEN** the user presses `O` on an attachment and the download returns an error `boom`
- **THEN** `Error fetching attachment: boom` is shown and no command is asked for or run

### Requirement: Open with prompt and suggestions
The prompt SHALL read `Open <file name> with: ` and SHALL suggest commands for the downloaded file just as dired's `&` does, including the user's dired settings. The first suggestion SHALL be shown in the prompt and taken when the input is empty, and the others SHALL be available with `M-n`. The prompt SHALL share its history with dired's shell commands.

#### Scenario: Accept the suggested program
- **WHEN** dired would suggest `xdg-open` for `photo.png` and the user presses `O` on that attachment and then `RET` with empty input
- **THEN** `xdg-open` runs with the downloaded file

#### Scenario: Earlier dired command in history
- **WHEN** the user ran `mpv --loop` with `&` in dired, then presses `O` on an attachment and `M-p` at the prompt
- **THEN** the input becomes `mpv --loop`

#### Scenario: No suggestion and empty input
- **WHEN** nothing is suggested for the file and the user enters an empty command
- **THEN** no command runs

### Requirement: Open with runs asynchronously
The chosen command SHALL run asynchronously, without blocking Emacs, the same way dired's `&` runs it. Dired's substitution rules SHALL apply: a standalone `*` or `?` is replaced by the file name, and otherwise the file name is added at the end. The file name SHALL be quoted for the shell.

#### Scenario: File path with spaces
- **WHEN** the downloaded file's path contains a space (for example, in the media directory) and the user enters `open -a Preview`
- **THEN** the command receives the whole path as one argument

#### Scenario: Placeholder in the command
- **WHEN** the user enters `cp ? ~/Desktop/`
- **THEN** the file name replaces `?` and nothing is added at the end

### Requirement: Open with on targets without a file
`O` on a spoiler, on a non-`mxc://` link, or on a location attachment SHALL show `No file to open here` and do nothing else. On a message without an attachment it SHALL show `No attachment on this message`.

#### Scenario: Link
- **WHEN** the cursor is on the link text `docs` of `[docs](https://example.org)` and the user presses `O`
- **THEN** `No file to open here` is shown, nothing is fetched and no prompt appears

#### Scenario: Location attachment
- **WHEN** the user presses `O` on a message with a location attachment
- **THEN** `No file to open here` is shown

#### Scenario: Message without attachment
- **WHEN** the user presses `O` on a text message
- **THEN** `No attachment on this message` is shown

# Design

## Context

`neoment-room-open-attachment` (`neoment-media.el`) picks a target at point in this order: spoiler, link, `mxc://` emoticon or reaction, message attachment (location or file). It then downloads the file and calls `neoment-media--call-handler`. For emoticons and reactions, `neoment-media-open-image` downloads through the image cache, detects the type, copies the file to `<name>-<hash><ext>`, and then calls the handler from `neoment-media--open-image-file`. In both paths, "what to do with the downloaded file" is hard-coded to the handler at the end of an async callback.

Dired's `&` has two parts, both in `dired-aux` (built in):
- `dired-guess-shell-command PROMPT FILES`: reads a command with `read-shell-command`. The first guess goes in the prompt and is returned for empty input, `M-n` shows all guesses and the history is `dired-shell-command-history`. On Emacs 29 the guesses come from `dired-guess-default` (`dired-guess-shell-alist-user` + defaults). On Emacs 30+ they come from `shell-command-guess` (user alist, mailcap, xdg, macOS `open`). The package floor is Emacs 29.1 and the function exists on both.
- `dired-do-async-shell-command COMMAND nil FILE-LIST`: applies `*`/`?` substitution, quotes the file names and runs the command through `*Async Shell Command*`. I checked that it works from a non-dired buffer when given an explicit `FILE-LIST`: `echo` on `a b.pdf` received `a\ b.pdf` correctly.

## Goals / Non-Goals

**Goals:**
- Same prompt, guesses and history as dired `&`, so the user's existing dired configuration applies.
- No duplicated target resolution or download logic between `o` and `O`.

**Non-Goals:**
- Remembering a per-file-type choice, or changing `neoment-on-open-attachment-function`.
- Open with for URLs (links, locations). Dired's guessing works on files, and `browse-url` already has its own way to choose a browser.
- The `M` room menu (issue #199).

## Decisions

### Reuse dired's functions directly rather than reimplement
Call `dired-guess-shell-command` and `dired-do-async-shell-command` after `(require 'dired-aux)`. This gives exact `&` parity for free: the user's `dired-guess-shell-alist-user`, Emacs 30's `shell-command-guess-functions`, shared history, `*`/`?` semantics, shell quoting, Windows `start /b`, and the `dired-confirm-shell-command` confirmations. Alternative: call `read-shell-command` plus `async-shell-command` with our own guess table. That loses the user's dired configuration and duplicates quoting rules. Rejected.

Wrap the call in a small function, `neoment-media--open-with (path attachment)`, so tests can stub the prompt (`dired-guess-shell-command`) and the runner (`dired-do-async-shell-command`) without spawning processes.

### Download first, then prompt
Guessing works on the real file (xdg/mailcap guesses on Emacs 30 can look at the content, and the emoticon extension is only known after type detection), so the prompt runs in the download callback. That is also what dired does: the file always exists when `&` asks. Downloads of files that are already cached finish at once. Alternative: prompt first from the expected file name. Rejected: the emoticon extension is unknown at that point, and the guesses would differ from dired's for the same file.

Prompting from an async callback while the minibuffer is already in use would make it recursive. If `(active-minibuffer-window)` is non-nil when the download finishes, show `Open with cancelled: minibuffer is busy` and do nothing.

### Parameterise the "open" step instead of copying the command
Refactor so the target resolution and download in `neoment-room-open-attachment` and `neoment-media-open-image` / `neoment-media--open-image-file` take an `OPENER` function `(path attachment)`, with `neoment-media--call-handler` as the default. `neoment-room-open-attachment` passes the handler. The new `neoment-room-open-attachment-with` resolves the target the same way but:
- spoiler, non-`mxc://` link and location → `No file to open here`;
- emoticon or reaction → `neoment-media-open-image` with `#'neoment-media--open-with`;
- file attachment → the same download, with `#'neoment-media--open-with`.

The "Fetching attachment ..." message is kept. "Opening attachment ..." is shown only after the user has picked a command.

### Keymap
Bind `"O"` to `neoment-room-open-attachment-with` in `neoment-room-mode-map`, replacing `neoment-player-menu`. The menu stays autoloaded and usable with `M-x`. Issue #199 will give it the `M M` key.

### `default-directory` while running
Bind `default-directory` to the media directory around the runner, so relative paths in the user's command and the shell's working directory are predictable (that directory is where the file lives).

## Risks / Trade-offs

- [Command output buffer pops up] `dired-do-async-shell-command` shows `*Async Shell Command*` according to `async-shell-command-display-buffer`. This is the same as dired, and users who opened files with `&` have probably configured it already. → Accept it, and mention it in the README.
- [Breaking key change for `O`] Users of the player menu lose the key. → Mention it in the README and point to `M-x neoment-player-menu` and issue #199.
- [Internal dired API] `dired-guess-shell-command` is not documented as a public API, but it has been stable since Emacs 28 and is what `&` calls. → It is wrapped in a single function, so a future change only touches that one place.
- [Prompt arrives late on slow downloads] The minibuffer appears when the download finishes. → The "Fetching attachment" message tells the user why, and the busy-minibuffer guard prevents a recursive prompt.

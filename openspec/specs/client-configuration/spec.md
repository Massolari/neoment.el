# client-configuration Specification

## Purpose

Defines how users configure and drive Neoment in Emacs: the user options and their validation, theme-aware faces and icons, the top-level commands, keymap conventions, user-facing message formatting, and optional transient integration.

## Requirements

### Requirement: Platform support
The package SHALL require Emacs 29.1 or newer and SHALL work in both GUI frames and `emacs -nw`. Images and popups are limited to GUI frames. Quitting Emacs while requests are in flight SHALL NOT ask for confirmation.

#### Scenario: Terminal use
- **WHEN** Neoment runs in `emacs -nw`
- **THEN** all features except inline images and graphical popups work

#### Scenario: Quit during sync
- **WHEN** the user quits Emacs while a sync request is in flight
- **THEN** Emacs exits without asking about active processes

### Requirement: User options
The package SHALL define a `neoment` customisation group that holds every option of the original (session saving, login method, notifier, desktop notifications, pickers, attachment handler, room-list display and icons), with the types and defaults defined in `neoment-config.el`, except `neoment-desktop-notifications-source` and the custom level options (`neoment-desktop-notifications-buffer`, `-favorites`, `-people`, `-rooms`, `-per-room`), which are not ported.

#### Scenario: Defaults
- **WHEN** no options are customised
- **THEN** sessions are saved, desktop notifications are enabled, and the room title format is `room_space`

### Requirement: HTTP backend
The package SHALL NOT require `plz`. The option `neoment-http-backend` SHALL choose how requests are sent: `auto` (the default) uses `plz` when it is installed and `url.el` otherwise, `plz` always uses `plz`, and `url` always uses `url.el`. Both backends SHALL give the same results and errors, honour the request's total timeout, and never make Emacs ask about their processes on exit.

#### Scenario: plz not installed
- **WHEN** `plz` is not installed and `neoment-http-backend` is `auto`
- **THEN** requests are sent with `url-retrieve` and the client works

#### Scenario: Timeout with url.el
- **WHEN** a request sent with the `url` backend gets no answer within its total timeout
- **THEN** it fails with an error without a status, which the sync loop treats as transient and retries

### Requirement: Option validation
An invalid value of `neoment-login-method` SHALL produce a warning. `neoment-reload-config` SHALL run validation again and show `Configuration reloaded`.

#### Scenario: Invalid login method
- **WHEN** `neoment-login-method` is set to `foo`
- **THEN** a warning is shown

### Requirement: Message prefix and notifier
Every user-facing message SHALL be prefixed with `[Neoment] ` and sent through `neoment-notifier` (a function of message and level), which defaults to `message`.

#### Scenario: Custom notifier
- **WHEN** the user sets `neoment-notifier` to a custom function
- **THEN** all Neoment messages go to that function with their level

### Requirement: Faces
The package SHALL define the `neoment-*` faces defined in `neoment-faces.el`, inheriting from standard faces so they follow the theme, plus 20 per-user sender faces. In bubble border faces, the foreground SHALL be the bubble content's background and the background SHALL be the default background. Border faces SHALL be recomputed when a theme is enabled.

#### Scenario: Theme switch
- **WHEN** the user loads a different theme
- **THEN** bubble border colours match the new bubble background

### Requirement: Icons
`neoment-icons` SHALL default to the Nerd Font glyphs in `neoment-default-icons` and be customisable per key. The bubble edge glyphs (U+E0B6, U+E0B4) are fixed and not customisable. In a GUI frame where `char-displayable-p` reports that they cannot be displayed, the client SHALL use `▐` (U+2590) and `▌` (U+258C) with the same border faces. Both are one column wide, so layouts are unchanged.

#### Scenario: Override icon
- **WHEN** the user sets the `room` icon to `#`
- **THEN** room lines use `#`

#### Scenario: GUI without Nerd Font
- **WHEN** no installed font can display U+E0B6 in a GUI frame
- **THEN** bubbles render as `▐<content>▌` with the border faces, and every column position is unchanged

### Requirement: Top-level commands
The package SHALL provide autoloaded interactive commands:
- `neoment`
- `neoment-join`, `neoment-knock`, `neoment-logout`
- `neoment-pick-room`, `neoment-pick-open-room`
- `neoment-sync-start`, `neoment-sync-stop`
- `neoment-reload-config`, `neoment-clear-cache`
- `neoment-toggle-rooms-list`
- `neoment-notification-settings` (global notification settings)
- `neoment-profile` (the logged-in user's profile)
- the dispatcher `neoment-command`, which offers these as subcommands with completion

#### Scenario: Dispatcher
- **WHEN** the user runs `neoment-command` and picks `logout`
- **THEN** the logout flow starts

#### Scenario: Knock is autoloaded
- **WHEN** Neoment is installed but not loaded and the user runs `M-x neoment-knock`
- **THEN** the knock command runs

#### Scenario: Profile is autoloaded
- **WHEN** Neoment is installed but not loaded and the user runs `M-x neoment-profile`
- **THEN** the profile command runs

### Requirement: Keymap conventions
The read-only buffers (rooms list, room, space, info) SHALL use single-letter bindings in keymaps derived from `special-mode`. Every binding SHALL call a named interactive command. `?` SHALL show the mode's key help.

#### Scenario: Help
- **WHEN** the user presses `?` in a room buffer
- **THEN** a list of the room-mode bindings is shown

### Requirement: Focus tracking
The client SHALL track whether an Emacs frame has focus, for notification suppression.

#### Scenario: Unfocused
- **WHEN** all Emacs frames lose focus
- **THEN** messages in the current room are eligible for notification

### Requirement: Nerd Font routing for icons
Before rendering in a GUI frame, the client SHALL map each private-use character in the configured icons, the default icons and the bubble edges to the font family named by `neoment-icon-font-family` (default `"Symbols Nerd Font Mono"`). It SHALL do this only when that family is installed, and SHALL append the mapping to the default fontset so fonts the user already configured for those characters take precedence. A `nil` option disables the mapping. Terminal frames are unaffected.

#### Scenario: Plane-15 icon with a non-Nerd default font
- **WHEN** the default font is Iosevka, `Symbols Nerd Font Mono` is installed, and the room list is shown in a GUI frame
- **THEN** the room icon U+F0BA7 is drawn with `Symbols Nerd Font Mono` instead of a hex box

#### Scenario: User font for the code point wins
- **WHEN** the user has already set a font for U+F0BA7 in the default fontset
- **THEN** that font is still used for U+F0BA7

#### Scenario: Family not installed
- **WHEN** `neoment-icon-font-family` names a family that is not installed
- **THEN** the default fontset is not modified

#### Scenario: Routing disabled
- **WHEN** `neoment-icon-font-family` is `nil`
- **THEN** the default fontset is not modified

### Requirement: Plain icon fallback
The client SHALL provide `neoment-plain-icons`, an alist with a single-column plain Unicode string for every key of `neoment-default-icons`. In a GUI frame, when the icon for a key is still its default Nerd glyph and some character of it cannot be displayed, the client SHALL use that key's plain icon. Icons the user customised are used unchanged. Terminal frames always use the configured icon.

#### Scenario: Default icon not displayable
- **WHEN** no installed font can display U+F0BA7 in a GUI frame and `room` has its default value
- **THEN** room lines use the plain `room` icon `#`

#### Scenario: Customised icon not displayable
- **WHEN** the user sets `room` to a glyph that no font can display
- **THEN** room lines use the user's glyph unchanged

#### Scenario: Default icon displayable
- **WHEN** U+F0BA7 can be displayed in the GUI frame
- **THEN** room lines use `󰮧`

#### Scenario: Terminal frame
- **WHEN** the room list renders in a terminal frame
- **THEN** every icon is the configured one, with no displayability check

#### Scenario: Preset as user setting
- **WHEN** the user sets `neoment-icons` to `neoment-plain-icons`
- **THEN** every icon is plain in both GUI and terminal frames

### Requirement: Encryption helper option
The option `neoment-crypto-program` SHALL name the encryption helper, as a program looked up in `exec-path` or as an absolute file name. With its default, `neoment-crypto`, the helper that `neoment-crypto-install` installed SHALL be used when there is one, else the one in `exec-path`. With nil the client SHALL behave as when the helper is not installed. A change SHALL apply the next time a helper is started.

#### Scenario: Default
- **WHEN** `neoment-crypto` is in a directory of `exec-path`, none was installed by Neoment, and the option has its default value
- **THEN** that program is started

#### Scenario: Installed by Neoment
- **WHEN** the option has its default value, an older `neoment-crypto` is in `exec-path`, and Neoment installed one
- **THEN** the one Neoment installed is started, also after a restart of Emacs

#### Scenario: Installed one deleted
- **WHEN** the user deletes the program that Neoment installed
- **THEN** the one in `exec-path` is used again

#### Scenario: File name
- **WHEN** the option is the absolute name of an executable file outside `exec-path`
- **THEN** that file is started

#### Scenario: Customized with an installed helper
- **WHEN** Neoment installed a helper and the option names another program
- **THEN** the program the option names is started

#### Scenario: Disabled
- **WHEN** the helper is installed and the option is nil
- **THEN** no helper starts, no error is shown and placeholders say that encryption support is not installed

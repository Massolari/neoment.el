# Spec Delta

## ADDED Requirements

### Requirement: Rooms opened from server replies wait for a free minibuffer
When a room or space would open next to the list from a server reply (a create, join, invite accept or preview summary) while the minibuffer is active, the client SHALL NOT open it: no window, buffer or focus change and no error. It SHALL show `<name> not opened: minibuffer is busy; open it from the room list`, `<name>` naming the room. Otherwise the room SHALL open as before.

#### Scenario: Space created while the minibuffer is active
- **WHEN** the user runs `neoment-create-space` for `Emacs`, then starts another command that reads from the minibuffer, and the `createRoom` reply with room id `!new:s` arrives while that minibuffer is active
- **THEN** `Created space Emacs` and `Emacs not opened: minibuffer is busy; open it from the room list` are shown, no space buffer opens, the selected window is still the minibuffer window and no error is signalled

#### Scenario: Space created while the minibuffer is inactive
- **WHEN** the `createRoom` reply of `neoment-create-space` for `Emacs` arrives while no minibuffer is active
- **THEN** `Created space Emacs` is shown and the space buffer of `!new:s` opens next to the room list

#### Scenario: Subspace created while the minibuffer is active
- **WHEN** a subspace `Docs` of `Neovim Brasil` is created and the `m.space.child` reply arrives while the minibuffer is active
- **THEN** `Created space Docs in Neovim Brasil` is shown, the parent's space buffer is reloaded, `Docs not opened: minibuffer is busy; open it from the room list` is shown and no space buffer opens

#### Scenario: DM created while the minibuffer is active
- **WHEN** `neoment-join` with `@bob:s` creates a DM and the `createRoom` reply with `!dm:s` arrives while the minibuffer is active
- **THEN** `Created DM with @bob:s` and `@bob:s not opened: minibuffer is busy; open it from the room list` are shown, no room buffer opens and no error is signalled

#### Scenario: DM created while the minibuffer is inactive
- **WHEN** the `createRoom` reply of a DM with `@bob:s` arrives while no minibuffer is active
- **THEN** `Created DM with @bob:s` is shown and `!dm:s` opens

#### Scenario: Room created while the minibuffer is active
- **WHEN** `neoment-create-room` creates `Project X` and the reply arrives while the minibuffer is active
- **THEN** `Created room Project X` and `Project X not opened: minibuffer is busy; open it from the room list` are shown and no room opens

#### Scenario: Join reply while the minibuffer is active
- **WHEN** the user joins `#emacs:s` (from `neoment-join`, the room directory, a space buffer, a preview or an invite) and the join reply arrives while the minibuffer is active
- **THEN** the join's usual success message, if any, is shown, the room is not opened, and a message naming the room ends in `not opened: minibuffer is busy; open it from the room list`

#### Scenario: Synchronous openers are unaffected
- **WHEN** the user opens a room with RET in the room list or with a room picker
- **THEN** the room opens as before

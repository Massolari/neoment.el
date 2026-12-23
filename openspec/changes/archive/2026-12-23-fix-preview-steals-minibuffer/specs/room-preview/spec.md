# Spec Delta

## ADDED Requirements

### Requirement: Previews from server replies are not shown over a busy minibuffer
When a preview buffer would be shown, or the cannot-preview question asked, because a server reply arrived (the first page of messages, an alias lookup, a summary or a refused `/messages`) while the minibuffer is active, the client SHALL NOT show it or ask it: no window switch, no new buffer and no focus change, no prompt and no error. It SHALL show `Preview of <name> not opened: minibuffer is busy; preview it again`, `<name>` naming the room. Otherwise the preview SHALL behave as before.

#### Scenario: First page arrives while the minibuffer is active
- **WHEN** the user previews `!r:s` named `Emacs`, then starts another command that reads from the minibuffer, and the `/messages` reply arrives while that minibuffer is active
- **THEN** `Preview of Emacs not opened: minibuffer is busy; preview it again` is shown, no preview buffer exists, the selected window is unchanged, the previewed room is not kept and no error is signalled

#### Scenario: First page arrives while the minibuffer is inactive
- **WHEN** the `/messages` reply of the preview of `!r:s` named `Emacs` arrives while no minibuffer is active
- **THEN** the buffer `*neoment-preview: Emacs*` is shown next to the room list

#### Scenario: Reload of a hidden preview while the minibuffer is active
- **WHEN** the user presses `g` in the preview of `Emacs`, switches that window to another buffer, starts a command that reads from the minibuffer, and the `/messages` reply arrives while it is active
- **THEN** the preview buffer holds the new page but is not shown in any window, the selected window is unchanged and `Preview of Emacs not opened: minibuffer is busy; preview it again` is shown

#### Scenario: Alias resolves to an existing preview while the minibuffer is active
- **WHEN** the preview buffer of `!r:s` exists, the user previews `#emacs:s`, and the alias lookup answering `!r:s` arrives while the minibuffer is active
- **THEN** the existing preview buffer is neither shown nor reloaded, no `/messages` request is sent and `Preview of #emacs:s not opened: minibuffer is busy; preview it again` is shown

#### Scenario: Cannot-preview question while the minibuffer is active
- **WHEN** the summary of `!r:s` with alias `#r:s` has `world_readable` false, and the minibuffer is active when the question would be asked
- **THEN** no question is asked, no request is sent and `Preview of #r:s not opened: minibuffer is busy; preview it again` is shown

#### Scenario: Refused messages while the minibuffer is active
- **WHEN** `/messages` for the preview of `!r:s` answers 403 `M_FORBIDDEN`, and the minibuffer is active when the question would be asked
- **THEN** no question is asked and `Preview of !r:s not opened: minibuffer is busy; preview it again` is shown

#### Scenario: Cannot-preview question asked directly
- **WHEN** the user presses the preview key on a room that is not world readable in the room directory
- **THEN** the cannot-preview question is asked as before, with no busy-minibuffer check

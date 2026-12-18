# Spec Delta

## MODIFIED Requirements

### Requirement: Hover popups
When a command leaves the cursor on a reaction, the client SHALL at once show a popup near the cursor. It has the reaction label (emoji name from the emoji table, or the key) in bold, an empty line, and the display names of the reactors. For `mxc://` keys in GUI frames, it also shows the image (8 lines). On an `mxc://` emoticon in a GUI frame, it SHALL show the bold title and the image. Leaving it or the buffer SHALL close it at once. Without popup support the text goes to the echo area.

#### Scenario: Terminal frame
- **WHEN** the cursor rests on a 👍 reaction in `emacs -nw`
- **THEN** the echo area shows the emoji label and the reactors' names

#### Scenario: Shown with no delay
- **WHEN** a cursor motion command ends with the cursor on a 👍 reaction in a GUI frame
- **THEN** the popup is shown before Emacs is idle, with no timer started for it

#### Scenario: Moving off closes it
- **WHEN** a popup is shown for a reaction and the next command moves the cursor to plain text
- **THEN** the popup is hidden when that command ends and no new popup is shown

#### Scenario: Fast movement
- **WHEN** the user holds a motion key so the cursor crosses several reactions and stops on plain text
- **THEN** no popup frame is left visible, and no popup image download is started for a reaction the cursor only crossed while the key was held

#### Scenario: Image keeps the border
- **WHEN** the popup for an `mxc://` reaction is shown in a GUI frame and its image finishes loading while the cursor is still on it
- **THEN** the popup is shown again with the image and with the same border as before

#### Scenario: Late image after moving away
- **WHEN** the cursor leaves an `mxc://` reaction before its image finishes loading
- **THEN** the popup stays hidden when the image arrives

#### Scenario: Image downloaded while the cursor stays
- **WHEN** the popup for an `mxc://` reaction is shown in a GUI frame, its image is not cached, and the download finishes while the cursor is still on the reaction in the selected window
- **THEN** the popup is shown again with the image

#### Scenario: Moving within one reaction
- **WHEN** a popup is shown for the reaction `👍 2` and the next command moves the cursor to another character of `👍 2`
- **THEN** the popup is neither hidden nor shown again

#### Scenario: Switching to another buffer
- **WHEN** a popup is shown for a reaction in a room buffer and the user selects a window showing a thread buffer, or any other buffer
- **THEN** the popup of the room buffer is hidden; in the thread buffer the popup for the reaction at its cursor, if any, is shown instead

### Requirement: Link URL at point
As soon as a command leaves the cursor on a link's visible text in a room or thread buffer, with no idle delay, the echo area SHALL show the link's URL, in GUI and terminal frames, without adding it to `*Messages*`. Moving the cursor onto another link SHALL show that link's URL. A spoiler SHALL show nothing. An `mxc://` emoticon SHALL keep its hover popup instead. The mouse tooltip on link text SHALL still show the URL.

#### Scenario: Cursor on a link
- **WHEN** the body is `see [docs](https://example.org)` and a command leaves the cursor on `docs`, in a GUI or a terminal frame
- **THEN** the echo area shows `https://example.org` at once, no popup frame is shown, and `*Messages*` does not gain the URL

#### Scenario: Cursor on a mention
- **WHEN** the cursor rests on the mention `Alice` of `[Alice](https://matrix.to/#/@alice:s)`
- **THEN** the echo area shows `https://matrix.to/#/@alice:s`

#### Scenario: Cursor on a spoiler
- **WHEN** the cursor rests on `Spoiler` of `[Spoiler](<the end>)`
- **THEN** nothing is shown and `the end` does not appear in the echo area

#### Scenario: Cursor on an emoticon
- **WHEN** the cursor rests on an `mxc://` emoticon link in a GUI frame
- **THEN** the emoticon popup is shown as before, not the `mxc://` URL

#### Scenario: Cursor off a link
- **WHEN** the cursor rests on plain body text
- **THEN** no URL is shown

#### Scenario: Mouse hover keeps the tooltip
- **WHEN** the mouse hovers over the link text `docs`
- **THEN** the tooltip (or the echo area, with `tooltip-mode` off) shows `https://example.org`

## ADDED Requirements

### Requirement: Popup echo keeps command output
Echo-area text from a hover popup or a link URL SHALL NOT replace a message that the command which moved the cursor showed, and SHALL NOT be shown while the minibuffer is active. A posframe popup SHALL still be shown in those cases.

#### Scenario: Command shows a message
- **WHEN** a command moves the cursor onto the link `docs` and shows `Mark set` in the echo area
- **THEN** the echo area keeps `Mark set` and does not show the URL

#### Scenario: Minibuffer active
- **WHEN** the minibuffer is active and the cursor of the room buffer lands on a link
- **THEN** the URL is not shown in the echo area

#### Scenario: Posframe with a command message
- **WHEN** a command moves the cursor onto a 👍 reaction in a GUI frame and shows a message
- **THEN** the message stays in the echo area and the reaction popup is shown in its posframe

# Proposal

## Why

Room previews show their buffer, or ask the cannot-preview question, from the reply of a server request (issue #271). If the user has started another command by the time the reply arrives, the minibuffer is active: showing the preview selects another window and moves focus out of the minibuffer while the user is typing (or signals an error), and the deferred Join/Knock question starts a prompt on top of the user's input. #265 fixed the same problem for rooms opened from replies, but left previews out (its design lists them as a follow-up). Keyboard-only users chain commands quickly, so they hit this most.

## What Changes

- When a preview would be shown from a server reply while the minibuffer is active, the client SHALL NOT show it: no window switch, no new buffer and no focus change, no error. It shows `Preview of <name> not opened: minibuffer is busy; preview it again` instead. This covers:
  - the first page of messages arriving (`neoment-preview--show`, from the history reply of `neoment-preview--fetch-messages`); a new preview buffer is not created, and an existing one not shown in any window is refreshed but not displayed;
  - an alias resolving to a room whose preview buffer already exists (`neoment-preview--reload-existing`, from the `neoment-api-resolve-alias` reply); the existing buffer is neither shown nor reloaded.
- When the cannot-preview question (Join/Knock and Cancel) would be asked, deferred from a server reply (`world_readable` false in the summary, or `/messages` refused), while the minibuffer is active at the moment it would be asked, the question SHALL NOT be asked and the same message is shown.
- When the minibuffer is free, previews behave as today. Synchronous callers (`neoment-preview-room` reusing an existing buffer before any request, the room directory's and space buffer's direct `neoment-preview-offer-join` calls) are unchanged.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `room-preview`: adds a requirement that previews and the cannot-preview question started from server replies are not shown over a busy minibuffer.

## Impact

- `neoment-preview.el`: one busy-minibuffer helper; `neoment-preview--show`, the alias-resolution callback of `neoment-preview-room`, and the two `neoment--defer` sites of `neoment-preview-offer-join` use it.
- Tests in `test/neoment-preview-test.el`.
- No API, dependency or configuration change.

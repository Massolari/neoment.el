# Proposal

## Why

Neoment can read and write encrypted messages and attachments, but every room and direct message (DM) it creates is unencrypted. A user who wants a private conversation has to create it in another client. This change (issue #365, step 2d of #354) lets Neoment create encrypted rooms and DMs.

## What Changes

- `neoment-create-room`, and creating a room in a space, ask `Encrypt <name>` for a room that is not public. `RET` takes the default: yes when the encryption helper is installed, no when it is not.
- A public room is not asked about and is created unencrypted.
- Choosing encryption without the helper first says that Neoment could not read or write in the room, and asks whether to go on. "No" returns to the encryption question.
- New DMs are encrypted, without a question, when the helper is installed. Without it they stay unencrypted, as now. An existing DM is still opened as it is.
- Spaces stay unencrypted.
- The README no longer says that created rooms are not encrypted.

Out of scope: turning on encryption in an existing room, encrypted public rooms, and options for the defaults.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-creation`: "Rooms are created unencrypted" is replaced by the encryption question, its default, the warning without the helper, and what is never encrypted.
- `room-membership`: a new DM is encrypted when the helper is installed.

## Impact

- Elisp: `neoment-create.el`, `neoment-http.el` (DM request), `neoment-room.el` (the caller of that request), their tests and the README.
- The encryption helper does not change: no new protocol, version or release.

# Design

## Context

See proposal.md for the motivation. Everything that creates a room goes through `neoment-api-create-room`, which has three callers:

| Path | Commands | After this change |
| --- | --- | --- |
| `neoment-create--send`, body from `neoment-create--room-body` | `neoment-create-room`; `neoment-space-create-room`, through the same questions | asks, unless public |
| `neoment-api-create-dm`, only called by `neoment--open-or-create-dm` | `neoment-join` with a user id, `neoment-direct-message`, "Open direct message" in the room information | encrypted when the helper is installed |
| `neoment-space--create`, body from `neoment-space--create-body` | `neoment-create-space`, `neoment-space-create-subspace` | unchanged, never encrypted |

A room upgrade also makes a new room, but through `/upgrade`: the server creates it and copies the encryption of the old one.

What the code already knows about the helper:

- `neoment-encryption-installed-p`: its program is found. It is nil when `neoment-crypto-program` is nil, which is how a user turns encryption off.
- `neoment-crypto-status`: `ready`, `starting` (also while a passphrase question is open), or `off` (sync is not running, or the helper failed, such as a wrong passphrase, an old protocol, or keys in use by another Emacs).

The sending pipeline asks the server about the encryption of a room it does not know yet, so the first message to a new room is not sent in plaintext before sync delivers the room. Nothing is needed there.

## Goals / Non-Goals

**Goals:**
- One question more for a room, none for a DM.
- One definition of the encryption event, used by both requests.

**Non-Goals:**
- Changing `neoment-space.el`: a space has no messages to encrypt, and its body is built separately.
- Choosing encryption for a single DM. `neoment-create-room` with one invitee and `no` gives an unencrypted room for two.

## Decisions

### 1. "Available" means installed

The defaults use `neoment-encryption-installed-p`, not `neoment-crypto-status`. `starting` and `off` are states that end or that the user can correct, while the choice made at creation stays: encryption cannot be turned off, and the messages sent without it stay readable to the server. A DM made while the helper restarts must not become unencrypted without a word. If encryption is off, `neoment-encrypt-refusal` says so in the new room, with nothing sent, and `Encryption is off: ...` has named the cause.

*Alternative:* require `ready`. The same command would then give an encrypted or an unencrypted DM depending on the moment.

### 2. A `completing-read` question with a default

`neoment-create--read-encrypted NAME` asks with `(completing-read (format-prompt "Encrypt %s" DEFAULT NAME) '("yes" "no") nil t nil nil DEFAULT)`. `RET` takes the default, `n RET` completes to `no`, and `C-g` cancels the command as in the other questions. The minibuffer needs no mouse.

*Alternatives:* `y-or-n-p` and `read-multiple-choice`, used by the questions around it, have no default for `RET`, and the issue asks for one. A prefix argument would be hard to find and is not available from `neoment-menu`.

The question comes right after the join choice, since it depends on it. The answers get the key `:encrypted`, nil for a public room.

### 3. Public rooms are not asked

Anyone can join a public room and read it, so encryption only costs there, and other clients advise against it. The issue wants it not offered by default; without an option there is no other case, so it is not offered at all.

### 4. Warn, and go back on "no"

`neoment-create--read-encrypted` loops: after `yes` without an installed helper it asks the `y-or-n-p` of the spec, and `n` asks the encryption question again. So a user who did not know this keeps the name and topic already typed. This is how the invite question treats an answer that needs correction. The install hint is added when `neoment-crypto-default-program-p`, as in `neoment-encrypt-refusal`.

There is no warning for an installed helper that is not ready (decision 1). A DM needs no warning: without the helper it is not encrypted.

### 5. Requests

A constant in `neoment-http.el`, `neoment-api-encryption-event`, holds the `m.room.encryption` event. `neoment-create--room-body` appends it to its state events when `:encrypted` is non-nil. `neoment-api-create-dm` gets an argument ENCRYPTED, and its caller passes `(neoment-encryption-installed-p)`, so `neoment-http.el` only builds the request.

The event has only the `algorithm`. The rotation periods keep the defaults of the specification.

## Risks / Trade-offs

- [With an installed helper that never gets ready, new DMs cannot be used from Neoment] → The room says why. Setting `neoment-crypto-program` to nil gives unencrypted DMs again; the README says so.
- [The invited user has a client without encryption] → Not known before creating. Other clients have the same default.
- [A server can be configured to encrypt every new room, also after `no`] → Neoment follows the state that sync delivers, and never sends plaintext there.
- [An existing unencrypted DM stays unencrypted] → Encrypting it cannot be undone and concerns the other person too, so it is not done silently. The README mentions it.

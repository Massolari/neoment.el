# Spec Delta

## ADDED Requirements

### Requirement: Reverting to an edit shows that edit's attachment
When a message or a reply quote that knows its version before the first edit reverts to a remaining edit because the edit it showed was redacted, its attachment SHALL be that remaining edit's attachment, else the earlier version's, or none. The redacted edit's attachment MUST NOT stay. A message that does not know that version keeps its attachment. Non-revert edits are unchanged.

#### Scenario: Revert to a text edit drops the redacted edit's attachment
- **WHEN** text message `$h` with content `hello` is edited by `$e1` (ts 10, `m.text` `v1`) and then by `$e2` (ts 20, `m.image` with url `mxc://s/b`), and then `$e2` is redacted
- **THEN** `$h` shows `v1` and has no attachment

#### Scenario: Revert to a text edit restores the original attachment
- **WHEN** image message `$i` with url `mxc://s/a` is edited by `$e1` (ts 10, `m.text` `v1`) and then by `$e2` (ts 20, `m.image` with url `mxc://s/b`), and then `$e2` is redacted
- **THEN** `$i` shows `v1` and its attachment's url is `mxc://s/a`

#### Scenario: Revert to an edit that has its own attachment
- **WHEN** image message `$i` with url `mxc://s/a` is edited by `$e1` (ts 10, `m.image` with url `mxc://s/b`) and then by `$e2` (ts 20, `m.image` with url `mxc://s/c`), and then `$e2` is redacted
- **THEN** `$i`'s attachment's url is `mxc://s/b`

#### Scenario: Untracked room reverts the attachment too
- **WHEN** an untracked room keeps text message `$h`, which is edited by `$e1` (ts 10, `m.text` `v1`) and then by `$e2` (ts 20, `m.image` with url `mxc://s/b`), and then `$e2` is redacted
- **THEN** `$h` shows `v1` and has no attachment

#### Scenario: Quote of an unloaded message reverts the attachment
- **WHEN** the quote of an unloaded text message `$orig` received the edits `$e1` (ts 10, `m.text` `v1`) and `$e2` (ts 20, `m.image` with url `mxc://s/b`), and `$e2` is redacted
- **THEN** the quote shows `v1`, has no attachment, and keeps the id `$orig`

#### Scenario: Message without its version before the first edit keeps its attachment
- **WHEN** a message restored from the cache shows edit `$e2` (with url `mxc://s/b`) but does not know its version before the first edit, and `$e2` is redacted while edit `$e1` (`m.text` `v1`) remains
- **THEN** the message shows `v1` and its attachment's url stays `mxc://s/b`

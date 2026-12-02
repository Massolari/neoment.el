# Spec Delta

## ADDED Requirements

### Requirement: Forwarding ignores stale attachment info
When a message is forwarded, its saved attachment `mimetype` SHALL be sent only when it is a string and its `size` only when it is a non-negative integer; any other saved value SHALL be sent as unknown. A mimetype that is not a string SHALL give the msgtype `m.file`. Forwarding SHALL never signal an error because of such values.

#### Scenario: Forwarding a message saved with malformed info
- **WHEN** the user forwards a message whose saved attachment has mimetype `3` and size `"5"`, with mxc url `mxc://s/pic`
- **THEN** the forwarded message has msgtype `m.file`, url `mxc://s/pic`, and `info` with `null` mimetype and size, and no error is signaled

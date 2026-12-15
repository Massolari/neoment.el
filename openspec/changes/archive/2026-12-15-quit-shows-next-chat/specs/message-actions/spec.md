# Spec Delta

## MODIFIED Requirements

### Requirement: Room info and quit
`i` SHALL open or focus room info in a window to the right, 50 columns wide. `q` SHALL kill the room buffer; in a room (not thread) buffer its window SHALL then show the most recently used other open room buffer, preferring one no other window of the selected frame shows. With no other room buffer open, Emacs chooses the buffer shown. `P` SHALL load more history.

#### Scenario: Quit
- **WHEN** the user presses `q` in a room buffer and no thread buffer of that room is open
- **THEN** the room buffer is killed and the room is untracked

#### Scenario: Quit with a thread buffer open
- **WHEN** the user presses `q` in a room buffer while a thread buffer of that room is open
- **THEN** the room buffer is killed, the room stays tracked, and the room list no longer shows the room under Buffers

#### Scenario: Quit shows another open room
- **WHEN** room buffers for rooms A, B and C are open, C was used more recently than B, only A is shown, and the user presses `q` in A
- **THEN** A is killed and the same window shows the room buffer of C, rendered, so `f`, `F` and the other room keys work there

#### Scenario: Quit skips rooms shown in other windows
- **WHEN** room buffers for rooms A, B and C are open, C was used more recently than B, A and C are each shown in a window of the frame, and the user presses `q` in A
- **THEN** A's window shows the room buffer of B

#### Scenario: Quit when every other room is shown elsewhere
- **WHEN** room buffers for rooms A, B and C are open, C was used more recently than B, A, B and C are each shown in a window of the frame, and the user presses `q` in A
- **THEN** A is killed and A's window shows the room buffer of C, which is then shown in two windows

#### Scenario: Quit skips thread buffers
- **WHEN** a room buffer for room A and a thread buffer of room B are the only Neoment room or thread buffers, and the user presses `q` in A
- **THEN** A is killed, no room is opened in its place, and Emacs chooses the buffer shown, which may be the thread buffer

#### Scenario: Quit the last room buffer
- **WHEN** the only open room buffer is shown and the user presses `q` in it
- **THEN** the room buffer is killed and Emacs chooses the buffer shown in the window, as before

#### Scenario: Quit in a thread buffer
- **WHEN** a thread buffer is shown in a window, another room buffer is open, and the user presses `q` in the thread buffer
- **THEN** the thread buffer is killed and Emacs chooses the buffer shown in that window, as before

#### Scenario: Other ways of killing a room buffer
- **WHEN** another room buffer is open and the user kills a shown room buffer with `C-x k`
- **THEN** Emacs chooses the buffer shown in the window, as before

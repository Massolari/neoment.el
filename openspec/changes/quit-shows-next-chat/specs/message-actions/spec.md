# Spec Delta

## ADDED Requirements

### Requirement: Quit shows another open room
After `q` kills a room buffer (not a thread buffer), the window it was in SHALL show another open room buffer: the most recently used one that no other window of the frame shows, or, when every other open room buffer is shown in another window, the most recently used of them. Only when no other room buffer is open SHALL Emacs choose the buffer shown, as for any killed buffer.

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
- **THEN** A is killed and the window does not show the thread buffer; Emacs chooses the buffer shown

#### Scenario: Quit the last room buffer
- **WHEN** the only open room buffer is shown and the user presses `q` in it
- **THEN** the room buffer is killed and Emacs chooses the buffer shown in the window, as before

#### Scenario: Quit in a thread buffer
- **WHEN** a thread buffer is shown in a window, another room buffer is open, and the user presses `q` in the thread buffer
- **THEN** the thread buffer is killed and Emacs chooses the buffer shown in that window, as before

#### Scenario: Other ways of killing a room buffer
- **WHEN** another room buffer is open and the user kills a shown room buffer with `C-x k`
- **THEN** Emacs chooses the buffer shown in the window, as before

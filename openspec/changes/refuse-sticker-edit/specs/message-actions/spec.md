## ADDED Requirements

### Requirement: Stickers cannot be edited
On the user's own sticker, `e` SHALL show `Stickers cannot be edited` and open no compose buffer, so no `m.room.message` replacement of an `m.sticker` event is ever sent. On another user's sticker, `e` SHALL show `You can only edit your own messages`, as for any other message. Editing the user's own `m.room.message` messages, including images, is unchanged.

#### Scenario: Edit own sticker
- **WHEN** the user presses `e` on their own sticker
- **THEN** `Stickers cannot be edited` is shown, no compose buffer opens and nothing is sent

#### Scenario: Edit someone else's sticker
- **WHEN** the user presses `e` on Bob's sticker
- **THEN** `You can only edit your own messages` is shown

#### Scenario: Edit own image message still works
- **WHEN** the user presses `e` on their own `m.image` message
- **THEN** the compose buffer opens in edit mode with the image attachment

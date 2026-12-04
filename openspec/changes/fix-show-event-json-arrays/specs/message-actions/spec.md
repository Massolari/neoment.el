# Spec Delta

## MODIFIED Requirements

### Requirement: Show raw event
`V` SHALL show the message's raw event as indented JSON in a pop-up buffer titled `Event: <id>`, closed with `q`. Without an event it shows `Event not found for this message`. Any stored event MUST be shown without error, whatever its shape. This includes JSON arrays of objects, arrays of strings, numbers or booleans, and nested arrays and objects. Each array is shown as a JSON array with its elements in order, and each object as a JSON object.

#### Scenario: State message without event
- **WHEN** the underlying raw event is not stored
- **THEN** `Event not found for this message` is shown

#### Scenario: Event with an array of objects
- **WHEN** the user presses `V` on a message whose event content has `m.url_previews` `[{"matched_url": "https://t.me/iv?rhash=x&url=y"}]`
- **THEN** the `Event: <id>` buffer opens without error and shows `m.url_previews` as a JSON array holding one object whose `matched_url` is `https://t.me/iv?rhash=x&url=y`

#### Scenario: Event with arrays of scalars
- **WHEN** the user presses `V` on a message whose event content has `m.mentions` `{"user_ids": ["@a:s", "@b:s"]}` and a key holding `[1, 2]`
- **THEN** the buffer shows `user_ids` as the JSON array `["@a:s", "@b:s"]` and the other key as `[1, 2]`

#### Scenario: Event with nested arrays
- **WHEN** the user presses `V` on a message whose event holds an array of objects that themselves hold arrays of objects
- **THEN** the buffer shows every level with its original array and object structure

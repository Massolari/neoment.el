# Neoment for Emacs

[![CI](https://github.com/Massolari/neoment.el/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/Massolari/neoment.el/actions/workflows/test.yml)

A Matrix client for Emacs, ported from [Neoment](https://github.com/Massolari/neoment) for
Neovim. It has the same features, layouts and messages: a room list in a side window, room
and thread timelines, a markdown compose buffer, reactions, threads, pinned messages, media,
spaces, room information and notification settings.

Requires Emacs 29.1 or newer and works both in GUI frames and in `emacs -nw` (inline images
and graphical popups only appear in GUI frames).

## Installation

Neoment needs nothing beyond Emacs. Two packages are optional:

- [`plz`](https://elpa.gnu.org/packages/plz.html) (GNU ELPA) sends requests with `curl`, which
  handles the 30-second sync long-polls more reliably than the built-in `url.el`. When it is
  installed, Neoment uses it automatically (see `neoment-http-backend`).
- [`posframe`](https://elpa.gnu.org/packages/posframe.html) shows hover popups.

```elisp
(use-package neoment
  :vc (:url "https://github.com/Massolari/neoment.el")
  :commands (neoment neoment-command neoment-menu))
```

To read and write in encrypted rooms, run `M-x neoment-crypto-install` once: it downloads the
[encryption helper](#encryption-helper).

Optional external tools: `mpv` (audio playback, controlled from Emacs; see below), `pngpaste` or `osascript` (macOS clipboard
images), `xclip` or `wl-paste` (Linux clipboard images).

## Quick start

1. `M-x neoment`
2. Enter your Matrix ID (`@you:example.org`), a server name (`example.org`) or a homeserver
   URL (`https://matrix.example.org`).
3. Neoment discovers the homeserver and picks a login method: OAuth device code (preferred),
   password, or Single Sign-On.
4. The room list opens on the left once the first sync completes. Press `RET` on a room.

The session is saved and restored the next time you run `M-x neoment`.

## Commands

| Command | Description |
| --- | --- |
| `neoment` | Log in, or toggle the room list when logged in |
| `neoment-command` | Run a subcommand chosen with completion |
| `neoment-menu` | Transient menu of the commands below; also `M` in the room list |
| `neoment-join` | Join a room id or alias, or open/create a DM with a user id (a new DM is encrypted when the [encryption helper](#encryption-helper) is installed); offers a knock when the room requires one |
| `neoment-direct-message` | Open the DM with a user, or create one: type a user id, or a name (or partial id such as `@carol`) that is searched in your homeserver's user directory, then pick the user from the results. A new DM is encrypted when the [encryption helper](#encryption-helper) is installed; also `direct_message` in `neoment-command` and "Direct message" (`m`) in `neoment-menu` |
| `neoment-knock` | Knock on a room id or alias with an optional reason; a member accepts by inviting you |
| `neoment-create-room` | Create a room: name, topic, who can join (invite only or public), whether to encrypt it (not asked for a public room, see [Encrypted rooms](#encrypted-rooms)), an address and room directory publication for a public room, and users to invite (user ids, or names that are looked up in the user directory, the pick replacing the name); all from the minibuffer; also `c r` in the room list, `create_room` in `neoment-command` and "Create a room" in `neoment-menu` |
| `neoment-room-directory` | Browse and search the public room directory of your homeserver (or of another server with `S`), and join rooms from it |
| `neoment-left-rooms` | List the rooms you left, were kicked or banned from and have not forgotten, to forget them for good or join them again; also `left_rooms` in `neoment-command` and "Left rooms" (`x`) in `neoment-menu` |
| `neoment-create-space` | Create a private (invite only) or public space; also `C` or `c s` in the room list, `create_space` in `neoment-command` and "Create a space" in `neoment-menu` |
| `neoment-preview-room` | Read the recent messages of a room id or alias without joining it, and join it from there |
| `neoment-open-permalink` | Open a matrix.to link or a `matrix:` URI to a room or a message in Neoment (the link at point by default, else a pasted one); joins the room first when you are not in it. See [Permalinks](#permalinks) |
| `neoment-search` | Search messages with the homeserver, in the room of the current room or thread buffer, or in all joined rooms (anywhere else, or with `C-u`); also `/` in room buffers, `search` in `neoment-command` and "Search messages" (`g`) in `neoment-menu` |
| `neoment-logout` | Log out and delete the saved session |
| `neoment-devices` | List the account's sessions; rename them and log out the others; also `devices` in `neoment-command` and "Sessions" (`D`) in `neoment-menu` |
| `neoment-account-menu` | Transient menu of the account commands below; also "Account" (`A`) in `neoment-menu` |
| `neoment-account-change-password` | Change your password: the new one twice, then whether to log out your other sessions, then your current password; also `change_password` in `neoment-command` and `p` in `neoment-account-menu` |
| `neoment-account-emails` | List the email addresses of your account; add and remove them; also `account_emails` in `neoment-command` and `e` in `neoment-account-menu` |
| `neoment-account-deactivate` | Deactivate your account for good, after two confirmations; also `deactivate_account` in `neoment-command` and `X` in `neoment-account-menu` |
| `neoment-account-open-page` | Open your server's account management page (accounts that log in with OAuth only); also `account_page` in `neoment-command` and `o` in `neoment-account-menu` (shown only for those accounts) |
| `neoment-pick-room` | Pick a room and open it |
| `neoment-pick-open-room` | Pick one of the rooms open in buffers |
| `neoment-sync-start` | Start the sync loop |
| `neoment-sync-stop` | Stop the sync loop |
| `neoment-quit` | Stop sync, timers and processes, kill all Neoment buffers and keep the session |
| `neoment-reload-config` | Validate the options again |
| `neoment-clear-cache` | Delete the room cache |
| `neoment-crypto-install` | Download the [encryption helper](#encryption-helper) from GitHub and install or update it, after a `yes-or-no-p` confirmation; also `install_encryption_helper` in `neoment-command` and "Install the encryption helper" (`e`) in `neoment-menu` |
| `neoment-ignore-user` | Ignore a user typed as `@user:server`, after a `yes-or-no-p` confirmation; works from any buffer, no room needed; also `ignore` in `neoment-command` and "Ignore a user" (`I`) in `neoment-menu` |
| `neoment-unignore-user` | Stop ignoring one of the users you ignore, chosen with completion (the list is fetched first when not known yet); works from any buffer; also `unignore` in `neoment-command`, "Unignore a user" (`i`) in `neoment-menu` and `M Y` in room buffers |
| `neoment-toggle-rooms-list` | Show or hide the room list |
| `neoment-notification-settings` | Global notification settings |
| `neoment-profile` | Show and change your display name and avatar |
| `neoment-profile-set-display-name` | Set your display name (an empty name removes it, after confirmation) |
| `neoment-profile-set-avatar` | Set your avatar from an image file |
| `neoment-profile-remove-avatar` | Remove your avatar, after confirmation |
| `neoment-set-room-display-name` | Set your display name in the room of the current room or room information buffer (an empty name resets it to your profile name, after confirmation) |
| `neoment-set-room-avatar` | Set your avatar in the room of the current buffer from an image file (with a prefix argument, reset it to your profile avatar) |
| `neoment-reset-room-avatar` | Reset your avatar in the room of the current buffer to your profile avatar, after confirmation |

## Keys

Every buffer is read-only and uses single letters. Every key calls a named command you can
rebind with `keymap-set`, and `?` shows the bindings of the mode.

### Room list (`neoment-rooms-mode-map`)

| Key | Command |
| --- | --- |
| `RET` | `neoment-rooms-enter` (open, or answer an invite) |
| `TAB` | `neoment-rooms-toggle-fold` |
| `n` / `p` | `neoment-rooms-next` / `neoment-rooms-previous` |
| `a` | `neoment-rooms-toggle-favorite` |
| `l` | `neoment-rooms-toggle-low-priority` |
| `d` | `neoment-rooms-toggle-direct` (local only) |
| `r` | `neoment-rooms-toggle-read` (marking read sends a private receipt, whatever `neoment-read-receipt-type` says) |
| `s` | `neoment-rooms-change-status` |
| `u` | `neoment-rooms-refresh-room-state` |
| `U` | `neoment-rooms-toggle-superseded` (show or hide rooms replaced by an upgraded room you joined) |
| `i` | `neoment-rooms-show-room-info` |
| `N` | `neoment-rooms-room-notification-settings` |
| `M-n` | `neoment-notification-settings` |
| `M` | `neoment-menu` (menu of the Neoment commands) |
| `P` | `neoment-rooms-show-profile` (your profile, next to the room list) |
| `f` / `F` | `neoment-pick-room` / `neoment-pick-open-room` |
| `/` | `neoment-room-directory` |
| `c r` | `neoment-create-room` |
| `C` / `c s` | `neoment-create-space` |
| `Z` | `neoment-rooms-open-call` (open the call of the room on the current line in a browser, see [Calls](#calls)) |
| `q` | `neoment-toggle-rooms-list` |
| `Q` | `neoment-rooms-quit` (asks, then runs `neoment-quit`) |

### Room and thread buffers (`neoment-room-mode-map`)

| Key | Command |
| --- | --- |
| `RET` | `neoment-room-compose`; on a reaction bubble, `neoment-room-toggle-reaction-at-point` (add or remove your reaction with that key, also with `mouse-1`); on the new-room notice of an upgraded room, go to the new room; on the old-room line at the top of an upgraded room, go to the old room; on a pin notice that names one message (`Bob pinned a message`), go to that message; on a missing messages line, `neoment-room-load-gap-at-point` (load them); on a poll answer, `neoment-room-poll-vote` for that answer (also with `mouse-1`, see [Polls](#polls)) |
| `r` | `neoment-room-reply` |
| `e` | `neoment-room-edit` |
| `t` | `neoment-room-open-thread` |
| `n` / `p` | `neoment-room-next-message` / `neoment-room-previous-message` |
| `a` / `A` | `neoment-room-react-emoji` / `neoment-room-react-text` |
| `d` | `neoment-room-redact` |
| `w` | `neoment-room-forward` |
| `R` | `neoment-room-goto-replied` (go to the message replied to; an older one is shown with the messages around it, see [Older messages](#older-messages)) |
| `m` | `neoment-room-set-read-marker` (in a thread buffer, a threaded receipt for the reply at point; see below) |
| `V` | `neoment-room-show-event` |
| `W` | `neoment-room-show-read-receipts` (who has read the message at point, and when; the time shown is that of each member's latest receipt, which may be on a later message) |
| `TAB` | `neoment-room-toggle-reply-quote` (expand or cut the reply quote of the message at point, from any line of it; lasts until the buffer is killed) |
| `x` | `neoment-room-toggle-pin` (pin the message at point, or unpin it when it is pinned) |
| `v` | `neoment-room-list-pinned` (choose one of the room's pinned messages with completion and go to it) |
| `Q` | `neoment-room-poll-vote` (vote in the poll at point: on an answer line, choose or unchoose that answer; elsewhere on the poll, choose with completion; see [Polls](#polls)) |
| `M-t` | `neoment-room-list-threads`: choose one of the room's threads with completion, newest activity first, and open it, also when its first message is older than the loaded messages; with `C-u`, only the threads you took part in. See [Threads](#threads) |
| `!` | `neoment-room-report` (report the message at point to your homeserver admins, after a confirmation that previews it and an optional reason; the report names the original message, not an edit; your own messages cannot be reported) |
| `y` / `k` | `neoment-room-send-again` / `neoment-room-discard-unsent`: send the message at point again after it failed, or discard it, with its text put in the kill ring (see [Compose buffer](#compose-buffer-neoment-compose-mode-map)) |
| `P` | `neoment-room-load-previous` (older messages; in a view of older messages, older messages of that view) |
| `>` | `neoment-room-load-newer` (in a view of older messages, load the newer messages after it; otherwise go to the end of the buffer) |
| `.` | `neoment-room-goto-live` (leave a view of older messages and go to the latest messages, the mark where you came from; otherwise go to the end of the buffer) |
| `j` | `neoment-room-jump-to-date`: asks for a date (typed, relative like `-2w` or `-mon` to go back, or picked in the calendar; without a year it is this year, while a bare weekday like `mon` means the next one, so use `-mon` for the last one) and moves to the first message of that day, showing it with the messages around it when it is older than the loaded messages; `C-u C-SPC` goes back |
| `/` | `neoment-search` (search the messages of the room; with `C-u`, of all joined rooms) |
| `L` | `neoment-room-leave` (leave the room, or leave and forget it; with `C-u`, always leave and forget; see below) |
| `I` | `neoment-room-invite` (read a user id with completion over the users you know; a name is searched in the user directory) |
| `K` / `B` | `neoment-room-kick` / `neoment-room-ban` the sender of the message at point, after a confirmation and an optional reason; with `C-u`, or off a message, read the member with completion |
| `+` | `neoment-room-set-power-level` of the sender of the message at point (`C-u`, or off a message, reads the member, you included): *Admin (100)*, *Moderator (50)*, *Default* or *Custom...* |
| `h` | `neoment-room-ignore-user`: ignore the sender of the message at point in every room, after a `yes-or-no-p` confirmation; with `C-u`, or off a message, read the user with completion over the room's members (any `@user:server` can be typed). See [Ignoring users](#ignoring-users) |
| `o` / `s` | `neoment-room-open-attachment` (open the link, attachment, emoticon or custom reaction at point; on a spoiler, show its content; elsewhere on a message without an attachment, open its only link or ask which of its links to open; a matrix.to or `matrix:` link to a room or a message opens in Neoment, see [Permalinks](#permalinks)) / `neoment-room-save-attachment` |
| `u` / `U` | `neoment-room-upload` / `neoment-room-upload-clipboard-image` |
| `S` | `neoment-room-send-sticker`: read a sticker from your image packs by its shortcode (the pack name is shown beside it) and send it to the room, or to the thread in a thread buffer; with `C-u`, reply with it to the message at point. See [Stickers](#stickers) |
| `z` | `neoment-room-toggle-image-zoom` (on the header line or attachment line of a message with an inline image) |
| `O` | `neoment-room-open-attachment-with` (open the link, attachment, emoticon or custom reaction at point, or a link chosen from a message without an attachment as with `o`, with a program you choose, like dired's `&`: same suggestions and history, output in `*Async Shell Command*`) |
| `b` | `neoment-room-preview-link`: show the homeserver's preview of a link (its bold title, description, then site and URL), in a popup near point in GUI frames and in the echo area otherwise. On a link it previews that link; elsewhere on a message it takes the message's links as `o` does (one is used, several are offered with `Preview link: `). `matrix.to` links and non-HTTP links are never previewed: on one, `b` says `This link cannot be previewed`. See [Link previews](#link-previews) |
| `i` | `neoment-room-show-info` |
| `N` | `neoment-room-notification-settings` |
| `]` | `neoment-room-goto-replacement` (go to the room that replaced this one after an upgrade) |
| `[` | `neoment-room-goto-predecessor` (go to the room this one continues after an upgrade) |
| `Z` | `neoment-room-open-call` (open the room's call in a browser, from anywhere in the buffer and whether or not a call is running; see [Calls](#calls)) |
| `f` / `F` / `l` | room pickers and `neoment-toggle-rooms-list` |
| `q` / `g` | `neoment-room-quit` (kill the room buffer and show another open room in its window) / `revert-buffer` |
| `M` | `neoment-room-menu`: a menu of every room command under its usual key (`M e` edits, `M w` forwards, and so on); `M M` opens `neoment-player-menu`. Its *Message* group has `x` (pin or unpin, greyed out when you may not change the pinned messages), `y` and `k` (send again or discard, greyed out unless point is on a message that was not sent), `!` (report the message, as the room key), `b` (preview a link, as the room key), `Q` (vote in the poll at point, as the room key), `M-q` (`neoment-room-poll-end`, end the poll at point after a confirmation, greyed out unless point is on an open poll you may end), its *Attachments* group `S` (send a sticker, as the room key) and its *Navigate* group `v` (pinned messages), `M-t` (list threads, as the room key), `/` (search messages), `>` (load newer messages, greyed out unless older messages are shown) and `.` (go to the latest messages). The menu shows the default keys even if you rebind them. Its *Moderation* group has `I`, `K`, `B`, `+`, `X` (`neoment-room-unban`, choosing among the banned users), `h` (`neoment-room-ignore-user`, as the room key), `Y` (`neoment-unignore-user`, choosing among the users you ignore) and `&` (`neoment-room-report-menu`, reporting to your homeserver admins: `m` `neoment-room-report` the message at point, `r` `neoment-room-report-room` the room, `u` `neoment-room-report-user` the sender of the message at point, or with `C-u` or off a message a member read with completion; a room or user report needs a reason, and an old homeserver may not support them; never greyed out, since any member may report), and its *Room settings* group has `E` (`neoment-room-set-name`), `T` (`neoment-room-set-topic`), `c` (`neoment-room-set-avatar`, from an image file), `C` (`neoment-room-set-avatar-from-clipboard`), `D` (`neoment-room-remove-avatar`), `J` (`neoment-room-set-join-rule`, who can join), `H` (`neoment-room-set-history-visibility`, who can read messages sent from now on), `G` (`neoment-room-toggle-guest-access`, whether guests can join), `=` (`neoment-room-set-required-level`, the power level an action needs, such as sending messages or kicking; it was `S` before `S` sent stickers), `%` (`neoment-room-toggle-read-only`, whether only moderators can send messages; it was `!` before `!` reported messages), `#` (`neoment-room-address-menu`: `a` `neoment-room-add-address`, `D` `neoment-room-remove-address`, `m` `neoment-room-set-main-address`, `p` `neoment-room-set-alt-addresses`, `v` `neoment-room-toggle-directory`) and `^` (`neoment-room-upgrade`, upgrade the room to another room version, see below; greyed out when the room is already upgraded or you may not send `m.room.tombstone`); its *Room* group also has `]` and `[` (go to the new or the old room of an upgrade, greyed out when there is none), `Z` (open the room's call in a browser, as the room key) and `@` (`neoment-room-my-profile-menu`: `n` `neoment-set-room-display-name`, `a` `neoment-set-room-avatar`, `A` `neoment-reset-room-avatar`, your own name and avatar in this room); entries your power level does not allow are greyed out |

#### Stickers

`S` sends a sticker from your MSC2545 image packs, the packs Cinny, FluffyChat and Nheko use:
your own pack, the packs of the current room, then the room packs you enabled everywhere (in
rooms you have joined). Only images meant as stickers are offered (a pack or image whose `usage`
is only `emoticon` is not); a shortcode found in two packs is offered as `shortcode (pack name)`.
The packs are kept in the room cache, so they survive a restart; the packs of a room loaded from
an older cache are fetched the first time `S` needs them. `S` shows `You do not have permission
to send stickers in this room` when the room's power levels do not allow `m.sticker`, and `No
stickers in your image packs` when there is nothing to offer. With `neoment-sticker-preview`
set, the chosen sticker is shown and confirmed with `y`/`n` before it is sent. A sticker has no
local echo: it shows once the server sends it back, normally within a second. Neoment does not
create or edit packs, and does not use them for custom emoji or reactions.

#### Ignoring users

Ignoring a user hides what they send in every room and needs no power level. The list is the
`m.ignored_user_list` account data of your account, so it is shared with your other clients, and
the server stops sending you the user's new messages and invites. Neoment hides the ignored user's
messages (also those already loaded), their state lines (the room state still changes), their
reactions and read receipts, and never previews, notifies about or marks a room unread for their
messages; a reply to one of their messages stays shown, with `Message from an ignored user` as its
quote, and `R` on it stops with `The replied message is from an ignored user` instead of loading
history. A pinned message of theirs is listed as `Message from an ignored user` and is not opened.
They are left out of the typing line and their new thread replies do not raise a thread's reply
count (a count sent by the server may still include them). An invite they sent is dropped.
Unignoring shows their loaded messages again; older ones come back with `P`. `h` ignores (refusing
your own id and users already ignored), `neoment-ignore-user` ignores a typed user from any buffer,
`neoment-unignore-user` unignores, and in the room information buffer `h` on a member line ignores or unignores that
member. A second change is refused (`An ignore change is still being sent`) until the first one is
answered.

Moderation commands check your power level first and say which level they need, so `d`
(`neoment-room-redact`) on someone else's message tells you when you may not redact it before
asking for a reason. A server refusal (`M_FORBIDDEN`) is shown as `Not allowed to ...` with the
server's message.

As soon as the cursor lands on a reaction or an emoticon, a popup shows its name (and who
reacted). The popup uses `posframe` in GUI frames and the echo area otherwise. On a link, the
echo area shows the link's URL at once, in GUI and terminal frames. Neither replaces a message
that the command which moved the cursor showed. Spoilers show nothing
until you press `o`. Mouse hover still shows the URL as a tooltip. Bare `http://` and
`https://` URLs in messages are links too, so `o` opens them and the echo area shows them.

Leaving and forgetting: forgetting a room you left removes it from your account's history on the
server, so your other clients stop listing it; this cannot be undone. With
`neoment-forget-on-leave` set to `ask` (the default), `L` asks whether to leave (`l`), leave and
forget (`f`) or cancel (`c`), and the question about an invite also offers `f` (reject and
forget). With `t`, `L` asks yes or no and always forgets the room, and rejecting an invite forgets
it too; with `nil`, nothing is forgotten or offered. `C-u L` asks yes or no and forgets the room
whatever the option says. The room is forgotten only once the server accepted that you left it;
when only the forgetting fails, the message says so. When someone kicks or bans you, a notice in
the minibuffer tells you: `o`, `RET` or `C-g` closes it and, with `ask`, `f` forgets the room once
you type `yes` in full. With `t` the room is forgotten at once and the notice says whether that
worked. Rooms left without forgetting them can be forgotten later from `neoment-left-rooms` (see
[Left rooms](#left-rooms-neoment-left-rooms-mode-map)).

Room upgrades: when a room has been upgraded, the upgrade notice, the new room's address and
`Press RET here or ] to go to the new room.` follow its last message (only the `Typing:` line
comes after them). `RET` on any of those lines, or `]` anywhere in the buffer, opens the new
room, joining it first when you are not in it. The join goes through the server of the new
room's address, the server of the user who upgraded the room, and the servers of the old room's
members (besides your own server); when the new room refuses the join but accepts knocks,
Neoment offers to knock. The new room's buffer starts with `This room continues an older room.
Press RET here or [ to open it.`. `RET` on that line, or `[` anywhere in the buffer, opens the
old room; when you are not in it, Neoment asks whether to join it, preview it or cancel. The
keys in both lines follow your bindings. Thread buffers show the notice but not the old-room
line, and a preview shows the notice and the new room's address only. Once you join the new
room, the old room is left out of the room list (except under Buffers while it is open); `U` in
the room list shows it again, and `f` or `[` from the new room still reach it.

To upgrade a room yourself, press `M ^` in its buffer or `^` in its room information buffer, from
any line. Neoment reads the room versions your server supports and asks for the new one with
completion: the server's default comes first and is the default answer, and each version is
marked `(default)`, `(unstable)` or `(current)` when that applies. After a `yes-or-no-p`
confirmation (the old room is closed and its members have to join the new one) the server creates
the new room, which opens next to the room list. You need the power level that sending
`m.room.tombstone` requires, and a room already upgraded cannot be upgraded again.

Missing messages: when several messages arrive between two syncs (after sleep, a network drop or
in a busy room), the sync only brings the newest one. In a room with an open room or thread
buffer, Neoment then loads the skipped ones in the background and shows them in their place,
one request at a time for all rooms. Meanwhile a line there says `Loading missing messages...`.
Neoment loads at most 250 events (5 pages of 50) by itself; when more are missing, or a request
fails, the line says `Messages are missing here. Press RET here to load them.`, and `RET` on it
loads up to 250 more, from where loading stopped. The line is left out of copied text.

Pinned messages end their last line with ` (pinned)`, after ` (edited)` when the message was
edited; like ` (edited)`, it is left out of copied text. When someone pins or unpins a message,
the timeline shows `Bob pinned a message`, `Bob unpinned a message` or `Bob changed the pinned
messages`. `v` reads the room's current pinned messages from the server and offers them newest
pin first, as `TIME  SENDER: FIRST-LINE`; pinned messages that are not loaded are fetched, and
one that cannot be fetched shows as `[Unavailable message]`. Choosing one moves the cursor to it
(`C-u C-SPC` goes back), in its thread buffer for a thread reply. When it (or, for a thread
reply, its thread's first message) is older than the loaded messages, Neoment asks once and then
loads history until it reaches it. `x` checks your power level first (`You need power level N to
pin messages in ROOM`), reads the current pinned messages from the server, so a pin added
meanwhile by someone else is kept, and adds or removes the message at point; pressing `x` again
undoes it. A redacted message can be unpinned but not pinned.

In a room where your power level is too low to post (an announcement room, for example), the
buffer ends with `You do not have permission to post to this room`. `RET`, `r`, `e`, `u`, `U`
and starting a thread with `t` show that message instead of opening a compose buffer, and `w`
does not offer such rooms. When reactions are not allowed, `a` and `A` show `You do not have
permission to react in this room` before asking for a reaction, unless the message already has
one of yours: picking a reaction you already added still removes it. Removing a reaction needs
permission to redact; without it, `You do not have permission to remove reactions in this room`
is shown.

A custom emoji reaction (an `mxc://` key) never shows its URL. Its bubble reads its shortcode,
such as `:party:` (cut to 24 characters), or the image icon when the sender gave none. In GUI
frames, the emoji image is drawn over that label, one line tall, once it is downloaded; the label
stays in the buffer, so search and the keys above keep working, and it shows again when the
image cannot be downloaded or displayed. `neoment-reaction-images` set to `nil` keeps the
labels. Its popup is titled with the shortcode (or `Custom emoji`) and plays animated images,
and `o` opens the image from a file named after the shortcode. `RET` on a bubble joins someone else's custom
reaction, sending the same shortcode.

Read receipts: while `neoment-show-read-receipts` is non-nil (the default), a message is
followed by a right-aligned line such as `Read by Bob, Carol +2`, naming, newest first, the
other members whose latest read receipt is on it (at most three names, then `+N`). A receipt
on an event the buffer does not show (a reaction, an edit, a state event, or a thread reply in
the room buffer) is shown under the nearest earlier message; one on an event not loaded yet
shows once older history holding it is loaded. A receipt on an edit is placed by the time of
the edit, not on the edited message. You are never named. The room buffer shows
main-timeline receipts only, and a thread buffer only the threaded receipts sent for that
thread: a receipt without a thread (as sent by clients that do not support threads) is shown in
the room buffer only, even when it is on a thread reply. The
line is decoration: it is left out of copied text and belongs to its message, so the message
keys work on it. `W` lists everyone who has read the message at point (their receipt is on it
or on a later message) in `*neoment-read-receipts*` (`q` closes it); it works with the lines
turned off too. Receipts are kept in the room cache, so they survive a restart.

Reading a room sends the receipt chosen by `neoment-read-receipt-type`: `public` (`m.read`,
the default, seen by other members) or `private` (`m.read.private`, seen only by your own
clients), together with the fully read marker. `m` sends the same type. A selected thread
buffer sends a threaded receipt (with the thread root as `thread_id`) for the newest reply, so
other clients see that you read the thread; it never changes the room's read state or unread
mark. In a thread buffer, `m` likewise sends a threaded receipt for the reply at point and
leaves the room's read marker alone; on the thread root, which belongs to the room timeline,
it sends nothing and says so. A receipt moved back with `m` stays where it is until a reply
newer than it arrives. The room list's `r` always marks a room read with a private
receipt.

#### Older messages

Going to a message older than the loaded ones (`R` on a reply, a pinned message with `v`, a
search result, a date with `j`, or a permalink) loads only that message and the messages around
it, with one request, and shows them in the room buffer in place of the latest messages. The
header line then ends with `[older messages; . for the latest]`, and the last line says `Newer
messages are not shown. Press RET here or > to load them, or . for the latest.` (both name your
key if you rebind the commands). `P` loads older messages of this view and `>` (or `RET` on the
last line) newer ones; when the newer messages reach the latest ones, the view becomes the
normal timeline again. `.` goes back to the latest messages at once and leaves the mark where
you came from, so `C-u C-SPC` returns to it. Sending a message also goes back to the latest
messages. While older messages are shown, new messages arrive as usual but are not shown, there
is no typing line, and the room is not marked read automatically (`m` still sets the read
marker). Thread buffers are not affected. The older messages are forgotten when you leave the
view.

#### Permalinks

`o` on a matrix.to link (`https://matrix.to/#/!room:server/$event`) or a `matrix:` URI
(`matrix:roomid/room:server/e/event`, `matrix:r/alias:server`) to a room or a message opens it in
Neoment instead of a browser: a room alias is resolved, a joined room opens on the message (see
[Older messages](#older-messages)), and a room you are not in is offered to join, through the
servers the link names (`via`); after the join, Neoment goes to the message. A link to a user
still opens in the browser. `M-x neoment-open-permalink` opens such a link from anywhere, the
link at point by default. Set `neoment-open-permalinks-in-emacs` to nil to open these links in
the browser with `o`; `O` always runs a program of your choice.

#### Threads

`t` opens the thread of the message at point in a thread buffer, on the right. The thread
buffer loads the newest replies of the thread from the server (`neoment-thread-page-size` at a
time, 50 by default), and its first message too when it is older than the loaded messages;
meanwhile it shows `Loading thread...`. `P` in a thread buffer loads the thread's older replies
(`No more replies to load` at its first reply) instead of the room's older messages. Messages
loaded only for a thread are shown in its thread buffer, not in the room buffer, until the room's
own history reaches them, and they do not change reply counts, unread state or notifications.
`M-t` lists the room's threads, newest activity first, as `TIME  SENDER: FIRST-LINE  (N
replies)`, TIME being that of the latest reply; `Load more threads...` at the end loads more of
them. A homeserver without thread support (before Matrix 1.4) says `This server does not support
thread history` once per thread, and the thread buffer then shows the replies of the loaded
messages, `P` loading the room's older messages as before; `M-t` says `This server does not
support thread lists`.

#### Calls

Emacs cannot take part in a call, but Neoment shows them. A 1:1 call (`m.call.*` events, in
any room) adds grey lines to the timeline: `Alice started a voice call` (or `a video call`),
then `Call ended, 3 min` (`42 sec` under a minute) after an answered call, `Missed call from
Alice` when the caller hung up before anyone answered or the invite timed out, `Bob ended the
call` when Bob, the person called, hung up without answering (or the start of the call was not
loaded), or `Bob declined the call`. Like other state lines they never send desktop
notifications. A call line that was redacted shows `[Redacted]`.

While a group call (Element Call) is running in a room, the room list shows the `call` icon
right after the room name, and the header line of the room and thread buffers shows
` [call in progress]` after the name. The running call is saved with the room cache, so it is
still shown after a restart, until the call ends or its members expire.

`Z` opens the room's call in a browser with `browse-url`, at `neoment-call-url-format` (default
`https://app.element.io/#/room/%s`, `%s` being the URL-encoded room id), so you can join or
start a call there. It works whether or not a call is running, in room and thread buffers, from
the room command menu (`M Z`) and on a room line of the room list. Calls in encrypted rooms are
not shown as calls: they are encrypted messages that say `Unsupported encrypted event` (see
[Encrypted rooms](#encrypted-rooms)). The group call marker still works there.

#### Polls

A poll (`m.poll.start`, from Element, FluffyChat and others) shows its question after the
`poll` icon, then one line per answer and a status line:

```
▥ Lunch?
  (•) Pizza  ████████░░ 3 (75%)
  ( ) Sushi  ███░░░░░░░ 1 (25%)
4 votes
```

The marker is `( )`/`(•)` when one answer may be chosen and `[ ]`/`[x]` when several may; the
filled markers (in bold) are your own vote. Each user's latest vote counts. The bars, counts and
percentages show only for a poll whose results are disclosed, or once the poll has ended; an
undisclosed poll says `Results when the poll ends` until then. An ended poll starts its status
line with `Ended ·`, ends it with `Final results`, and shows its winning answers in the winner
face. When a poll is first shown, all its votes are loaded from the server; until then, or when
there are too many to load, the status line adds `Results may be incomplete`, and `Could not
load all votes` after a failed load.

`RET` on an answer line votes for it: in a poll with one choice it becomes your vote, or your
vote is removed when it already was; in a poll with several choices it is added or removed
(`You can choose at most N answers` past the limit). `Q` does the same on an answer line, and
elsewhere on the poll reads your choice with completion (`1. Pizza`, `2. Sushi`, several
separated by commas when allowed); empty input asks to remove your vote. Your vote shows at once.
`M M-q` ends the poll at point after a confirmation: only the poll's creator or a member who
may redact their messages can end it. Polls cannot be edited (`e`) or forwarded (`w`).
Redacting a vote brings back the voter's previous one. An encrypted poll is shown with its votes
once it is decrypted, and your votes and ends of polls in an encrypted room are sent encrypted (see
[Encrypted rooms](#encrypted-rooms)).

#### Link previews

`b` asks your homeserver for the title and description of a link
(`/_matrix/client/v1/media/preview_url`, so the homeserver needs authenticated media, as for
downloads). With `neoment-url-previews` set to `t`, the messages in or near a window get a
short block under their body as well: a bar, the bold title and the description cut to
`neoment-url-preview-description-lines` lines, for the first
`neoment-url-preview-max-per-message` links of each message. The block is left out when
copying, and keys such as `r` on it act on its message. Previews are kept in memory for the
session only, never on disk, and forgotten on logout.

Privacy: the homeserver fetches the page and learns which links you previewed, so automatic
previews are off by default. In an encrypted room, for an encrypted message in any room, or in a
room whose encryption is not known yet
(it is then fetched once), nothing is previewed unless
`neoment-url-previews-in-encrypted-rooms` is `t`: `b` says `URL previews are disabled in
encrypted rooms`, or `Could not check whether the room is encrypted` when that check failed
(automatic previews then leave the room alone until you log in again). A homeserver with previews turned off makes `b` say `URL previews are not
available on this homeserver`.

#### Encrypted rooms

With the [encryption helper](#encryption-helper), Neoment reads encrypted messages: text, stickers,
polls, replies, threads, edits, reactions and votes are shown as in any other room. It does not show
whether the device a message comes from is verified. `V` shows the event as the server sent it,
followed by what was decrypted.

Messages, replies, thread replies, edits, stickers, reactions, votes and ends of polls are sent with
the same keys as in other rooms, and are sent encrypted. The server sees who sends something and when,
and to what it belongs: the message or thread that is answered, the message that is edited, the poll,
and the message and the emoji of a reaction. The text, the choice of a vote and which sticker is sent
are not visible in the event, but the image of a sticker is an unencrypted, public file on the server.
Every device of the members gets the key, also the ones that nobody verified, since Neoment cannot
verify devices yet. Invited users get it too, unless the room shows its history only from the moment
of joining. Someone who left does not get the keys of later messages. The first message to a room can
take a moment, since Neoment asks for its members and their devices. It asks for the members again
after it may have missed that someone left, such as when the connection was down or the computer slept.

A file or clipboard image that you upload (`u`, `U`) is encrypted on your computer first. The server
gets only the encrypted file, without its name and type; its size and the time are visible. The name,
the caption and the key are in the encrypted message. An upload that you never send leaves an encrypted
file on the server that nobody can open. The files that Neoment makes for an upload are deleted when it
ends. When a file cannot be encrypted, nothing is uploaded and `Error uploading file: ...` is shown, with
`Could not encrypt the file: ...` and the error of your system, `the encryption helper stopped`, or one
of the two texts at the end of the next table.

Encrypted attachments work like others: images are shown inline, and `o`, `O` and `s` open and save
the decrypted file, which is [kept on disk](#files). When that fails, these keys say `Error fetching
attachment: ...`, with one of the first three texts of the table below or one of these:

| Text | What to do |
| --- | --- |
| `The file is damaged or was changed on the server` | Try again; if it stays, ask the sender to send it again |
| `Could not decrypt the file: ...` | The rest is the error of your system, such as a full disk |
| `The encryption helper crashed` or `The encryption helper did not answer` | The helper starts again by itself; the file may be broken, or too large to decrypt or encrypt in 30 seconds |

An inline image that could not be decrypted is left out until you log in again or restart Emacs, but
`o` tries again.

A message that is not decrypted says why, with its sender, time, reply quote and thread. The room
list then says `Encrypted message`.

| Text | What to do |
| --- | --- |
| `Unable to decrypt: encryption support is not installed (M-x neoment-crypto-install)` | Run that command, see [Encryption helper](#encryption-helper) |
| `Unable to decrypt: encryption support is not installed` | `neoment-crypto-program` is `nil` or names a program that is not found: correct it and run `M-x neoment-sync-start` |
| `Unable to decrypt: encryption is off` | See the message `Encryption is off: ...` for the cause, correct it and run `M-x neoment-sync-start` |
| `Unable to decrypt yet: encryption is starting` | Wait, or answer the question about the passphrase |
| `Decrypting…` | Wait: it ends after 30 seconds at the latest |
| `Unable to decrypt message (waiting for keys)` | No key arrived for this session. The message is shown when the key arrives. Messages from before this session existed stay like this: read them in the client you used then |
| `Unable to decrypt message (the sender only sends keys to verified sessions)` | Neoment cannot verify sessions yet |
| `Unable to decrypt message (the sender withheld the key)` | Ask the sender |
| `Unable to decrypt message (this session got the key too late)` | It was sent before this session got the key |
| `Unable to decrypt message (the key belongs to another user)` | Do not trust it: the event says it is from someone else than the owner of the key |
| `Unable to decrypt message` | The event is broken, or the helper crashed twice at it |
| `Unsupported encrypted event` | It was decrypted, but Neoment does not show this kind, such as a call |

Decrypted text stays in memory. It is not written to `cache.json`, so after a restart the room list
says `Encrypted message` until the room gets a new message or is opened. Desktop notifications do show
it, and your system may keep them: set `neoment-desktop-notifications-enabled` to `nil` if you do not
want that. The server cannot see who is mentioned in an encrypted message, so a room set to mentions
only sends no notifications for them.

Nothing is sent in plaintext to an encrypted room. A message whose file is not encrypted is refused
with `This room is encrypted, but the file of this message is not`: forwarding a file from an
unencrypted room, editing the caption of a file from before the room was encrypted, and sending a file
that was uploaded just before that. Save the file (`s`) and upload it instead. When it is not known
whether a room is encrypted, or when the last sync response is older than a minute, Neoment asks the
server before it sends or uploads anything, and sends nothing when that fails (`Could not check whether
the room is encrypted`). No option turns this off.

What cannot be encrypted is not sent. The keys for sending say so at once when the helper is not
ready; otherwise a new message stays in the timeline as `Not sent: ...`, for `y` or `k`, an edit stays
open for `C-c C-c`, and for the others an error is shown: use the key again.

| Text | What to do |
| --- | --- |
| `This room is encrypted; sending needs the encryption helper (M-x neoment-crypto-install)` | Run that command, see [Encryption helper](#encryption-helper) |
| `This room is encrypted; sending needs the encryption helper` | `neoment-crypto-program` is `nil` or names a program that is not found: correct it and run `M-x neoment-sync-start` |
| `This room is encrypted and encryption is off` | See the message `Encryption is off: ...` for the cause, correct it and run `M-x neoment-sync-start` |
| `This room is encrypted and encryption is still starting` | Wait, or answer the question about the passphrase |
| `the encryption helper stopped` | It starts again by itself after a crash; then send it again |
| `the encryption algorithm of the room is not supported` | Neoment only knows `m.megolm.v1.aes-sha2` |
| `fetching the ... failed: ...` | The server did not say who is in the room or how it is encrypted: send it again later |
| `... keys ... failed: ...`, `looking up the devices of users failed: ...` | The server refused a request for the keys: send it again later |

What Matrix never encrypts still works: redacting messages, removing your reactions, pinning, room
settings, members, read receipts, typing notices and reports. Your own encrypted message can be edited
(`e`) once it is decrypted, and so can the caption of your encrypted attachment. A decrypted message can
be forwarded (`w`); in an unencrypted room it is then sent in plaintext. An encrypted attachment is
forwarded with the same key, without a new upload, and only to an encrypted room: for any other one
Neoment says `This file is encrypted and can only be forwarded to an encrypted room`, since the server
could open the file with the key. To send it unencrypted, save the file (`s`) and upload it in that room.

When you create a room that is not public, Neoment asks whether to encrypt it; `RET` says yes when the
helper is installed and no when it is not. A new direct message is encrypted, without a question, when
the helper is installed; set `neoment-crypto-program` to `nil` to create unencrypted ones. Encryption
cannot be turned off later. Public rooms and spaces are created unencrypted, and an existing direct
message is opened as it is.

The header line of the room and thread buffers shows ` [encrypted]` after the room name, and the
room information has an `Encryption:` line.

Another way of reading encrypted messages, without the helper, is [pantalaimon](https://github.com/matrix-org/pantalaimon), a proxy
that decrypts messages between the homeserver and the client. It is not supported by Neoment, its
project is archived, it needs the deprecated libolm library, and Neoment cannot verify devices
with it. Log in with a password and the proxy's address (`http://localhost:8009` by default) as the
server. Tested with pantalaimon 0.10.5 and Synapse 1.167.1:

- Password login works, and new messages and pages of older messages are decrypted, thread replies
  that arrive live included.
- Not decrypted: messages loaded around a permalink, thread replies loaded when a thread is opened,
  and quotes of messages that are not loaded; they show the text above. Attachments are listed, but
  without the helper their files cannot be opened.
- Sending needs the helper, as without pantalaimon, since the room is still an encrypted one.
- Not tested: other versions and homeservers, device verification, the thread list, pinned messages
  and message search.

#### Encryption helper

The encryption keys are held by a small program written in Rust, in the `crypto/` directory. It
creates and stores the keys of your session, receives and stores the keys that others send for their
messages, decrypts the messages and their files, and encrypts what you write and upload. It is optional, and
everything else works without it.

Install it with `M-x neoment-crypto-install`. The command asks GitHub for the newest
[release](https://github.com/Massolari/neoment.el/releases) that your version of Neoment can use,
shows the URL of the program and downloads it only when you answer `yes`. It checks the SHA-256 of the
program and puts it in `~/.emacs.d/neoment/bin/`. When Neoment is syncing, the helper starts at once
and the open encrypted messages are tried again. Neoment never contacts GitHub by itself.

There are programs for Linux (x86_64 and aarch64, any distribution), macOS (Intel and Apple Silicon)
and Windows (x86_64). The one for your Emacs is chosen.

To update the helper, run the command again. This is needed when Neoment says `The encryption helper
speaks protocol 5, but Neoment needs 6: run M-x neoment-crypto-install` (or other numbers). Until then
everything but encryption works, and your keys are kept. When the message ends with `update Neoment`,
the helper is newer than Neoment.

To remove it, delete `~/.emacs.d/neoment/bin/`. Do this too when you want to use a program in
`exec-path` instead: with the default `neoment-crypto-program`, the installed one is used first. A
value of your own always wins, and `neoment-crypto-install` then refuses to install one that would not
be used.

##### What the checksum protects against

The checksum finds a download that is damaged or incomplete, or that a proxy changed. It does **not**
protect you from someone who can publish releases of this repository or change it: the checksums come
from the same place as the program. For that you rely on HTTPS, on GitHub, and on the owner of the
repository. The programs are built by GitHub Actions from the public commit of the tag, with the
dependency versions in `crypto/Cargo.lock`; the encryption itself is `matrix-sdk-crypto` 0.21.0. They
are not signed or notarized. To avoid trusting the release, build the helper yourself.

##### Other ways to install it

Rename the program to "neoment-crypto" and put it in a directory of `exec-path`, or set its full name:

```elisp
(setq neoment-crypto-program "~/src/neoment.el/crypto/target/release/neoment-crypto")
```

Then run `M-x neoment-sync-start`. The version of the helper is `0.<protocol>.<n>`, and this Neoment
needs protocol 6, so take a version that starts with `0.6.`.

- **A release, by hand**: download the program and the checksums. On Linux x86_64:

  ```sh
  curl -fLO https://github.com/Massolari/neoment.el/releases/download/crypto-v0.6.0/neoment-crypto-x86_64-unknown-linux-musl
  curl -fLO https://github.com/Massolari/neoment.el/releases/download/crypto-v0.6.0/SHA256SUMS
  sha256sum --ignore-missing -c SHA256SUMS
  chmod +x neoment-crypto-x86_64-unknown-linux-musl
  ```

  On macOS, check it with `shasum -a 256 --ignore-missing -c SHA256SUMS`. macOS refuses to run a program
  that was downloaded with a browser until you run `xattr -d com.apple.quarantine` on it.
- **With cargo**, which needs Rust 1.96 or newer and a C compiler:

  ```sh
  cargo install --locked --git https://github.com/Massolari/neoment.el --tag crypto-v0.6.0 neoment-crypto
  ```

  It goes to `~/.cargo/bin`, which has to be in `exec-path`. It often is not when Emacs was started from
  the desktop.
- **From the source** of the Neoment you use, with the same tools. Run this in its directory, and again
  when Neoment needs another protocol:

  ```sh
  cd crypto
  cargo build --release --locked
  ```

  The program is `crypto/target/release/neoment-crypto`.

##### How it works

The helper starts together with sync and ends with `neoment-quit`, on logout or when Emacs exits. It
makes no network connection: Neoment talks to it through a pipe and sends its requests.

What goes to your homeserver is the public half of your session's keys, which makes it a session that
others can encrypt for. Other clients show it as not verified. Neoment also asks for the public keys
of the members it knows of your encrypted rooms. The private keys never leave your computer.

When you write in an encrypted room, the key of your messages goes to each device of its members, in a
message that only that device can read. A new key is made when someone leaves, and after the time or
the number of messages that the room asks for.

The keys are encrypted with a passphrase that Neoment reads with `auth-source`. The first time, a
random one is generated, and Neoment asks whether to save it, once you have not typed for two seconds.
When you decline, or it cannot be saved, no keys are created and encryption stays off. By default
Emacs saves it in the plain text file `~/.authinfo`, and makes that file readable only by you each
time it saves to it. To have it in a file encrypted with GnuPG instead, put that file first before
the first login, which keeps your other sources:

```elisp
(with-eval-after-load 'auth-source
  (setq auth-sources (cons "~/.authinfo.gpg" (remove "~/.authinfo.gpg" auth-sources))))
```

Emacs 31 and newer skip a file that does not exist when another one does, so create it first: visit
`~/.authinfo.gpg`, write a comment line such as `# passwords` and save it.

You can also write the entry yourself, with your own user ID:

```
machine neoment-crypto login @you:example.org password "a long passphrase"
```

A file you write yourself keeps its permissions, so run `chmod 600 ~/.authinfo` if others can read
it.

Keep the entry: without it the keys cannot be read. When it is missing or wrong, Neoment asks whether
to delete the keys and start with new ones; anything but `yes` keeps them. When the old keys were
already sent to the server, the new ones only work after you log out and log in again. The entry stays
after a logout, and is used again for the keys of the next session; remove it by hand if you want.

The keys can be used by one Emacs at a time. A second one with the same session works, with
encryption off, but the server may give it keys that the first one then never gets. So log in
separately in each Emacs when you use encryption, for example with another `user-emacs-directory`.

Whenever a message says `Encryption is off`, correct the cause and run `M-x neoment-sync-start` to try
again. Keys that others send while it is off are lost, and so are those that arrived while a question
about the passphrase was open when you close Emacs: messages encrypted with them will not be readable
in this session.

`Encryption is off: the server has other encryption keys for this session, log out and log in again`
means that the keys of this session were lost, for example because `~/.emacs.d/neoment/crypto/` was
deleted. Other clients do not accept new keys for a session they know, so log out
(`M-x neoment-logout`) and log in again: a login after a logout makes a new session. The same helps
when the message says that the server has no encryption keys for this session: the session was removed
on the server, and a later login took over its keys.

With `neoment-save-session` set to `nil`, every start of Emacs also makes a new session, with its own
keys on disk and on the server: log out before you quit, or save the session.

### Audio player (`*neoment-player*`)

Opening an audio attachment with `o` plays it with `mpv` (Windows and systems without `mpv`
use the system program) and shows a one-line state buffer, for example
`▶ voice.ogg  0:42 / 1:15  1.5x  vol 80`. The buffer is read-only and, while
`neoment-player-forward-keys` is non-nil, sends every unmodified key to `mpv`, so its own
bindings and your `input.conf` work: `SPC` pause, `<left>`/`<right>` seek, `[`/`]` speed,
`m` mute, `9`/`0` volume, and so on. `C-` and `M-` chords keep their Emacs meaning, and `q`
stops the player and closes the window. Bindings that need a video window have no effect.
With the option set to nil only `SPC`, `<left>`, `<right>`, `[`, `]`, `=` and `q` are bound.

From a room buffer, `M M` opens `neoment-player-menu` (pause, seek, speed, stop) without
leaving the room. Seek and speed steps are `neoment-player-seek-step` and
`neoment-player-speed-step`.

### Inline images (`neoment-media-image-map`)

In GUI frames, an image (or a video or location thumbnail) shows on its own line below the
message's attachment line (after the quote of a reply; for other messages that is the header
line). The cursor can move onto that line with `C-n` / `C-p`. The line belongs to its
message, so `r`, `e`, `a`, `s` and the other message keys work there, and it is left out of
copied text. Re-renders keep the cursor on the image and keep each image's size while the
buffer lives. With the cursor on the image line, these keys apply (every other key falls
through to the room keys):

| Key | Command |
| --- | --- |
| `z` | `neoment-room-toggle-image-zoom` (20% ↔ 100% of the usable window height; a resized image goes back to 20%; also works on the message's header line and attachment line) |
| `+` / `-` | `neoment-room-image-enlarge` / `neoment-room-image-shrink` (×1.25 / ÷1.25, between 5% and 100% of the usable window height) |
| `o` | `neoment-room-image-open` (full image in `*neoment-image: <file>*` in `image-mode`; video and location thumbnails open as attachments) |

The usable height is the window body minus three lines and the `scroll-margin` at the top and
bottom, so a zoomed image fits in the window with the attachment line above it. When `z`, `+`
or `-` leaves the image partly off screen, the window scrolls so the message header line is at
the top (just below the `scroll-margin`) and the whole image shows; when a reply's quote makes
that too tall, the attachment line is at the top instead (or the cursor's line, if it is above).
The cursor does not move. Lines use the
window's line height, including `line-spacing`.

### Compose buffer (`neoment-compose-mode-map`)

| Key | Command |
| --- | --- |
| `C-c C-c` | `neoment-compose-send-and-close` |
| `C-c C-k` | `neoment-compose-cancel` |

Type `@` and a part of a room member's user id or display name, then use `completion-at-point`
(`C-M-i`) to mention them; with point inside a mention, the whole mention is completed. The `@`
must start the line or follow whitespace or one of `( [ { " '`, as in `ask (@jane`, so `foo@bar` and
email addresses are not completed.
Candidates are every member except you whose id or display name in the room contains the typed
text, ignoring case, shown as `@jane:s Jane Smith` (the name is dimmed and left out when unknown).
A single match is completed; with several, the typed text is kept (or extended to the common
start of their ids when they all start with it) and the list narrows as you type. Choosing a
candidate replaces the typed text with the user id (`@jane:s`). The completion function is
`neoment-compose-mention-capf`; its completion category is named neoment-user and uses the
neoment-mention style by default, which matches anywhere in the candidate but never inserts a
common part of several names. Because neoment adds this default to `completion-category-defaults`,
it applies even when `completion-styles` is set to orderless; to use orderless here, add an entry
for neoment-user to `completion-category-overrides`, as in
`(add-to-list 'completion-category-overrides '(neoment-user (styles orderless)))`. Orderless
works there, but `substring`, `flex` and `partial-completion` can insert the common part of the
names (`@j` becomes `@j Smith`).

Type `:` and at least two characters of an emoji name, starting with a letter or digit (at the
start of a line or after a space, as in `lol :joy`), then use `completion-at-point` to insert an
emoji. Candidates are the emoji whose name contains the typed text, shown as
`:face_with_tears_of_joy:` with the emoji beside them (UIs that only show annotations show the
bare name and the emoji); choosing one replaces the typed `:joy` with the emoji itself (😂), not
the shortcode. Names are the CLDR names used by `C-x 8 e`, the same as in the reaction picker
(`a`). A single match is inserted (`hi :exhal` becomes 😮‍💨); with several, the typed text is kept
(or extended to the common prefix of the names when they all start with it, so `:smiling_face_w`
becomes `:smiling_face_with_`); `lol :tears_of` stays and offers 😂 and 😹. When no emoji
matches, other completion functions, such as spell checking, run instead. The completion function is `neoment-compose-emoji-capf`; its
completion category is named neoment-emoji and uses the neoment-mention style by default, like
mentions, which matches anywhere in the name but never inserts a common part of several names.
`completion-category-overrides` can give it another completion style, as in
`(add-to-list 'completion-category-overrides '(neoment-emoji (styles orderless)))`. Orderless
works there, but `substring`, `flex` and `partial-completion` can insert the common part of the
names (`:tears_of` becomes `:_with_tears_of_joy`).

`C-c C-c` closes the compose buffer of a new message, reply, thread message or attachment, and shows
the message at the end of the timeline at once, dimmed and followed by `(sending...)` until the
server confirms it. A thread message is shown in the thread buffer, or in the room buffer followed by
`(in thread)` while the thread has none. Forwarded messages are shown in the target room in the same
way. Until the message comes back from the server, commands that act on a message, such as replying
or reacting, only say that it is not in the room yet; copying its text works.

If the send fails, or gets no answer within 60 seconds, the message stays in the timeline with the
reason below it, also after you close and open the room again. With point on it, `y` sends it again
and `k` discards it and puts its text, as written, in the kill ring, so you can change it in a new
compose buffer. Sending it again does not duplicate a message the server had already received.

If the session ends, or you leave or are removed from the room, the texts of the messages that the
server had not confirmed are added to the buffer `*neoment-unsent*`, which is then shown. A message
that was being sent may have been received. `neoment-quit` discards unsent messages.

An edit is not shown in the timeline until the server sends it back. `C-c C-c` returns to the room at
once, but the compose buffer stays open, read-only and with `Sending...` in its mode line, until the
server confirms the edit, and then closes by itself. If the send fails, the error is shown and the
buffer can be edited again: press `C-c C-c` in it to try again. While the edit is being sent,
`C-c C-c` only says so, and closing the buffer (`C-c C-k`) discards its text but does not stop the
send; if that send fails, only the error is shown. If the session ends during a send, the buffer can
be edited again.

`C-c C-c` keeps the buffer open when you are no longer in its room or may no longer post there.

While you write, the other members of the room see that you are typing. The notice ends when you
make no change for 10 seconds, clear the text, send the message, or close the buffer by cancelling
or killing it; only the compose buffer you changed last has one. Opening an edit does not send a
notice until you change its text, and nothing is sent for a room you have not joined or cannot
post in. When you quit Neoment or log out, the server ends the notice within 30 seconds. Set
`neoment-send-typing-notifications` to `nil` to send no typing notices.

### Spaces (`neoment-space-mode-map`) and room information (`neoment-room-info-mode-map`)

The space buffer loads every page of the space hierarchy before showing the tree, so large spaces
are listed in full; until then it keeps what it was showing.

In a graphical frame, the space buffer shows the space's avatar on its own line under the space
name, at most 16 columns wide and 8 lines tall. Only `mxc://` avatars are downloaded. When the
space has no such avatar, the frame is a terminal, or the download fails, no avatar line is shown.
The avatar is also not shown when the hierarchy arrives while the buffer is not displayed in a
window (`g` brings it back); `z` zooms it to the window size and back, and the zoom survives `g`.

In the space buffer, `a` adds one of your joined rooms, spaces or direct messages to the space, `d`
removes the room on the current line from the space it is listed under (after asking), and `s`
toggles whether that room is suggested there; suggested rooms show a `Suggested` bubble. `c r`
creates a new room in the space of the buffer, whatever line point is on: it asks the same questions
as `neoment-create-room`, with a third choice of who can join, the members of the space. Adding,
creating, removing and toggling suggested need the permission to manage the rooms of that space;
creating a room also needs membership of the space (a space you just created counts).

`neoment-create-space` (`C` or `c s` in the room list) creates a space: it asks for a name, an optional
topic and whether the space is invite only or public. A public space also needs an address such as
`my-space` (it becomes `#my-space:<your server>`) and is listed in your server's room directory.
In the space buffer, `C` (or `c s`) creates a subspace the same way and adds it to the space of the buffer;
for a subspace the visibility also offers "space members", listed first, which lets members of
the parent space join without an invite (a restricted join rule). Creating a subspace needs membership of that space (a space you just created counts) and the permission to
manage its rooms. The new space opens once it is created.

Rooms you have not joined that anyone can read (world readable) show a `Preview` bubble, and `p`
previews the room on the current line without joining it (see [Room
preview](#room-preview-neoment-preview-mode-map)); on a joined room `p` opens it and on a space it
opens that space's buffer. On a room that cannot be previewed, `p` offers to join or knock.

The `Room version:` line of a joined room, right after `Room Type:`, shows the room version
(`Unknown` until it is fetched), followed by `(unstable)` when your server lists that version as
unstable, and by the `[^] upgrade` hint when you may upgrade the room (you may send
`m.room.tombstone` and the room is not upgraded yet). Opening the buffer fetches an unknown room
version, and reads the server's room versions once per session. `^` upgrades the room from any
line, as `M ^` does in a room buffer; without the hint it says why it cannot.

In the room information buffer the expanded member list shows each member's role (`Creator`,
`Admin`, `Mod` or `Level N`) and is followed by the `Invited` and `Banned` users. On a member
line, `k` kicks that member (or revokes the invitation, on an invited line), `b` bans them, `u`
unbans them (on a banned line), `P` sets their power level, and `RET` offers the actions that apply
to them with completion, including opening a direct message, `Ignore` or `Unignore` (see
[Ignoring users](#ignoring-users)), reporting them to your homeserver admins (neither on your own
line) and copying the user id. `h` ignores the member on the line, after a confirmation, or
unignores them when they are ignored; ignored members are marked `(ignored)`. Off a member
line, `k`, `b` and `P` ask for the member, `u` for a banned user and `h` for a user to ignore. `I` invites a user, `E` renames
the room and `T` changes its topic. `O` sets the room avatar from an image file, `C` from the
clipboard image, and `D` removes it. `J` changes who can join the room (shown on the `Access:`
line): public, invite only, ask to join, or members of chosen spaces, as the room version allows;
a room made public is offered for the room directory. The `History:` line shows who can read the
room's messages, and `H` changes it, choosing one of the four settings with completion; the change
only applies to messages sent from then on. The `Guests:` line shows whether guest accounts may
join, and `G` switches it between `Allowed` and `Forbidden` with completion; guests only get in
without an invite while the room is public. The `Encryption:` line shows whether the room is
encrypted (see [Encrypted rooms](#encrypted-rooms)). The `Permissions` section of a joined room lists the
power level each action needs (sending messages, inviting, kicking, banning, removing others'
messages, notifying everyone with `@room`, changing the name, topic, avatar, other settings or the
permissions themselves), shown as `Admin (100)`, `Moderator (50)`, `Default (N)` or `Custom (N)`;
it starts with a `Your level:` line showing your own level in the room in the same format
(`Creator` for a room creator).
`RET` on a permission line changes it, `S` changes a permission from any line (asking which one
off a permission line), choosing the new level with completion, the current one as default; `!`
toggles read-only, letting only moderators (level 50) send messages, or everyone again. The
`My name here:` line of a joined room shows your display name in the room, followed by `(profile:
<name>)` when it differs from your global profile name; `n` changes your name in the room and `M`
your avatar there (`C-u M` resets it to your profile avatar), see
[Profile](#profile-neoment-profile-mode-map). The buffer re-renders after each sync that changed
the room.

The `Links` section of a joined room shows the room's addresses: the `Main address:`, the
`Alternative addresses:` (both published in the room's `m.room.canonical_alias`), the `Local
addresses:` that point to the room on your server, and whether the room is listed in your server's
room directory (`Room directory:`). Opening the buffer fetches the local addresses and the directory
status. `A` adds a local address (it asks for the part after `#`; the address is created on your
server) and then offers to publish it (as the main address when the room has none, else as an
alternative), `m` chooses the main address and `p` the alternatives with
completion (any address can be typed), and `V` publishes the room in the room directory or removes
it from there. On an address line, `RET` offers the actions for that address (make it the main
address, publish it as an alternative or unpublish it, remove it, copy it) and `D` removes it when
it is a local address, or else unpublishes it, after asking in both cases; off an address line `D` still removes the avatar.
The published addresses are fetched again before every change, so a stale value is never sent back.

| Key | Space buffer | Room information |
| --- | --- | --- |
| `RET` | `neoment-space-enter` | `neoment-room-info-member-actions` (on a member line: choose an action for that member; on an address line: `neoment-room-info-address-actions`; on a permission line: `neoment-room-info-set-required-level`) |
| `p` | `neoment-space-preview` | `neoment-room-info-set-alt-addresses` |
| `A` | | `neoment-room-info-add-address` |
| `m` | | `neoment-room-info-set-main-address` |
| `V` | | `neoment-room-info-toggle-directory` |
| `TAB` | | `neoment-room-info-toggle-members` |
| `a` | `neoment-space-add-room` | `neoment-room-info-toggle-favorite` |
| `c r` | `neoment-space-create-room` | |
| `d` | `neoment-space-remove-room` | `neoment-room-info-toggle-direct` |
| `s` | `neoment-space-toggle-suggested` | |
| `C` / `c s` | `neoment-space-create-subspace` | |
| `l` | | `neoment-room-info-toggle-low-priority` |
| `k` / `b` / `u` | | `neoment-room-info-kick` / `neoment-room-info-ban` / `neoment-room-info-unban` |
| `P` | | `neoment-room-info-set-power-level` |
| `h` | | `neoment-room-info-toggle-ignore` (ignore the member on the line, or unignore them when ignored; off a member line, read a user to ignore) |
| `I` | | `neoment-room-info-invite` |
| `E` / `T` | | `neoment-room-info-set-name` / `neoment-room-info-set-topic` |
| `J` | | `neoment-room-info-set-join-rule` |
| `H` | | `neoment-room-info-set-history-visibility` (who can read messages sent from now on) |
| `G` | | `neoment-room-info-toggle-guest-access` (whether guests can join) |
| `S` | | `neoment-room-info-set-required-level` (the permission on the current line, or one read with completion) |
| `!` | | `neoment-room-info-toggle-read-only` (whether only moderators can send messages) |
| `^` | | `neoment-room-info-upgrade` (upgrade the room to another room version) |
| `n` | | `neoment-set-room-display-name` (your name in this room) |
| `M` | | `neoment-set-room-avatar` (your avatar in this room; `C-u M` resets it to your profile avatar) |
| `o` / `z` | `neoment-space-open-avatar` / `neoment-space-toggle-avatar-zoom` | `neoment-room-info-open-avatar` / `neoment-room-info-toggle-avatar-zoom` |
| `O` / `C` / `D` | | `neoment-room-info-set-avatar` (from an image file) / `neoment-room-info-set-avatar-from-clipboard` / `neoment-room-info-remove-avatar` (on an address line, `D` removes or unpublishes that address) |
| `q` | `neoment-space-quit` | `neoment-room-info-quit` |
| `g` | `revert-buffer` | `revert-buffer` |

### Room directory (`neoment-room-directory-mode-map`)

`neoment-room-directory` (also `/` in the room list, `room_directory` in `neoment-command` and
"Room directory" in `neoment-menu`) lists the public rooms of your homeserver, most popular
first, next to the room list. Each line shows the room's alias and name, the markers `[joined]`,
`[invited]`, `[space]`, `[knock]` and `[preview]`, the member count (`1.2k`, `1.1M`) and the first
line of its topic. Every command acts on the room on the current line.

Rooms come 30 at a time. When there are more, the last line is `Load more…`: `RET` on it, or `+`
anywhere, adds the next page at the end; nothing is loaded by itself. `s` searches (an empty term
returns to the popular rooms) and `g` runs the current search again from the first page. The
header line shows the server and the search.

`RET` on a room opens it when you are a member (a space opens in the space buffer), answers the
invite of an `[invited]` room, offers to knock on a `[knock]` room (a `knock_restricted` room
offers the join first and the knock when the join is forbidden), and otherwise asks whether to
join, then opens the room.

`p` previews the room on the current line without joining it (see [Room
preview](#room-preview-neoment-preview-mode-map)). `[preview]` marks the rooms anyone can read
(world readable) that you have not joined. A server can only preview rooms it participates in,
so a `[preview]` room from another server's directory may still answer that it can't be
previewed. On a joined room `p` opens it, on a `[space]` it opens that space's buffer, and on a
room that is not world readable it offers to join or knock.

`S` shows the directory of another server, such as `matrix.org` or `gitter.im`. It offers your
server, then `neoment-room-directory-servers`, then the servers added during this Emacs session,
and accepts any other server name (`host` or `host:port`, without a scheme or a path); an
empty answer picks the first offered server other than the current one. Each
server has its own buffer, `*neoment: room directory <server>*`, with its own search and pages;
picking a server whose buffer exists shows it as it is. After the first successful load from a
server you typed, neoment asks once whether to save it to `neoment-room-directory-servers`.
Joining or knocking from another server's directory goes through that server. Many servers do
not share their directory with other servers; their buffer then shows `<server> does not share
its room directory with other servers`, and `g` tries again.

| Key | Command |
| --- | --- |
| `RET` | `neoment-room-directory-enter` (open, join, answer the invite or knock; load more on `Load more…`) |
| `i` | `neoment-room-directory-details` (name, alias, id, members, join rule, access, type and topic; `q` closes it) |
| `p` | `neoment-room-directory-preview` (preview without joining) |
| `s` | `neoment-room-directory-search` |
| `+` | `neoment-room-directory-load-more` |
| `g` | `neoment-room-directory-reload` |
| `S` | `neoment-room-directory-select-server` |
| `/` | `neoment-room-directory` |
| `f` / `F` | `neoment-pick-room` / `neoment-pick-open-room` |
| `l` | `neoment-toggle-rooms-list` |
| `q` | `quit-window` |
| `?` | `describe-mode` |

### Left rooms (`neoment-left-rooms-mode-map`)

`neoment-left-rooms` (also `left_rooms` in `neoment-command` and "Left rooms" in `neoment-menu`)
lists, next to the room list, the rooms you left, were kicked from or were banned from and have
not forgotten, whether you left them from neoment or from another client. Left rooms stay out of
the room list and the room pickers; this buffer is the only place they show. Each line shows the
room's name (else its alias, else its id), the date you left, and what happened: `left`,
`kicked by <who>`, `banned by <who>`, `unbanned by <who>`, `invite rejected`, `invite withdrawn
by <who>`, `knock withdrawn` or `knock declined by <who>`, followed by `: <reason>` when one was
given. The most recent come first; the header line shows how many rooms are listed.

The list is loaded from the server when the buffer is created and when you press `g`; it is not
updated by itself, and running `neoment-left-rooms` again shows the buffer as it is. Logging out
or logging in as another account closes the buffer. Every command acts on the room on the
current line.

`f` asks whether to forget the room for good (type `yes` in full). Forgetting removes the room
from your account's history on the server: it is no longer listed here or by your other clients,
and its history can no longer be read unless you join it again. This cannot be undone. The line
goes away once the server forgot the room; if it refuses (for example because you joined the room
again from another client), the error is shown and the line stays.

`j` joins the room again, without asking, and opens it; a room that requires knocking asks for an
optional reason and knocks instead. If the server refuses the join (for example because you are
banned), the error is shown and the line stays.

| Key | Command |
| --- | --- |
| `f` | `neoment-left-rooms-forget` (forget the room for good, after a yes or no question) |
| `j` | `neoment-left-rooms-join` (join the room again and open it, or knock) |
| `n` / `p` | `next-line` / `previous-line` |
| `g` | `neoment-left-rooms-reload` |
| `q` | `quit-window` |
| `?` | `describe-mode` |

### Message search (`neoment-search-mode-map`)

`neoment-search` (also `/` in room and thread buffers, `search` in `neoment-command` and "Search
messages" in `neoment-menu`) asks for a term and searches your messages with the homeserver, which
covers the whole history you may read without loading it. In a room or thread buffer it searches
that room; with `C-u`, or anywhere else, all joined rooms. The results open next to the room list,
in `*neoment: search <room name>*` or `*neoment: search all rooms*`: each scope has its own buffer,
reused by its next search.

Each result shows its time, its room (when all rooms are searched, or when it comes from the old
room of an upgrade), its sender and its text, with the matches highlighted. The messages just
before (`↑`) and after (`↓`) it are under it; every key works on them as on the result. The header
line shows the term, the scope, the order and about how many results there are.

Results come `neoment-search-page-size` at a time (20 by default). When there are more, the last
line is `Load more…`: `RET` on it, or `+` anywhere, adds the next page at the end; nothing is
loaded by itself. `o` switches between newest first and most relevant first; a new search starts in
the order of `neoment-search-order`. Some servers give only one page of the most relevant results;
raise `neoment-search-page-size` to see more of them.

`RET` on a result opens its room with the cursor on the message (`C-u C-SPC` goes back), in its
thread buffer for a thread reply. When the message (or, for a thread reply, its thread's first
message) is older than the loaded messages, Neoment asks once and then loads history until it
reaches it, as for a pinned message. While the first messages of the room are still loading, another
jump into it only says `Already loading`.

Servers can't search encrypted messages, so those are never found. An edited message is found by
its original text: one that only matches after its edit is not listed. Some servers have no
message search; the buffer then says so.

| Key | Command |
| --- | --- |
| `RET` | `neoment-search-goto` (go to the message; load more on `Load more…`) |
| `n` / `p` | `neoment-search-next` / `neoment-search-previous` |
| `s` | `neoment-search-change-term` (search another term in the same scope and order) |
| `a` | `neoment-search-toggle-scope` (search all rooms, or again the room the search was started from) |
| `o` | `neoment-search-toggle-order` |
| `+` | `neoment-search-load-more` |
| `g` | `neoment-search-reload` (run the search again) |
| `V` | `neoment-search-show-event` (JSON of the result's event) |
| `f` / `F` | `neoment-pick-room` / `neoment-pick-open-room` |
| `l` | `neoment-toggle-rooms-list` |
| `q` | `quit-window` |
| `?` | `describe-mode` |

### Room preview (`neoment-preview-mode-map`)

`neoment-preview-room` (also `p` in the room directory and in the space buffer, `preview_room` in
`neoment-command` and "Preview a room" in `neoment-menu`) shows the newest 20 messages of a room
you have not joined in a `*neoment-preview: <name>*` buffer next to the room list, rendered as in
a room buffer. The header line starts with `Preview — not joined`. Nothing is sent to the room
from a preview (no messages, reactions, read receipts or read markers), and the room is not
added to your rooms, the room list or the room cache; closing the preview forgets it. The
preview does not update by itself: `g` reloads it.

Only world-readable rooms can be previewed, and your server can only preview rooms it
participates in. When a world-readable room is refused because your server isn't in it,
neoment says `Your homeserver isn't in this room yet, so it can't be previewed; join it to
read messages`; otherwise it says `This room can't be previewed; join it to read messages`.
Either way it offers to join (or knock). A room you are a member of opens as usual, and a space
opens in the space buffer.

| Key | Command |
| --- | --- |
| `n` / `p` | `neoment-room-next-message` / `neoment-room-previous-message` |
| `P` | `neoment-preview-load-previous` (older messages) |
| `R` | `neoment-room-goto-replied` |
| `TAB` | `neoment-room-toggle-reply-quote` |
| `o` / `O` | `neoment-room-open-attachment` / `neoment-room-open-attachment-with` |
| `s` | `neoment-room-save-attachment` |
| `z` | `neoment-room-toggle-image-zoom` |
| `V` | `neoment-room-show-event` |
| `j` | `neoment-preview-join` (join or knock, then open the room in place of the preview) |
| `g` | `revert-buffer` (reload) |
| `q` | `neoment-preview-quit` (close the preview) |
| `f` / `F` | `neoment-pick-room` / `neoment-pick-open-room` |
| `l` | `neoment-toggle-rooms-list` |
| `?` | `describe-mode` |

### Profile (`neoment-profile-mode-map`)

`neoment-profile` (also `P` in the room list, `profile` in `neoment-command` and "Profile" in the
Settings column of `neoment-menu`) shows your user id, display name and avatar in a
`*neoment-profile*` buffer (next to the room list when run from it), fetched from the server
each time it opens. A change is reported in
the echo area; a refused one shows the server's error and keeps the old values. After a
display name change, the room list header and the rooms where you used your global name show
the new name at once; room-specific nicknames are kept. The commands `neoment-profile-set-display-name`,
`neoment-profile-set-avatar` and `neoment-profile-remove-avatar` work without the buffer.

You can also go by a different name and avatar in one room (like Element's `/myroomnick` and
`/myroomavatar`). In a room buffer or room information buffer, wherever point is,
`neoment-set-room-display-name` sets your name in that room (the prompt starts with your current
name there; an empty name resets it to your profile name, after confirmation),
`neoment-set-room-avatar` sets your avatar there from an image file (with `C-u`, it resets it to
your profile avatar) and `neoment-reset-room-avatar` resets the avatar. They are also `n` and `M`
in the room information buffer and `M @` in a room buffer. Your current member event is fetched
first and sent back with only the name or avatar changed. The room shows a new name at once; a
refused change shows the server's error. Note that changing your global display name or avatar
later makes the server replace the room name or avatar in every room.

| Key | Command |
| --- | --- |
| `n` | `neoment-profile-set-display-name` (the prompt starts with the current name) |
| `a` | `neoment-profile-set-avatar` (completion offers image files only) |
| `A` | `neoment-profile-remove-avatar` |
| `o` / `z` | `neoment-profile-open-avatar` / `neoment-profile-toggle-avatar-zoom` |
| `g` | `revert-buffer` (fetch again) |
| `q` | `neoment-profile-quit` |
| `?` | `describe-mode` |

### Sessions (`neoment-devices-mode-map`)

`neoment-devices` (also `devices` in `neoment-command` and "Sessions" (`D`) in the Session
column of `neoment-menu`, next to "Log out") lists every session (device) logged in to your
account in a `*neoment: sessions*` buffer next to the room list, reloaded each time it opens. Each line
shows a mark column, the session name, its device id, when it was last seen (local time) and
from which IP. Your current session is first and reads `(this session)`; the others follow,
most recently seen first. Every key acts on the session on the line at point.

Logging out other sessions asks you to prove who you are again. When the server offers more
than one way (for example password or Single Sign-On), you pick one in the minibuffer; the
server's first choice is the default. With a password, it is read with hidden input, sent once
and then cleared; it is never stored. With Single Sign-On, the server's authentication page
opens in the browser (over SSH, or when no browser opens, its URL is shown and copied to the
kill ring) and Emacs asks you to confirm once you are done. With an account that logged in with
OAuth, `d` and `x` open the server's account management page instead, on the session (or the
session list) when the server supports it, where you log the sessions out; press `g`
afterwards. Your current session cannot be logged out from this buffer: use `neoment-logout`.
After logging out or switching accounts the buffer reads `Not logged in`; press `g` once logged
in again.

| Key | Command |
| --- | --- |
| `r` | `neoment-devices-rename` (also works on the current session) |
| `d` | `neoment-devices-delete`: log out the session, after confirmation |
| `m` / `u` | `neoment-devices-mark` / `neoment-devices-unmark`, then move to the next line |
| `x` | `neoment-devices-delete-marked`: log out every marked session in one request, after one confirmation |
| `g` | `neoment-devices-refresh` |
| `n` / `p` | `next-line` / `previous-line` |
| `q` | `quit-window` |
| `?` | `describe-mode` |

### Account (`neoment-account-emails-mode-map`)

"Account" (`A`) in the Session column of `neoment-menu`, next to "Sessions", opens
`neoment-account-menu`: `p` changes the password, `e` lists the email addresses, `o` opens the
account management page (shown only for an account that logged in with OAuth) and `X`
deactivates the account. Each command is also in `neoment-command`.

**Changing the password.** `neoment-account-change-password` first checks that the server
allows it. It reads the new password twice with hidden input (`New password: `, then `Repeat
the new password: `); when they differ, nothing is sent and you run the command again. It then
asks whether to log out your other sessions, and the server asks you to prove who you are as
when logging out sessions (your current password, or Single Sign-On). Your current session
stays logged in. The new password is never stored, logged or added to a history; it is cleared
once the server answered.

**Deactivating the account.** `neoment-account-deactivate` cannot be undone: the account
cannot be reactivated and its user ID cannot be registered again. It asks a `yes-or-no-p`
question, then asks you to type your full user ID, then whether to erase your messages for
future users too, and the server asks you to prove who you are. Sync pauses while the request
is in flight (and resumes if it fails). Once the server accepted it, the saved session, cache
and UI state are deleted locally and you are logged out; no logout request is sent.

**Email addresses.** `neoment-account-emails` lists the email addresses (and phone numbers,
which cannot be changed here) of your account in a `*neoment: emails*` buffer next to the room
list, reloaded each time it opens. Every key acts on the line at point. Adding an address sends
a validation link to it; click it, then answer yes to
`Click the link sent to <address>, then confirm here.  Finished validating the email? ` and the
server asks you to prove who you are. When adding fails (for example because the link was not
clicked yet), you can try again with the same validation; trying again asks for your password
again, because the server checks it first. When the server does not allow changing email
addresses, `a` and `d` say so and send nothing. After logging out or switching accounts the
buffer reads `Not logged in`.

| Key | Command |
| --- | --- |
| `a` | `neoment-account-emails-add`: add an email address |
| `d` | `neoment-account-emails-remove`: remove the email address on the line, after confirmation |
| `o` | `neoment-account-emails-open-page`: open the account page (OAuth accounts only) |
| `g` | `neoment-account-emails-refresh` |
| `n` / `p` | `next-line` / `previous-line` |
| `q` | `quit-window` |
| `?` | `describe-mode` |

**Accounts that log in with OAuth.** Their servers manage the account on their own web page,
so `neoment-account-change-password`, `neoment-account-deactivate` (without the
confirmations) and `a`, `d` and `o` of the emails buffer open the server's account management
page instead, on the matching section when the server supports it; the emails buffer reads
`Email addresses are managed on the account page; press o to open it`. Over SSH, or when no
browser opens, the page's URL is shown instead.

### Evil

No evil bindings are shipped. Configure the states yourself, for example:

```elisp
(with-eval-after-load 'evil
  (dolist (mode '(neoment-rooms-mode neoment-room-mode neoment-space-mode
                  neoment-room-info-mode neoment-room-directory-mode
                  neoment-preview-mode neoment-profile-mode
                  neoment-devices-mode neoment-account-emails-mode
                  neoment-search-mode neoment-left-rooms-mode))
    (evil-set-initial-state mode 'emacs)))
```

## Options

All options are in the `neoment` customization group (`M-x customize-group RET neoment`).

| Option | Default | Description |
| --- | --- | --- |
| `neoment-save-session` | `t` | Save the session and the room cache to disk |
| `neoment-login-method` | `nil` | `nil` (automatic), `oauth_device`, `password` or `sso` |
| `neoment-http-backend` | `auto` | `auto` (`plz` when installed, else `url.el`), `plz` or `url` |
| `neoment-crypto-program` | `"neoment-crypto"` | The [encryption helper](#encryption-helper), a program of `exec-path` or a full file name; the default is the one `neoment-crypto-install` installed, else the one in `exec-path`; `nil` disables it |
| `neoment-notifier` | `neoment-notify-default-notifier` | Function `(msg level)` showing messages |
| `neoment-desktop-notifications-enabled` | `t` | Send desktop notifications |
| `neoment-desktop-notifications-handler` | `neoment-notify-default-desktop-handler` | Function `(title content)` |
| `neoment-room-picker-function` | `neoment-completing-read-picker` | Function `(items callback prompt)` |
| `neoment-open-room-picker-function` | `neoment-completing-read-picker` | Same, for open rooms |
| `neoment-on-open-attachment-function` | `neoment-media-default-open-handler` | Function `(path attachment)` |
| `neoment-open-permalinks-in-emacs` | `t` | Open matrix.to and `matrix:` links to rooms and messages in Neoment with `o`, instead of the browser |
| `neoment-player-seek-step` | `10` | Seconds the player seeks back or forward |
| `neoment-player-speed-step` | `0.25` | Speed change of the player's faster/slower commands |
| `neoment-player-mpv-arguments` | `nil` | Extra `mpv` arguments, e.g. `("--volume=70")` |
| `neoment-player-forward-keys` | `t` | Forward keys typed in the player buffer to `mpv` |
| `neoment-sticker-preview` | `nil` | Show the chosen sticker and ask before sending it with `S` |
| `neoment-reaction-images` | `t` | Show custom emoji reaction images in GUI frames (`nil` shows their shortcodes) |
| `neoment-room-hide-markup` | `t` | Hide markdown markers and link URLs in room buffers (`nil` shows them dimmed) |
| `neoment-reply-quote-max-lines` | `3` | Rows of text shown in a reply quote, counting 80 columns as one row (`nil` shows quotes in full) |
| `neoment-url-previews` | `nil` | Preview the links of the messages near the window in a block under them (the homeserver learns the links) |
| `neoment-url-previews-in-encrypted-rooms` | `nil` | Allow link previews, automatic or with `b`, in encrypted rooms |
| `neoment-url-preview-max-per-message` | `1` | Links of one message previewed automatically |
| `neoment-url-preview-description-lines` | `2` | Description lines of a preview block |
| `neoment-show-read-receipts` | `t` | Show a `Read by` line under the messages other members have read up to |
| `neoment-read-receipt-type` | `public` | Receipt sent when you read a room or thread: `public` (`m.read`) or `private` (`m.read.private`) |
| `neoment-send-typing-notifications` | `t` | Tell the room that you are typing while you write in a compose buffer |
| `neoment-forget-on-leave` | `ask` | Forget the rooms you leave, reject or are removed from: `ask`, `t` (always) or `nil` (never) |
| `neoment-rooms-display-last-message` | `message` | `no`, `message`, `sender_message`, `sender_message_inline` |
| `neoment-rooms-room-title-format` | `room_space` | `space_room`, `room` or `room_space` |
| `neoment-rooms-show-superseded-rooms` | `nil` | List rooms replaced by an upgraded room you joined (`U` in the room list toggles it for the session) |
| `neoment-room-directory-servers` | `("matrix.org")` | Servers offered by `S` in the room directory, after your own |
| `neoment-search-order` | `recent` | Order of a new message search: `recent` (newest first) or `rank` (most relevant first) |
| `neoment-search-page-size` | `20` | Messages requested per page of a message search |
| `neoment-thread-page-size` | `50` | Threads per page of the thread list (`M-t`), and replies per page loaded in a thread buffer |
| `neoment-call-url-format` | `"https://app.element.io/#/room/%s"` | URL `Z` opens a room's call at; each `%s` is replaced by the URL-encoded room id; other text, a literal `%` included, is kept |
| `neoment-icons` | Nerd Font glyphs | Alist of icons, see below |
| `neoment-icon-font-family` | `"Symbols Nerd Font Mono"` | Font for icon glyphs in GUI frames, `nil` to disable |

Desktop notifications follow your Matrix push rules (set them with
`neoment-notification-settings`). They are never sent during the first sync, for your own
messages, or for the room you are looking at while Emacs has focus.

## Icons and fonts

The default icons are [Nerd Font](https://www.nerdfonts.com/) glyphs. In GUI frames Neoment
routes them to the family in `neoment-icon-font-family` (default `Symbols Nerd Font Mono`),
when it is installed, so they render even if your default font is not a Nerd Font. The font
is appended to the default fontset, so fonts you set for those characters keep priority. Set
the option to `nil` to disable this.

Bubble edges use U+E0B6/U+E0B4; in GUI frames where no font has them, Neoment uses `▐`/`▌`
instead. Default icons that still cannot be displayed fall back to their plain counterparts;
icons you set yourself are never replaced. The `call` icon (a phone, `☎` among the plain
icons) marks the rooms with a running group call in the room list, and the `poll` icon (`▥`
among the plain icons) starts the question of a poll. To use plain icons
everywhere:

```elisp
(setq neoment-icons neoment-plain-icons)
```

## Files

- `~/.emacs.d/neoment/data.json`: session credentials (mode 0600)
- `~/.emacs.d/neoment/ui_state.json`: fold state of the room list
- `~/.emacs.d/neoment/oauth_clients.json`: OAuth client ids (kept on logout)
- `~/.emacs.d/neoment/cache/cache.json` and `cache/media/`: room cache and downloads
  (without the text of encrypted messages). `cache/media/` also has the files of encrypted messages
  that were shown, opened or saved, decrypted and with mode 0600. Like other downloads they stay there
  after logout, redaction and quit; you can delete them at any time
- `~/.emacs.d/neoment/crypto/`: encrypted key stores of the [encryption helper](#encryption-helper),
  one directory (mode 0700) per user and session. It is deleted when you log out or deactivate the
  account, and when the server says the session no longer exists. It is kept when you quit, and when
  the server only asks you to log in again. `neoment-save-session` does not affect it: with `nil` the
  keys are still stored, and stay there unless you log out before you quit
- `~/.emacs.d/neoment/bin/`: the [encryption helper](#encryption-helper) that `neoment-crypto-install`
  installed (mode 0700). It is kept on logout; you can delete it at any time

## Troubleshooting

- **Sync errors or stalls without `plz`**: install `plz`, or set `neoment-http-backend` to
  `plz` once it is installed. The `url.el` backend aborts a request after its timeout and
  retries, but curl is more robust on flaky networks.
- **Login method not offered**: unset `neoment-login-method` to let Neoment choose.
- **Session expired**: run `M-x neoment` again to log in.
- **Squares instead of icons**: install `Symbols Nerd Font Mono` (or set
  `neoment-icon-font-family` to an installed Nerd Font), or use
  `(setq neoment-icons neoment-plain-icons)`.
- **`Could not install the encryption helper: ...`**: the rest of the message says why. `HTTP 403` means
  that GitHub got too many requests from your address: try again in an hour. After any failure the
  helper you had stays; [other ways to install it](#other-ways-to-install-it) do not need the command.
- **Encryption is off**: the rest of the message says why, see
  [Encryption helper](#encryption-helper); `M-x neoment-sync-start` tries again. After a crash of the
  helper, the buffer ` *neoment-crypto-stderr*` (its name starts with a space) says where it happened.
- **`Encryption: ... failed: HTTP ...`**: the server refused a request for the encryption keys. Neoment
  tries it again every five minutes and shows this once each time the helper starts.
- **Stale room list**: `M-x neoment-clear-cache`, then restart the sync.
- **No clipboard images on Linux**: install `xclip` (X11) or `wl-clipboard` (Wayland).

## Not supported

Neoment does not support verifying sessions, taking part in voice and video calls (they are only shown, and `Z` opens them in a
browser, see [Calls](#calls)), creating and editing polls (they can be read, voted in and
ended, see [Polls](#polls)), or server-wide moderation (policy lists, server ACLs). Upgrading a room does not add other creators (`additional_creators` of room
version 12) nor invite the old room's members; they follow the tombstone to the new room.

## Development

```sh
make deps     # install plz (for its backend tests) and package-lint into .deps/
make test     # run the ERT suite
make compile  # byte-compile with warnings as errors
make lint     # checkdoc and package-lint
openspec validate --all --strict  # validate specs and active changes (needs the OpenSpec CLI; CI pins 2.4.1)
```

CI runs `make test`, `make compile` and `make lint` on every push to `main` and on every pull
request, on Emacs 29.1, 31.1 and snapshot (lint only on 31.1; snapshot failures do not fail the
run). It also runs `openspec validate --all --strict --no-interactive` with the OpenSpec CLI
pinned to 2.4.1, failing the run on any error or warning in the specs or active changes.

The encryption helper is checked in the `crypto/` directory, with Rust 1.96 or newer:

```sh
cargo fmt --check
cargo clippy --all-targets --locked -- -D warnings
cargo test --locked
cargo build --locked  # `make test` then also tests Neoment against this helper
```

CI runs these with Rust 1.101.0, and the tests of `neoment-crypto.el` against the helper, only when a
change touches `crypto/`, the workflow `crypto.yml` or an elisp file that it lists.

The workflow `crypto-release.yml` builds and tests the helper for the five platforms. On a pull request
that touches `crypto/` or the workflow it stops after the checksums, and the files can be downloaded
from the run. To release the helper:

1. Set the version in `crypto/Cargo.toml` to `0.<protocol>.<n>`, with `<n>` one higher than in the last
   release for that protocol, or 0 for a new one. Run a cargo command without `--locked` to update
   `Cargo.lock`, and correct the version in the test `hello` and, for a new protocol, in this file.
2. Merge that into `main`.
3. Push the tag `crypto-v<version>` on a commit of `main`; elsewhere GitHub may refuse the release:

   ```sh
   git fetch origin
   git tag crypto-v0.6.0 origin/main
   git push origin crypto-v0.6.0
   ```

When a build fails or the tag is not the version, nothing is published. Release at once after a change
of the protocol: until then `neoment-crypto-install` finds no helper for the Neoment in `main`. A recipe
for a package archive must not take versions from the `crypto-v` tags; MELPA's default does not.

;;; neoment-config.el --- User options for Neoment  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Douglas M.

;; This file is not part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; The `neoment' customization group and every user option of the
;; package, plus their validation.

;;; Code:

(require 'seq)

(defgroup neoment nil
  "A Matrix client."
  :group 'comm
  :prefix "neoment-")

(defcustom neoment-save-session t
  "Whether the session and the room cache are saved to disk."
  :type 'boolean)

(defcustom neoment-login-method nil
  "Login method to use.
nil picks one automatically, preferring OAuth device code."
  :type '(choice (const :tag "Automatic" nil)
                 (const :tag "OAuth (device code)" oauth_device)
                 (const :tag "Password" password)
                 (const :tag "Single Sign-On (browser)" sso)))

(defcustom neoment-http-backend 'auto
  "How HTTP requests are sent.
`auto' uses the `plz' package (curl) when it is installed and the
built-in `url.el' otherwise.  `plz' and `url' force one of them."
  :type '(choice (const :tag "plz when installed, else url.el" auto)
                 (const :tag "plz (curl)" plz)
                 (const :tag "url.el" url)))

(defcustom neoment-crypto-program "neoment-crypto"
  "Program that holds the encryption keys.
With the default, it is the one that `neoment-crypto-install' installed,
or else `neoment-crypto' in the variable `exec-path'.  Another name is
looked up there too, unless it is an absolute file name.  When it is nil
or not found, Neoment works without it.  A change applies the next time
the program is started."
  :type '(choice (string :tag "Program")
                 (const :tag "Disabled" nil)))

(defcustom neoment-notifier 'neoment-notify-default-notifier
  "Function that shows a message to the user.
It is called with the message (already prefixed with \"[Neoment] \")
and a level, one of the symbols `info', `warn' or `error'."
  :type 'function)

(defcustom neoment-desktop-notifications-enabled t
  "Whether desktop notifications are sent."
  :type 'boolean)

(defcustom neoment-desktop-notifications-handler
  'neoment-notify-default-desktop-handler
  "Function that shows a desktop notification.
It is called with the title and the content of the notification."
  :type 'function)

(defcustom neoment-room-picker-function 'neoment-completing-read-picker
  "Function used to pick a room.
It is called with ITEMS, a list of (LINE . ROOM-ID) pairs, CALLBACK,
a function called with the chosen ROOM-ID, and PROMPT."
  :type 'function)

(defcustom neoment-open-room-picker-function 'neoment-completing-read-picker
  "Function used to pick one of the rooms open in buffers.
It takes the same arguments as `neoment-room-picker-function'."
  :type 'function)

(defcustom neoment-on-open-attachment-function
  'neoment-media-default-open-handler
  "Function called to open a downloaded attachment.
It is called with the local PATH (or a URL for locations) and the
ATTACHMENT plist, whose `:origin' says where it came from.  When the
attachment is encrypted, PATH is the decrypted file and `:encryption' in
ATTACHMENT holds its key."
  :type 'function)

(defcustom neoment-open-permalinks-in-emacs t
  "Whether room buffers open Matrix permalinks in Neoment.
When non-nil, `neoment-room-open-attachment' on a matrix.to link or
on a `matrix:' URI to a room or to a message opens that room or goes
to that message, offering to join a room the user is not in.  When
nil, they open with `browse-url', like any other web link.
`neoment-open-permalink' opens in Neoment either way."
  :type 'boolean)

(defcustom neoment-player-seek-step 10
  "Seconds the audio player seeks backward or forward."
  :type 'number)

(defcustom neoment-player-speed-step 0.25
  "Amount the audio player changes the speed by."
  :type 'number)

(defcustom neoment-player-mpv-arguments nil
  "Extra arguments appended to the `mpv' command line, e.g. (\"--volume=70\")."
  :type '(repeat string))

(defcustom neoment-player-forward-keys t
  "Whether keys typed in the player buffer are forwarded to `mpv'.
When non-nil every unmodified key is sent to mpv, so its own bindings,
including your input.conf, apply.  `q' always stops the player."
  :type 'boolean)

(defcustom neoment-room-hide-markup t
  "Whether markdown markup is hidden in room and thread buffers.
When non-nil, emphasis markers, code backticks and the brackets and
URL of links are invisible.  When nil they are shown in the
`neoment-markup' face.  Copied text always keeps the markup.  Re-render
the buffer with \\[revert-buffer] after changing it."
  :type 'boolean)

(defcustom neoment-reaction-images t
  "Whether custom emoji reactions show their image in GUI frames.
When nil, or in a terminal frame, they show their shortcode or the
image icon.  A change takes effect on the next render."
  :type 'boolean)

(defcustom neoment-reply-quote-max-lines 3
  "Maximum number of text rows shown in the quote of a reply.
A quoted line counts as one row for every 80 columns, so a very long
line is cut too.  The line naming the sender and lines without visible
text are not counted.  A cut quote ends in `…',
and `neoment-room-toggle-reply-quote' shows all of it.
When nil, quotes are shown in full; a number below 1 counts as 1.  A
change takes effect on the next render."
  :type '(choice (const :tag "No limit" nil) integer))

(defcustom neoment-thread-page-size 50
  "Number of threads or thread replies requested per page.
It is the `limit' of the thread list and of each page of a thread's
replies loaded in a thread buffer."
  :type 'integer
  :group 'neoment)

(defcustom neoment-sticker-preview nil
  "Whether sending a sticker shows it and asks before sending.
When nil, `neoment-room-send-sticker' sends the chosen sticker at once.
When non-nil, it shows the sticker's image (its name in a terminal or
when the image cannot be downloaded) and asks for confirmation."
  :type 'boolean)

(defcustom neoment-show-read-receipts t
  "Whether room and thread buffers show who read each message.
When non-nil, a message is followed by a `Read by' line naming the
other members whose latest read receipt is on it.  Receipts are still
tracked when nil, and `neoment-room-show-read-receipts' works either
way.  A change takes effect on the next render."
  :type 'boolean)

(defcustom neoment-read-receipt-type 'public
  "Which read receipt is sent when you read a room or a thread.
`public' sends `m.read', which other members see; `private' sends
`m.read.private', which only your own clients see.  The room list's
read toggle always sends a private receipt."
  :type '(choice (const :tag "Public (m.read)" public)
                 (const :tag "Private (m.read.private)" private)))

(defcustom neoment-send-typing-notifications t
  "Whether other members see that you are typing.
When non-nil, writing in a compose buffer sends typing notifications to
its room."
  :type 'boolean)

(defcustom neoment-forget-on-leave 'ask
  "Whether rooms you leave or are removed from are forgotten.
Forgetting removes the room from your account's history on the server.
`ask' offers it when you leave a room, reject an invite, or are kicked
or banned; t always forgets the room; nil never does.  With a prefix
argument, `neoment-room-leave' forgets the room whatever the value."
  :type '(choice (const :tag "Ask" ask)
                 (const :tag "Always" t)
                 (const :tag "Never" nil)))

(defcustom neoment-rooms-display-last-message 'message
  "How the room list shows the last message of each room."
  :type '(choice (const :tag "Do not show" no)
                 (const :tag "Message" message)
                 (const :tag "Sender, then message" sender_message)
                 (const :tag "Sender: message" sender_message_inline)))

(defcustom neoment-rooms-room-title-format 'room_space
  "How room names are shown in the room list."
  :type '(choice (const :tag "Space/Room" space_room)
                 (const :tag "Room" room)
                 (const :tag "Room, then space" room_space)))

(defcustom neoment-rooms-show-superseded-rooms nil
  "Non-nil to list rooms superseded by an upgraded room you joined.
A room is superseded when its tombstone names a replacement room that
you are a member of.  When nil, the room list leaves it out, except
under Buffers while it is open."
  :type 'boolean)

(declare-function neoment-room-refresh-all "neoment-room")

(defcustom neoment-url-previews nil
  "Whether room and thread buffers preview the links of messages.
When non-nil, the homeserver is asked for the title and description of
the links of the messages in or near a window, and they are shown in a
short block under the message.  The homeserver then learns which links
you looked at, so this is off by default; the preview command
\<neoment-room-mode-map>\[neoment-room-preview-link] works either way.
Encrypted rooms get no previews, see
`neoment-url-previews-in-encrypted-rooms'.  Setting it with Customize
re-renders the open room buffers."
  :type 'boolean
  :initialize #'custom-initialize-default
  :set (lambda (symbol value)
         (set-default symbol value)
         (when (fboundp 'neoment-room-refresh-all)
           (neoment-room-refresh-all))))

(defcustom neoment-url-previews-in-encrypted-rooms nil
  "Whether links of encrypted rooms may be previewed.
When nil, no preview is requested in a room that is encrypted, or
whose encryption is not known yet: the homeserver would learn links it
cannot otherwise read.  This applies to the preview command and to
`neoment-url-previews'."
  :type 'boolean)

(defcustom neoment-url-preview-max-per-message 1
  "Most links of one message previewed by `neoment-url-previews'.
The first links of the message are used, in order."
  :type 'natnum)

(defcustom neoment-url-preview-description-lines 2
  "Most description lines of a preview block under a message.
A longer description is cut and ends in `…'.  0 shows the title only."
  :type 'natnum)

(defcustom neoment-call-url-format "https://app.element.io/#/room/%s"
  "URL a room's call opens at, see `neoment-room-open-call'.
Each %s is replaced by the URL-encoded room id.  Other text, a
literal % included, is used as is."
  :type 'string)

(defconst neoment-default-icons
  '((invite . "")
    (buffer . "\U000F0BAB")
    (favorite . "")
    (people . "")
    (space . "\U000F0D16")
    (room . "\U000F0BA7")
    (low_priority . "\U000F0604")
    (reply . "↳")
    (right_arrow . "▶")
    (down_arrow . "▼")
    (down_arrow_circle . "")
    (bell . "\U000F0D5B")
    (dot . "•")
    (dot_circle . "")
    (vertical_bar . "│")
    (vertical_bar_thick . "┃")
    (image . "\U000F02E9")
    (file . "\U000F0219")
    (audio . "")
    (location . "\U000F034E")
    (video . "")
    (call . "\U000F03F2")
    (poll . "\U000F0128"))
  "Default icons (Nerd Font glyphs).")

(defcustom neoment-icons neoment-default-icons
  "Icons used by Neoment, as an alist of (KEY . STRING).
Keys missing from this alist use the value in `neoment-default-icons'."
  :type '(alist :key-type symbol :value-type string))

(defconst neoment-plain-icons
  '((invite . "✉") (buffer . "▣") (favorite . "★") (people . "@")
    (space . "◈") (room . "#") (low_priority . "↓") (reply . "↳")
    (right_arrow . "▶") (down_arrow . "▼") (down_arrow_circle . "↓")
    (bell . "!") (dot . "•") (dot_circle . "◉") (vertical_bar . "│")
    (vertical_bar_thick . "┃") (image . "▧")
    (file . "▤") (audio . "♪") (location . "⌖") (video . "▶")
    (call . "☎") (poll . "▥"))
  "Plain single-column Unicode icons, usable without a Nerd Font.
Set `neoment-icons' to this to use them everywhere.")

(defvar neoment-icon--font-applied nil
  "The `neoment-icon-font-family' already routed in the default fontset.")

(defcustom neoment-icon-font-family "Symbols Nerd Font Mono"
  "Font family used for Neoment's private-use icon glyphs in GUI frames.
Neoment appends it to the default fontset for its own icon characters,
so fonts you set for them keep priority.  Nil disables this."
  :type '(choice (const :tag "Disabled" nil) string)
  :set (lambda (symbol value)
         (set-default symbol value)
         (setq neoment-icon--font-applied nil)))

(defvar neoment-icon--displayable (make-hash-table :test 'eql)
  "Cache of `char-displayable-p' results, keyed by character.")

(defun neoment-icon--clear-cache ()
  "Forget the cached icon displayability results."
  (clrhash neoment-icon--displayable))

(defun neoment-icon--char-displayable-p (char)
  "Return non-nil when CHAR can be displayed, caching the answer."
  (let ((hit (gethash char neoment-icon--displayable 'unknown)))
    (if (eq hit 'unknown)
        (puthash char (and (char-displayable-p char) t)
                 neoment-icon--displayable)
      hit)))

(defun neoment-icon (key)
  "Return the icon string for KEY.
In a graphical frame, a default icon that cannot be displayed is replaced
by its plain counterpart; icons you customised are used unchanged."
  (let* ((default (alist-get key neoment-default-icons))
         (value (or (alist-get key neoment-icons) default "")))
    (if (and default
             (equal value default)
             (display-graphic-p)
             (not (seq-every-p #'neoment-icon--char-displayable-p value)))
        (or (alist-get key neoment-plain-icons) value)
      value)))

(declare-function neoment-notify--message "neoment-notify")

(defconst neoment-config--choices
  '((neoment-login-method nil oauth_device password sso)
    (neoment-http-backend auto plz url)
    (neoment-forget-on-leave ask t nil)
    (neoment-rooms-display-last-message no message sender_message
                                        sender_message_inline)
    (neoment-rooms-room-title-format space_room room room_space))
  "Valid values of the options checked by `neoment-config-validate'.")

(defun neoment-config-validate ()
  "Check the user options and warn about invalid values.
Return non-nil when every option is valid."
  (let ((valid t))
    (pcase-dolist (`(,var . ,choices) neoment-config--choices)
      (let ((value (symbol-value var)))
        (unless (memq value choices)
          (setq valid nil)
          (display-warning
           'neoment
           (format "Invalid value for `%s': %S (expected one of %s)"
                   var value
                   (mapconcat (lambda (c) (format "%S" c)) choices ", "))
           :warning))))
    (dolist (var '(neoment-notifier neoment-desktop-notifications-handler
                   neoment-room-picker-function
                   neoment-open-room-picker-function
                   neoment-on-open-attachment-function))
      (unless (let ((f (symbol-value var)))
                (or (functionp f) (and f (symbolp f))))
        (setq valid nil)
        (display-warning 'neoment
                         (format "`%s' is not a function: %S"
                                 var (symbol-value var))
                         :warning)))
    valid))

;;;###autoload
(defun neoment-reload-config ()
  "Validate the user options again."
  (interactive)
  (require 'neoment-notify)
  (neoment-config-validate)
  (neoment-notify--message "Configuration reloaded"))

(provide 'neoment-config)
;;; neoment-config.el ends here

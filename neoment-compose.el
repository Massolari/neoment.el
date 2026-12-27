;;; neoment-compose.el --- The compose buffer  -*- lexical-binding: t; -*-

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

;; A temporary buffer, 10 lines high below the room, where messages are
;; written in markdown.  `C-c C-c' sends and `C-c C-k' cancels.  It
;; also builds the outgoing message events: text, replies, threads,
;; edits and attachments.
;;
;; A new message closes the buffer at once and is shown in the timeline
;; as a local echo, see `neoment-echo'.  An edit has none, so its buffer
;; stays open until the server confirms it.
;;
;; `neoment-encrypt-send-event' sends them encrypted in an encrypted room,
;; where only encrypted attachments can be sent.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-echo)
(require 'neoment-encrypt)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-markdown)
(require 'url-util)
(require 'neoment-emoji)
(require 'neoment-events)

(declare-function neoment-room-show-live "neoment-room" (room-id))

(defvar-local neoment-compose--thread-root-id nil
  "Thread the message goes to, if any.")

(defvar-local neoment-compose--relation nil
  "Plist (:type reply|replace :message MESSAGE), or nil.")

(defvar-local neoment-compose--attachment nil
  "Attachment plist (:filename :url :mimetype :size :type), or nil.
:type, :filename, :mimetype and :size are optional; an unknown or
invalid :mimetype or :size is left out of `info'.  :width, :height,
:duration and :thumbnail, a plist (:mxc-url :width :height :mimetype),
are optional too; see `neoment-compose-message-content'.  An encrypted
file or thumbnail has an :encryption, as in
`neoment-events--media-source'.")

(defvar-local neoment-compose--room-window nil
  "The window of the room the compose buffer belongs to.")

(defvar-local neoment-compose--attempt nil
  "The last send of this buffer's edit, as (CONTENT . TXN-ID).
See the ATTEMPT argument of `neoment-compose-send'.")

(defvar-local neoment-compose--sending nil
  "Non-nil while the edit of this buffer is being sent.")

;;;; Message content

(defun neoment-compose-msgtype (mimetype &optional type)
  "Return the msgtype of an attachment with MIMETYPE and TYPE.
TYPE, one of the symbols `image', `video', `audio' or `file', gives the
matching msgtype.  Any other TYPE, such as nil, `location' or a string,
falls back to MIMETYPE.  A MIMETYPE that is not a string, such as a
malformed value saved before attachment info was validated, gives
\"m.file\"."
  (cond
   ((eq type 'image) "m.image")
   ((eq type 'video) "m.video")
   ((eq type 'audio) "m.audio")
   ((eq type 'file) "m.file")
   ((not (stringp mimetype)) "m.file")
   ((string-prefix-p "image/" mimetype) "m.image")
   ((string-prefix-p "video/" mimetype) "m.video")
   ((string-prefix-p "audio/" mimetype) "m.audio")
   (t "m.file")))

(defun neoment-compose--html-with-mentions (body &optional room-id)
  "Return (HTML . MENTIONS) for the markdown BODY sent to ROOM-ID.
Mentions of users with a known display name in ROOM-ID become links."
  (let ((mentions nil))
    (cons (neoment-markdown-to-html
           body
           (lambda (user)
             (let ((name (and (neoment-has-display-name user room-id)
                              (neoment-display-name user room-id))))
               (if (or (null name) (equal name user))
                   user
                 (cl-pushnew user mentions :test #'equal)
                 (format "<a href=\"https://matrix.to/#/%s\">%s</a>"
                         user (neoment-markdown--escape name))))))
          (nreverse mentions))))

(defun neoment-compose--media-source (url-key file-key mxc encryption)
  "Return the pair that gives the file MXC in a content.
Its key is URL-KEY, or FILE-KEY when the file has an ENCRYPTION, as in
`neoment-events--media-source'."
  (if encryption
      (cons file-key (neoment-crypto-file-object encryption mxc))
    (cons url-key mxc)))

(defun neoment-compose--attachment-info (attachment)
  "Return the `info' object of ATTACHMENT, a plist, or nil when empty.
`mimetype' is present only when :mimetype is a string, and `size' only
when :size is a non-negative integer; an unknown value is left out,
never sent as null.  `w', `h' and `duration' come from :width, :height
and :duration, and are present only when non-nil.  `thumbnail_url', or
`thumbnail_file' when :thumbnail has an :encryption, and
`thumbnail_info' are present only when :thumbnail has an mxc :mxc-url;
`thumbnail_info' holds only the non-nil :width, :height and :mimetype
of the thumbnail, as `w', `h' and `mimetype'."
  (let* ((thumbnail (plist-get attachment :thumbnail))
         (thumbnail-url (plist-get thumbnail :mxc-url))
         (mimetype (plist-get attachment :mimetype))
         (size (plist-get attachment :size))
         (info nil))
    (when (stringp mimetype)
      (setq info (list (cons 'mimetype mimetype))))
    (when (natnump size)
      (setq info (append info (list (cons 'size size)))))
    (dolist (field '((w . :width) (h . :height) (duration . :duration)))
      (let ((value (plist-get attachment (cdr field))))
        (when value
          (setq info (append info (list (cons (car field) value)))))))
    (when (neoment-events-mxc-p thumbnail-url)
      (let ((thumbnail-info nil))
        (dolist (field '((w . :width) (h . :height) (mimetype . :mimetype)))
          (let ((value (plist-get thumbnail (cdr field))))
            (when value
              (setq thumbnail-info (append thumbnail-info
                                           (list (cons (car field) value)))))))
        (setq info (append info (list (neoment-compose--media-source
                                       'thumbnail_url 'thumbnail_file thumbnail-url
                                       (plist-get thumbnail :encryption)))))
        ;; An empty alist is nil, which would be written as `{}'.
        (when thumbnail-info
          (setq info (append info `((thumbnail_info . ,thumbnail-info)))))))
    info))

(cl-defun neoment-compose-message-content (body &key room-id reply-to reply-sender
                                                thread-root-id replace
                                                replaced-mentions kept-mentions
                                                attachment msgtype)
  "Return the `m.room.message' content for the markdown BODY.
ROOM-ID is the room the message is sent to, whose display names the
mention links use.  REPLY-TO is the event id replied to and
REPLY-SENDER the user id of its sender, THREAD-ROOT-ID the thread,
REPLACE the event id being edited, REPLACED-MENTIONS the user ids
mentioned by the version being edited, KEPT-MENTIONS user ids to keep
mentioning although the body does not name them, and ATTACHMENT a
plist.  `m.mentions' lists the body mentions, then REPLY-SENDER, then
the strings in KEPT-MENTIONS, each unless it is already listed or is
the current user.  With REPLACE, that full list,
possibly empty, goes in `m.new_content', which has no `m.relates_to',
and the top-level `m.mentions' always lists the mentions absent from
REPLACED-MENTIONS, possibly none.  REPLACED-MENTIONS is ignored unless
it is a list.  With REPLACE, ATTACHMENT goes in `m.new_content' and the
outer content stays an `m.text' fallback.  ATTACHMENT has :url and
these optional keys: :encryption, with which the content has `file'
instead of `url'; :mimetype, sent only when a string, and :size,
sent only when a non-negative integer; :width, :height, :duration and
:thumbnail, sent in `info' only when present (see
`neoment-compose--attachment-info'); :type, which gives the msgtype as
in `neoment-compose-msgtype'; and :filename, sent only when it is a
non-empty string.  When `info' would be empty, the content has no
`info' key.  A thread message is marked `is_falling_back' only when it
is not a real reply.
With ATTACHMENT and a blank BODY (see `string-blank-p'), the body is
the attachment's `:filename', or \"attachment\" when that is not a
non-blank string, also in an edit's \"* \" fallback; the content then
has no `format' or `formatted_body', and the filename is not scanned
for mentions.
Without ATTACHMENT, a MSGTYPE of \"m.emote\" or \"m.notice\" replaces
\"m.text\" in the content and, with REPLACE, in the outer \"* \"
fallback, so an edit keeps the edited message's msgtype.  Any other
MSGTYPE, and any MSGTYPE with ATTACHMENT, is ignored."
  (let* ((text-msgtype (if (and (not attachment)
                                (member msgtype '("m.emote" "m.notice")))
                           msgtype
                         "m.text"))
         (blank-caption (and attachment (string-blank-p (or body ""))))
         (body (if blank-caption
                   (let ((name (plist-get attachment :filename)))
                     (if (and (stringp name) (not (string-blank-p name)))
                         name
                       "attachment"))
                 body))
         (html (unless blank-caption
                 (neoment-compose--html-with-mentions body room-id)))
         (mentions (cdr html))
         (content (if blank-caption
                      `((msgtype . "m.text")
                        (body . ,body))
                    `((msgtype . ,text-msgtype)
                      (body . ,body)
                      (format . "org.matrix.custom.html")
                      (formatted_body . ,(car html))))))
    (when (and reply-sender
               (not (equal reply-sender (neoment-user-id)))
               (not (member reply-sender mentions)))
      (setq mentions (append mentions (list reply-sender))))
    (dolist (user kept-mentions)
      (when (and (stringp user)
                 (not (equal user (neoment-user-id)))
                 (not (member user mentions)))
        (setq mentions (append mentions (list user)))))
    ;; An edit's `m.new_content' always has `m.mentions', like its top level.
    (when (or mentions replace)
      (setq content (append content `((m.mentions . ((user_ids . ,(vconcat mentions))))))))
    ;; The attachment goes in the edited content, so an edit's outer
    ;; content stays a plain text fallback.
    (when attachment
      ;; Copy first: the pairs above may be shared backquote constants.
      (setq content (copy-alist content))
      (setf (alist-get 'msgtype content)
            (neoment-compose-msgtype (plist-get attachment :mimetype)
                                     (plist-get attachment :type)))
      (let ((filename (plist-get attachment :filename)))
        ;; A nil value would be written as `{}', so leave the key out.
        (when (and (stringp filename) (not (string-empty-p filename)))
          (setq content (append content `((filename . ,filename))))))
      (setq content (append content (list (neoment-compose--media-source
                                           'url 'file (plist-get attachment :url)
                                           (plist-get attachment :encryption)))))
      ;; A nil `info' would be written as `{}', so leave the key out.
      (let ((info (neoment-compose--attachment-info attachment)))
        (when info
          (setq content (append content `((info . ,info)))))))
    (if replace
        ;; Receivers ignore `m.relates_to' in `m.new_content', so an edit
        ;; only has the `m.replace' relation.  The top-level `m.mentions'
        ;; lists only the newly mentioned users, and is always present so
        ;; servers skip the legacy push rules.
        (let ((new (seq-difference mentions (and (listp replaced-mentions)
                                                 replaced-mentions))))
          (setq content `((msgtype . ,text-msgtype)
                          (body . ,(concat "* " body))
                          (m.new_content . ,content)
                          (m.mentions . ((user_ids . ,(vconcat new))))
                          (m.relates_to . ((rel_type . "m.replace") (event_id . ,replace))))))
      (let ((relates (neoment-compose--relates-to thread-root-id reply-to)))
        (when relates
          (setq content (append content `((m.relates_to . ,relates)))))))
    content))

(defun neoment-compose--relates-to (thread-root-id reply-to)
  "Return the `m.relates_to' of a new event, or nil when it has none.
THREAD-ROOT-ID is the thread and REPLY-TO the event id replied to.  A
thread event is marked `is_falling_back' only when it is not a reply."
  (let ((relates nil))
    (when thread-root-id
      (setq relates `((rel_type . "m.thread") (event_id . ,thread-root-id)
                      ,@(unless reply-to '((is_falling_back . t))))))
    (when reply-to
      (setq relates (append relates `((m.in_reply_to . ((event_id . ,reply-to)))))))
    relates))

(cl-defun neoment-compose-sticker-content (sticker &key thread-root-id reply-to
                                                   reply-sender)
  "Return the `m.sticker' content of STICKER.
STICKER is a plist (:url :body :info :shortcode), see
`neoment-image-packs-stickers'.  `body' is its :body when a non-empty
string, else its :shortcode.  `info' is always present: it holds `w'
and `h' only when positive integers, `size' only when a non-negative
integer and `mimetype' only when a string, and is `{}' when none
remain.  THREAD-ROOT-ID and REPLY-TO give the relation, as in
`neoment-compose-message-content'.  `m.mentions' is always present, so
servers do not match the body against mention keywords: it lists
REPLY-SENDER, the sender of REPLY-TO, unless that is the current user,
and is `{}' otherwise."
  (let* ((info (plist-get sticker :info))
         (info (and (consp info) (proper-list-p info) info))
         (valid nil))
    (dolist (field `((w . neoment-events--positive-int)
                     (h . neoment-events--positive-int)
                     (size . neoment-events--natnum)
                     (mimetype . neoment-events--string)))
      (let ((value (funcall (cdr field)
                            (ignore-errors (alist-get (car field) info)))))
        (when value
          (push (cons (car field) value) valid))))
    (let ((content `((body . ,(or (neoment-events--non-empty-string
                                   (plist-get sticker :body))
                                  (plist-get sticker :shortcode)))
                     (url . ,(plist-get sticker :url))
                     ;; nil is written as `{}'.
                     (info . ,(nreverse valid))
                     (m.mentions
                      . ,(and reply-to reply-sender
                              (not (equal reply-sender (neoment-user-id)))
                              `((user_ids . ,(vector reply-sender)))))))
          (relates (neoment-compose--relates-to thread-root-id reply-to)))
      (if relates
          (append content `((m.relates_to . ,relates)))
        content))))

(cl-defun neoment-compose-send-sticker (room-id sticker &key thread-root-id reply-to
                                                reply-sender)
  "Send STICKER to ROOM-ID as an `m.sticker' event.
See `neoment-compose-sticker-content' for STICKER, THREAD-ROOT-ID,
REPLY-TO and REPLY-SENDER.  There is no local echo: the sticker shows
once sync delivers it.  On success the room's fully read marker moves
to it and, unless THREAD-ROOT-ID, the room's read marker hold is
cleared.  Unless THREAD-ROOT-ID, a room buffer showing older messages
shows the latest ones again, where the sticker arrives.  A failure is
shown as an error."
  (let ((content (neoment-compose-sticker-content
                  sticker :thread-root-id thread-root-id :reply-to reply-to
                  :reply-sender reply-sender)))
    (unless thread-root-id
      (when (fboundp 'neoment-room-show-live)
        (neoment-room-show-live room-id)))
    (neoment-notify--message "Sending sticker...")
    (neoment-encrypt-send-event
     room-id "m.sticker" content
     (lambda (result)
       (if (plist-get result :error)
           (neoment-notify--error
            (concat "Sticker not sent: "
                    (neoment-http-error-message (plist-get result :error))))
         (neoment-compose--sent room-id (plist-get result :ok)
                                (not thread-root-id))
         (neoment-notify--message "Sticker sent"))))))

(defun neoment-compose--sent (room-id event-id clear-hold &optional keep-marker)
  "Move the fully read marker of ROOM-ID to its sent message EVENT-ID.
The user's own message then does not show as new.  With CLEAR-HOLD, end
the room's read marker hold too.  With KEEP-MARKER, do not move the
marker."
  (let ((room (neoment-has-room room-id)))
    (when (and room event-id)
      (when clear-hold
        (neoment-room-clear-read-hold room))
      (unless keep-marker
        (neoment-room-set-fully-read room event-id)))))

(defun neoment-compose--echo-result (echo result)
  "Apply the RESULT of sending ECHO.
An ECHO that is no longer listed was received or dropped meanwhile, and
does not change; its failure is not shown.  Nor is that of an earlier
attempt once a later one was confirmed."
  (let ((room-id (neoment-echo-room-id echo))
        (id (plist-get result :ok))
        (err (plist-get result :error))
        (listed (neoment-echo-find (neoment-echo-txn-id echo))))
    (when id
      ;; Only a plain main timeline message ends a marker moved back
      ;; with `m'; a thread reply does not.
      (neoment-compose--sent room-id id
                             (not (neoment-message-thread-root-id
                                   (neoment-echo-message echo)))
                             ;; The marker may be on a message sent later.
                             (not (neoment-echo-confirm echo))))
    (when (and listed (not (and err (neoment-echo-event-id echo))))
      (cond
       (err
        (setf (neoment-echo-state echo) 'failed
              (neoment-echo-error echo) (neoment-http-error-message err))
        (neoment-notify--error (format "Message to %s not sent: %s"
                                       (neoment-echo-room-name echo)
                                       (neoment-echo-error echo))))
       ((and id (neoment-events-known-p (neoment-has-room room-id) id))
        (neoment-echo-remove echo id))
       (t
        (setf (neoment-echo-state echo) 'sent
              (neoment-echo-event-id echo) id)
        (when (and id (neoment-echo-missed echo))
          (neoment-events-fetch-echo echo))))
      (neoment-client-mark-room-changed room-id))))

(defun neoment-compose-send-echo (echo)
  "Send the message of ECHO, for the first time or again.
The transaction id is always that of ECHO, so the server ignores a
message it already has.  In an encrypted room it is sent encrypted."
  (setf (neoment-echo-state echo) 'sending)
  (neoment-client-mark-room-changed (neoment-echo-room-id echo))
  (condition-case err
      (neoment-encrypt-send-event
       (neoment-echo-room-id echo) "m.room.message" (neoment-echo-content echo)
       (lambda (result) (neoment-compose--echo-result echo result))
       (neoment-echo-txn-id echo))
    ((error quit)
     (neoment-compose--echo-result echo (list :error (error-message-string err))))))

(defun neoment-compose--show-error (err)
  "Show the error ERR of a failed edit."
  (neoment-notify--error (concat "Error sending message: "
                                 (neoment-http-error-message err))))

(cl-defun neoment-compose-send (room-id body &key reply-to reply-sender
                                        thread-root-id replace replaced-mentions
                                        kept-mentions attachment msgtype
                                        attempt callback)
  "Send BODY to ROOM-ID, see `neoment-compose-message-content'.
REPLY-TO, REPLY-SENDER, THREAD-ROOT-ID, REPLACE, REPLACED-MENTIONS,
KEPT-MENTIONS, ATTACHMENT and MSGTYPE are passed to it unchanged.
On success the room's fully read marker moves to the new event, so
the user's own message does not show as new, and, unless THREAD-ROOT-ID
or REPLACE is given, the room's read marker hold is cleared.  The marker
does not move to a new message when one sent later is already confirmed.
A new message is shown in the timeline at once as a local echo, which
also shows a failure; a room buffer showing older messages shows the
latest ones again for it, unless THREAD-ROOT-ID is given.  ATTEMPT
and CALLBACK are for edits, which have no echo, and are ignored
without REPLACE.
ATTEMPT, if non-nil, is a cons (CONTENT . TXN-ID) with the previous
attempt to send this edit, or (nil . nil).  Its transaction id is used
again when the content is the same, so the server ignores an edit it
already has; otherwise ATTEMPT is updated.
CALLBACK, if non-nil, receives the result and the sent content, and
reports the errors, which are shown here only without it."
  (let ((content (neoment-compose-message-content
                  body :room-id room-id
                  :reply-to reply-to :reply-sender reply-sender
                  :thread-root-id thread-root-id :replace replace
                  :replaced-mentions replaced-mentions
                  :kept-mentions kept-mentions :attachment attachment
                  :msgtype msgtype)))
    (if (not replace)
        (let* ((txn-id (neoment-api-txn-id))
               (echo (neoment-echo--create
                      :txn-id txn-id :room-id room-id
                      :room-name (neoment-room-display-name room-id)
                      :content content
                      :message (neoment-events-echo-message
                                (neoment-get-room room-id) content txn-id))))
          (neoment-echo-add echo)
          ;; The echo is shown in the live timeline: a room buffer
          ;; showing older messages goes back there.
          (unless thread-root-id
            (when (fboundp 'neoment-room-show-live)
              (neoment-room-show-live room-id)))
          (neoment-compose-send-echo echo))
      (when (and attempt (not (equal content (car attempt))))
        (setcar attempt content)
        (setcdr attempt (neoment-api-txn-id)))
      (neoment-encrypt-send-event
       room-id "m.room.message" content
       (lambda (result)
         (if (plist-get result :error)
             (unless callback
               (neoment-compose--show-error (plist-get result :error)))
           (neoment-compose--sent room-id (plist-get result :ok) nil))
         (when callback (funcall callback result content)))
       (cdr attempt)))))

;;;; Mention completion

(defun neoment-compose--mention-candidates ()
  "Return the mention candidates of the room of the compose buffer.
There is one string per member except the user: the user id without
its `@', then, when the member's display name in the room differs from
the id, a space and the name in the `completions-annotations' face.
Newlines, other control characters and runs of whitespace in the name
become single spaces, so that a candidate fits on one line."
  (let ((room (neoment-has-room neoment--room-id)))
    (when room
      (mapcar (pcase-lambda (`(,id . ,name))
                (let ((bare (string-remove-prefix "@" id))
                      (name (and name (not (equal name id))
                                 (string-trim
                                  (replace-regexp-in-string
                                   "[[:cntrl:][:blank:]]+" " " name)))))
                  (if (or (null name) (string-empty-p name))
                      bare
                    (concat bare " "
                            (propertize name 'face 'completions-annotations)))))
              (neoment-room-other-members room)))))

(defun neoment-compose--mention-id (candidate)
  "Return the user id, with its `@', of the mention CANDIDATE."
  (concat "@" (substring-no-properties
               candidate 0 (string-search " " candidate))))

(defun neoment-compose--mention-table ()
  "Return the completion table of the mentions of the compose buffer.
It holds every candidate of `neoment-compose--mention-candidates' and
matches its STRING as a prefix, like a plain list, so each completion
style filters it in its own way and it narrows when a completion UI
queries it again with another STRING.  Matching the display name
comes from the `neoment-mention' style of the `neoment-user' category."
  (let ((candidates (neoment-compose--mention-candidates)))
    (lambda (string pred action)
      (if (eq action 'metadata)
          '(metadata (category . neoment-user))
        (complete-with-action action candidates string pred)))))

(defun neoment-compose--mention-all-completions (string table pred point)
  "Return the completions of STRING in TABLE, matched anywhere.
PRED and POINT are those of a completion style.  This is the
`all-completions' function of the `neoment-mention' style, used by the
`neoment-user' and `neoment-emoji' categories, the one of the
`substring' style."
  (completion-substring-all-completions string table pred point))

(defun neoment-compose--mention-try-completion (string table pred point)
  "Complete STRING in TABLE without merging common substrings.
PRED and POINT are those of a completion style.  This is the
`try-completion' function of the `neoment-mention' style, used by the
`neoment-user' and `neoment-emoji' categories.  STRING is matched
anywhere in the candidates, as by `substring'.  No match returns nil.
A sole match returns t when it is STRING, and otherwise itself.  With
several matches that all start with STRING, ignoring case when
`completion-ignore-case' is non-nil, it returns what the `basic' style
returns, their common prefix.  Otherwise STRING is kept as typed."
  (let* ((all (neoment-compose--mention-all-completions string table pred point))
         ;; Drop the base size in the last cdr.
         (matches (take (safe-length all) all)))
    (cond
     ((null matches) nil)
     ((null (cdr matches))
      (let ((match (substring-no-properties (car matches))))
        (if (string= match string) t (cons match (length match)))))
     ((seq-every-p (lambda (match) (string-prefix-p string match completion-ignore-case)) matches)
      (completion-basic-try-completion string table pred point))
     (t (cons string point)))))

(add-to-list 'completion-styles-alist
             '(neoment-mention
               neoment-compose--mention-try-completion
               neoment-compose--mention-all-completions
               "Match anywhere in the candidate and never merge substrings.
A sole match is completed.  With several matches the text is kept, or
extended to their common prefix when they all start with it.  Used for
mentions and emoji names."))

;; Match the typed text in the user id and the display name by default.
(add-to-list 'completion-category-defaults '(neoment-user (styles neoment-mention)))

(defun neoment-compose-mention-capf ()
  "Complete the user mention at point, as in `@jane'.
The `@' must be at the start of a line or follow whitespace or one of
the characters ( [ { \" \=', so an `@' inside a word, as in `foo@bar'
or an email address, does not start a completion.
The completed text is the one after the `@', up to the end of the
mention after point.  Candidates are shown as `@id Name', and choosing
one replaces the `@' and the candidate with the user id.

When no member matches, other completion functions run.  When one
does, this one is exclusive: `completion-at-point' skips a
non-exclusive function whose table has no prefix match for the text,
which is the case of a member matched by display name."
  (when (looking-back "\\(?:^\\|[[:space:]([{\"']\\)@\\([^[:space:]@]*\\)"
                     (line-beginning-position))
    (let* ((start (match-beginning 1))
           (end (save-excursion (skip-chars-forward "^[:space:]@") (point)))
           (table (neoment-compose--mention-table))
           (matches (completion-all-completions
                     (buffer-substring-no-properties start end) table nil
                     (- (point) start))))
      (list start end table
            :affixation-function
            (lambda (candidates)
              (mapcar (lambda (candidate) (list candidate "@" "")) candidates))
            :exit-function
            (lambda (candidate status)
              (when (memq status '(finished exact sole))
                ;; The id first: `replace-match' needs the match data of
                ;; `looking-back'.
                (let ((id (neoment-compose--mention-id candidate)))
                  (when (looking-back (concat "@" (regexp-quote candidate))
                                      (line-beginning-position))
                    (replace-match id t t)))))
            :exclusive (if (consp matches) t 'no)))))

;;;; Emoji completion

(defconst neoment-compose--emoji-regexp
  "\\(?:^\\|[[:space:]]\\):\\([a-zA-Z0-9][a-zA-Z0-9_+-]+\\)"
  "Regexp of an emoji name being typed, as in `:joy'.
The `:' starts the line or follows whitespace, and is followed by a
letter or digit and at least one more name character, so emoticons
such as `:-D' do not match.  Group 1 is the name to complete.")

(defvar neoment-compose--emoji-names nil
  "Cache of the emoji names, as (TABLE ALIST NAMES).
TABLE is the list returned by `neoment-emoji-list', ALIST maps each
name of TABLE to its emoji and NAMES is the list of names.")

(defun neoment-compose--emoji-cache ()
  "Return the cache of the emoji names, built for the current table."
  (let ((table (neoment-emoji-list)))
    (unless (eq (car neoment-compose--emoji-names) table)
      (let ((alist (mapcar (pcase-lambda (`(,label . ,emoji))
                             ;; The label is "EMOJI :name:".
                             (cons (substring label (+ 2 (length emoji)) -1) emoji))
                           table)))
        (setq neoment-compose--emoji-names
              (list table alist (mapcar #'car alist)))))
    neoment-compose--emoji-names))

(defun neoment-compose--emoji (name)
  "Return the emoji named NAME in the whole emoji table, or nil."
  (cdr (assoc name (nth 1 (neoment-compose--emoji-cache)))))

(defun neoment-compose--emoji-table (string pred action)
  "Complete the emoji name STRING, as a completion table.
PRED and ACTION are those of a completion table.  The table holds every
emoji name and matches STRING as a prefix, like a plain list, so each
completion style filters it in its own way and it narrows when a
completion UI queries it again with a longer STRING.  Matching a word
inside the name, as `joy' in `face_with_tears_of_joy', comes from the
`neoment-mention' style of the `neoment-emoji' category."
  (if (eq action 'metadata)
      '(metadata (category . neoment-emoji))
    (complete-with-action action (nth 2 (neoment-compose--emoji-cache))
                          string pred)))

;; Match the typed text anywhere in the name by default, without merging
;; the common part of the names.  `setf' replaces an older entry.
(setf (alist-get 'neoment-emoji completion-category-defaults)
      '((styles neoment-mention)))

(defun neoment-compose-emoji-capf ()
  "Complete the emoji name before point, as in `:joy'.
The completed text is the name after the `:'.  Candidates are shown as
`:name:' with the emoji, and choosing one replaces the `:' and the name
with the emoji itself.

When no emoji matches, other completion functions run.  When one does,
this one is exclusive: `completion-at-point' skips a non-exclusive
function whose table has no prefix match for the text, which is the
case of a word inside the name, as `tears_of'."
  (when (looking-back neoment-compose--emoji-regexp (line-beginning-position))
    (let* ((start (match-beginning 1))
           (end (save-excursion (skip-chars-forward "a-zA-Z0-9_+-") (point)))
           (matches (completion-all-completions
                     (buffer-substring-no-properties start end)
                     #'neoment-compose--emoji-table nil (- (point) start))))
      (list start end #'neoment-compose--emoji-table
            :affixation-function
            (lambda (names)
              (mapcar (lambda (name)
                        (list name ":" (concat ": " (neoment-compose--emoji name))))
                      names))
            :annotation-function
            (lambda (name) (concat " " (neoment-compose--emoji name)))
            :exit-function
            (lambda (name status)
              (let ((emoji (neoment-compose--emoji name)))
                (when (and emoji (memq status '(finished exact sole))
                           (looking-back (concat ":" (regexp-quote name) ":?")
                                         (line-beginning-position)))
                  (replace-match emoji t t))))
            :exclusive (if (consp matches) t 'no)))))

;;;; Typing notifications

(defvar neoment-compose--typing nil
  "The active typing notice, a plist (:room-id :buffer :sent), or nil.
:buffer is the compose buffer changed last and :sent the time, as by
`float-time', when the notice was last sent.")

(defvar neoment-compose--typing-timer nil
  "Timer that ends the typing notice after a pause, or nil.")

(defconst neoment-compose--typing-pause 10
  "Seconds without a change after which the typing notice ends.")

(defconst neoment-compose--typing-interval 20
  "Seconds after which a change sends the typing notice again.
It is shorter than the server timeout, see `neoment-api-set-typing'.")

(defun neoment-compose--typing-forget ()
  "Drop the typing notice and its timer without sending anything."
  (when neoment-compose--typing-timer
    (cancel-timer neoment-compose--typing-timer))
  (setq neoment-compose--typing-timer nil
        neoment-compose--typing nil))

;; Quitting contacts no server, and a new client must not end the notice
;; of the old one.
(add-hook 'neoment-http-shutdown-hook #'neoment-compose--typing-forget)
(add-hook 'neoment-client-reset-hook #'neoment-compose--typing-forget)

(defun neoment-compose--typing-stop (&optional buffer)
  "End the active typing notice.
With BUFFER, do it only when the notice belongs to BUFFER."
  (when (and neoment-compose--typing
             (or (null buffer)
                 (eq buffer (plist-get neoment-compose--typing :buffer))))
    (let ((room-id (plist-get neoment-compose--typing :room-id)))
      (neoment-compose--typing-forget)
      (neoment-api-set-typing room-id nil))))

(defun neoment-compose--typing-stop-current ()
  "End the typing notice of the current buffer, if any."
  (neoment-compose--typing-stop (current-buffer)))

(defun neoment-compose--typing-after-change (&rest _)
  "Send, keep or end the typing notice after a change in the current buffer."
  (save-match-data
    (save-current-buffer
      (let ((room (neoment-has-room neoment--room-id)))
        (cond
         ((string-blank-p (buffer-string))
          (neoment-compose--typing-stop-current))
         ((and neoment-send-typing-notifications room
               (neoment-room-can-send-p room "m.room.message"))
          (unless (equal (plist-get neoment-compose--typing :room-id)
                         neoment--room-id)
            (neoment-compose--typing-stop))
          (let* ((now (float-time))
                 (sent (plist-get neoment-compose--typing :sent))
                 (send (or (null sent)
                           (>= (- now sent) neoment-compose--typing-interval))))
            ;; The state goes first: a request that ends the session at
            ;; once clears it.
            (neoment-compose--typing-forget)
            (setq neoment-compose--typing (list :room-id neoment--room-id
                                                :buffer (current-buffer)
                                                :sent (if send now sent))
                  neoment-compose--typing-timer
                  (run-at-time neoment-compose--typing-pause nil
                               #'neoment-compose--typing-stop))
            (when send
              (neoment-api-set-typing neoment--room-id t)))))))))

;;;; Mode

(defconst neoment-compose-font-lock-keywords
  `(("^#\\{1,3\\} .*$" . 'bold)
    ("\\*\\*[^*\n]+\\*\\*" . 'bold)
    ("__[^_\n]+__" . 'bold)
    ("\\(?:^\\|[^*]\\)\\(\\*[^*\n]+\\*\\)" 1 'italic)
    ("`[^`\n]+`" . 'font-lock-constant-face)
    ("^```.*$" . 'font-lock-constant-face)
    ("\\[[^]\n]*\\]([^)\n]*)" . 'link)
    ("^>.*$" . 'font-lock-comment-face)
    (,neoment-markdown-mention-regexp . 'neoment-mention))
  "Markdown highlighting of the compose buffer.")

(defvar-keymap neoment-compose-mode-map
  :doc "Keymap of `neoment-compose-mode'."
  "C-c C-c" #'neoment-compose-send-and-close
  "C-c C-k" #'neoment-compose-cancel)

(define-derived-mode neoment-compose-mode text-mode "Neoment Compose"
  "Major mode for writing a Neoment message.
\\<neoment-compose-mode-map>Send with \\[neoment-compose-send-and-close], \
cancel with \\[neoment-compose-cancel].

\\{neoment-compose-mode-map}"
  (setq-local font-lock-defaults '(neoment-compose-font-lock-keywords)
              window-size-fixed 'height
              ;; Emoji names are completed as in `:JOY'.
              completion-ignore-case t)
  (when (fboundp 'display-line-numbers-mode)
    (display-line-numbers-mode -1))
  (visual-line-mode 1)
  (hl-line-mode 1)
  (add-hook 'completion-at-point-functions #'neoment-compose-mention-capf nil t)
  (add-hook 'completion-at-point-functions #'neoment-compose-emoji-capf nil t))

(defun neoment-compose-buffer-name (room-id &optional thread-root-id relation attachment)
  "Return the compose buffer name for ROOM-ID.
THREAD-ROOT-ID, RELATION and ATTACHMENT are as in `neoment-compose-open'."
  (let* ((room (neoment-room-display-name room-id))
         (name (pcase (plist-get relation :type)
                 ('reply (concat "Replying to "
                                 (neoment-display-name
                                  (neoment-message-sender (plist-get relation :message))
                                  room-id)))
                 ('replace (concat "Editing message on " room))
                 (_ (if thread-root-id
                        (concat "Sending to thread in " room)
                      (concat "Sending to " room))))))
    (concat "*neoment-compose: " name
            (cond
             ((not attachment) "")
             ((let ((filename (plist-get attachment :filename)))
                (and (stringp filename) (not (string-empty-p filename))
                     (concat " with the attachment " filename))))
             (t " with an attachment"))
            "*")))

(defun neoment-compose--unpill-mentions (html)
  "Return HTML with its user mention pills replaced by their user ids.
A pill is a link `<a href=\"https://matrix.to/#/ID\">TEXT</a>' whose ID,
percent-decoded, is a whole user id.  TEXT, a display name, can change
when the user renames or leaves, and is not compared."
  (neoment-markdown--gsub
   "<a href=\"https://matrix\\.to/#/\\([^\"]*\\)\">[^<]*</a>"
   html
   (lambda (groups)
     (let ((id (decode-coding-string (url-unhex-string (nth 1 groups)) 'utf-8)))
       (if (string-match-p (concat "\\`" neoment-markdown-mention-regexp "\\'") id)
           id
         (nth 0 groups))))))

(defun neoment-compose--edit-text (message room-id)
  "Return the text to edit MESSAGE of ROOM-ID with.
It is MESSAGE's plain content when it has no formatted content, or when
that formatted content is the HTML the plain content would be sent with
to ROOM-ID, mention pills compared by user id only, so a mentioned user
renaming or leaving does not count.  Otherwise it is the formatted
content converted to editable markdown, see `neoment-markdown-from-html',
with mention pills turned back into user ids so that sending the edit
mentions them again."
  (let ((content (or (neoment-message-content message) ""))
        (formatted (neoment-message-formatted-content message)))
    (if (or (null formatted)
            (equal (neoment-compose--unpill-mentions formatted)
                   (neoment-compose--unpill-mentions
                    (car (neoment-compose--html-with-mentions content room-id)))))
        content
      (neoment-markdown-unlink-mentions
       (string-replace "\0" "" (neoment-markdown-from-html formatted t))))))

(cl-defun neoment-compose-open (room-id &key thread-root-id relation attachment)
  "Open a compose buffer for ROOM-ID below the selected window.
THREAD-ROOT-ID sends to a thread.  RELATION is a plist (:type reply or
replace, :message MESSAGE).  ATTACHMENT is an attachment plist, see
`neoment-compose--attachment'.  An edit is prefilled with the message's
edit text (see `neoment-compose--edit-text'), empty lines included, with
only the newlines at its start and end removed, unless ATTACHMENT's
:filename equals its plain content: the content is then the file name,
not a caption, and the buffer starts empty."
  (let* ((room-window (selected-window))
         (buffer (generate-new-buffer
                  (neoment-compose-buffer-name room-id thread-root-id relation attachment)))
         (editing (eq (plist-get relation :type) 'replace)))
    (with-current-buffer buffer
      (neoment-compose-mode)
      (setq neoment--room-id room-id
            neoment-compose--thread-root-id thread-root-id
            neoment-compose--relation relation
            neoment-compose--attachment attachment
            neoment-compose--room-window room-window
            neoment-compose--attempt (cons nil nil))
      (when editing
        (let* ((message (plist-get relation :message))
               (content (neoment-message-content message)))
          (unless (and attachment
                       (stringp content)
                       (equal (plist-get attachment :filename) content))
            (insert (string-trim (neoment-compose--edit-text message room-id)
                                 "\n+" "\n+")))))
      ;; After the prefill, which is not typing.
      (add-hook 'after-change-functions #'neoment-compose--typing-after-change nil t)
      (add-hook 'kill-buffer-hook #'neoment-compose--typing-stop-current nil t))
    (let ((window (display-buffer buffer '((display-buffer-below-selected)
                                           (window-height . 10)))))
      (when window
        (select-window window)
        (goto-char (point-max))))
    buffer))

(defun neoment-compose--close ()
  "Close the current compose buffer.
Return to its room only when its window is the selected one."
  (let* ((buffer (current-buffer))
         (room-window neoment-compose--room-window)
         (window (get-buffer-window buffer t))
         (selected (eq window (selected-window))))
    ;; Killing the buffer of a dedicated window can delete its frame.
    (neoment-compose--set-sending nil)
    (when (and window (eq (window-deletable-p window) t))
      (delete-window window))
    (kill-buffer buffer)
    (when (and selected (window-live-p room-window))
      (select-window room-window))))

(defun neoment-compose--update-dedicated ()
  "Make the windows of the current buffer dedicated only while it is sent."
  (dolist (window (get-buffer-window-list nil nil t))
    (set-window-dedicated-p window neoment-compose--sending)))

(defun neoment-compose--set-sending (sending)
  "Mark the current buffer as being sent, or as editable if SENDING is nil."
  (setq neoment-compose--sending sending
        buffer-read-only sending
        mode-line-process (and sending " Sending..."))
  ;; Leaving the minibuffer restores the windows, but not a dedicated one
  ;; whose buffer was killed meanwhile.  After a failed send the window
  ;; comes back dedicated: the hook corrects it.
  (neoment-compose--update-dedicated)
  (add-hook 'window-configuration-change-hook
            #'neoment-compose--update-dedicated nil t)
  (force-mode-line-update))

(defun neoment-compose--clear-sending ()
  "Make the compose buffers being sent editable again."
  (dolist (buffer (buffer-list))
    (when (buffer-local-value 'neoment-compose--sending buffer)
      (with-current-buffer buffer
        (neoment-compose--set-sending nil)))))

;; The callbacks of the old client's requests never run.
(add-hook 'neoment-client-reset-hook #'neoment-compose--clear-sending)

(defun neoment-compose--send-failed (buffer err)
  "Make the compose BUFFER, if live, editable again and show the error ERR."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (neoment-compose--set-sending nil)))
  (neoment-compose--show-error err))

(defun neoment-compose-cancel ()
  "Discard the text and close the compose buffer.
An edit that is already being sent is still sent."
  (interactive)
  (neoment-compose--close))

(defun neoment-compose--unnamed-mentions (message &optional room-id)
  "Return the mentions of MESSAGE of ROOM-ID that its edit text does not name.
They are the user ids in its stored mentions, when those are a list,
that `neoment-markdown-to-html' does not find as mentions in the text
an edit of MESSAGE is prefilled with, `neoment-compose--edit-text': ids
inside code or markdown links do not count."
  (let ((mentions (neoment-message-mentions message)))
    (when (listp mentions)
      (let ((named nil))
        (neoment-markdown-to-html (neoment-compose--edit-text message room-id)
                                  (lambda (user) (push user named) user))
        (seq-remove (lambda (user) (member user named)) mentions)))))

(defun neoment-compose-send-and-close ()
  "Send the message and close the compose buffer.
The buffer of a new message closes at once: the timeline shows the
message, also when the send fails.  The buffer of an edit closes once it
is sent.  Until then it is read-only and the room window is selected; if
the send fails, it can be edited and sent again.  Nothing happens when
the message is empty and there is no attachment."
  (interactive)
  (let ((body (string-join (split-string (buffer-string) "\n") "\n"))
        (attachment neoment-compose--attachment))
    (cond
     (neoment-compose--sending
      (neoment-notify--message "This message is already being sent"))
     ((and (null attachment) (string-blank-p body)))
     ((not (neoment-has-room neoment--room-id))
      (neoment-notify--error "You are not in this room"))
     ;; Permission may have been lost since the buffer was opened: keep
     ;; the buffer and its text.
     ((not (neoment-room-can-send-p (neoment-has-room neoment--room-id)
                                    "m.room.message"))
      (neoment-notify--error neoment-no-post-permission-message))
     ;; The room may have become encrypted since then, or the helper may
     ;; have stopped.  After leaving and joining again, it is not known
     ;; whether the room is encrypted.
     ((when-let* ((room (neoment-has-room neoment--room-id))
                  (refusal
                   (or (neoment-encrypt-refusal
                        room (neoment-encrypt-plain-attachment-p attachment))
                       (and (eq (plist-get neoment-compose--relation :type) 'replace)
                            (neoment-encrypt-edit-refusal
                             room (plist-get neoment-compose--relation :message))))))
        (neoment-notify--error refusal)
        t))
     (t
      (let* ((buffer (current-buffer))
             (relation neoment-compose--relation)
             (message (plist-get relation :message))
             (editing (eq (plist-get relation :type) 'replace))
             (room (neoment-has-room neoment--room-id))
             ;; The room's message when it is loaded, else the quote.
             (replied (and message
                           (neoment-room-replied-message room message))))
        (neoment-compose--typing-stop-current)
        (when editing
          ;; Before sending, as the callback may run at once.
          (neoment-compose--set-sending t)
          (when (window-live-p neoment-compose--room-window)
            (select-window neoment-compose--room-window)))
        (condition-case err
            (with-current-buffer buffer
              (neoment-compose-send
               neoment--room-id body
               :reply-to (and (eq (plist-get relation :type) 'reply)
                              (neoment-message-effective-id message))
               ;; An edit of a reply keeps mentioning the replied-to sender
               ;; in `m.new_content'.
               :reply-sender (pcase (plist-get relation :type)
                               ('reply (neoment-message-sender message))
                               ('replace (and replied
                                              (not (neoment-message-placeholder replied))
                                              (neoment-message-sender replied))))
               :replace (and editing (neoment-message-effective-id message))
               ;; The mentions of the version shown, so an edit pings only
               ;; the users it adds.
               :replaced-mentions (and editing (neoment-message-mentions message))
               ;; While the replied-to message is a placeholder its sender is
               ;; unknown: keep the mentions the shown body does not name,
               ;; which include that sender.
               :kept-mentions (and editing replied
                                   (neoment-message-placeholder replied)
                                   (neoment-compose--unnamed-mentions
                                    message neoment--room-id))
               :thread-root-id neoment-compose--thread-root-id
               :attachment attachment
               :attempt neoment-compose--attempt
               ;; An edit keeps the msgtype of an emote or a notice.
               :msgtype (and editing (neoment-message-msgtype message))
               :callback
               (lambda (result content)
                 (if (plist-get result :error)
                     (neoment-compose--send-failed buffer (plist-get result :error))
                   ;; Until the edit comes back through sync, the message
                   ;; keeps its old mentions: record the new ones so that a
                   ;; quick second edit does not ping the same users again.
                   (setf (neoment-message-mentions message)
                         (append (neoment-json-get content 'm.new_content
                                                   'm.mentions 'user_ids)
                                 nil))
                   ;; The text may have changed if the mark was cleared.
                   (when (and (buffer-live-p buffer)
                              (buffer-local-value 'neoment-compose--sending buffer))
                     (with-current-buffer buffer
                       (neoment-compose--close))))))
              ;; The text of a new message is in its local echo now.
              (unless editing
                (neoment-compose--close)))
          ((error quit)
           (neoment-compose--send-failed buffer (error-message-string err)))))))))

(provide 'neoment-compose)
;;; neoment-compose.el ends here

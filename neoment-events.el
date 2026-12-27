;;; neoment-events.el --- Matrix event processing  -*- lexical-binding: t; -*-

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

;; Turns Matrix events into the room and message model: messages,
;; edits, replies, threads, redactions, reactions, receipts,
;; membership text and state.
;;
;; Nothing blocks: replied events and display names are fetched in the
;; background, and the room is marked changed when they arrive.
;;
;; An encrypted event is applied at once: a message shows a placeholder,
;; and an edit, reaction or vote changes nothing yet.  `neoment-decrypt'
;; then hands the decrypted event to `neoment-events-apply-decrypted',
;; which fills the placeholder or applies the relation like one in
;; plaintext.  A decrypted event holds the encrypted one, see
;; `neoment-events-encrypted-original'.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'neoment-client)
(require 'neoment-decrypt)
(require 'neoment-echo)
(require 'neoment-http)
(require 'neoment-notify)

(defconst neoment-events-attachment-types
  '(("m.image" . image) ("m.file" . file) ("m.audio" . audio)
    ("m.location" . location) ("m.video" . video))
  "Attachment type of each message msgtype.")

;;;; Helpers

(defun neoment-events--room-label (room)
  "Return the id of ROOM, a room, an invited room or a string."
  (cond ((neoment-room-p room) (neoment-room-id room))
        ((neoment-invited-room-p room) (neoment-invited-room-id room))
        (t (format "%s" room))))

(defun neoment-events--error-text (room event err)
  "Return a text for ERR, which EVENT of ROOM raised.
ROOM is as in `neoment-events-skip-function'.  The data of ERR could quote
a decrypted message, so only its kind is told when there can be one."
  (let ((room (if (stringp room) (neoment-has-room room) room)))
    (if (or (and (neoment-room-p room) (neoment-room-encrypted-p room))
            (and (listp event) (neoment-events--from-encrypted-p event)))
        (format "%s" (car err))
      (error-message-string err))))

(defun neoment-events--report-skip (room event err)
  "Show a warning that EVENT of ROOM failed with ERR and was skipped."
  (neoment-notify--message
   (format "Skipped an event in %s that failed to process: %s"
           (neoment-events--room-label room)
           (neoment-events--error-text room event err))
   'warn))

(defvar neoment-events-skip-function #'neoment-events--report-skip
  "Function called when an event or room fails and is skipped.
It is called with the room (a room, an invited room or a room id
string), the event (an alist, any other JSON value, or nil when the
failure is not tied to one event) and the error.  A sync binds it to
collect the failures and report them once.")

(defmacro neoment-events--guard (room event &rest body)
  "Run BODY, skipping it when it signals an error.
On an error, call `neoment-events-skip-function' with ROOM, EVENT
and the error, and return nil.  With `debug-on-error' set the error
is not caught, so the debugger shows it."
  (declare (indent 2) (debug t))
  (let ((err (make-symbol "err")))
    `(condition-case-unless-debug ,err
         (progn ,@body)
       (error (funcall neoment-events-skip-function ,room ,event ,err)
              nil))))

(defun neoment-events--get (event &rest keys)
  "Follow KEYS into EVENT."
  (apply #'neoment-json-get event keys))

(defun neoment-events--positive-int (value)
  "Return VALUE when it is a positive integer, else nil."
  (and (natnump value) (> value 0) value))

(defun neoment-events--natnum (value)
  "Return VALUE when it is a non-negative integer, else nil."
  (and (natnump value) value))

(defconst neoment-events--mxc-regexp
  (concat "\\`mxc://"
          ;; Server name per the Matrix spec: a DNS name or IPv4
          ;; address (not made of dots alone), or a bracketed IPv6
          ;; literal, with an optional port.
          "\\(\\(?:[.]*[A-Za-z0-9-][A-Za-z0-9.-]*\\|\\[[0-9A-Fa-f:.]+]\\)"
          "\\(?::[0-9]\\{1,5\\}\\)?\\)"
          ;; Media id per the Matrix spec.
          "/\\([A-Za-z0-9_-]+\\)\\'")
  "Regexp matching a whole mxc URI, capturing its server and media id.
Both parts follow the Matrix spec grammar, so nothing that could
alter the request (whitespace, control characters, `%', dot
segments) gets into a download URL.")

(defun neoment-events-mxc-p (url)
  "Return non-nil when URL is an mxc:// URL.
Given a homeserver, this holds exactly when
`neoment-events-mxc-to-url' maps URL to a URL."
  (and (stringp url) (string-match-p neoment-events--mxc-regexp url) t))

(defun neoment-events-mxc-to-url (mxc &optional homeserver)
  "Return the authenticated download URL of MXC on HOMESERVER, or nil.
HOMESERVER defaults to that of the current client; with neither,
return nil."
  (when-let* (((stringp mxc))
              ((string-match neoment-events--mxc-regexp mxc))
              (server (match-string 1 mxc))
              (media-id (match-string 2 mxc))
              (homeserver (or homeserver
                              (and neoment--client
                                   (neoment-client-homeserver neoment--client)))))
    (format "%s/_matrix/client/v1/media/download/%s/%s"
            homeserver (neoment-api-encode server) (neoment-api-encode media-id))))

;;;; Display names

(defvar neoment-events--profile-requests (make-hash-table :test 'equal)
  "Users whose display name is being fetched.")

(defconst neoment-events--profile-retry-delay 60
  "Seconds before a transiently failed display name is fetched again.")

(defvar neoment-events--profile-retry-at (make-hash-table :test 'equal)
  "Time before which a user's display name is not fetched again.")

(defun neoment-events-fetch-display-name (user-id)
  "Fetch the display name of USER-ID in the background."
  (unless (or (gethash user-id neoment-events--profile-requests)
              (when-let* ((retry-at (gethash user-id neoment-events--profile-retry-at)))
                (< (float-time) retry-at)))
    (puthash user-id t neoment-events--profile-requests)
    (let ((client neoment--client))
      (neoment-api-request
       'get (format "/_matrix/client/v3/profile/%s/displayname"
                    (neoment-api-encode user-id))
       :callback
       (lambda (result)
         ;; After a reset the marker belongs to the new client.
         (when (eq client neoment--client)
           (remhash user-id neoment-events--profile-requests)
           (let ((name (neoment-json-get (plist-get result :ok) 'displayname))
                 (err (plist-get result :error)))
             (cond
              ;; Transient failure: store nothing and retry after a cooldown.
              ((and err (not (neoment-events--definite-error-p err)))
               (puthash user-id (+ (float-time) neoment-events--profile-retry-delay)
                        neoment-events--profile-retry-at))
              (t
               ;; Remember definite failures too, so the name is not fetched
               ;; again.  Only profile fetches write the global table.
               (puthash user-id (cons (and (stringp name) name) 0)
                        (neoment-client-display-names client))
               (when (stringp name)
                 (neoment-client-mark-room-changed nil)))))))))))

(setq neoment-client-fetch-display-name-function
      #'neoment-events-fetch-display-name)

(add-hook 'neoment-client-reset-hook #'neoment-events-reset-caches)
(add-hook 'neoment-client-room-untracked-functions
          #'neoment-events-forget-room-replies)
(add-hook 'neoment-client-room-untracked-functions
          #'neoment-events--forget-room-calls)
(add-hook 'neoment-client-messages-removing-functions
          #'neoment-events--keep-reply-versions)

(defun neoment-events--same-sender-p (a b)
  "Return non-nil when sender A is a string equal to sender B."
  (and (stringp a) (equal a b)))

;;;; Replies

(defvar neoment-events--reply-cache (make-hash-table :test 'equal)
  "Replied messages per \"ROOM EVENT\": plist (:message :waiting :failed).
`:message' is the quote, `:waiting' the replies whose quote is still a
placeholder, and `:failed' is non-nil after a transient fetch failure.")

(defun neoment-events--new-content (content)
  "Return the `m.new_content' of the edit CONTENT, or nil.
It must have a string `body', as a message does; otherwise the edit is
ignored."
  (let ((new-content (alist-get 'm.new_content content)))
    (and (stringp (alist-get 'body new-content)) new-content)))

(defun neoment-events--replacement-content (content)
  "Return the `m.new_content' of CONTENT when it is an `m.replace' edit.
A stray `m.new_content' on an event that is not an edit gives nil."
  (and (equal (neoment-events--get content 'm.relates_to 'rel_type) "m.replace")
       (neoment-events--new-content content)))

(defun neoment-events--mentions (content)
  "Return a fresh list of the user ids in CONTENT's `m.mentions'.
Only a `user_ids' list counts, and only its string elements are kept."
  (let ((ids (neoment-events--get content 'm.mentions 'user_ids)))
    (and (proper-list-p ids) (seq-filter #'stringp ids))))

(defun neoment-events--formatted-body (content)
  "Return the HTML `formatted_body' of CONTENT, or nil.
CONTENT's own `format' must be `org.matrix.custom.html', and the edit
fallback \"* \" is not formatted content."
  (let ((formatted (alist-get 'formatted_body content)))
    (and (equal (alist-get 'format content) "org.matrix.custom.html")
         (stringp formatted)
         (not (equal formatted "* "))
         formatted)))

(defun neoment-events--event-message-fields (room-id event)
  "Return the message of the fields shown for EVENT of ROOM-ID.
A valid edit bundled in EVENT gives the shown fields.  The message then
records that edit as a live edit does: it takes the edit's id, its edit
data, and EVENT's version as its `original', and keeps EVENT's timestamp."
  (let ((message (neoment-events-event-to-message room-id event))
        (replacement (neoment-events--get event 'unsigned 'm.relations 'm.replace)))
    (when (and replacement
               ;; Polls are never edited.
               (not (member (alist-get 'type event) neoment-events-poll-start-types))
               (not (neoment-message-undecryptable message))
               (neoment-events--edit-allowed-p message replacement)
               (not (neoment-events--encrypted-p replacement))
               (neoment-events--replacement-content (alist-get 'content replacement))
               (not (neoment-events--redacted-p event))
               (neoment-events--same-sender-p (alist-get 'sender replacement)
                                              (alist-get 'sender event)))
      (let ((edited (neoment-events-event-to-message room-id replacement)))
        (neoment-events--save-original message)
        (neoment-events--note-encrypted message replacement)
        (setf (neoment-message-content message) (neoment-message-content edited)
              (neoment-message-formatted-content message)
              (neoment-message-formatted-content edited)
              (neoment-message-mentions message) (neoment-message-mentions edited)
              (neoment-message-msgtype message) (neoment-message-msgtype edited)
              ;; Without a usable attachment, the edit keeps the old one.
              (neoment-message-attachment message)
              (or (neoment-message-attachment edited)
                  (neoment-message-attachment message))
              (neoment-message-edit-data message)
              (list :id (alist-get 'event_id event)
                    :timestamp (or (alist-get 'origin_server_ts replacement) 0))
              (neoment-message-id message) (alist-get 'event_id replacement))))
    message))

(defun neoment-events--fill-message (target source)
  "Copy the displayed fields of message SOURCE into TARGET.
TARGET is a quote: it keeps its own id, and records the id of the edit
SOURCE shows as `:edit-id' in its edit data, with SOURCE's `original'
version and remembered edits, so that redacting that edit can revert it."
  (setf (neoment-message-edit-data target)
        (when-let* ((edit-data (neoment-message-edit-data source)))
          (list :id (plist-get edit-data :id)
                :timestamp (plist-get edit-data :timestamp)
                :edit-id (neoment-message-id source)))
        (neoment-message-original target) (neoment-message-original source)
        ;; A copy: the quote and the message each forget entries.
        (neoment-message-edits target)
        (copy-sequence (neoment-message-edits source))
        (neoment-message-sender target) (neoment-message-sender source)
        (neoment-message-content target) (neoment-message-content source)
        (neoment-message-formatted-content target)
        (neoment-message-formatted-content source)
        (neoment-message-timestamp target) (neoment-message-timestamp source)
        (neoment-message-mentions target) (neoment-message-mentions source)
        (neoment-message-attachment target) (neoment-message-attachment source)
        (neoment-message-msgtype target) (neoment-message-msgtype source)
        (neoment-message-was-redacted target) (neoment-message-was-redacted source)
        (neoment-message-undecryptable target) (neoment-message-undecryptable source)
        (neoment-message-encrypted target) (neoment-message-encrypted source)
        (neoment-message-placeholder target) nil))

(defun neoment-events--definite-error-p (err)
  "Return non-nil when ERR is a final server answer (403 or 404).
Network errors, timeouts and other statuses may succeed later."
  (or (memql (plist-get err :status) '(403 404))
      (member (plist-get err :errcode) '("M_FORBIDDEN" "M_NOT_FOUND"))))

(defun neoment-events--fetch-reply (room key placeholder)
  "Fetch the event behind PLACEHOLDER of ROOM cached under KEY and fill it."
  (let ((room-id (neoment-room-id room))
        (event-id (neoment-message-id placeholder))
        (client neoment--client))
    (neoment-api-request
     'get (format "/_matrix/client/v3/rooms/%s/event/%s"
                  (neoment-api-encode room-id) (neoment-api-encode event-id))
     :callback
     (lambda (result)
       (let ((data (plist-get result :ok))
             (done (lambda (result)
                     (neoment-events--reply-fetched
                      client room key placeholder result))))
         (if (consp data)
             (neoment-decrypt-events
              room-id (list data)
              (lambda (events) (funcall done (list :ok (car events)))))
           (funcall done result)))))))

(defun neoment-events--reply-fetched (client room key placeholder result)
  "Fill PLACEHOLDER of ROOM, cached under KEY, from RESULT.
RESULT is the answer to the request for its event, made with CLIENT."
  (when (eq client neoment--client)
    (let* ((room-id (neoment-room-id room))
           (event-id (neoment-message-id placeholder))
           (current (gethash key neoment-events--reply-cache))
           ;; Use the entry only while it holds this fetch's
           ;; placeholder.  It may have been dropped when the room
           ;; stopped being tracked, or dropped and created again
           ;; for a later fetch, which this one must leave alone.
           (entry (and (eq (plist-get current :message) placeholder)
                       current))
           (loaded (neoment-room-get-message room event-id))
           (data (plist-get result :ok))
           (fetched nil))
      (when (and data (or (alist-get 'content data)
                          (neoment-events--redacted-p data)))
        (setq fetched (neoment-events--event-message-fields room-id data)))
      (cond
       ;; The room's message already filled the quote: keep it.
       ((not (neoment-message-placeholder placeholder))
        (when entry (plist-put entry :waiting nil)))
       ;; The room loaded the message meanwhile: it is the quote's
       ;; source, whatever the answer, and the entry is kept.  An
       ;; entry dropped or replaced meanwhile is left alone.
       (loaded
        (when entry
          (neoment-events--fill-message placeholder loaded)
          (plist-put entry :waiting nil)
          (plist-put entry :failed nil)))
       (fetched
        (neoment-events--fill-message placeholder fetched)
        (setf (neoment-message-id placeholder) event-id)
        (when entry (plist-put entry :waiting nil)))
       ;; A transient failure keeps the placeholder for a later retry.
       ((and entry (plist-get result :error)
             (not (neoment-events--definite-error-p
                   (plist-get result :error))))
        (plist-put entry :failed t))
       (t
        ;; The replied event is unavailable: drop the entry and
        ;; show no reply in the replies waiting for it.  Without
        ;; an entry, no reply that is still shown waits for it.
        (when entry
          (remhash key neoment-events--reply-cache)
          (dolist (waiting (plist-get entry :waiting))
            (when (eq (neoment-message-replying-to waiting) placeholder)
              (setf (neoment-message-replying-to waiting) nil)))
          (plist-put entry :waiting nil))))
      (neoment-client-mark-room-changed room-id))))

(defun neoment-events--reply-to (room event-id message)
  "Return the quote of the message EVENT-ID of ROOM that MESSAGE replies to.
A message ROOM stores is never fetched: its quote is filled from it, and
the room's message is what readers show while it is stored, see
`neoment-room-replied-message'.  Otherwise, when the message is not known
yet, return a placeholder and fetch the event.  A placeholder whose fetch
failed transiently is fetched again.  Return nil when EVENT-ID is not a
valid event id."
  (let* ((valid (neoment-events--event-id-p event-id))
         (room-id (neoment-room-id room))
         (key (and valid (concat room-id " " event-id)))
         (entry (and valid (gethash key neoment-events--reply-cache)))
         (loaded (and valid (neoment-room-get-message room event-id))))
    (cond
     ((not valid) nil)
     ((and entry loaded)
      (plist-put entry :failed nil)
      (plist-get entry :message))
     (loaded
      (let ((quote (neoment-message--create :id event-id)))
        (neoment-events--fill-message quote loaded)
        (puthash key (list :message quote :waiting nil)
                 neoment-events--reply-cache)
        quote))
     (entry
      (let ((replied (plist-get entry :message)))
        (when (neoment-message-placeholder replied)
          (plist-put entry :waiting (cons message (plist-get entry :waiting)))
          (when (plist-get entry :failed)
            (plist-put entry :failed nil)
            (neoment-events--fetch-reply room key replied)))
        replied))
     (t
      (let ((placeholder (neoment-message--create :id event-id :placeholder t)))
        (puthash key (list :message placeholder :waiting (list message))
                 neoment-events--reply-cache)
        (neoment-events--fetch-reply room key placeholder)
        placeholder)))))

(defun neoment-events--apply-new-content (message new-content)
  "Show the replacement content NEW-CONTENT in MESSAGE."
  (when-let* ((attachment (neoment-events--content-attachment
                           new-content
                           (cdr (assoc (alist-get 'msgtype new-content)
                                       neoment-events-attachment-types)))))
    (setf (neoment-message-attachment message) attachment))
  ;; `m.new_content' is the whole new content: no `m.mentions' there means
  ;; no mentions.  The edit's top-level `m.mentions' only lists newly
  ;; mentioned users, so it is never read.
  (setf (neoment-message-content message) (alist-get 'body new-content)
        (neoment-message-formatted-content message)
        (neoment-events--formatted-body new-content)
        (neoment-message-mentions message) (neoment-events--mentions new-content)
        (neoment-message-msgtype message)
        (neoment-events--string (alist-get 'msgtype new-content))))

(defun neoment-events--reset-attachment (message)
  "Show the attachment of MESSAGE's version before its first edit.
Run before reverting MESSAGE to a remaining edit, whose own usable
attachment then replaces it: the redacted edit's attachment is never
kept.  A message that kept no such version keeps the attachment it shows."
  (when-let* ((original (neoment-message-original message)))
    (setf (neoment-message-attachment message) (plist-get original :attachment))))

(defun neoment-events--refresh-reply (room event-id source)
  "Apply SOURCE to the cached quote of message EVENT-ID of ROOM.
SOURCE is the redaction or the edit event that was just received; it is
applied with the same validation as for a message.  Only the quote of a
message ROOM does not store is changed: a stored message is the quote's
source while it is stored, and fills the quote when it leaves the room
\(see `neoment-events--keep-reply-versions').  A quote still waiting for
its fetch, or whose fetch failed, and an invalid EVENT-ID are left alone."
  (let* ((room-id (neoment-room-id room))
         (entry (and (neoment-events--event-id-p event-id)
                     (gethash (concat room-id " " event-id)
                              neoment-events--reply-cache)))
         (quote (plist-get entry :message)))
    (when (and quote
               (not (neoment-message-placeholder quote))
               (not (neoment-room-get-message room event-id)))
      (cond
       ((equal (alist-get 'type source) "m.room.redaction")
        (neoment-events--apply-redaction room-id quote event-id source))
       (t
        (let ((new-content (neoment-events--new-content (alist-get 'content source)))
              (edit-data (neoment-message-edit-data quote))
              (ts (or (alist-get 'origin_server_ts source) 0)))
          (when (and new-content
                     (not (neoment-message-was-redacted quote))
                     (not (neoment-message-undecryptable quote))
                     (neoment-events--edit-allowed-p quote source)
                     (neoment-events--same-sender-p
                      (alist-get 'sender source) (neoment-message-sender quote)))
            ;; Remembered even when older than the applied edit, so
            ;; that redacting the applied edit can revert to it.
            (neoment-events--remember-edit quote (alist-get 'event_id source)
                                           ts new-content)
            (when (or (null edit-data) (< (plist-get edit-data :timestamp) ts))
              (neoment-events--save-original quote)
              (neoment-events--note-encrypted quote source)
              (neoment-events--apply-new-content quote new-content)
              ;; The quote keeps its id: the edit's id is only recorded.
              (setf (neoment-message-edit-data quote)
                    (list :id event-id :timestamp ts
                          :edit-id (alist-get 'event_id source))))))))
      (neoment-client-mark-room-changed room-id))))

(defun neoment-events--keep-reply-versions (room messages)
  "Fill the cached quotes of MESSAGES, about to leave ROOM, from them.
Each quote then keeps the version its message shows, with the edits it
remembers, and follows later edits and redactions as the quote of a
message ROOM does not store.  It is no longer waiting for a fetch."
  (unless (zerop (hash-table-count neoment-events--reply-cache))
    (let ((prefix (concat (neoment-room-id room) " ")))
      (dolist (message messages)
        (when-let* ((entry (gethash (concat prefix
                                            (neoment-message-effective-id message))
                                    neoment-events--reply-cache))
                    (quote (plist-get entry :message)))
          (neoment-events--fill-message quote message)
          ;; It no longer follows the message.
          (when (and (neoment-message-undecryptable quote)
                     (equal (neoment-message-content quote) (neoment-undecryptable-text)))
            (setf (neoment-message-content quote)
                  (neoment-undecryptable-text "undecryptable")))
          (plist-put entry :failed nil)
          (plist-put entry :waiting nil))))))

(defun neoment-events--revert-reply-edit (room edit-id)
  "Revert the cached quotes of ROOM that show the redacted edit EDIT-ID.
Only the quote of a message ROOM does not store is reverted: a stored
message is reverted by the redaction and is the quote's source.  The quote
shows the newest edit it still remembers, else its version before its
first edit, and keeps the replied message's id.  A quote that remembers
EDIT-ID without showing it forgets it, which changes nothing shown.
Return non-nil when a quote changed."
  (let ((prefix (concat (neoment-room-id room) " "))
        (changed nil))
    (unless (zerop (hash-table-count neoment-events--reply-cache))
      (maphash
       (lambda (key entry)
         (let ((quote (plist-get entry :message)))
           (when (and quote
                      (string-prefix-p prefix key)
                      (not (neoment-room-get-message
                            room (substring key (length prefix)))))
             (let ((edit-data (neoment-message-edit-data quote)))
               (neoment-events--forget-edit quote edit-id)
               (when (equal (plist-get edit-data :edit-id) edit-id)
                 (let ((remaining (car (neoment-message-edits quote))))
                   (cond
                    (remaining
                     (neoment-events--reset-attachment quote)
                     (neoment-events--apply-new-content
                      quote (plist-get remaining :new-content))
                     (setf (neoment-message-edit-data quote)
                           (list :id (plist-get edit-data :id)
                                 :timestamp (plist-get remaining :timestamp)
                                 :edit-id (plist-get remaining :edit-id)))
                     (setq changed t))
                    ((neoment-message-original quote)
                     (neoment-events--restore-original quote)
                     (setq changed t)))))))))
       neoment-events--reply-cache))
    (when changed
      (neoment-client-mark-room-changed (neoment-room-id room)))
    changed))

(defun neoment-events-forget-room-replies (room)
  "Drop the cached reply quotes of ROOM, except its kept message's quote.
Run when ROOM stops being tracked: it resolves no replies until it is
tracked again, which reloads its history.  The quote of the message ROOM
keeps is kept, so it still follows edits and redactions; its waiting
replies are trimmed to that message, as the others are no longer kept.
A quote that was not decrypted is dropped too, to be fetched again."
  (unless (zerop (hash-table-count neoment-events--reply-cache))
    (let* ((prefix (concat (neoment-room-id room) " "))
           (last (neoment-room-last-message room))
           (kept (and last (neoment-message-replying-to last)))
           (keys nil))
      (maphash (lambda (key entry)
                 (when (string-prefix-p prefix key)
                   (if (and kept (eq (plist-get entry :message) kept)
                            (not (neoment-message-undecryptable kept)))
                       (plist-put entry :waiting
                                  (and (memq last (plist-get entry :waiting))
                                       (list last)))
                     (push key keys))))
               neoment-events--reply-cache)
      (dolist (key keys)
        (remhash key neoment-events--reply-cache)))))

;;;; Messages

(defun neoment-events--base64 (value length alphabet)
  "Return VALUE without its padding when it is base64, else nil.
It must have LENGTH characters then.  ALPHABET is the part of a regexp
for the two characters that differ between the kinds of base64."
  (let ((case-fold-search nil))
    (and (stringp value)
         (string-match (format "\\`\\([A-Za-z0-9%s]\\{%d\\}\\)=\\{0,2\\}\\'" alphabet length)
                       value)
         (match-string 1 value))))

(defun neoment-events--media-source (object url-key file-key)
  "Return (MXC . ENCRYPTION) of the media that OBJECT describes, or nil.
Plain media is the mxc URL under URL-KEY, and its ENCRYPTION is nil.
Encrypted media is the object under FILE-KEY, which counts even when it
is not usable: the URL next to it could be that of its ciphertext.  Its
ENCRYPTION is a plist (:key K :iv IV :sha256 HASH) of base64 strings
without padding."
  (let ((file (neoment-json-get object file-key))
        (url (neoment-json-get object url-key)))
    (if (not (neoment-json--alist-p file))
        (and (neoment-events-mxc-p url) (list url))
      (let ((url (neoment-json-get file 'url))
            (key (neoment-events--base64 (neoment-json-get file 'key 'k) 43 "_-"))
            (iv (neoment-events--base64 (neoment-json-get file 'iv) 22 "+/"))
            (hash (neoment-events--base64 (neoment-json-get file 'hashes 'sha256) 43 "+/")))
        (and (neoment-events-mxc-p url) key iv hash
             (equal (neoment-json-get file 'v) "v2")
             (equal (neoment-json-get file 'key 'alg) "A256CTR")
             (list url :key key :iv iv :sha256 hash))))))

(defun neoment-events--thumbnail (content)
  "Return the thumbnail plist of CONTENT, or nil.
Only a usable `info.thumbnail_file' or `info.thumbnail_url' is needed
\(see `neoment-events--media-source'), so a CONTENT whose `info' is not
an object has no thumbnail.  `info.thumbnail_info' is optional: its
`w' and `h' are kept only when they are positive integers and its
`mimetype' only when it is a string; otherwise they are nil."
  (pcase-let ((`(,mxc . ,encryption)
               (neoment-events--media-source (neoment-events--get content 'info)
                                             'thumbnail_url 'thumbnail_file)))
    (when mxc
      (let ((w (neoment-events--get content 'info 'thumbnail_info 'w))
            (h (neoment-events--get content 'info 'thumbnail_info 'h))
            (mimetype (neoment-events--get content 'info 'thumbnail_info 'mimetype)))
        (list :type 'image :filename "thumbnail"
              :url (neoment-events-mxc-to-url mxc)
              :mxc-url mxc
              :encryption encryption
              :height (neoment-events--positive-int h)
              :width (neoment-events--positive-int w)
              :mimetype (and (stringp mimetype) mimetype))))))

(defun neoment-events--geo-url (geo)
  "Return the map URL for the `geo:lat,lon' URI GEO, or nil.
Only the leading `geo:lat,lon' is read, so altitude and parameters are
ignored; anything else, including a non-string GEO, gives nil."
  (and (stringp geo)
       (string-match
        "\\`geo:\\(-?[0-9]+\\(?:\\.[0-9]+\\)?\\),\\(-?[0-9]+\\(?:\\.[0-9]+\\)?\\)\\(?:[,;]\\|\\'\\)"
        geo)
       (format "https://maps.google.com/?q=%s,%s"
               (match-string 1 geo) (match-string 2 geo))))

(defun neoment-events--attachment (content type)
  "Return the attachment plist of TYPE for the message CONTENT.
`info' is read only when it is an object.  Its `w' and `h' are kept only
when they are positive integers, `size' and `duration' only when they
are non-negative integers, and `mimetype' only when it is a string; any
other value, or an `info' that is not an object, gives nil.  A
`filename' that is not a string gives no file name.  The :encryption of
an encrypted file is as in `neoment-events--media-source'.
An image and a video keep `w', `h' and the thumbnail (see
`neoment-events--thumbnail'), so an edit or forward can send them again."
  (if (eq type 'location)
      (list :type 'location
            :url (neoment-events--geo-url (alist-get 'geo_uri content))
            :thumbnail (neoment-events--thumbnail content))
    (let* ((source (neoment-events--media-source content 'url 'file))
           (mxc (car source))
           (url (neoment-events-mxc-to-url mxc))
           (mimetype (neoment-events--string
                      (neoment-events--get content 'info 'mimetype)))
           (width (neoment-events--positive-int
                   (neoment-events--get content 'info 'w)))
           (height (neoment-events--positive-int
                    (neoment-events--get content 'info 'h)))
           (size (neoment-events--natnum
                  (neoment-events--get content 'info 'size)))
           (duration (neoment-events--natnum
                      (neoment-events--get content 'info 'duration)))
           (attachment (list :type type
                             :mimetype mimetype
                             :mxc-url (and url mxc)
                             :url url
                             :encryption (cdr source)
                             :filename (neoment-events--string
                                        (alist-get 'filename content)))))
      (pcase type
        ('image (append attachment
                        (list :size size :height height :width width
                              :thumbnail (neoment-events--thumbnail content))))
        ('file (append attachment (list :size size)))
        ('audio (append attachment (list :size size :duration duration)))
        ('video (append attachment
                        (list :size size
                              :duration duration
                              :height height
                              :width width
                              :thumbnail (neoment-events--thumbnail content))))
        (_ attachment)))))

(defun neoment-events--content-attachment (content type)
  "Return the attachment of TYPE described by CONTENT, or nil.
A location needs a `geo_uri' of the form `geo:lat,lon'; every other TYPE
needs a usable `file' or `url', so an edit cannot replace a working
attachment with an unusable one."
  (when (and type
             (if (eq type 'location)
                 (neoment-events--geo-url (alist-get 'geo_uri content))
               (neoment-events--media-source content 'url 'file)))
    (neoment-events--attachment content type)))

(defun neoment-events--redacted-p (event)
  "Return non-nil when EVENT arrived redacted (`unsigned.redacted_because')."
  (and (neoment-events--get event 'unsigned 'redacted_because) t))

(defun neoment-events--encrypted-p (event)
  "Return non-nil when EVENT is encrypted."
  (equal (alist-get 'type event) "m.room.encrypted"))

(defun neoment-events--encrypted-relation-p (event)
  "Return non-nil when EVENT is an encrypted edit, reaction or poll event."
  (and (neoment-events--encrypted-p event)
       (member (neoment-events--get event 'content 'm.relates_to 'rel_type)
               '("m.replace" "m.annotation" "m.reference"))))

;; Uninterned symbols, so that no event of the server can hold them.
(defvar neoment-events--original-key (make-symbol "original")
  "Key of the encrypted event in a decrypted one.")

(defvar neoment-events--reason-key (make-symbol "reason")
  "Key of the reason why an encrypted event is not decrypted.")

(defun neoment-events-encrypted-original (event)
  "Return the encrypted event that EVENT was decrypted from, or nil."
  (alist-get neoment-events--original-key event))

(defun neoment-events--from-encrypted-p (event)
  "Return non-nil when EVENT is encrypted or was decrypted."
  (or (neoment-events--encrypted-p event)
      (and (neoment-events-encrypted-original event) t)))

(defun neoment-events--edit-allowed-p (message edit)
  "Return non-nil unless MESSAGE is an encrypted one and EDIT in plaintext.
Such an edit may come from the server."
  (or (not (eq (neoment-message-encrypted message) t))
      (neoment-events--from-encrypted-p edit)))

(defun neoment-events--note-encrypted (message event)
  "Note on MESSAGE that it shows EVENT when that was decrypted."
  (when (and (neoment-events-encrypted-original event)
             (null (neoment-message-encrypted message)))
    (setf (neoment-message-encrypted message) 'partly)))

(defun neoment-events-failed-event (event reason)
  "Return the encrypted EVENT with the REASON why it is not decrypted.
See `neoment-undecryptable-text'."
  (cons (cons neoment-events--reason-key reason) event))

(defun neoment-events-decrypted-event (event decrypted)
  "Return EVENT with the type and content of DECRYPTED, or nil.
The relation is the one in the clear, which the server knows too.  Nil
means that such an event is not accepted: only what adds a message
without one of the relations of an edit, reaction or poll event, and
those events with theirs."
  (let* ((type (alist-get 'type decrypted))
         (content (alist-get 'content decrypted))
         (relates (assq 'm.relates_to (alist-get 'content event)))
         (rel-type (neoment-events--get (cdr relates) 'rel_type)))
    ;; An empty one decodes to nil.
    (when (and (or (null content) (neoment-json--alist-p content))
               (pcase rel-type
                 ("m.replace" (equal type "m.room.message"))
                 ("m.annotation" (equal type "m.reaction"))
                 ("m.reference"
                  (or (member type neoment-events-poll-response-types)
                      (member type neoment-events-poll-end-types)))
                 ;; None, a thread, or one that Neoment does not know.
                 (_
                  (if (member type neoment-events-poll-start-types)
                      (neoment-events--poll-start-text content)
                    (and (member type '("m.room.message" "m.sticker"))
                         (stringp (alist-get 'body content)))))))
      (let ((result (copy-alist event)))
        (setf (alist-get 'type result) type
              (alist-get 'content result)
              (append (assq-delete-all 'm.relates_to (copy-sequence content))
                      (and relates (list relates))))
        (nconc result (list (cons neoment-events--original-key event)))))))

(defun neoment-events--string (value)
  "Return VALUE when it is a string, else nil."
  (and (stringp value) value))

(defun neoment-events--non-empty-string (value)
  "Return VALUE when it is a non-empty string, else nil."
  (and (stringp value) (not (string-empty-p value)) value))

(defun neoment-events--single-line (value)
  "Return the string VALUE on one trimmed line, or nil when it is blank.
Line breaks become a space: the renderer greys only the first line of
a state message.  A VALUE that is not a string counts as blank."
  (and (stringp value)
       (neoment-events--non-empty-string
        (string-trim (replace-regexp-in-string "[\n\r]+" " " value)))))

(defconst neoment-events--redactable-state-types
  '("m.room.name" "m.room.topic" "m.room.avatar"
    "m.call.invite" "m.call.hangup" "m.call.reject")
  "Event types whose state message shows a redaction.
Redaction empties their content, so the text of a room state event
would otherwise read as a removal, and a call event would lose the
call id it needs for its text.")

(defun neoment-events--redacted-state-p (event)
  "Return non-nil when the room state EVENT arrived redacted.
Only the types of `neoment-events--redactable-state-types' count."
  (and (member (alist-get 'type event) neoment-events--redactable-state-types)
       (neoment-events--redacted-p event)))

(defun neoment-events--redaction-text (room-id author redactor reason)
  "Return the text for a message by AUTHOR redacted by REDACTOR for REASON.
A nil REDACTOR counts as AUTHOR.  \" by <name>\" is added when REDACTOR
is not AUTHOR, with REDACTOR's name in ROOM-ID, and \": REASON\" when
REASON is a non-empty string."
  (concat "[Redacted"
          (and redactor (not (equal redactor author))
               (concat " by " (neoment-display-name redactor room-id)))
          (and (neoment-events--non-empty-string reason)
               (concat ": " reason))
          "]"))

;;;; Polls

(defconst neoment-events-poll-start-types
  '("m.poll.start" "org.matrix.msc3381.poll.start")
  "Event types of a poll start, stable and unstable.")

(defconst neoment-events-poll-response-types
  '("m.poll.response" "org.matrix.msc3381.poll.response")
  "Event types of a poll response, stable and unstable.")

(defconst neoment-events-poll-end-types
  '("m.poll.end" "org.matrix.msc3381.poll.end")
  "Event types of a poll end, stable and unstable.")

(defconst neoment-events--poll-max-answers 20
  "Number of answers of a poll that are kept.")

(defun neoment-events--json-object-p (value)
  "Return non-nil when VALUE is a parsed non-empty JSON object."
  (and (consp value) (consp (car value)) (symbolp (caar value))))

(defun neoment-events--poll-text (value)
  "Return the plain text of the extensible text VALUE, or nil.
VALUE is an `m.text' list, whose first entry without a `mimetype' or
with `text/plain' and a string `body' gives the text, or an
`org.matrix.msc1767.text' string, or an object holding either (the
`m.text' list first)."
  (cond
   ((stringp value) value)
   ((neoment-events--json-object-p value)
    (or (neoment-events--poll-text-list (alist-get 'm.text value))
        (neoment-events--string (alist-get 'org.matrix.msc1767.text value))))
   (t (neoment-events--poll-text-list value))))

(defun neoment-events--poll-text-list (entries)
  "Return the body of the first plain text entry of the `m.text' ENTRIES."
  (and (proper-list-p entries)
       (seq-some (lambda (entry)
                   (and (neoment-events--json-object-p entry)
                        (member (alist-get 'mimetype entry) '(nil "text/plain"))
                        (neoment-events--string (alist-get 'body entry))))
                 entries)))

(defun neoment-events--non-blank (value)
  "Return VALUE when it is a string that is not blank, else nil."
  (and (stringp value) (not (string-blank-p value)) value))

(defun neoment-events--poll-answers (answers)
  "Return the valid ANSWERS of a poll as ((ID . TEXT) ...), in poll order.
An answer needs a non-empty string id (`m.id' or `id') and a non-blank
text; a repeated id keeps its first answer, and only the first
`neoment-events--poll-max-answers' valid answers are kept.  An answer
is shown on one line: each run of whitespace in its text, newlines
included, becomes one space, and the text is trimmed."
  (let ((result nil))
    (when (proper-list-p answers)
      (dolist (answer answers)
        (when (neoment-events--json-object-p answer)
          (let ((id (neoment-events--non-empty-string
                     (or (alist-get 'm.id answer) (alist-get 'id answer))))
                (text (neoment-events--non-blank (neoment-events--poll-text answer))))
            (when text
              (setq text (string-trim (replace-regexp-in-string
                                       "[[:space:]\t\n\r\f\v]+" " " text))))
            (when (and id text (not (assoc id result))
                       (< (length result) neoment-events--poll-max-answers))
              (push (cons id text) result))))))
    (nreverse result)))

(defun neoment-events--poll-from-content (content)
  "Return the poll of the poll start CONTENT, or nil when it has none.
The poll is read from `m.poll' or `org.matrix.msc3381.poll.start'.  The
result is a plist (:question TEXT :kind KIND :max-selections N
:answers ANSWERS :responses nil :ends nil :relations nil): the
`:question' is the message content, the rest is its poll data.  A poll
needs a non-blank question and at least one valid answer, see
`neoment-events--poll-answers'.  `max_selections' defaults to 1 and is
limited to 1..number of answers.  The kind is `disclosed' for
`m.disclosed' and its unstable name, and `undisclosed' otherwise, as
MSC3381 asks of kinds a client does not know."
  (let ((poll (and (consp content)
                   (or (alist-get 'm.poll content)
                       (alist-get 'org.matrix.msc3381.poll.start content)))))
    (when (neoment-events--json-object-p poll)
      (let ((question (neoment-events--non-blank
                       (neoment-events--poll-text (alist-get 'question poll))))
            (answers (neoment-events--poll-answers (alist-get 'answers poll)))
            (max (alist-get 'max_selections poll)))
        (when (and question answers)
          (list :question question
                :kind (if (member (alist-get 'kind poll)
                                  '("m.disclosed" "org.matrix.msc3381.poll.disclosed"))
                          'disclosed
                        'undisclosed)
                :max-selections (if (integerp max)
                                    (max 1 (min max (length answers)))
                                  1)
                :answers answers
                :responses nil
                :ends nil
                :relations nil))))))

(defun neoment-events--poll-start-text (content)
  "Return the text shown for the poll start CONTENT, or nil.
That is the question of its poll, else its text fallback: the top-level
`m.text', else `org.matrix.msc1767.text', else a string `body'."
  (or (plist-get (neoment-events--poll-from-content content) :question)
      (and (consp content)
           (or (neoment-events--poll-text content)
               (neoment-events--string (alist-get 'body content))))))

(defun neoment-events--poll-selections (content)
  "Return the selections of the poll response CONTENT.
They are `m.selections', else the `answers' of
`org.matrix.msc3381.poll.response'.  A value that is not a list, or a
response with neither, gives the symbol `invalid'."
  (let ((value (cond
                ((assq 'm.selections content) (alist-get 'm.selections content))
                ((assq 'org.matrix.msc3381.poll.response content)
                 (neoment-events--get content 'org.matrix.msc3381.poll.response
                                      'answers))
                (t 'invalid))))
    (if (and (listp value) (proper-list-p value)) value 'invalid)))

(defun neoment-events--poll-record-key (records id)
  "Return the key of `neoment-message-poll' holding the record ID, or nil.
RECORDS is the poll data."
  (seq-find (lambda (key)
              (seq-find (lambda (r) (equal (plist-get r :event-id) id))
                        (plist-get records key)))
            '(:responses :ends)))

(defun neoment-events--record-poll-relation (message key record &optional txn-id)
  "Record RECORD under KEY (`:responses' or `:ends') of MESSAGE's poll.
Return non-nil when the poll changed.  A record made locally carries
`:local' t, and its `:ts' is the local clock's: it is not recorded when
its event id is listed already, so it never replaces the server's time.
A record from the server replaces a local record listed under its event
id or under TXN-ID, the transaction id of the server copy of a vote
sent from here; a server record listed already is kept."
  (let* ((poll (neoment-message-poll message))
         (records (plist-get poll key))
         (id (plist-get record :event-id))
         (same (lambda (r) (equal (plist-get r :event-id) id))))
    (if (plist-get record :local)
        (unless (seq-find same records)
          (setf (neoment-message-poll message)
                (plist-put poll key (append records (list record))))
          t)
      (let* ((local (lambda (r)
                      (and (plist-get r :local)
                           (or (funcall same r)
                               (and txn-id (equal (plist-get r :event-id) txn-id))))))
             (kept (seq-remove local records)))
        (unless (and (= (length kept) (length records)) (seq-find same records))
          (setf (neoment-message-poll message)
                (plist-put poll key (append (seq-remove same kept) (list record))))
          t)))))

(defun neoment-events-record-poll-response (message id sender ts selections
                                                    &optional local txn-id)
  "Record on MESSAGE's poll the response ID of SENDER at TS with SELECTIONS.
LOCAL is non-nil for a response recorded locally, whose TS is the local
clock's; TXN-ID is the transaction id of a server response.  See
`neoment-events--record-poll-relation'.  Return non-nil when the poll
changed."
  (neoment-events--record-poll-relation
   message :responses (append (list :event-id id :sender sender :ts ts
                                    :selections selections)
                              (and local (list :local t)))
   txn-id))

(defun neoment-events-record-poll-end (message id sender ts &optional local txn-id)
  "Record on MESSAGE's poll the end ID of SENDER at TS.
LOCAL and TXN-ID are as for `neoment-events-record-poll-response'.
Return non-nil when the poll changed."
  (neoment-events--record-poll-relation
   message :ends (append (list :event-id id :sender sender :ts ts)
                         (and local (list :local t)))
   txn-id))

(defun neoment-events-confirm-poll-record (message txn-id id)
  "Give the local record TXN-ID of MESSAGE's poll its event id ID.
For a vote recorded locally under its transaction id once the server
answered with ID.  When ID is listed already (the server copy came
first), the local record is removed instead.  It stays local, so the
server copy still replaces its time.  Return non-nil when the poll
changed."
  (let* ((poll (neoment-message-poll message))
         (key (and poll (neoment-events--poll-record-key poll txn-id))))
    (when key
      (if (neoment-events--poll-record-key poll id)
          (neoment-events--remove-poll-record message txn-id)
        (setf (neoment-message-poll message)
              (plist-put poll key
                         (mapcar (lambda (r)
                                   (if (equal (plist-get r :event-id) txn-id)
                                       (plist-put (copy-sequence r) :event-id id)
                                     r))
                                 (plist-get poll key))))
        t))))

(defun neoment-events--handle-poll-relation (room event)
  "Handle the poll response or end EVENT of ROOM.
It needs an `m.reference' relation to a valid event id.  When the poll
is not loaded, EVENT is kept pending (in a tracked room only); when the
target has no poll, EVENT is dropped.  Return non-nil when something
was recorded."
  (let* ((content (alist-get 'content event))
         (relates (and (consp content) (alist-get 'm.relates_to content)))
         (target-id (and (consp relates) (alist-get 'event_id relates)))
         (id (alist-get 'event_id event))
         (txn-id (neoment-events--get event 'unsigned 'transaction_id))
         (message (and (neoment-events--event-id-p target-id)
                       (neoment-room-get-message room target-id))))
    (cond
     ((not (equal (alist-get 'rel_type relates) "m.reference")) nil)
     ((not (neoment-events--event-id-p target-id)) nil)
     ((not (neoment-events--event-id-p id)) nil)
     ((null message)
      (neoment-events--add-pending room target-id event)
      nil)
     ;; It may be a poll, see `neoment-events--fill-placeholder'.
     ((neoment-message-undecryptable message)
      (neoment-events--add-pending room target-id event)
      nil)
     ((null (neoment-message-poll message)) nil)
     ((progn (neoment-events--note-encrypted message event) nil))
     ((member (alist-get 'type event) neoment-events-poll-end-types)
      (neoment-events-record-poll-end
       message id (alist-get 'sender event) (neoment-events--timestamp event)
       nil txn-id))
     (t
      (neoment-events-record-poll-response
       message id (alist-get 'sender event) (neoment-events--timestamp event)
       (neoment-events--poll-selections content) nil txn-id)))))

(defun neoment-events--remove-poll-record (message id)
  "Remove the poll response or end ID from MESSAGE's poll.
Return non-nil when it was removed."
  (let ((poll (neoment-message-poll message))
        (removed nil))
    (when poll
      (dolist (key '(:responses :ends))
        (let ((records (plist-get poll key)))
          (when (seq-find (lambda (r) (equal (plist-get r :event-id) id)) records)
            (setq removed t
                  poll (plist-put poll key
                                  (seq-remove (lambda (r)
                                                (equal (plist-get r :event-id) id))
                                              records))))))
      (setf (neoment-message-poll message) poll))
    removed))

(defun neoment-events--poll-later-p (a b)
  "Return non-nil when the poll record A is later than B.
Records are ordered by `:ts', then by `:event-id'."
  (let ((ta (or (plist-get a :ts) 0))
        (tb (or (plist-get b :ts) 0)))
    (if (= ta tb)
        (string< (or (plist-get b :event-id) "") (or (plist-get a :event-id) ""))
      (> ta tb))))

(defun neoment-events--poll-normalize (selections answers max)
  "Return SELECTIONS made valid for a poll with ANSWERS and MAX selections.
SELECTIONS are cut to MAX entries first, then non-strings, unknown ids
and repeats are dropped.  Return nil for a spoiled vote: invalid
SELECTIONS, or none left."
  (when (and (listp selections) (proper-list-p selections))
    (let ((result nil))
      (dolist (id (seq-take selections max))
        (when (and (stringp id) (assoc id answers) (not (member id result)))
          (push id result)))
      (nreverse result))))

(defun neoment-events-poll-tally (poll &optional end-valid-p user-id)
  "Return the tally of POLL, the poll data of a message.
END-VALID-P, when non-nil, is called with an end's sender and says
whether that end counts; nil counts every end.  USER-ID, by default
the user's, is the user whose own selection is reported.

The result is a plist (:closed :end-ts :voters :counts :own :winners
:visible).  The first counting end by timestamp, then event id,
closes the poll at its `:end-ts'; responses after it are ignored (one
at the same timestamp counts).  Of each sender's remaining responses,
the latest by timestamp, then event id, is their vote; see
`neoment-events--poll-normalize' for a spoiled vote.  `:voters' is the
number of non-spoiled votes, `:own' USER-ID's selection, `:counts'
the alist (ANSWER-ID . N) in poll order, only when `:visible' (a
disclosed poll, or any closed poll), and `:winners' the answer ids at
the highest count of a closed poll with votes."
  (let* ((user-id (or user-id (neoment-user-id)))
         (answers (plist-get poll :answers))
         (max (or (plist-get poll :max-selections) 1))
         (end (car (sort (seq-filter (lambda (e)
                                       (or (null end-valid-p)
                                           (funcall end-valid-p (plist-get e :sender))))
                                     (plist-get poll :ends))
                         (lambda (a b) (neoment-events--poll-later-p b a)))))
         (end-ts (and end (or (plist-get end :ts) 0)))
         (latest (make-hash-table :test 'equal))
         (counts (mapcar (lambda (answer) (cons (car answer) 0)) answers))
         (voters 0)
         (own nil))
    (dolist (response (plist-get poll :responses))
      (let ((sender (plist-get response :sender)))
        (when (and (stringp sender)
                   (or (null end-ts) (<= (or (plist-get response :ts) 0) end-ts)))
          (let ((current (gethash sender latest)))
            (when (or (null current) (neoment-events--poll-later-p response current))
              (puthash sender response latest))))))
    (maphash (lambda (sender response)
               (let ((ids (neoment-events--poll-normalize
                           (plist-get response :selections) answers max)))
                 (when ids
                   (cl-incf voters)
                   (dolist (id ids)
                     (cl-incf (alist-get id counts nil nil #'equal)))
                   (when (equal sender user-id)
                     (setq own ids)))))
             latest)
    (let* ((closed (and end t))
           (visible (or closed (eq (plist-get poll :kind) 'disclosed)))
           (top (and closed (> voters 0) (apply #'max (mapcar #'cdr counts)))))
      (list :closed closed
            :end-ts end-ts
            :voters voters
            :counts (and visible counts)
            :own own
            :winners (and top (mapcar #'car (seq-filter (lambda (c) (= (cdr c) top))
                                                        counts)))
            :visible visible))))

(defun neoment-events-event-to-message (room-id event)
  "Convert the message EVENT of ROOM-ID into a `neoment-message'.
A poll start gets its poll data and the question as content, or its
text fallback when it holds no poll.  An encrypted event that is not
decrypted gets a fixed text and is marked undecryptable; only the
relation in its content is read.  Replies are not resolved here."
  (let* ((encrypted (neoment-events--encrypted-p event))
         (relates (neoment-events--get event 'content 'm.relates_to))
         (content (if encrypted
                      `((body . ,(neoment-undecryptable-text
                                  (alist-get neoment-events--reason-key event))))
                    (alist-get 'content event)))
         ;; An edit's `m.new_content' replaces the text entirely; the outer
         ;; content only holds its "* " fallback.  A stray `m.new_content'
         ;; on an event that is not an `m.replace' is ignored.
         (new-content (neoment-events--replacement-content content))
         (source (or new-content content))
         (body (neoment-events--string (alist-get 'body source)))
         (formatted (neoment-events--formatted-body source))
         (redacted (neoment-events--redacted-p event))
         (redacted-because (neoment-events--get event 'unsigned 'redacted_because))
         (type (or (cdr (assoc (alist-get 'msgtype content)
                               neoment-events-attachment-types))
                   (and (equal (alist-get 'type event) "m.sticker") 'image)))
         (thread-count (neoment-events--get event 'unsigned 'm.relations
                                            'm.thread 'count))
         (poll-start (member (alist-get 'type event) neoment-events-poll-start-types))
         (poll (and poll-start (not redacted)
                    (neoment-events--poll-from-content content))))
    (when poll-start
      (setq body (and (not redacted) (neoment-events--poll-start-text content))
            formatted nil
            type nil
            new-content nil)
      (when poll
        (setq poll (cddr poll))))
    (when redacted
      (setq body (neoment-events--redaction-text
                  room-id
                  (alist-get 'sender event)
                  (alist-get 'sender redacted-because)
                  (neoment-events--get redacted-because 'content 'reason))
            formatted body))
    (neoment-message--create
     :id (alist-get 'event_id event)
     :sender (alist-get 'sender event)
     :content body
     :formatted-content formatted
     :timestamp (alist-get 'origin_server_ts event)
     :was-redacted redacted
     :undecryptable (and encrypted (not redacted))
     :encrypted (neoment-events--from-encrypted-p event)
     :age (neoment-events--get event 'unsigned 'age)
     :mentions (neoment-events--mentions source)
     ;; An unusable attachment in `m.new_content' keeps the outer one, as a
     ;; live edit keeps the old attachment.
     :attachment (and (not redacted)
                      (or (and new-content
                               (neoment-events--content-attachment
                                new-content
                                (cdr (assoc (alist-get 'msgtype new-content)
                                            neoment-events-attachment-types))))
                          (neoment-events--content-attachment content type)))
     :is-sticker (equal (alist-get 'type event) "m.sticker")
     :msgtype (and (not poll-start)
                   (neoment-events--string (alist-get 'msgtype source)))
     :thread-root-id (and (equal (alist-get 'rel_type relates) "m.thread")
                          (alist-get 'event_id relates))
     :thread-replies-count (and (neoment-events--get event 'unsigned 'm.relations
                                                     'm.thread)
                                (or thread-count 0))
     :poll poll)))

(defun neoment-events--state-message (event content)
  "Return a state message for EVENT with CONTENT."
  (neoment-message--create
   :id (alist-get 'event_id event)
   :sender (alist-get 'sender event)
   :content content
   :timestamp (alist-get 'origin_server_ts event)
   :age (neoment-events--get event 'unsigned 'age)
   :is-state t))

(defun neoment-events--stored-name (room user-id)
  "Return the display name of USER-ID stored in ROOM, or nil when unknown."
  (and user-id
       (car (gethash user-id (neoment-room-member-names room)))))

(defun neoment-events-member-message (room-id event)
  "Return the membership state message of the `m.room.member' EVENT, or nil.
Names are the display names in ROOM-ID.  A `displayname' (current or
previous) that is not a string counts as absent.  Nothing is stored:
the caller updates the room's names first."
  (let* ((content (alist-get 'content event))
         (membership (alist-get 'membership content))
         (prev (neoment-events--get event 'unsigned 'prev_content))
         (prev-membership (alist-get 'membership prev))
         (sender (alist-get 'sender event))
         (target (alist-get 'state_key event))
         (by-other (not (equal sender target)))
         (s (neoment-display-name sender room-id))
         (name (neoment-events--string (alist-get 'displayname content)))
         (prev-name (neoment-events--string (alist-get 'displayname prev)))
         (action
          (pcase membership
            ("join"
             (cond
              ((not (equal prev-membership "join")) "joined the room")
              ((not (equal name prev-name))
               (if name
                   (concat "changed display name"
                           (if prev-name (concat " from " prev-name) "")
                           " to " name)
                 "removed their display name"))
              ((not (equal (alist-get 'avatar_url content)
                           (alist-get 'avatar_url prev)))
               "changed avatar picture")
              ;; Same name and avatar: nothing visible changed, so no
              ;; message.  The caller still stores the name.
              (t nil)))
            ("leave"
             (pcase prev-membership
               ("invite" (if by-other
                             (concat "had their invite to the room revoked by " s)
                           "rejected the invite to the room"))
               ((and "join" (guard by-other)) (concat "was removed from the room by " s))
               ("ban" (concat "was unbanned from the room by " s))
               ("knock" (if by-other
                            (concat "had their knock to the room denied by " s)
                          "retracted their knock to the room"))
               (_ "left the room")))
            ("invite"
             (pcase prev-membership
               ("leave" "was re-invited to the room")
               ("knock" (concat "had their knock to the room accepted by " s))
               (_ "was invited to the room")))
            ("ban"
             (if (equal prev-membership "join")
                 (concat "was kicked and banned from the room by " s)
               (concat "was banned from the room by " s)))
            ("knock"
             (if (equal prev-membership "invite")
                 "is re-knocking on the room"
               "is knocking on the room")))))
    (when action
      (neoment-events--state-message
       event (format "Membership: %s %s"
                     (neoment-display-name target room-id) action)))))

(defun neoment-events--store-member-name (room event is-history)
  "Update ROOM's display name of the target of the `m.room.member' EVENT.
Only `join' and `invite' carry the target's name: a string `displayname'
sets it, anything else clears it.  When IS-HISTORY is non-nil, the name
never replaces a current one.  A live event also keeps the global
profile names current: another user's cached profile name that differs
is forgotten so it is fetched again.  The user's own cached name is
never forgotten, as the rooms list header shows it: when the event
renamed the user (its name differs from the previous content's, or
there is none) to a name other than the cached one, the profile name is
fetched again and replaces the cached one when it arrives.  The event's
name is never stored as the global name, as it may be a room nickname."
  (let* ((target (alist-get 'state_key event))
         (content (alist-get 'content event))
         (name (alist-get 'displayname content))
         (name (and (stringp name) name))
         (ts (or (alist-get 'origin_server_ts event) 0)))
    (when (and (stringp target)
               (member (alist-get 'membership content) '("join" "invite")))
      (when (or (not is-history)
                (neoment-room-history-may-set-member-name-p room target ts))
        (neoment-room-set-member-name room target name ts))
      (unless is-history
        (let ((global (gethash target (neoment-client-display-names
                                       neoment--client))))
          (when (and global (not (equal (car global) name)))
            (if (equal target (neoment-user-id))
                (when (and neoment-client-fetch-display-name-function
                           (neoment-events--renamed-p event name))
                  (funcall neoment-client-fetch-display-name-function target))
              (neoment-forget-display-name target))))))))

(defun neoment-events--renamed-p (event name)
  "Return non-nil when the member EVENT changed the display name to NAME.
That is when EVENT has no previous content, or its previous content's
`displayname' differs from NAME."
  (let ((prev (neoment-events--get event 'unsigned 'prev_content)))
    (or (null prev)
        (let ((old (alist-get 'displayname prev)))
          (not (equal (and (stringp old) old) name))))))

;;;; Pending events

(defun neoment-events--event-id-p (id)
  "Return non-nil when ID is usable as an event id: a non-empty string."
  (and (stringp id) (not (string-empty-p id))))

(defun neoment-events--add-pending (room target-id event)
  "Keep EVENT of ROOM until the event TARGET-ID arrives.
An untracked room keeps no pending events: it does not keep the
target, and loading history when the room is opened delivers EVENT
again together with its target.  An invalid TARGET-ID never arrives,
so EVENT is then not kept."
  (when (and (neoment-events--event-id-p target-id)
             (neoment-room-is-tracked room))
    (let ((id (alist-get 'event_id event))
          (pending (neoment-room-pending-events room)))
      (remhash id (neoment-room-events room))
      (puthash target-id
               (append (seq-remove (lambda (e) (equal (alist-get 'event_id e) id))
                                   (gethash target-id pending))
                       (list event))
               pending))))

;;;; Local echoes

(defun neoment-events-echo-message (room content txn-id)
  "Return the message shown for CONTENT while it is sent to ROOM as TXN-ID.
It is built as the message of a received event, with TXN-ID as its id."
  (neoment-events--resolved-message
   room `((type . "m.room.message")
          (event_id . ,txn-id)
          (sender . ,(neoment-user-id))
          (origin_server_ts . ,(neoment--now-ms))
          ;; Received content holds lists, not the vectors of CONTENT.
          (content . ,(neoment-json-decode (neoment-json-encode content))))))

(defun neoment-events--remove-echo (room event)
  "Remove the local echo of ROOM that the message EVENT replaces, if any."
  (when (equal (alist-get 'sender event) (neoment-user-id))
    (let ((id (alist-get 'event_id event))
          (txn-id (neoment-events--get event 'unsigned 'transaction_id)))
      (when-let* ((echo (seq-find
                         (lambda (echo)
                           (or (equal (neoment-echo-txn-id echo) txn-id)
                               (and id (equal (neoment-echo-event-id echo) id))))
                         (neoment-echo-in-room (neoment-room-id room)))))
        (neoment-echo-remove echo id)))))

(defun neoment-events-fetch-echo (echo)
  "Fetch the event of the confirmed ECHO, which a limited sync skipped.
ECHO stays when the fetch fails."
  (let ((room-id (neoment-echo-room-id echo))
        (client neoment--client))
    (neoment-api-request
     'get (neoment-api-room-path room-id "event" (neoment-echo-event-id echo))
     :callback
     (lambda (result)
       (when-let* (((eq client neoment--client))
                   (event (plist-get result :ok))
                   (room (neoment-has-room room-id)))
         (when (neoment-events-handle-multiple room (list event))
           (neoment-client-mark-room-changed room-id)))))))

(defun neoment-events-recover-echoes (room)
  "Look for the events of ROOM's local echoes that a limited sync skipped.
An echo the server has not confirmed yet is marked, so that its event is
fetched once its id is known."
  (dolist (echo (neoment-echo-in-room (neoment-room-id room)))
    (if (neoment-echo-event-id echo)
        (neoment-events-fetch-echo echo)
      (setf (neoment-echo-missed echo) t))))

;;;; Handlers

(defvar neoment-events--timeline-limited nil
  "Non-nil while applying a sync timeline that has a gap before it.
Other users' thread replies then count as unread activity.")

(defvar neoment-events--state-block nil
  "Non-nil while applying the events of a state block.
A state block is the `state.events' of a sync, the `state' of a history
page or the fetched room state.  Its events update the room but add no
state message, and are not recorded as seen, so the same event still
adds its message when it later arrives in a timeline.")

(defvar neoment-events--account-data nil
  "Non-nil while applying the events of a room's account data block.
The marked unread flag is only read from there, so the same event
types in a timeline or state block do not change it.")

(defvar neoment-events--batch-ids nil
  "Hash set of ids of thread roots with a server count, or nil.
It holds the messages stored in the current batch that carry a positive
`unsigned.m.relations.m.thread.count'.  `neoment-events-handle-multiple'
binds it.  Such a count already includes the replies delivered in the
same batch.")

(defconst neoment-events--max-remembered-edits 8
  "Number of valid edits each message and reply quote remembers.
An untracked room keeps no raw events, and a quote of a message the room
does not store has none either: their remembered edits are what a revert
falls back to when the applied edit is redacted.")

(defun neoment-events--remember-edit (message edit-id ts new-content)
  "Remember the valid edit EDIT-ID of MESSAGE, sent at TS with NEW-CONTENT.
An entry with the same id is replaced.  The list stays sorted newest
first and keeps at most `neoment-events--max-remembered-edits' entries."
  (when (neoment-events--event-id-p edit-id)
    ;; A non-number timestamp would make every later sort fail.
    (let ((entries (cons (list :edit-id edit-id
                               :timestamp (if (numberp ts) ts 0)
                               :new-content new-content)
                         (seq-remove (lambda (entry)
                                       (equal (plist-get entry :edit-id) edit-id))
                                     (neoment-message-edits message)))))
      (setf (neoment-message-edits message)
            (seq-take (sort entries (lambda (a b)
                                      (> (plist-get a :timestamp)
                                         (plist-get b :timestamp))))
                      neoment-events--max-remembered-edits)))))

(defun neoment-events--forget-edit (message edit-id)
  "Forget the remembered edit EDIT-ID of MESSAGE.
Return non-nil when an entry was removed."
  (let* ((edits (neoment-message-edits message))
         (remaining (seq-remove (lambda (entry)
                                  (equal (plist-get entry :edit-id) edit-id))
                                edits)))
    (unless (= (length remaining) (length edits))
      (setf (neoment-message-edits message) remaining)
      t)))

(defun neoment-events--save-original (message)
  "Keep the version MESSAGE shows in its `original' slot, before a first edit."
  ;; A message restored from the cache already shows an edit that it did
  ;; not keep the original of: it has none to record.
  (unless (or (neoment-message-original message)
              (neoment-message-edit-data message))
    (setf (neoment-message-original message)
          (list :content (neoment-message-content message)
                :formatted-content (neoment-message-formatted-content message)
                :attachment (neoment-message-attachment message)
                :mentions (neoment-message-mentions message)
                :msgtype (neoment-message-msgtype message)))))

(defun neoment-events--restore-original (message)
  "Show the version of MESSAGE kept in its `original' slot, unedited."
  (let ((original (neoment-message-original message)))
    (setf (neoment-message-edit-data message) nil
          (neoment-message-content message) (plist-get original :content)
          (neoment-message-formatted-content message)
          (plist-get original :formatted-content)
          (neoment-message-attachment message) (plist-get original :attachment)
          (neoment-message-mentions message) (plist-get original :mentions)
          (neoment-message-msgtype message) (plist-get original :msgtype))))

(defun neoment-events--apply-edit (message new-content original-id timestamp edit-id)
  "Show NEW-CONTENT, the edit EDIT-ID sent at TIMESTAMP, on MESSAGE.
ORIGINAL-ID is the id of the edited event.  The first edit keeps the
version it replaces in the `original' slot, for `neoment-events--revert-edit'."
  (neoment-events--save-original message)
  (neoment-events--apply-new-content message new-content)
  (setf (neoment-message-edit-data message)
        (list :id original-id :timestamp timestamp)
        (neoment-message-id message) edit-id))

(defun neoment-events--remaining-edit (room message redacted-id)
  "Return the newest valid edit of MESSAGE in ROOM, except REDACTED-ID.
The result is a plist (:edit-id :timestamp :new-content), or nil.  A
tracked room scans its raw events, where redacted events have no
content and are never valid.  An untracked room keeps no raw events: it
uses the edits MESSAGE remembers."
  (if (not (neoment-room-is-tracked room))
      (seq-find (lambda (entry)
                  (not (equal (plist-get entry :edit-id) redacted-id)))
                (neoment-message-edits message))
    (let ((original-id (plist-get (neoment-message-edit-data message) :id))
          best)
      (maphash
       (lambda (id event)
         (let* ((content (alist-get 'content event))
                (relates (alist-get 'm.relates_to content)))
           (when (and (not (equal id redacted-id))
                      (equal (alist-get 'type event) "m.room.message")
                      (equal (alist-get 'rel_type relates) "m.replace")
                      (equal (alist-get 'event_id relates) original-id)
                      (neoment-events--new-content content)
                      (neoment-events--edit-allowed-p message event)
                      (neoment-events--same-sender-p
                       (alist-get 'sender event) (neoment-message-sender message))
                      (or (null best)
                          (> (or (alist-get 'origin_server_ts event) 0)
                             (or (alist-get 'origin_server_ts best) 0))))
             (setq best event))))
       (neoment-room-events room))
      (and best
           (list :edit-id (alist-get 'event_id best)
                 :timestamp (or (alist-get 'origin_server_ts best) 0)
                 :new-content (neoment-events--new-content
                               (alist-get 'content best)))))))

(defun neoment-events--revert-edit (room message redacted-id)
  "Revert MESSAGE of ROOM after its applied edit REDACTED-ID was redacted.
Show the newest remaining valid edit, else the original version.  Leave
MESSAGE unchanged when neither exists.  Return non-nil when it changed."
  (neoment-events--forget-edit message redacted-id)
  (let ((edit (neoment-events--remaining-edit room message redacted-id))
        (original (neoment-message-original message)))
    (cond
     (edit
      ;; MESSAGE already shows an edit: `apply-edit' keeps no new original.
      (neoment-events--reset-attachment message)
      (neoment-events--apply-edit
       message (plist-get edit :new-content)
       (plist-get (neoment-message-edit-data message) :id)
       (plist-get edit :timestamp)
       (plist-get edit :edit-id))
      t)
     (original
      (setf (neoment-message-id message)
            (plist-get (neoment-message-edit-data message) :id))
      (neoment-events--restore-original message)
      t))))

(defvar neoment-events--segment nil
  "The run of the timeline the page being applied belongs to.
A `neoment-segment' while a page of a room's detached window is
applied (its context, or an older or newer page of it), `live' while a
sync timeline, a missing messages page or a live history page is
applied, and nil otherwise.  See `neoment-room--note-page'.")

(defun neoment-events-timeline-ids (events)
  "Return the event ids of EVENTS, the timeline events of a page."
  (delq nil (mapcar (lambda (event)
                      (and (consp event)
                           (let ((id (alist-get 'event_id event)))
                             (and (neoment-events--event-id-p id) id))))
                    events)))

(defvar neoment-events--thread-page nil
  "Non-nil while applying events loaded only for a thread.
These are the replies of a thread relations page and a thread root
fetched or listed for a thread buffer.  They are applied as history,
and the messages they add are thread-only, see
`neoment-events--handle-message'.")

(defun neoment-events--resolved-message (room event)
  "Convert the message EVENT of ROOM, with the quote it replies to.
An untracked room resolves no reply: opening its buffer reloads history
as tracked, which resolves it then.  The local echo of a reply sent from
an untracked room has no quote until its event replaces it."
  (let* ((relates (neoment-events--get event 'content 'm.relates_to))
         (message (neoment-events-event-to-message (neoment-room-id room) event))
         (in-reply-to (neoment-events--get relates 'm.in_reply_to 'event_id)))
    (when (and (neoment-events--event-id-p in-reply-to)
               (neoment-room-is-tracked room)
               (not (eq (alist-get 'is_falling_back relates) t)))
      (setf (neoment-message-replying-to message)
            (neoment-events--reply-to room in-reply-to message)))
    message))

(defun neoment-events--handle-message (room event is-history)
  "Handle the message EVENT of ROOM.
IS-HISTORY is non-nil for paginated history.  Return non-nil when the
room changed.

A thread reply adds one to its loaded root's replies count unless the
root was stored in the same batch with a server count: that count
already includes the replies that existed when the server sent the
root.  A reply from a thread page (`neoment-events--thread-page')
never adds to the count, and neither does a reply from older history
whose root is thread-only: such a root's server count was read after
every reply that history can still deliver.  Otherwise the root of a
reply from older history is in its own page or not loaded yet, so only
a reply that a sync skipped adds to an earlier count.

While `neoment-events--thread-page' is non-nil, the new message is
stored as thread-only, and the room's last activity and unread
activity do not change."
  (let* ((content (alist-get 'content event))
         (relates (alist-get 'm.relates_to content))
         (event-ts (or (alist-get 'origin_server_ts event) 0))
         (encrypted (neoment-events--encrypted-p event))
         (poll-start (member (alist-get 'type event) neoment-events-poll-start-types)))
    (cond
     ;; An encrypted edit, reaction, poll response or verification step
     ;; applies to another event: it adds nothing before it is decrypted.
     ((and encrypted
           (or (assq 'state_key event)
               (neoment-events--encrypted-relation-p event)))
      nil)
     ;; Polls are never edited: a poll start replacing another adds nothing.
     ((and poll-start (equal (alist-get 'rel_type relates) "m.replace"))
      nil)
     ;; A server-redacted event has empty content but is still shown.  A
     ;; poll start has its question, or its text fallback, instead of a
     ;; `body', and an encrypted event has none.
     ((not (or (neoment-events--redacted-p event)
               encrypted
               (if poll-start
                   (neoment-events--poll-start-text content)
                 (stringp (alist-get 'body content)))))
      nil)
     ;; Edit
     ((equal (alist-get 'rel_type relates) "m.replace")
      (let* ((target-id (alist-get 'event_id relates))
             (target (neoment-room-get-message room target-id))
             (new-content (neoment-events--new-content content)))
        (cond
         ((null new-content) nil)
         ((null target)
          (neoment-events--add-pending room target-id event)
          (neoment-events--refresh-reply room target-id event)
          nil)
         ;; Polls are never edited.
         ((neoment-message-poll target) nil)
         ;; Nor is an encrypted message, in plaintext.
         ((not (neoment-events--edit-allowed-p target event)) nil)
         ;; Only the original sender may edit, and state is never edited.
         ((or (neoment-message-is-state target)
              (not (neoment-events--same-sender-p
                    (alist-get 'sender event) (neoment-message-sender target))))
          nil)
         ;; A redacted message keeps its redaction text, whatever order
         ;; the edit and the redaction arrive in.
         ((neoment-message-was-redacted target) nil)
         (t
          ;; Every valid edit is remembered, even one older than the
          ;; applied edit, so that redacting the applied edit can revert
          ;; to it in an untracked room.
          (neoment-events--remember-edit target (alist-get 'event_id event)
                                         event-ts new-content)
          (neoment-events--note-encrypted target event)
          ;; A placeholder shows it once it is decrypted, see
          ;; `neoment-events--fill-placeholder'.
          (unless (or (neoment-message-undecryptable target)
                      (and (neoment-message-edit-data target)
                           (>= (plist-get (neoment-message-edit-data target) :timestamp)
                               event-ts)))
            (neoment-events--apply-edit target new-content target-id event-ts
                                        (alist-get 'event_id event))
            t)))))
     (t
      (let ((message (neoment-events--resolved-message room event)))
        (when neoment-events--thread-page
          (setf (neoment-message-thread-only message) t))
        (neoment-room-add-message room message)
        (neoment-events--remove-echo room event)
        (when-let* ((neoment-events--batch-ids)
                    (count (neoment-events--get event 'unsigned 'm.relations
                                                'm.thread 'count))
                    ((and (integerp count) (> count 0))))
          (puthash (alist-get 'event_id event) t neoment-events--batch-ids))
        (unless (or is-history
                    (neoment-user-ignored-p (neoment-message-sender message)))
          (neoment-notify-add-candidate room message))
        ;; An ignored user's reply is hidden, so it is not counted.
        (when-let* (((not neoment-events--thread-page))
                    (root-id (neoment-message-thread-root-id message))
                    ((not (neoment-user-ignored-p (neoment-message-sender message))))
                    ((not (and neoment-events--batch-ids
                               (gethash root-id neoment-events--batch-ids))))
                    (root (neoment-room-get-message room root-id))
                    ((not (and is-history (neoment-message-thread-only root)))))
          (setf (neoment-message-thread-replies-count root)
                (1+ (or (neoment-message-thread-replies-count root) 0))))
        (when-let* ((replace (neoment-events--get event 'unsigned 'm.relations
                                                  'm.replace)))
          (neoment-events-handle room replace is-history))
        ;; A message redacted before it arrived is not new activity,
        ;; and neither is one loaded only for a thread.
        (unless (or (neoment-message-was-redacted message)
                    neoment-events--thread-page)
          (let ((id (alist-get 'event_id event))
                (age (neoment-events--get event 'unsigned 'age)))
            (neoment-room-set-last-activity room event-ts id age)
            (unless (or (equal (neoment-message-sender message) (neoment-user-id))
                        (neoment-user-ignored-p (neoment-message-sender message))
                        ;; In a limited timeline, main-timeline messages
                        ;; before this reply may be missing, so count it.
                        (and (neoment-message-thread-root-id message)
                             (not neoment-events--timeline-limited)))
              (neoment-room-set-unread-activity room event-ts id age))))
        t)))))

(defun neoment-events--fill-placeholder (room message event)
  "Show the decrypted EVENT in MESSAGE of ROOM, the placeholder of it.
What others did to it meanwhile is kept, and so are its place and its
quote.  Edits that were decrypted before it, and the votes of a poll,
are applied now."
  (let ((source (neoment-events-event-to-message (neoment-room-id room) event))
        (edit (car (neoment-message-edits message)))
        (id (alist-get 'event_id event)))
    (setf (neoment-message-content message) (neoment-message-content source)
          (neoment-message-formatted-content message)
          (neoment-message-formatted-content source)
          (neoment-message-attachment message) (neoment-message-attachment source)
          (neoment-message-mentions message) (neoment-message-mentions source)
          (neoment-message-msgtype message) (neoment-message-msgtype source)
          (neoment-message-is-sticker message) (neoment-message-is-sticker source)
          (neoment-message-poll message) (neoment-message-poll source)
          (neoment-message-undecryptable message) nil)
    ;; Polls are never edited.
    (when (and edit (not (neoment-message-poll message)))
      (neoment-events--apply-edit message (plist-get edit :new-content) id
                                  (plist-get edit :timestamp)
                                  (plist-get edit :edit-id)))
    (when-let* ((pending (gethash id (neoment-room-pending-events room))))
      (remhash id (neoment-room-pending-events room))
      (neoment-events-handle-multiple room pending t))))

(defun neoment-events-apply-decrypted (room event decrypted)
  "Apply DECRYPTED, the type and content of the encrypted EVENT, to ROOM.
EVENT was applied before, so this is no new activity.  Return `unsupported'
when it is not accepted, else t when ROOM changed."
  (let* ((id (alist-get 'event_id event))
         (message (neoment-room-get-message room id))
         (decrypted (neoment-events-decrypted-event event decrypted)))
    (cond
     ((null decrypted) 'unsupported)
     (t
      (when (neoment-room-is-tracked room)
        (puthash id decrypted (neoment-room-events room)))
      (if (neoment-events--encrypted-relation-p event)
          (and (neoment-events--dispatch room decrypted t) t)
        (when (and message (neoment-message-undecryptable message))
          (neoment-events--fill-placeholder room message decrypted)
          t))))))

(defun neoment-events--apply-redaction (room-id message redacts event)
  "Replace MESSAGE (REDACTS in ROOM-ID) by the text of redaction EVENT."
  (let ((text (neoment-events--redaction-text
               room-id
               (neoment-message-sender message)
               (alist-get 'sender event)
               (neoment-events--get event 'content 'reason))))
    (setf (neoment-message-content message) text
          (neoment-message-formatted-content message) text
          (neoment-message-was-redacted message) t
          (neoment-message-undecryptable message) nil
          (neoment-message-attachment message) nil
          ;; A message that arrives redacted has no mentions or msgtype either.
          (neoment-message-mentions message) nil
          (neoment-message-msgtype message) nil
          ;; Drop any applied edit, so the message is not
          ;; shown as edited and keeps its original id.
          (neoment-message-edit-data message) nil
          (neoment-message-edits message) nil
          (neoment-message-poll message) nil
          (neoment-message-id message) redacts)))

(defun neoment-events--redact-message (room redacts event)
  "Replace the message REDACTS of ROOM by the text of redaction EVENT.
Return the message, or nil when ROOM does not store it."
  (let ((message (neoment-room-get-message room redacts)))
    (when message
      (neoment-events--apply-redaction (neoment-room-id room) message redacts event))
    message))

(defun neoment-events--remove-reaction (message reaction-id &optional key)
  "Remove the reaction REACTION-ID from MESSAGE.  Return non-nil when removed.
Search only under KEY when it is non-nil, else under every key.  A key
whose list becomes empty is dropped; the other keys keep their order."
  (let ((removed nil))
    (setf (neoment-message-reactions message)
          (delq
           nil
           (mapcar
            (lambda (pair)
              (if (and (or (null key) (equal (car pair) key))
                       (assoc reaction-id (cdr pair)))
                  (let ((remaining (seq-remove (lambda (r) (equal (car r) reaction-id))
                                               (cdr pair))))
                    (setq removed t)
                    (unless remaining
                      (setf (neoment-message-reaction-shortcodes message)
                            (assoc-delete-all (car pair)
                                              (neoment-message-reaction-shortcodes message))))
                    (and remaining (cons (car pair) remaining)))
                pair))
            (neoment-message-reactions message))))
    removed))

(defconst neoment-events--shortcode-invalid-regexp
  "[\x0-\x1f\u007f-\u009f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]"
  "Match a character a reaction shortcode must not hold.
That is a C0 or C1 control, DEL, or a bidi control character.")

(defun neoment-events--reaction-shortcode (content)
  "Return the valid shortcode of the reaction CONTENT, or nil.
It is `shortcode', else `com.beeper.reaction.shortcode', trimmed.  A
value that is not a string, is empty or holds a control character is
ignored: C0, DEL, C1, or a bidi control that could reorder the reaction
line."
  (seq-some (lambda (field)
              (let ((value (alist-get field content)))
                (when (stringp value)
                  (setq value (string-trim value))
                  (and (not (string-empty-p value))
                       (not (string-match-p neoment-events--shortcode-invalid-regexp value))
                       value))))
            '(shortcode com.beeper.reaction.shortcode)))

(defun neoment-events--record-shortcode (message key content)
  "Record on MESSAGE the shortcode of the reaction CONTENT under KEY.
Only mxc keys get one, and the first shortcode recorded for a key wins."
  (when-let* (((neoment-events-mxc-p key))
              ((not (assoc key (neoment-message-reaction-shortcodes message))))
              (shortcode (neoment-events--reaction-shortcode content)))
    (setf (neoment-message-reaction-shortcodes message)
          (append (neoment-message-reaction-shortcodes message)
                  (list (cons key shortcode))))))

(defun neoment-events--handle-redaction (room event)
  "Handle the redaction EVENT of ROOM.  Return non-nil when it changed.
The target is the first valid id among the top-level `redacts' and
`content.redacts'.  A redaction without one is ignored."
  (let* ((redacts (seq-find #'neoment-events--event-id-p
                            (list (alist-get 'redacts event)
                                  (neoment-events--get event 'content 'redacts))))
         (target (and redacts (gethash redacts (neoment-room-events room)))))
    ;; Never notify with a redacted message, even in an untracked room
    ;; whose raw events are not kept.
    (when redacts
      (neoment-decrypt-forget room redacts)
      (when-let* ((original (neoment-events-encrypted-original target)))
        (setf (alist-get 'content original) nil))
      (neoment-notify-forget-candidate room redacts)
      ;; A room pack is state, never a timeline message, so this does
      ;; not change what the rest decides.
      (neoment-events--remove-redacted-pack room redacts))
    (cond
     ((null redacts) nil)
     ;; The target was seen only in a state block, which adds no message:
     ;; there is nothing to redact, and keeping the redaction pending
     ;; would keep it forever.
     ((and (null target) (gethash redacts (neoment-room-state-ids room)))
      nil)
     ;; REDACTS may also be the edit shown by the quote of a message
     ;; that is not loaded: revert that quote.
     ((and (null target) (neoment-room-is-tracked room))
      (neoment-events--add-pending room redacts event)
      (neoment-events--refresh-reply room redacts event)
      (neoment-events--revert-reply-edit room redacts)
      nil)
     ;; An untracked room keeps no raw events, only its last message:
     ;; redact that message when it is the target, or drop it when the
     ;; target is its applied edit, as a tracked room does.  The target
     ;; cannot arrive later, so nothing is kept pending.  A quote of the
     ;; kept message shows that message, so only the quote of a message
     ;; the room does not keep follows the redaction.  When REDACTS is
     ;; neither the kept message nor its applied edit, it may be a
     ;; reaction on the kept message, removed as a tracked room does, or
     ;; the edit shown by a quote: revert that quote.
     ((null target)
      (let* ((message (neoment-room-find-message room redacts))
             (changed
              (cond
               ;; REDACTS may be a response to or the end of the kept poll.
               ((and (null message)
                     (seq-some (lambda (kept)
                                 (neoment-events--remove-poll-record kept redacts))
                               (hash-table-values (neoment-room-messages room))))
                t)
               ;; REDACTS may be a reaction on the kept message.
               ((and (null message)
                     (seq-some (lambda (kept)
                                 (neoment-events--remove-reaction kept redacts))
                               (hash-table-values (neoment-room-messages room))))
                t)
               ((null message)
                ;; An edit that was not applied changes nothing shown,
                ;; but a later revert must never bring it back.
                (dolist (kept (hash-table-values (neoment-room-messages room)))
                  (neoment-events--forget-edit kept redacts))
                (neoment-events--revert-reply-edit room redacts)
                nil)
               ((neoment-message-was-redacted message) nil)
               ((equal (neoment-message-effective-id message) redacts)
                (neoment-events--redact-message room redacts event)
                t)
               (t (neoment-events--revert-edit room message redacts)))))
        (unless message
          (neoment-events--refresh-reply room redacts event))
        changed))
     ((null (alist-get 'content target)) nil)
     ((member (alist-get 'type target) neoment-events--redactable-state-types)
      ;; The target event is now empty, so it is not redacted twice.
      (setf (alist-get 'content target) nil)
      (and (neoment-events--redact-message room redacts event) t))
     ((member (alist-get 'type target)
              (append '("m.room.message" "m.sticker" "m.room.encrypted")
                      neoment-events-poll-start-types))
      (let ((relates (neoment-events--get target 'content 'm.relates_to))
            (changed t))
        (cond
         ((not (equal (alist-get 'rel_type relates) "m.replace"))
          ;; An encrypted reaction or poll response has no message.
          (setq changed (and (neoment-events--redact-message room redacts event) t)))
         ;; An edit without a valid target was never applied, so
         ;; redacting it changes nothing shown.
         ((not (neoment-events--event-id-p (alist-get 'event_id relates)))
          (setq changed nil))
         (t
          (let* ((edited-id (alist-get 'event_id relates))
                 (edited (neoment-room-get-message room edited-id)))
            ;; Whether or not it was applied, a redacted edit is never
            ;; shown again, even after the room is untracked.
            (when edited
              (neoment-events--forget-edit edited redacts))
            ;; Only the applied edit reverts the message: one from the
            ;; message's own sender, never of a state message, and never
            ;; of a redacted message (whose redaction placeholder must
            ;; stay).  Redacting any other edit changes nothing shown.
            (setq changed
                  (and edited
                       (not (neoment-message-is-state edited))
                       (not (neoment-message-was-redacted edited))
                       (neoment-events--same-sender-p
                        (alist-get 'sender target) (neoment-message-sender edited))
                       (equal (neoment-message-id edited) redacts)
                       (neoment-events--revert-edit room edited redacts))))))
        ;; The target event is now empty, so it is not redacted twice.
        (setf (alist-get 'content target) nil)
        changed))
     ((member (alist-get 'type target)
              (append neoment-events-poll-response-types neoment-events-poll-end-types))
      (let* ((poll-id (neoment-events--get target 'content 'm.relates_to 'event_id))
             (message (and (neoment-events--event-id-p poll-id)
                           (neoment-room-get-message room poll-id))))
        (setf (alist-get 'content target) nil)
        (and message (neoment-events--remove-poll-record message redacts))))
     ((equal (alist-get 'type target) "m.reaction")
      (let* ((relates (neoment-events--get target 'content 'm.relates_to))
             (key (alist-get 'key relates))
             (message (neoment-room-get-message room (alist-get 'event_id relates))))
        (setf (alist-get 'content target) nil)
        (and message (neoment-events--remove-reaction message redacts key)))))))

(defun neoment-events--receipt (room stored ts event-id)
  "Return the read receipt of ROOM on EVENT-ID sent at TS.
Record the event's own timestamp when it is loaded, or when STORED, the
current receipt, is on the same event and knows it.  It keeps a receipt
moved back to an older event from counting as read once that event is
no longer loaded."
  (let ((event-ts (or (neoment-room-event-timestamp room event-id)
                      (and (equal event-id (plist-get stored :event-id))
                           (plist-get stored :event-ts)))))
    (append (list :ts ts :event-id event-id)
            (and event-ts (list :event-ts event-ts)))))

(defun neoment-events--merge-member-receipt (room user thread event-id ts)
  "Merge USER's receipt on EVENT-ID at TS in THREAD into ROOM's receipts.
THREAD is \"main\" or a root id.  The kept receipt is replaced only when
TS is greater than its ts, or when either ts is missing.  A receipt
stored locally when it was sent is always replaced.  Return non-nil when
the kept receipt changed."
  (let* ((all (neoment-room-receipts room))
         (users (or (gethash thread all)
                    (puthash thread (make-hash-table :test 'equal) all)))
         (stored (gethash user users))
         (stored-ts (plist-get stored :ts)))
    (when (or (null stored)
              (not (numberp ts))
              (not (numberp stored-ts))
              (plist-get stored :is-local)
              (> ts stored-ts))
      (let ((receipt (neoment-events--receipt room stored ts event-id)))
        (unless (equal receipt stored)
          (puthash user receipt users)
          t)))))

(defun neoment-events--handle-receipt (room event)
  "Handle the `m.receipt' EVENT of ROOM.
The current user's main receipt sets the room's read receipt.  Every
user's `m.read' and `m.read.private' receipt is also kept per thread in
the room's receipts.  Return non-nil when the read receipt changed, or
when a kept receipt changed in a tracked room."
  (let* ((user (neoment-user-id))
         (stored (neoment-room-read-receipt room))
         (last (or stored (list :ts 0 :event-id nil)))
         (newest (if (plist-get last :is-local) -1 (or (plist-get last :ts) 0)))
         (changed nil)
         (members-changed nil))
    (dolist (by-event (alist-get 'content event))
      (let ((event-id (symbol-name (car by-event))))
        (dolist (by-type (cdr by-event))
          (dolist (by-user (cdr by-type))
            (let* ((data (cdr by-user))
                   (thread (alist-get 'thread_id data))
                   (ts (alist-get 'ts data)))
              (when (and (memq (car by-type) '(m.read m.read.private))
                         (or (null thread) (stringp thread))
                         (neoment-events--merge-member-receipt
                          room (symbol-name (car by-user)) (or thread "main")
                          event-id ts))
                (setq members-changed t))
              (when (and (equal (symbol-name (car by-user)) user)
                         (or (null thread) (equal thread "main")))
                (cond
                 ((and (numberp ts) (> ts newest))
                  (setq newest ts
                        last (neoment-events--receipt room stored ts event-id)
                        changed t))
                 ((and (not (numberp ts))
                       (not (equal event-id (plist-get last :event-id))))
                  (setq last (neoment-events--receipt
                              room stored (plist-get last :ts) event-id)
                        changed t)))))))))
    (when changed
      (neoment-room-set-read-receipt room last))
    (or changed
        (and members-changed (neoment-room-is-tracked room) t))))

(defun neoment-events--aliases (content)
  "Return the non-empty aliases of the `m.room.canonical_alias' CONTENT.
The canonical alias comes first, followed by the alternative aliases."
  (neoment-canonical-alias-list (neoment-canonical-alias-from-content content)))

(defun neoment-events-set-canonical-alias (room content)
  "Record the `m.room.canonical_alias' CONTENT as the addresses of ROOM.
Both the published addresses (`neoment-room-canonical-alias') and the
flat alias list (`neoment-room-aliases') are set.  Return the list."
  (let* ((canonical (neoment-canonical-alias-from-content content))
         (aliases (neoment-canonical-alias-list canonical)))
    (setf (neoment-room-canonical-alias room) canonical
          (neoment-room-aliases room) aliases)
    aliases))

(defun neoment-events--handle-canonical-alias (room event &optional is-history)
  "Handle the `m.room.canonical_alias' EVENT of ROOM.
IS-HISTORY is non-nil for paginated history.  The state message is then
still added, but the aliases of ROOM are left unchanged.  The explicit
name of ROOM is never changed: the display name derives the alias.
No state message is added for an event of a state block."
  (let* ((content (alist-get 'content event))
         (aliases (if is-history
                      (neoment-events--aliases content)
                    (neoment-events-set-canonical-alias room content)))
         (sender (neoment-display-name (alist-get 'sender event)
                                      (neoment-room-id room))))
    (neoment-events--add-state-message
     room event (if aliases
                    (format "%s set the room aliases to %s"
                            sender (string-join aliases ", "))
                  (format "%s removed the room aliases" sender)))
    t))

(defun neoment-events--add-state-message (room event text &optional pinned-id)
  "Add the state message TEXT of EVENT to ROOM.
Nothing is added for an event of a state block.  The message counts as
redacted when EVENT arrived redacted.  PINNED-ID, when non-nil, is the
id of the message a pin notice refers to, see `neoment-message-pinned-id'."
  (unless neoment-events--state-block
    (let ((message (neoment-events--state-message event text)))
      (when (neoment-events--redacted-state-p event)
        (setf (neoment-message-was-redacted message) t))
      (when pinned-id
        (setf (neoment-message-pinned-id message) pinned-id))
      (neoment-room-add-message room message))))

(defun neoment-events-pinned-from-content (content)
  "Return the pinned event ids of the `m.room.pinned_events' CONTENT.
Only the strings of its `pinned' list are kept, in order, without
repeats.  A missing `pinned', or one that is not a list, gives nil."
  (let ((pinned (and (consp content) (alist-get 'pinned content)))
        (result nil))
    (when (or (vectorp pinned) (and (consp pinned) (proper-list-p pinned)))
      (seq-doseq (id pinned)
        (when (and (stringp id) (not (member id result)))
          (push id result))))
    (nreverse result)))

(defun neoment-events-pinned-diff (old new)
  "Return (ADDED . REMOVED) between the pinned event id lists OLD and NEW.
ADDED holds the ids of NEW missing from OLD, and REMOVED the ids of OLD
missing from NEW, both in list order."
  (cons (seq-remove (lambda (id) (member id old)) new)
        (seq-remove (lambda (id) (member id new)) old)))

(defun neoment-events-toggle-pinned (pinned id &optional alias)
  "Return the pinned event id list PINNED with ID toggled.
ALIAS is another id of the same message, such as the id of its edit.
When ID or ALIAS is present, every one present is removed; otherwise ID
is appended."
  (if (or (member id pinned) (and alias (member alias pinned)))
      (seq-remove (lambda (pin) (or (equal pin id) (equal pin alias))) pinned)
    (append pinned (list id))))

(defun neoment-events-pinned-content (pinned)
  "Return the `m.room.pinned_events' content for the id list PINNED.
The list is a vector, so that an empty one is sent as a JSON array."
  `((pinned . ,(vconcat pinned))))

(defun neoment-events--pinned-text (room-id event old new)
  "Return (TEXT . PINNED-ID) of the pin notice of EVENT in ROOM-ID.
OLD and NEW are the pinned event id lists before and after EVENT.
PINNED-ID is the one id added or removed, or nil when the change is
anything else."
  (let* ((sender (neoment-display-name (alist-get 'sender event) room-id))
         (diff (neoment-events-pinned-diff old new))
         (added (car diff))
         (removed (cdr diff)))
    (cond
     ((and (= (length added) 1) (null removed))
      (cons (format "%s pinned a message" sender) (car added)))
     ((and (= (length removed) 1) (null added))
      (cons (format "%s unpinned a message" sender) (car removed)))
     (t (cons (format "%s changed the pinned messages" sender) nil)))))

(defun neoment-events--handle-pinned (room event is-history)
  "Handle the `m.room.pinned_events' EVENT of ROOM.
IS-HISTORY is non-nil for paginated history, which leaves the pinned
events of ROOM unchanged but still adds the notice.  The old list is
the `prev_content' of EVENT when present, else the stored list for a
live event and none for history.  Return non-nil when ROOM changed."
  (when (equal (alist-get 'state_key event) "")
    (let* ((unsigned (alist-get 'unsigned event))
           (prev (or (assq 'prev_content unsigned)
                     (assq 'prev_content event)))
           (old (cond (prev (neoment-events-pinned-from-content (cdr prev)))
                      (is-history nil)
                      (t (neoment-room-pinned-events room))))
           (new (neoment-events-pinned-from-content (alist-get 'content event)))
           (changed (neoment-events--set-room-state
                     room event is-history #'neoment-room-pinned-events
                     (lambda (r v) (setf (neoment-room-pinned-events r) v))
                     (lambda () new))))
      (if neoment-events--state-block
          changed
        (let ((text (neoment-events--pinned-text
                     (neoment-room-id room) event old new)))
          (neoment-events--add-state-message room event (car text) (cdr text))
          t)))))

(defun neoment-events--room-state-text (room-id event)
  "Return the state message text of the room state EVENT of ROOM-ID, or nil.
EVENT is an `m.room.name', `m.room.topic', `m.room.avatar' or
`m.room.tombstone' event.  The name and topic are shown on one line,
and a blank one counts as removed.  A name, topic or avatar event that
arrived redacted shows the text of a redacted message instead."
  (let ((sender (neoment-display-name (alist-get 'sender event) room-id))
        (content (alist-get 'content event)))
    (pcase (alist-get 'type event)
      ((guard (neoment-events--redacted-state-p event))
       (let ((because (neoment-events--get event 'unsigned 'redacted_because)))
         (neoment-events--redaction-text
          room-id
          (alist-get 'sender event)
          (alist-get 'sender because)
          (neoment-events--get because 'content 'reason))))
      ("m.room.name"
       (if-let* ((name (neoment-events--single-line (alist-get 'name content))))
           (format "%s set the room name to %s" sender name)
         (format "%s removed the room name" sender)))
      ("m.room.topic"
       (if-let* ((topic (neoment-events--single-line (alist-get 'topic content))))
           (format "%s set the room topic to %s" sender topic)
         (format "%s removed the room topic" sender)))
      ("m.room.avatar"
       (if (neoment-events--non-empty-string (alist-get 'url content))
           (format "%s changed the room avatar" sender)
         (format "%s removed the room avatar" sender)))
      ("m.room.tombstone"
       (format "%s upgraded the room" sender)))))

;;;; Calls

(defun neoment-events--forget-room-calls (room)
  "Clear the 1:1 call table of ROOM, which stopped being tracked."
  (clrhash (neoment-room-calls room)))

(defun neoment-events--call-id (event)
  "Return the `call_id' of the call EVENT when it is a non-empty string."
  (let ((content (alist-get 'content event)))
    (and (consp content)
         (neoment-events--non-empty-string (alist-get 'call_id content)))))

(defun neoment-events--call-duration (ms)
  "Return the call duration MS, in milliseconds, as text.
Under a minute it is whole seconds, rounded down and never negative.
From a minute on it is minutes, with half a minute rounding up."
  (let ((ms (max 0 (truncate ms))))
    (if (< ms 60000)
        (format "%d sec" (/ ms 1000))
      (format "%d min" (/ (+ ms 30000) 60000)))))

(defun neoment-events--call-video-p (content)
  "Return non-nil when the `m.call.invite' CONTENT offers video.
Its `offer.sdp' must be a string with a line starting with \"m=video\"."
  (let* ((offer (and (consp content) (alist-get 'offer content)))
         (sdp (and (consp offer) (alist-get 'sdp offer))))
    (and (stringp sdp)
         (string-match-p "^m=video" sdp))))

(defun neoment-events--call-text (room event)
  "Return the timeline text of the call EVENT of ROOM, or nil.
EVENT is an `m.call.invite', `m.call.hangup' or `m.call.reject' event;
an `m.call.answer' or an event without a valid `call_id' gives nil.
One that arrived redacted shows the text of a redacted message.  A
hangup reads the call table of ROOM, see `neoment-room-calls'."
  (let* ((room-id (neoment-room-id room))
         (sender-id (alist-get 'sender event))
         (sender (neoment-display-name sender-id room-id))
         (content (alist-get 'content event))
         (call-id (neoment-events--call-id event)))
    (cond
     ((neoment-events--redacted-state-p event)
      (let ((because (neoment-events--get event 'unsigned 'redacted_because)))
        (neoment-events--redaction-text
         room-id sender-id (alist-get 'sender because)
         (neoment-events--get because 'content 'reason))))
     ((not call-id) nil)
     (t
      (pcase (alist-get 'type event)
        ("m.call.invite"
         (format (if (neoment-events--call-video-p content)
                     "%s started a video call"
                   "%s started a voice call")
                 sender))
        ("m.call.hangup"
         (let* ((call (gethash call-id (neoment-room-calls room)))
                (caller (or (plist-get call :caller) sender-id))
                (answer-ts (plist-get call :answer-ts)))
           (cond
            ((or (equal (alist-get 'reason content) "invite_timeout")
                 (and (plist-get call :caller)
                      (equal caller sender-id)
                      (not answer-ts)))
             (format "Missed call from %s"
                     (neoment-display-name caller room-id)))
            (answer-ts
             (format "Call ended, %s"
                     (neoment-events--call-duration
                      (- (neoment-events--timestamp event) answer-ts))))
            (t (format "%s ended the call" sender)))))
        ("m.call.reject"
         (format "%s declined the call" sender)))))))

(defun neoment-events--record-call (room event)
  "Update the call table of ROOM with the call EVENT.
An invite or an answer records its call; a hangup or a reject drops
it.  An event without a valid `call_id' changes nothing."
  (when-let* ((call-id (neoment-events--call-id event)))
    (let* ((calls (neoment-room-calls room))
           (call (gethash call-id calls)))
      (pcase (alist-get 'type event)
        ("m.call.invite"
         (puthash call-id
                  (thread-first call
                                (plist-put :caller (alist-get 'sender event))
                                (plist-put :invite-ts
                                           (neoment-events--timestamp event)))
                  calls))
        ("m.call.answer"
         (puthash call-id
                  (plist-put call :answer-ts (neoment-events--timestamp event))
                  calls))
        ((or "m.call.hangup" "m.call.reject")
         (remhash call-id calls))))))

(defun neoment-events--handle-call (room event)
  "Handle the 1:1 call EVENT of ROOM.
Only a tracked room records the call and keeps its message.  Return
non-nil when a timeline message was added."
  (when (neoment-room-is-tracked room)
    (let ((text (neoment-events--call-text room event)))
      (neoment-events--record-call room event)
      (when (and text (not neoment-events--state-block))
        (neoment-events--add-state-message room event text)
        t))))

(defconst neoment-events--call-member-default-expires (* 4 60 60 1000)
  "Lifetime in ms of a call member session without a number `expires'.")

(defun neoment-events--call-member-expiry (event)
  "Return the expiry time in ms of the call member EVENT, or nil.
A content with a `memberships' array is the legacy format: its expiry
is the latest one of its memberships, each `expires_ts', or its
`created_ts' (else the `origin_server_ts' of EVENT) plus `expires'.
Any other non-empty object is a session: `created_ts' (else
`origin_server_ts', else now) plus `expires', or plus
`neoment-events--call-member-default-expires'.  An empty content, an
empty `memberships' or a session whose `application' is a string
other than \"m.call\" gives nil."
  (let* ((content (alist-get 'content event))
         (event-ts (alist-get 'origin_server_ts event))
         (event-ts (and (numberp event-ts) event-ts)))
    (when (and (consp content) (proper-list-p content))
      (if (assq 'memberships content)
          (let ((memberships (alist-get 'memberships content))
                (latest nil))
            (when (or (vectorp memberships) (proper-list-p memberships))
              (seq-doseq (membership memberships)
                (when (consp membership)
                  (let* ((expires-ts (alist-get 'expires_ts membership))
                         (created (alist-get 'created_ts membership))
                         (base (if (numberp created) created event-ts))
                         (expires (alist-get 'expires membership))
                         (expiry (cond ((numberp expires-ts) expires-ts)
                                       ((and base (numberp expires))
                                        (+ base expires)))))
                    (when (and expiry (or (null latest) (> expiry latest)))
                      (setq latest expiry))))))
            latest)
        (let ((application (alist-get 'application content))
              (created (alist-get 'created_ts content))
              (expires (alist-get 'expires content)))
          (unless (and (stringp application) (not (equal application "m.call")))
            (+ (cond ((numberp created) created)
                     (event-ts)
                     (t (neoment--now-ms)))
               (if (numberp expires)
                   expires
                 neoment-events--call-member-default-expires))))))))

(defun neoment-events--handle-call-member (room event is-history)
  "Update the group call members of ROOM from the call member EVENT.
Nothing changes for paginated history (IS-HISTORY non-nil) or a state
key that is not a string.  A member without a future expiry is
removed, and so are the other members that have expired.  Return
non-nil when whether ROOM has an active call changed."
  (let ((key (alist-get 'state_key event)))
    (unless (or is-history (not (stringp key)))
      (let* ((now (neoment--now-ms))
             (before (neoment-room-call-active-p room now))
             (expiry (neoment-events--call-member-expiry event))
             (members (neoment-room-call-members room)))
        (if (and expiry (> expiry now))
            (puthash key expiry members)
          (remhash key members))
        (neoment-room-prune-call-members room now)
        (not (eq before (neoment-room-call-active-p room now)))))))

(defun neoment-events--set-room-state (room event is-history getter setter compute)
  "Set a state slot of ROOM from the state EVENT, which adds no message.
GETTER and SETTER read and write the slot, and COMPUTE returns its new
value.  Nothing changes for paginated history (IS-HISTORY non-nil) or a
state key other than \"\".  Return non-nil when the slot changed."
  (unless (or is-history (not (equal (alist-get 'state_key event) "")))
    (let ((value (funcall compute)))
      (unless (equal value (funcall getter room))
        (funcall setter room value)
        t))))

(defvar neoment-events--room-pack-fetches
  (make-hash-table :test 'eq :weakness 'key)
  "Room struct -> pack changes seen while its packs are being fetched.
A room is a key while a fetch of its whole state is in flight, see
`neoment-events-room-pack-fetch-start'; the value lists, newest first,
functions that replay the live pack changes that arrived meanwhile.")

(defun neoment-events-room-pack-fetch-start (room)
  "Record that the whole state of ROOM is being fetched for its packs.
Until `neoment-events-room-pack-fetch-end', live pack changes that
cannot apply because the packs of ROOM are unknown are kept."
  (when (eq (gethash room neoment-events--room-pack-fetches 'none) 'none)
    (puthash room nil neoment-events--room-pack-fetches)))

(defun neoment-events-room-pack-fetch-end (room)
  "End the pack fetch of ROOM and return the changes kept meanwhile.
They are functions of no argument, oldest first, to call once the
fetched packs are installed, as those are older than the changes."
  (prog1 (reverse (gethash room neoment-events--room-pack-fetches))
    (remhash room neoment-events--room-pack-fetches)))

(defun neoment-events--keep-pack-change (room function)
  "Keep FUNCTION to replay when the pack fetch of ROOM lands.
Return non-nil when a fetch is in flight, so FUNCTION was kept."
  (let ((pending (gethash room neoment-events--room-pack-fetches 'none)))
    (unless (eq pending 'none)
      (puthash room (cons function pending) neoment-events--room-pack-fetches)
      t)))

(defun neoment-events--set-room-pack (room event is-history &optional complete)
  "Set or remove the image pack of ROOM from the `im.ponies.room_emotes' EVENT.
Nothing changes for paginated history (IS-HISTORY non-nil) or a state
key that is not a string.  An empty content, one that is not an object,
or an EVENT that arrived redacted removes the pack of that state key;
any other content becomes the pack, with the id of EVENT.  The event
adds no message.
While the packs of ROOM are unknown, one event cannot tell the others,
so nothing changes unless COMPLETE is non-nil, given when EVENT comes
with the whole room state: the packs then become known.  While a fetch
of that state is in flight, EVENT is kept and applied on top of the
fetched state, see `neoment-events-room-pack-fetch-start'.  Return
non-nil when the packs changed."
  (let ((key (alist-get 'state_key event))
        (content (neoment-client--json-object (alist-get 'content event))))
    (when (and (not is-history) (stringp key) (not complete)
               (not (neoment-room-image-packs-known-p room)))
      (neoment-events--keep-pack-change
       room (lambda () (neoment-events--set-room-pack room event nil))))
    (unless (or is-history (not (stringp key))
                (and (not complete)
                     (not (neoment-room-image-packs-known-p room))))
      (let* ((old (neoment-room-image-packs room))
             (packs (if (listp old) old nil))
             (entry (cons key (list :event-id (alist-get 'event_id event)
                                    :content content)))
             (new (cond
                   ((or (null content) (neoment-events--redacted-p event))
                    (seq-remove (lambda (pair) (equal (car pair) key)) packs))
                   ;; A replaced pack keeps its place.
                   ((assoc key packs)
                    (mapcar (lambda (pair) (if (equal (car pair) key) entry pair))
                            packs))
                   (t (append packs (list entry))))))
        (unless (equal new old)
          (setf (neoment-room-image-packs room) new)
          t)))))

(defun neoment-events--remove-redacted-pack (room redacts)
  "Remove the image pack of ROOM set by the event REDACTS.
While the packs of ROOM are unknown and being fetched, the redaction is
kept and applied on top of the fetched state.  Return non-nil when a
pack was removed."
  (let ((packs (neoment-room-image-packs room)))
    (unless (neoment-room-image-packs-known-p room)
      (neoment-events--keep-pack-change
       room (lambda () (neoment-events--remove-redacted-pack room redacts))))
    (when (and (consp packs)
               (seq-some (lambda (pair)
                           (equal (plist-get (cdr pair) :event-id) redacts))
                         packs))
      (setf (neoment-room-image-packs room)
            (seq-remove (lambda (pair)
                          (equal (plist-get (cdr pair) :event-id) redacts))
                        packs))
      t)))

(defun neoment-events-apply-fetched-create (room event)
  "Apply the fetched `m.room.create' EVENT to ROOM.
EVENT is the whole event, or an alist holding only its `content' when
the server ignored `format=event'.  Make the creators of ROOM known and
set them, its room type, its room version and its predecessor.  Return
a plist (:creators-changed B :type-changed B :version-changed B
:predecessor-changed B)."
  (let* ((content (alist-get 'content event))
         (creators (neoment-creators-from-create-event event))
         (room-type (neoment-room-type-from-create-content content))
         (version (neoment-room-version-from-create-content content))
         (predecessor (neoment-room-predecessor-from-create-event event))
         (creators-changed (not (equal creators (neoment-room-creators room))))
         (type-changed (not (equal room-type (neoment-room-room-type room))))
         (version-changed (not (equal version (neoment-room-room-version room))))
         (predecessor-changed
          (not (equal predecessor (neoment-room-predecessor room)))))
    (setf (neoment-room-creators-known room) t
          (neoment-room-creators room) creators
          (neoment-room-room-type room) room-type
          (neoment-room-room-version room) version
          (neoment-room-predecessor room) predecessor)
    (list :creators-changed creators-changed
          :type-changed type-changed
          :version-changed version-changed
          :predecessor-changed predecessor-changed)))

(defun neoment-events--space-child-via-p (via)
  "Return non-nil when VIA is a valid `via' of an `m.space.child' event.
It must be a non-empty JSON array, which decodes to a proper list
holding at least one string; an object decodes to an alist, which
holds none."
  (and (consp via) (proper-list-p via) (seq-some #'stringp via) t))

(defun neoment-events-known-p (room id)
  "Return non-nil when the timeline event ID of ROOM was already handled."
  (if (neoment-room-is-tracked room)
      (gethash id (neoment-room-events room))
    (neoment-room-seen-event-id-p room id)))

(defun neoment-events-handle (room event &optional is-history)
  "Apply EVENT to ROOM.
IS-HISTORY is non-nil for paginated history.  It turns off
notifications and keeps the current state of ROOM unchanged: state
events from history only add their timeline messages.  An encrypted
event is decrypted later.  Return non-nil when the room changed in a way
that needs a re-render."
  (let ((id (alist-get 'event_id event)))
    ;; Before the duplicate check, so that an event seen again still
    ;; fills in a missing fully read timestamp.
    (neoment-room-record-fully-read-event room event)
    (if (and id (not neoment-events--state-block)
             (neoment-events-known-p room id))
        ;; The room timeline reached a message loaded only for a thread:
        ;; it is part of the room's history from now on.
        (when-let* (((not neoment-events--thread-page))
                    ((neoment-room-is-tracked room))
                    (message (neoment-room-get-message room id))
                    ((neoment-message-thread-only message)))
          (setf (neoment-message-thread-only message) nil)
          t)
      (when id
        (cond
         ;; A state block event is only known, so that a redaction of it
         ;; is dropped instead of waiting for it forever.  It is not
         ;; recorded as seen, so it still adds its message later.
         (neoment-events--state-block
          (when (neoment-room-is-tracked room)
            (puthash id t (neoment-room-state-ids room))))
         ((neoment-room-is-tracked room)
          (puthash id event (neoment-room-events room)))
         (t (neoment-room-remember-event-id
             room id (alist-get 'origin_server_ts event)))))
      (prog1 (neoment-events--dispatch room event is-history)
        (unless neoment-events--state-block
          (neoment-decrypt-add room event))))))

(defun neoment-events--dispatch (room event is-history)
  "Apply EVENT to ROOM by its type, whether or not it was seen before.
IS-HISTORY and the value are as in `neoment-events-handle'."
  (let ((id (alist-get 'event_id event))
        (type (alist-get 'type event))
        (content (alist-get 'content event)))
    (pcase type
      ("m.fully_read"
       (neoment-room-set-fully-read room (alist-get 'event_id content))
       t)
      ((or "m.marked_unread" "com.famedly.marked_unread")
       (when neoment-events--account-data
         (setf (neoment-room-unread room) (eq (alist-get 'unread content) t))
         t))
      ("m.tag"
       (let ((tags (alist-get 'tags content)))
         (setf (neoment-room-is-favorite room) (and (assq 'm.favourite tags) t)
               (neoment-room-is-lowpriority room)
               (and (assq 'm.lowpriority tags) t)))
       t)
      ("m.receipt" (neoment-events--handle-receipt room event))
      ((or "m.room.message" "m.sticker" "m.room.encrypted"
           "m.poll.start" "org.matrix.msc3381.poll.start")
       (neoment-events--handle-message room event is-history))
      ((or "m.poll.response" "org.matrix.msc3381.poll.response"
           "m.poll.end" "org.matrix.msc3381.poll.end")
       (neoment-events--handle-poll-relation room event))
      ((or "m.room.name" "m.room.topic" "m.room.avatar" "m.room.tombstone")
       (unless is-history
         (pcase type
           ("m.room.name"
            (setf (neoment-room-name room)
                  (or (neoment-events--non-empty-string (alist-get 'name content))
                      (neoment-room-id room))))
           ("m.room.topic"
            (setf (neoment-room-topic room)
                  (or (neoment-events--string (alist-get 'topic content)) "")))
           ("m.room.avatar"
            (setf (neoment-room-avatar-url room)
                  (neoment-events--string (alist-get 'url content))))
           ("m.room.tombstone"
            (setf (neoment-room-tombstone room)
                  (list :body (or (neoment-events--string (alist-get 'body content))
                                  "This room has been upgraded")
                        :replacement-room (neoment-events--non-empty-string
                                           (alist-get 'replacement_room content))
                        :sender (neoment-events--string
                                 (alist-get 'sender event)))))))
       (neoment-events--add-state-message
        room event (neoment-events--room-state-text (neoment-room-id room) event))
       t)
      ((or "m.call.invite" "m.call.answer" "m.call.hangup" "m.call.reject")
       (neoment-events--handle-call room event))
      ((or "org.matrix.msc3401.call.member" "m.rtc.member")
       ;; Adds no message, so state blocks count too.
       (neoment-events--handle-call-member room event is-history))
      ("m.room.canonical_alias"
       (neoment-events--handle-canonical-alias room event is-history))
      ("m.room.pinned_events"
       (neoment-events--handle-pinned room event is-history))
      ("m.room.encryption"
       ;; Unlike other state, history counts too: encryption is never
       ;; turned off, so an old event is still true now.
       ;; Its settings can be old, though.
       (when (equal (alist-get 'state_key event) "")
         (unless is-history
           (setf (neoment-room-encryption-settings room)
                 (neoment-encryption-settings-from-content content)
                 (neoment-room-stale-facts room)
                 (remq 'settings (neoment-room-stale-facts room))))
         (neoment-room-set-encryption room 'encrypted)))
      ("m.room.power_levels"
       (neoment-events--set-room-state
        room event is-history #'neoment-room-power-levels
        (lambda (r v) (setf (neoment-room-power-levels r) v))
        (lambda () (neoment-power-levels-from-content content))))
      ("im.ponies.room_emotes"
       ;; Not shown: the packs re-render nothing.
       (neoment-events--set-room-pack room event is-history)
       nil)
      ("m.room.history_visibility"
       (unless (or is-history (not (equal (alist-get 'state_key event) "")))
         (setf (neoment-room-stale-facts room)
               (remq 'visibility (neoment-room-stale-facts room))))
       (neoment-events--set-room-state
        room event is-history #'neoment-room-history-visibility
        (lambda (r v) (setf (neoment-room-history-visibility r) v))
        (lambda ()
          (or (neoment-events--non-empty-string
               (and (consp content) (alist-get 'history_visibility content)))
              "shared"))))
      ("m.room.guest_access"
       (neoment-events--set-room-state
        room event is-history #'neoment-room-guest-access
        (lambda (r v) (setf (neoment-room-guest-access r) v))
        (lambda ()
          (or (neoment-events--non-empty-string
               (and (consp content) (alist-get 'guest_access content)))
              "forbidden"))))
      ("m.room.create"
       (let ((creators (neoment-events--set-room-state
                        room event is-history #'neoment-room-creators
                        (lambda (r v) (setf (neoment-room-creators r) v))
                        (lambda () (neoment-creators-from-create-event event))))
             (room-type (neoment-events--set-room-state
                         room event is-history #'neoment-room-room-type
                         (lambda (r v) (setf (neoment-room-room-type r) v))
                         (lambda () (neoment-room-type-from-create-content content))))
             (version (neoment-events--set-room-state
                       room event is-history #'neoment-room-room-version
                       (lambda (r v) (setf (neoment-room-room-version r) v))
                       (lambda () (neoment-room-version-from-create-content content))))
             (predecessor (neoment-events--set-room-state
                           room event is-history #'neoment-room-predecessor
                           (lambda (r v) (setf (neoment-room-predecessor r) v))
                           (lambda () (neoment-room-predecessor-from-create-event event)))))
         (unless (or is-history (not (equal (alist-get 'state_key event) "")))
           (setf (neoment-room-creators-known room) t))
         (or creators room-type version predecessor)))
      ("m.room.join_rules"
       ;; A content without a string rule keeps the known join rules.
       (neoment-events--set-room-state
        room event is-history #'neoment-room-join-rules
        (lambda (r v) (setf (neoment-room-join-rules r) v))
        (lambda () (or (neoment-join-rules-from-content content)
                       (neoment-room-join-rules room)))))
      ("m.room.member"
       (let* ((target (alist-get 'state_key event))
              (old-name (neoment-events--stored-name room target))
              (message (progn
                         (neoment-events--store-member-name
                          room event is-history)
                         (neoment-events-member-message
                          (neoment-room-id room) event)))
              (membership (alist-get 'membership content)))
         (unless (or is-history (not (stringp membership)))
           (neoment-room-note-live-membership room target membership))
         (when message
           (neoment-events--add-state-message
            room event (neoment-message-content message)))
         ;; A hidden join adds no message but may still teach a name
         ;; that the rendered timeline shows.
         (or (and message t)
             (not (equal old-name
                         (neoment-events--stored-name room target))))))
      ("m.room.redaction" (neoment-events--handle-redaction room event))
      ("m.space.child"
       ;; A child without a valid `via' is a removed child.
       (let ((child (alist-get 'state_key event)))
         (when (and (stringp child) (not is-history))
           (if (neoment-events--space-child-via-p
                (and (consp content) (alist-get 'via content)))
               (neoment-room-add-space-child room child)
             (neoment-room-remove-space-child room child)))))
      ("m.reaction"
       (let ((relates (alist-get 'm.relates_to content)))
         (when (equal (alist-get 'rel_type relates) "m.annotation")
           (let* ((target-id (alist-get 'event_id relates))
                  (key (alist-get 'key relates))
                  (message (and (neoment-events--event-id-p target-id)
                                (neoment-room-get-message room target-id))))
             (cond
              ((not (neoment-events--event-id-p target-id)) nil)
              ;; The key is shown as text: drop one that is not a string.
              ((not (and (stringp key) (not (string-empty-p key)))) nil)
              ((null message)
               (neoment-events--add-pending room target-id event)
               nil)
              (t
               (let* ((reactions (neoment-message-reactions message))
                      (entry (cons id (alist-get 'sender event))))
                 (unless (and id (assoc id (cdr (assoc key reactions))))
                   (setf (neoment-message-reactions message)
                         (if (assoc key reactions)
                             (mapcar (lambda (pair)
                                       (if (equal (car pair) key)
                                           (cons key (append (cdr pair) (list entry)))
                                         pair))
                                     reactions)
                           (append reactions (list (list key entry)))))
                   (neoment-events--record-shortcode message key content)
                   (neoment-events--note-encrypted message event)
                   t))))))))
      ("m.typing"
       (setf (neoment-room-typing room) (alist-get 'user_ids content))
       t)
      (_ nil))))

(defun neoment-events-handle-multiple (room events &optional is-history)
  "Apply EVENTS to ROOM in timestamp order, with their pending events.
IS-HISTORY is non-nil for paginated history.  Return non-nil when the
room changed.  Recursive calls for pending events share the outer
call's `neoment-events--batch-ids'."
  (let ((changed nil)
        (neoment-events--batch-ids (or neoment-events--batch-ids
                                       (make-hash-table :test 'equal))))
    (dolist (event (sort (seq-filter
                          ;; An empty object or null decodes to nil
                          ;; and is dropped silently; any other value
                          ;; that is not an object is reported.
                          (lambda (event)
                            (cond ((consp event) t)
                                  ((null event) nil)
                                  (t (neoment-events--guard room event
                                       (error "Event is not a JSON object: %S"
                                              event)))))
                          events)
                         (lambda (a b)
                           (< (neoment-events--timestamp a)
                              (neoment-events--timestamp b)))))
      (when (neoment-events--guard room event
              (neoment-events-handle room event is-history))
        (setq changed t))
      (let* ((id (alist-get 'event_id event))
             (pending (and id (gethash id (neoment-room-pending-events room)))))
        (when pending
          (remhash id (neoment-room-pending-events room))
          ;; Released events are timeline events, even when a state
          ;; block event released them.
          (when (neoment-events--guard room nil
                  (let ((neoment-events--state-block nil))
                    (neoment-events-handle-multiple room pending is-history)))
            (setq changed t)))))
    changed))

(defun neoment-events-handle-history-page (room data)
  "Apply DATA, a page of /messages newest event first, to ROOM as history."
  (let ((chunk (alist-get 'chunk data))
        (state (let ((s (alist-get 'state data)))
                 (if (and (consp s) (assq 'events s)) (alist-get 'events s) s))))
    (when chunk
      ;; The state of the page comes first: it adds no timeline
      ;; messages, but its member events name the senders of the
      ;; chunk's state messages.
      (let ((neoment-events--state-block t))
        (neoment-events-handle-multiple room state t))
      ;; The order is kept: of two events with the same timestamp and
      ;; age, the one added last is shown first.
      (neoment-events-handle-multiple room chunk t))))

(defun neoment-events--timestamp (event)
  "Return the `origin_server_ts' of EVENT, or 0 when it is not a number."
  (let ((ts (alist-get 'origin_server_ts event)))
    (if (numberp ts) ts 0)))

(defun neoment-events-handle-invited (room event)
  "Apply the stripped state EVENT to the invited ROOM."
  (let ((content (alist-get 'content event)))
    (pcase (alist-get 'type event)
      ("m.room.name"
       (when-let* ((name (neoment-events--non-empty-string (alist-get 'name content))))
         (setf (neoment-invited-room-name room) name))
       t)
      ("m.room.canonical_alias"
       (let ((alias (car (neoment-events--aliases content))))
         (setf (neoment-invited-room-alias room) alias))
       t)
      ("m.room.topic"
       (setf (neoment-invited-room-topic room)
             (or (neoment-events--string (alist-get 'topic content)) ""))
       t)
      ("m.room.avatar"
       (setf (neoment-invited-room-avatar-url room)
             (neoment-events--string (alist-get 'url content)))
       t)
      ("m.room.member"
       ;; A non-string `state_key' is ignored and a non-string
       ;; `displayname' counts as absent, so members map string ids to
       ;; string names.  The sender of the user's own invite is the
       ;; inviter.
       (when (and (equal (alist-get 'membership content) "invite")
                  (equal (alist-get 'state_key event) (neoment-user-id))
                  (stringp (alist-get 'sender event)))
         (setf (neoment-invited-room-inviter room) (alist-get 'sender event)))
       (when (equal (alist-get 'membership content) "join")
         (let ((id (alist-get 'state_key event)))
           (when (stringp id)
             (setf (neoment-invited-room-members room)
                   (append (assoc-delete-all id (neoment-invited-room-members room))
                           (list (cons id (or (neoment-events--string
                                               (alist-get 'displayname content))
                                              id)))))))
         t))
      (_ nil))))

(defun neoment-events--forget-requests ()
  "Forget the display name and reply fetches in flight.
Run by `neoment-http-shutdown': their callbacks will never run.  A
reply still waiting for its event is marked as failed, so it is
fetched again the next time it is shown."
  (clrhash neoment-events--profile-requests)
  (maphash (lambda (_ entry)
             (when (neoment-message-placeholder (plist-get entry :message))
               (plist-put entry :failed t)))
           neoment-events--reply-cache))

(add-hook 'neoment-http-shutdown-hook #'neoment-events--forget-requests)

(defun neoment-events-reset-caches ()
  "Forget the cached replies and profile requests."
  (clrhash neoment-events--reply-cache)
  (clrhash neoment-events--profile-requests)
  (clrhash neoment-events--profile-retry-at))

(provide 'neoment-events)
;;; neoment-events.el ends here

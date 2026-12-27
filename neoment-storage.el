;;; neoment-storage.el --- Files on disk for Neoment  -*- lexical-binding: t; -*-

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

;; Where Neoment keeps its files, and the JSON helpers to read and write
;; them:
;;
;; - neoment/data.json            session credentials
;; - neoment/ui_state.json        fold state of the room list
;; - neoment/oauth_clients.json   OAuth client ids per issuer
;; - neoment/cache/cache.json     compact room cache
;; - neoment/cache/media/         downloaded media
;;
;; All these files are written with mode 0600, and the directories
;; `neoment/', `neoment/cache/' and `neoment/cache/media/' have mode
;; 0700.  Media files downloaded by an older version are tightened to
;; 0600 when they are next used; until then the 0700 directory
;; protects them.

;;; Code:

(require 'cl-lib)
(require 'neoment-config)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-notify)

(defun neoment-storage-dir ()
  "Return the directory holding Neoment's data files."
  (file-name-as-directory (locate-user-emacs-file "neoment/")))

(defun neoment-storage-cache-dir ()
  "Return the directory holding Neoment's cache."
  (file-name-as-directory (expand-file-name "cache" (neoment-storage-dir))))

(defun neoment-storage--set-private-modes (file mode)
  "Set the mode of FILE to MODE, ignoring file system errors.
Some file systems, and Windows, reject or ignore Unix modes."
  (condition-case nil
      (set-file-modes file mode)
    (file-error nil)))

(defun neoment-storage--ensure-private-dir (dir)
  "Create DIR with mode 0700 and make it and its data parents 0700.
The parents of DIR up to and including `neoment-storage-dir' are set
to 0700 too, but never a directory above `neoment-storage-dir'.  When
DIR is not inside `neoment-storage-dir', only DIR, and any missing
parents created for it, get mode 0700.  Paths are compared as
strings, without following symbolic links, so the walk never leaves
`neoment-storage-dir'."
  (let* ((dir (directory-file-name (expand-file-name dir)))
         (top (directory-file-name (expand-file-name (neoment-storage-dir))))
         (prefix (file-name-as-directory top)))
    (with-file-modes #o700
      (make-directory dir t))
    (neoment-storage--set-private-modes dir #o700)
    ;; Climb while CURRENT is strictly inside TOP; the last parent set
    ;; is TOP itself.
    (let ((current dir))
      (while (string-prefix-p prefix current)
        (setq current (directory-file-name (file-name-directory current)))
        (neoment-storage--set-private-modes current #o700)))))

(defun neoment-storage-media-dir ()
  "Return the directory holding downloaded media, creating it."
  (let ((dir (file-name-as-directory
              (expand-file-name "media" (neoment-storage-cache-dir)))))
    (neoment-storage--ensure-private-dir dir)
    dir))

(defun neoment-storage-file (name)
  "Return the path of the data file NAME."
  (expand-file-name name (neoment-storage-dir)))

(defun neoment-storage-session-file ()
  "Return the path of `data.json'."
  (neoment-storage-file "data.json"))

(defun neoment-storage-ui-state-file ()
  "Return the path of `ui_state.json'."
  (neoment-storage-file "ui_state.json"))

(defun neoment-storage-oauth-clients-file ()
  "Return the path of `oauth_clients.json'."
  (neoment-storage-file "oauth_clients.json"))

(defun neoment-storage-cache-file ()
  "Return the path of `cache.json'."
  (expand-file-name "cache.json" (neoment-storage-cache-dir)))

(defun neoment-storage-read-json (file)
  "Read and parse the JSON FILE, or return nil when missing or invalid."
  (when (file-readable-p file)
    (condition-case nil
        (with-temp-buffer
          (set-buffer-multibyte t)
          (let ((coding-system-for-read 'utf-8))
            (insert-file-contents file))
          (neoment-json-decode (buffer-string)))
      (error nil))))

(defun neoment-storage-write-json (file object)
  "Write OBJECT as JSON to FILE.
The file is only readable by the user (mode 0600), and its directory
is made private (see `neoment-storage--ensure-private-dir')."
  (neoment-storage--ensure-private-dir (file-name-directory file))
  (let ((json (neoment-json-encode object))
        (coding-system-for-write 'utf-8-unix))
    (when (file-exists-p file)
      (neoment-storage--set-private-modes file #o600))
    (with-file-modes #o600
      (write-region json nil file nil 'silent))
    (neoment-storage--set-private-modes file #o600)))

(defun neoment-storage-delete (file)
  "Delete FILE when it exists."
  (when (file-exists-p file)
    (delete-file file)))

;;;; UI state

(defun neoment-storage-load-ui-state ()
  "Return the saved UI state as a plist (:sections ALIST :spaces ALIST).
Each alist maps a name (string) to non-nil when folded."
  (let ((data (neoment-storage-read-json (neoment-storage-ui-state-file))))
    (cl-flet ((conv (alist)
                (mapcar (lambda (pair)
                          (cons (symbol-name (car pair)) (eq (cdr pair) t)))
                        alist)))
      (list :sections (conv (alist-get 'sections data))
            :spaces (conv (alist-get 'spaces data))))))

(defun neoment-storage-save-ui-state (sections spaces)
  "Save the fold state SECTIONS and SPACES (alists of NAME . FOLDED)."
  (cl-flet ((conv (alist)
              (mapcar (lambda (pair)
                        (cons (car pair) (if (cdr pair) t :false)))
                      alist)))
    (neoment-storage-write-json (neoment-storage-ui-state-file)
                                `((sections . ,(conv sections))
                                  (spaces . ,(conv spaces))))))

;;;; OAuth clients

(defun neoment-storage-oauth-client-id (issuer)
  "Return the saved OAuth client id for ISSUER, or nil."
  (let ((data (neoment-storage-read-json (neoment-storage-oauth-clients-file))))
    (cdr (assoc issuer (mapcar (lambda (p) (cons (symbol-name (car p)) (cdr p)))
                               data)))))

(defun neoment-storage-set-oauth-client-id (issuer client-id)
  "Save CLIENT-ID for ISSUER, or forget it when CLIENT-ID is nil."
  (let* ((data (mapcar (lambda (p) (cons (symbol-name (car p)) (cdr p)))
                       (neoment-storage-read-json
                        (neoment-storage-oauth-clients-file))))
         (data (assoc-delete-all issuer data)))
    (when client-id
      (setq data (append data (list (cons issuer client-id)))))
    (neoment-storage-write-json (neoment-storage-oauth-clients-file)
                                data)))

;;;; JSON conversion of the model

(defun neoment-storage--bool (value)
  "Return VALUE as a JSON boolean."
  (if (and value (not (eq value :false))) t :false))

(defun neoment-storage--parse-bool (value)
  "Return non-nil when the parsed JSON VALUE is true."
  (eq value t))

(defun neoment-storage--key (key)
  "Return the JSON key (a symbol) for the plist KEY."
  (intern (string-replace "-" "_" (substring (symbol-name key) 1))))

(defun neoment-storage--plist-key (key)
  "Return the plist keyword for the parsed JSON KEY (a symbol)."
  (intern (concat ":" (string-replace "_" "-" (symbol-name key)))))

(defun neoment-storage--plist-to-alist (plist)
  "Convert PLIST (possibly nested) to an alist for JSON."
  (cl-loop for (k v) on plist by #'cddr
           when v
           collect (cons (neoment-storage--key k)
                         (cond
                          ((and (consp v) (keywordp (car v)))
                           (neoment-storage--plist-to-alist v))
                          ((and (symbolp v) (not (memq v '(t :false :null))))
                           (symbol-name v))
                          (t v)))))

(defun neoment-storage--alist-to-plist (alist)
  "Convert the parsed JSON ALIST (possibly nested) to a plist."
  (cl-loop for (k . v) in alist
           append (list (neoment-storage--plist-key k)
                        (if (and (consp v) (consp (car v)) (symbolp (caar v)))
                            (neoment-storage--alist-to-plist v)
                          v))))

(defun neoment-storage--server-records (poll key)
  "Return the records under KEY of POLL that were not made locally."
  (seq-remove (lambda (record) (plist-get record :local)) (plist-get poll key)))

(defun neoment-storage--poll-to-json (poll)
  "Return the poll data POLL as a JSON value, `:null' when nil.
The relations load state is not written, nor are the records made
locally (see `neoment-events--record-poll-relation'): their time is
the local clock's, and a vote still being sent has no event id yet.
The relations load brings them back from the server."
  (if (null poll)
      :null
    `((kind . ,(symbol-name (plist-get poll :kind)))
      (max_selections . ,(plist-get poll :max-selections))
      (answers . ,(vconcat (mapcar (lambda (answer)
                                     `((id . ,(car answer)) (text . ,(cdr answer))))
                                   (plist-get poll :answers))))
      (responses . ,(vconcat
                     (mapcar (lambda (r)
                               (let ((selections (plist-get r :selections)))
                                 `((event_id . ,(plist-get r :event-id))
                                   (sender . ,(or (plist-get r :sender) :null))
                                   (ts . ,(or (plist-get r :ts) 0))
                                   (selections . ,(if (listp selections)
                                                      (vconcat selections)
                                                    :null)))))
                             (neoment-storage--server-records poll :responses))))
      (ends . ,(vconcat
                (mapcar (lambda (e)
                          `((event_id . ,(plist-get e :event-id))
                            (sender . ,(or (plist-get e :sender) :null))
                            (ts . ,(or (plist-get e :ts) 0))))
                        (neoment-storage--server-records poll :ends)))))))

(defun neoment-storage--poll-records (value fields)
  "Return the poll records of the parsed JSON list VALUE, or `invalid'.
FIELDS are the keys read into each record: always the event id, sender
and timestamp, and the selections when FIELDS has `selections'.  A
record that is malformed gives `invalid'."
  (if (not (proper-list-p value))
      'invalid
    (catch 'invalid
      (mapcar (lambda (record)
                (let ((id (and (consp record) (alist-get 'event_id record)))
                      (sender (and (consp record) (alist-get 'sender record)))
                      (ts (and (consp record) (alist-get 'ts record)))
                      (selections (and (consp record) (alist-get 'selections record))))
                  (unless (and (stringp id) (or (null sender) (stringp sender))
                               (integerp ts)
                               (proper-list-p selections))
                    (throw 'invalid 'invalid))
                  (append (list :event-id id :sender sender :ts ts)
                          (and (memq 'selections fields)
                               (list :selections selections)))))
              value))))

(defun neoment-storage--poll-from-json (data)
  "Return the poll data described by the parsed JSON DATA, or nil.
Anything malformed gives nil.  Saved invalid selections (null) load as
an empty list, which the tally also counts as a spoiled vote."
  (when (and (consp data) (consp (car data)))
    (let* ((kind (alist-get 'kind data))
           (max (alist-get 'max_selections data))
           (answers (alist-get 'answers data))
           (answers (and (proper-list-p answers)
                         (catch 'invalid
                           (mapcar (lambda (answer)
                                     (let ((id (and (consp answer) (alist-get 'id answer)))
                                           (text (and (consp answer)
                                                      (alist-get 'text answer))))
                                       (unless (and (stringp id) (stringp text))
                                         (throw 'invalid nil))
                                       (cons id text)))
                                   answers))))
           (responses (neoment-storage--poll-records (alist-get 'responses data)
                                                     '(selections)))
           (ends (neoment-storage--poll-records (alist-get 'ends data) nil)))
      (when (and (member kind '("disclosed" "undisclosed"))
                 (natnump max) (> max 0)
                 answers
                 (not (eq responses 'invalid))
                 (not (eq ends 'invalid)))
        (list :kind (intern kind)
              :max-selections max
              :answers answers
              :responses responses
              :ends ends
              :relations nil)))))

(defun neoment-storage--without-decrypted (message)
  "Return the version of MESSAGE that may be saved.
Nothing that was decrypted is written to disk: a message that shows any
of it is saved as a placeholder, unless it was redacted."
  (if (null (neoment-message-encrypted message))
      message
    (let ((redacted (neoment-message-was-redacted message)))
      (neoment-message--create
       :id (neoment-message-effective-id message)
       :sender (neoment-message-sender message)
       :content (and redacted (neoment-message-content message))
       :formatted-content (and redacted (neoment-message-formatted-content message))
       :timestamp (neoment-message-timestamp message)
       :age (neoment-message-age message)
       :was-redacted redacted
       :undecryptable (not redacted)
       :thread-root-id (neoment-message-thread-root-id message)
       :thread-replies-count (neoment-message-thread-replies-count message)))))

(defun neoment-storage--message-to-json (message)
  "Return MESSAGE as a JSON alist.
See `neoment-storage--without-decrypted'."
  (setq message (neoment-storage--without-decrypted message))
  `((id . ,(neoment-message-id message))
    (sender . ,(or (neoment-message-sender message) :null))
    (content . ,(or (neoment-message-content message) :null))
    (formatted_content . ,(or (neoment-message-formatted-content message) :null))
    (timestamp . ,(or (neoment-message-timestamp message) 0))
    (age . ,(or (neoment-message-age message) 0))
    (edit_data . ,(if (neoment-message-edit-data message)
                      (neoment-storage--plist-to-alist
                       (neoment-message-edit-data message))
                    :null))
    (was_redacted . ,(neoment-storage--bool (neoment-message-was-redacted message)))
    (mentions . ,(vconcat (neoment-message-mentions message)))
    (reactions . ,(mapcar (lambda (pair)
                            (cons (car pair)
                                  (vconcat
                                   (mapcar (lambda (r)
                                             `((event_id . ,(car r))
                                               (sender . ,(cdr r))))
                                           (cdr pair)))))
                          (neoment-message-reactions message)))
    (reaction_shortcodes . ,(neoment-message-reaction-shortcodes message))
    (attachment . ,(if (neoment-message-attachment message)
                       (neoment-storage--plist-to-alist
                        (neoment-message-attachment message))
                     :null))
    (is_state . ,(neoment-storage--bool (neoment-message-is-state message)))
    (is_sticker . ,(neoment-storage--bool (neoment-message-is-sticker message)))
    (is_undecryptable
     . ,(neoment-storage--bool (neoment-message-undecryptable message)))
    (msgtype . ,(or (neoment-message-msgtype message) :null))
    (thread_root_id . ,(or (neoment-message-thread-root-id message) :null))
    (thread_replies_count . ,(or (neoment-message-thread-replies-count message)
                                 :null))
    (poll . ,(neoment-storage--poll-to-json (neoment-message-poll message)))))

(defun neoment-storage--message-from-json (data)
  "Return the message described by the parsed JSON DATA."
  (let ((attachment (alist-get 'attachment data))
        (msgtype (alist-get 'msgtype data))
        (undecryptable (neoment-storage--parse-bool
                        (alist-get 'is_undecryptable data))))
    (when attachment
      (setq attachment (neoment-storage--alist-to-plist attachment))
      (plist-put attachment :type (intern (format "%s" (plist-get attachment :type)))))
    (neoment-message--create
     :id (alist-get 'id data)
     :sender (alist-get 'sender data)
     ;; Nothing decrypts it before its room is opened.
     :content (if undecryptable
                  (neoment-undecryptable-text
                   (and (neoment-encryption-installed-p) "undecryptable"))
                (alist-get 'content data))
     :formatted-content (alist-get 'formatted_content data)
     :timestamp (alist-get 'timestamp data)
     :age (alist-get 'age data)
     :edit-data (and (alist-get 'edit_data data)
                     (neoment-storage--alist-to-plist (alist-get 'edit_data data)))
     :was-redacted (neoment-storage--parse-bool (alist-get 'was_redacted data))
     :mentions (alist-get 'mentions data)
     :reactions (mapcar (lambda (pair)
                          (cons (symbol-name (car pair))
                                (mapcar (lambda (r)
                                          (cons (alist-get 'event_id r)
                                                (alist-get 'sender r)))
                                        (cdr pair))))
                        (alist-get 'reactions data))
     :reaction-shortcodes (mapcar (lambda (pair)
                                    (cons (symbol-name (car pair)) (cdr pair)))
                                  (alist-get 'reaction_shortcodes data))
     :attachment attachment
     :is-state (neoment-storage--parse-bool (alist-get 'is_state data))
     :is-sticker (neoment-storage--parse-bool (alist-get 'is_sticker data))
     :undecryptable undecryptable
     :encrypted undecryptable
     :msgtype (and (stringp msgtype) msgtype)
     :thread-root-id (alist-get 'thread_root_id data)
     :thread-replies-count (alist-get 'thread_replies_count data)
     :poll (neoment-storage--poll-from-json (alist-get 'poll data)))))

(defun neoment-storage--room-to-json (room)
  "Return the compact JSON form of ROOM (only its last message)."
  (let ((last (neoment-room-last-message room))
        (members nil))
    (maphash (lambda (k _) (push (cons k k) members)) (neoment-room-members room))
    `((id . ,(neoment-room-id room))
      (name . ,(neoment-room-name room))
      (explicit_name . ,(if (equal (neoment-room-name room) (neoment-room-id room))
                            :null
                          (neoment-room-name room)))
      (aliases . ,(vconcat (neoment-room-aliases room)))
      (tombstone . ,(if (neoment-room-tombstone room)
                        (neoment-storage--plist-to-alist (neoment-room-tombstone room))
                      :null))
      (avatar_url . ,(or (neoment-room-avatar-url room) :null))
      (topic . ,(or (neoment-room-topic room) ""))
      (events)
      (pending_events)
      (messages . ,(and last (list (cons (neoment-message-effective-id last)
                                         (neoment-storage--message-to-json last)))))
      (last_activity . ,(if (neoment-room-last-activity room)
                            (neoment-storage--plist-to-alist
                             (neoment-room-last-activity room))
                          :null))
      (unread_activity . ,(if (neoment-room-unread-activity room)
                              (neoment-storage--plist-to-alist
                               (neoment-room-unread-activity room))
                            :null))
      (is_direct . ,(neoment-storage--bool (neoment-room-is-direct room)))
      (is_favorite . ,(neoment-storage--bool (neoment-room-is-favorite room)))
      (is_lowpriority . ,(neoment-storage--bool (neoment-room-is-lowpriority room)))
      (space_rooms . ,(vconcat (neoment-room-space-rooms room)))
      (members . ,(nreverse members))
      (typing . [])
      (is_tracked . :false)
      (unread_notifications . ,(or (neoment-room-unread-notifications room) 0))
      (unread_highlights . ,(or (neoment-room-unread-highlights room) 0))
      (joined_member_count . ,(or (neoment-room-joined-member-count room) :null))
      (unread . ,(neoment-storage--bool (neoment-room-unread room)))
      (read_receipt . ,(if (neoment-room-read-receipt room)
                           (neoment-storage--plist-to-alist
                            (let ((r (copy-sequence (neoment-room-read-receipt room))))
                              (plist-put r :is-local
                                         (neoment-storage--bool
                                          (plist-get r :is-local)))))
                         :null))
      (receipts . ,(neoment-storage--receipts-to-json room))
      (fully_read . ,(or (neoment-room-fully-read room) :null))
      (fully_read_ts . ,(or (neoment-room-fully-read-timestamp room) :null))
      (summary . ,(let ((summary (neoment-room-summary room)))
                    (if summary
                        `((heroes . ,(vconcat (plist-get summary :heroes)))
                          (joined . ,(or (plist-get summary :joined) 0))
                          (invited . ,(or (plist-get summary :invited) 0)))
                      :null)))
      (power_levels . ,(neoment-storage--power-levels-to-json
                        (neoment-room-power-levels room)))
      (creators . ,(vconcat (neoment-room-creators room)))
      (creators_known . ,(neoment-storage--bool (neoment-room-creators-known room)))
      (room_type . ,(or (neoment-room-room-type room) :null))
      (join_rules . ,(neoment-storage--join-rules-to-json
                      (neoment-room-join-rules room)))
      (room_version . ,(or (neoment-room-room-version room) :null))
      (history_visibility . ,(or (neoment-room-history-visibility room) :null))
      (guest_access . ,(or (neoment-room-guest-access room) :null))
      (canonical_alias . ,(neoment-storage--canonical-alias-to-json
                           (neoment-room-canonical-alias room)))
      (predecessor . ,(if (neoment-room-predecessor room)
                          (neoment-storage--plist-to-alist
                           (neoment-room-predecessor room))
                        :null))
      (pinned_events . ,(vconcat (neoment-room-pinned-events room)))
      (encrypted . ,(pcase (neoment-room-encryption room)
                      ('encrypted t)
                      ('unencrypted :false)
                      (_ :null)))
      (call_members . ,(neoment-storage--call-members-to-json room))
      ;; Unknown packs are not saved, so they stay unknown.
      ,@(let ((packs (neoment-room-image-packs room)))
          (and (listp packs)
               `((image_packs . ,(neoment-storage--room-packs-to-json packs))))))))

(defun neoment-storage--call-members-to-json (room)
  "Return the JSON object of the call members of ROOM, `{}' when none.
Members that have expired are not written."
  ;; nil is written as `{}'.
  (let ((now (neoment--now-ms))
        members)
    (maphash (lambda (key expiry)
               (when (and (numberp expiry) (> expiry now))
                 (push (cons key expiry) members)))
             (neoment-room-call-members room))
    (sort members (lambda (a b) (string< (car a) (car b))))))

(defun neoment-storage--call-members-from-json (value)
  "Return a call member table from the cached VALUE.
VALUE should be an object from state key to expiry in ms.  Entries that
are not numbers or have expired are dropped; a VALUE that is not an
object gives an empty table."
  (let ((members (make-hash-table :test 'equal))
        (now (neoment--now-ms)))
    (when (and (consp value) (proper-list-p value))
      (dolist (pair value)
        (when (and (consp pair) (symbolp (car pair))
                   (numberp (cdr pair)) (> (cdr pair) now))
          (puthash (symbol-name (car pair)) (cdr pair) members))))
    members))

(defun neoment-storage--room-packs-to-json (packs)
  "Return the JSON object of the room image PACKS, `{}' when none."
  ;; nil is written as `{}'.
  (mapcar (lambda (pair)
            (cons (car pair)
                  `((event_id . ,(or (plist-get (cdr pair) :event-id) :null))
                    (content . ,(plist-get (cdr pair) :content)))))
          packs))

(defun neoment-storage--room-packs-from-json (data)
  "Return the room image packs of the cached room DATA.
A cache from an older version has no `image_packs' key: the packs are
`unknown'.  Entries without an object content are dropped."
  (let ((entry (assq 'image_packs data)))
    (if (not entry)
        'unknown
      (let (packs)
        (dolist (pair (and (proper-list-p (cdr entry)) (cdr entry)))
          (when (and (consp pair) (symbolp (car pair)) (listp (cdr pair)))
            (let ((content (neoment-client--json-object
                            (alist-get 'content (cdr pair))))
                  (id (alist-get 'event_id (cdr pair))))
              (when content
                (push (cons (symbol-name (car pair))
                            (list :event-id (and (stringp id) id)
                                  :content content))
                      packs)))))
        (nreverse packs)))))

(defun neoment-storage--predecessor-from-json (value)
  "Return the predecessor plist of the cached VALUE, or nil.
VALUE must be an object with a non-empty `room_id' string; `event_id'
is kept when it is a non-empty string and `sender' when it is a string."
  (when (and (consp value) (proper-list-p value))
    (let ((room-id (alist-get 'room_id value))
          (event-id (alist-get 'event_id value))
          (sender (alist-get 'sender value)))
      (when (and (stringp room-id) (not (string-empty-p room-id)))
        (append (list :room-id room-id)
                (and (stringp event-id) (not (string-empty-p event-id))
                     (list :event-id event-id))
                (and (stringp sender) (list :sender sender)))))))

(defun neoment-storage--canonical-alias-to-json (canonical-alias)
  "Return the CANONICAL-ALIAS plist as JSON, or `:null' when unknown.
The result is {alias: main or null, alt_aliases: [aliases]}."
  (if canonical-alias
      `((alias . ,(or (plist-get canonical-alias :alias) :null))
        (alt_aliases . ,(vconcat (plist-get canonical-alias :alt))))
    :null))

(defun neoment-storage--join-rules-to-json (join-rules)
  "Return the JOIN-RULES plist as JSON, or `:null' when unknown.
The result is {join_rule, allow: [room ids]}."
  (if join-rules
      `((join_rule . ,(plist-get join-rules :rule))
        (allow . ,(vconcat (plist-get join-rules :allow))))
    :null))

(defun neoment-storage--join-rules-from-json (value)
  "Return the join rules saved as VALUE, or nil when unknown.
VALUE is what `neoment-storage--join-rules-to-json' wrote."
  (let ((rule (and (consp value) (alist-get 'join_rule value)))
        (allow (and (consp value) (alist-get 'allow value))))
    (and (stringp rule)
         (list :rule rule
               :allow (and (proper-list-p allow) (cl-remove-if-not #'stringp allow))))))

(defun neoment-storage--receipts-to-json (room)
  "Return the member receipts of ROOM as JSON.
The result maps each thread to a map from user id to the receipt's
event_id, ts and event_ts, the numbers being null when unknown.  The
receipts stored locally when sent, not yet echoed by the server, are
left out."
  (let ((threads nil))
    (maphash
     (lambda (thread users)
       (let ((entries nil))
         (maphash (lambda (user r)
                    ;; The own receipt stored when it was sent is left out:
                    ;; the server's echo of it is the one to keep.
                    (unless (plist-get r :is-local)
                      (push `(,user (event_id . ,(plist-get r :event-id))
                                    (ts . ,(or (plist-get r :ts) :null))
                                    (event_ts . ,(or (plist-get r :event-ts) :null)))
                            entries)))
                  users)
         (when entries
           (push (cons thread (nreverse entries)) threads))))
     (neoment-room-receipts room))
    (nreverse threads)))

(defun neoment-storage--receipts-from-json (room data)
  "Load into ROOM the member receipts of the parsed JSON DATA.
Entries that are not well formed are skipped."
  (when (listp data)
    (dolist (thread data)
      (when (and (consp thread) (symbolp (car thread)) (listp (cdr thread)))
        (dolist (entry (cdr thread))
          (when (and (consp entry) (symbolp (car entry)) (listp (cdr entry)))
            (let ((event-id (alist-get 'event_id (cdr entry)))
                  (ts (alist-get 'ts (cdr entry)))
                  (event-ts (alist-get 'event_ts (cdr entry))))
              (when (stringp event-id)
                (let* ((all (neoment-room-receipts room))
                       (key (symbol-name (car thread)))
                       (users (or (gethash key all)
                                  (puthash key (make-hash-table :test 'equal) all))))
                  (puthash (symbol-name (car entry))
                           (append (list :event-id event-id
                                         :ts (and (numberp ts) ts))
                                   (and (numberp event-ts) (list :event-ts event-ts)))
                           users))))))))))

(defun neoment-storage--power-levels-to-json (levels)
  "Return the power LEVELS of a room as JSON, or `:null' when unknown.
All keys are always written, so that empty but known power levels do
not decode to nil.  `state_default', `invite', `kick', `ban' and
`redact' are always numbers (their Matrix defaults when LEVELS has
none): the presence of `redact' marks a cache that knows them all.
`notifications' always holds `room' (50 when LEVELS has none): its
presence marks a cache that knows the notification levels."
  (if (null levels)
      :null
    `((users . ,(plist-get levels :users))
      (users_default . ,(or (plist-get levels :users-default) :null))
      (events . ,(plist-get levels :events))
      (events_default . ,(or (plist-get levels :events-default) :null))
      (state_default . ,(or (plist-get levels :state-default) 50))
      (invite . ,(or (plist-get levels :invite) 0))
      (kick . ,(or (plist-get levels :kick) 50))
      (ban . ,(or (plist-get levels :ban) 50))
      (redact . ,(or (plist-get levels :redact) 50))
      (notifications . ,(let ((notifications (plist-get levels :notifications)))
                          (if (assoc "room" notifications)
                              notifications
                            (append notifications (list (cons "room" 50)))))))))

(defun neoment-storage--room-name-from-json (data)
  "Return the explicit name of the room in DATA, or its id when it has none.
A cache from an older version has no explicit_name key and may hold an
alias-derived name under name: a name equal to one of the cached
aliases is then treated as no explicit name."
  (let ((id (alist-get 'id data)))
    (if (assq 'explicit_name data)
        (or (alist-get 'explicit_name data) id)
      (let ((name (alist-get 'name data)))
        (if (or (null name) (member name (alist-get 'aliases data)))
            id
          name)))))

(defun neoment-storage--room-from-json (data)
  "Return the room described by the parsed JSON DATA."
  (let ((room (neoment-room--create
               :id (alist-get 'id data)
               :name (neoment-storage--room-name-from-json data)
               :aliases (alist-get 'aliases data)
               :topic (or (alist-get 'topic data) "")
               :tombstone (and (alist-get 'tombstone data)
                               (neoment-storage--alist-to-plist
                                (alist-get 'tombstone data)))
               :avatar-url (alist-get 'avatar_url data)
               :last-activity (and (alist-get 'last_activity data)
                                   (neoment-storage--alist-to-plist
                                    (alist-get 'last_activity data)))
               ;; A cache from an older version has no unread_activity key.
               ;; A null value means the room has no unread activity.
               :unread-activity (let ((activity (if (assq 'unread_activity data)
                                                    (alist-get 'unread_activity data)
                                                  (alist-get 'last_activity data))))
                                  (and activity
                                       (neoment-storage--alist-to-plist activity)))
               :is-direct (neoment-storage--parse-bool (alist-get 'is_direct data))
               :is-favorite (neoment-storage--parse-bool (alist-get 'is_favorite data))
               :is-lowpriority (neoment-storage--parse-bool
                                (alist-get 'is_lowpriority data))
               :space-rooms (alist-get 'space_rooms data)
               :unread-notifications (or (alist-get 'unread_notifications data) 0)
               :unread-highlights (or (alist-get 'unread_highlights data) 0)
               :joined-member-count (alist-get 'joined_member_count data)
               :unread (neoment-storage--parse-bool (alist-get 'unread data))
               :fully-read (alist-get 'fully_read data)
               :summary (let ((summary (alist-get 'summary data)))
                          (and summary
                               (list :heroes (alist-get 'heroes summary)
                                     :joined (alist-get 'joined summary)
                                     :invited (alist-get 'invited summary))))
               ;; A cache from an older version has no power_levels key,
               ;; or power levels without state_default or without the
               ;; moderation levels (marked by redact) or without the
               ;; notification levels (marked by notifications), whose
               ;; real values are not known; null means unknown.  All
               ;; of them load as unknown, and are fetched again.
               :power-levels (let ((levels (alist-get 'power_levels data)))
                               (and (consp levels)
                                    (assq 'state_default levels)
                                    (assq 'redact levels)
                                    (assq 'notifications levels)
                                    (neoment-power-levels-from-content levels)))
               :creators (cl-remove-if-not #'stringp (alist-get 'creators data))
               ;; A cache from an older version has no creators_known
               ;; key: its creators are unknown and get fetched on open.
               ;; One without the room_type key has its create event
               ;; fetched again too, for the room type; until then its
               ;; spaces are known by their children only.
               ;; Likewise without the room_version key, for the room
               ;; version, and without the predecessor key, for the
               ;; predecessor.
               :creators-known (and (assq 'room_type data)
                                    (assq 'room_version data)
                                    (assq 'predecessor data)
                                    (neoment-storage--parse-bool
                                     (alist-get 'creators_known data)))
               :room-type (let ((type (alist-get 'room_type data)))
                            (and (stringp type) type))
               ;; A cache from an older version has no join_rules key:
               ;; the join rules are unknown, fetched when needed.
               :join-rules (neoment-storage--join-rules-from-json
                            (alist-get 'join_rules data))
               :room-version (let ((version (alist-get 'room_version data)))
                               (and (stringp version) version))
               ;; Missing in a cache from an older version: unknown,
               ;; fetched when the room info is opened.
               :history-visibility (let ((value (alist-get 'history_visibility data)))
                                     (and (stringp value) value))
               ;; Missing in a cache from an older version: unknown,
               ;; fetched when the room info is opened.
               :guest-access (let ((value (alist-get 'guest_access data)))
                               (and (stringp value) value))
               ;; Missing or null: unknown, fetched when the room info
               ;; is opened.  The flat aliases above are kept as cached.
               :canonical-alias (let ((value (alist-get 'canonical_alias data)))
                                  (and (consp value)
                                       (neoment-canonical-alias-from-content value)))
               ;; Missing in a cache from an older version: unknown
               ;; until the create event is fetched again (see
               ;; creators-known above).
               :predecessor (neoment-storage--predecessor-from-json
                             (alist-get 'predecessor data))
               ;; Missing in a cache from an older version, or not a
               ;; boolean: unknown, fetched before a link preview.
               :encryption (pcase (alist-get 'encrypted data)
                             ('t 'encrypted)
                             (:false 'unencrypted))
               ;; Missing in a cache from an older version: no pins
               ;; until a sync, the pinned list or a pin toggle.
               :pinned-events (let ((value (alist-get 'pinned_events data)))
                                (and (proper-list-p value)
                                     (cl-remove-duplicates
                                      (cl-remove-if-not #'stringp value)
                                      :test #'equal :from-end t)))
               :image-packs (neoment-storage--room-packs-from-json data)
               ;; Missing in a cache from an older version: no call
               ;; members until the next sync or state refresh.
               :call-members (neoment-storage--call-members-from-json
                              (alist-get 'call_members data))
               :is-tracked nil)))
    (let ((fully-read (alist-get 'fully_read data))
          (fully-read-ts (alist-get 'fully_read_ts data)))
      ;; A cache from an older version has no fully_read_ts key.
      (when (and (stringp fully-read) (numberp fully-read-ts))
        (setf (neoment-room-fully-read-ts room) (cons fully-read fully-read-ts))))
    (let ((receipt (alist-get 'read_receipt data)))
      (when receipt
        (setq receipt (neoment-storage--alist-to-plist receipt))
        (setf (neoment-room-read-receipt room)
              (plist-put receipt :is-local
                         (neoment-storage--parse-bool (plist-get receipt :is-local))))))
    ;; A cache from an older version has no receipts key.
    (neoment-storage--receipts-from-json room (alist-get 'receipts data))
    (dolist (pair (alist-get 'members data))
      (puthash (symbol-name (car pair)) t (neoment-room-members room)))
    ;; Key by the loaded message's effective id, not the stored key, so
    ;; caches written with an edit's id as key load correctly.
    (dolist (pair (alist-get 'messages data))
      (let ((msg (neoment-storage--message-from-json (cdr pair))))
        (puthash (neoment-message-effective-id msg) msg (neoment-room-messages room))))
    room))

(defun neoment-storage--invited-room-to-json (room)
  "Return the JSON form of the invited ROOM."
  `((id . ,(neoment-invited-room-id room))
    (name . ,(neoment-invited-room-name room))
    (alias . ,(or (neoment-invited-room-alias room) :null))
    (topic . ,(or (neoment-invited-room-topic room) ""))
    (members . ,(neoment-invited-room-members room))
    (avatar_url . ,(or (neoment-invited-room-avatar-url room) :null))
    (inviter . ,(or (neoment-invited-room-inviter room) :null))))

(defun neoment-storage--invited-room-from-json (data)
  "Return the invited room described by the parsed JSON DATA."
  (neoment-invited-room--create
   :id (alist-get 'id data)
   :name (or (alist-get 'name data) (alist-get 'id data))
   :alias (alist-get 'alias data)
   :topic (or (alist-get 'topic data) "")
   ;; A name saved by an earlier version may not be a string: use the
   ;; member's id instead, as for a member without a name.
   :members (mapcar (lambda (p)
                      (let ((id (symbol-name (car p))))
                        (cons id (if (stringp (cdr p)) (cdr p) id))))
                    (alist-get 'members data))
   :avatar-url (alist-get 'avatar_url data)
   ;; Caches written before invites kept their inviter have none.
   :inviter (let ((inviter (alist-get 'inviter data)))
              (and (stringp inviter) inviter))))

(defun neoment-storage-cache-json (&optional client)
  "Return the JSON form of the room cache of CLIENT."
  (let ((client (or client neoment--client))
        rooms invited knocked)
    (maphash (lambda (id room)
               (push (cons id (neoment-storage--room-to-json room)) rooms))
             (neoment-client-rooms client))
    (maphash (lambda (id room)
               (push (cons id (neoment-storage--invited-room-to-json room)) invited))
             (neoment-client-invited-rooms client))
    (maphash (lambda (id name) (push (cons id name) knocked))
             (neoment-client-knocked-rooms client))
    ;; While the encryption helper has not stored a response, its token
    ;; stays the one it was requested with, so the server sends the
    ;; response again when Emacs dies meanwhile.
    `((sync_token . ,(or (if-let* ((batches (neoment-client-crypto-batches client)))
                             (caar batches)
                           (neoment-client-sync-token client))
                         :null))
      (rooms . ,(nreverse rooms))
      (invited_rooms . ,(nreverse invited))
      (knocked_rooms . ,(nreverse knocked))
      ;; A vector, so an empty list is saved as [] and not as {}.  An
      ;; unknown list is not saved, so it stays unknown on the next start.
      ,@(let ((ignored (neoment-client-ignored-users client)))
          (and (listp ignored)
               `((ignored_users . ,(vconcat ignored)))))
      ;; Only the known types are saved, null for none, so an unknown
      ;; type stays unknown on the next start.
      ,@(let ((packs (neoment-client-user-image-packs client)))
          (and (consp packs)
               `((image_packs
                  . ,(let (object)
                       (dolist (entry '((user_emotes . :user-emotes)
                                        (emote_rooms . :emote-rooms)))
                         (let ((content (plist-get packs (cdr entry))))
                           (unless (eq content 'unknown)
                             (push (cons (car entry) (or content :null)) object))))
                       (nreverse object)))))))))

(defun neoment-storage-load-cache-json (data &optional client)
  "Load the parsed room cache DATA into CLIENT."
  (let ((client (or client neoment--client)))
    (setf (neoment-client-sync-token client) (alist-get 'sync_token data))
    (dolist (pair (alist-get 'rooms data))
      (puthash (symbol-name (car pair))
               (neoment-storage--room-from-json (cdr pair))
               (neoment-client-rooms client)))
    (dolist (pair (alist-get 'invited_rooms data))
      (puthash (symbol-name (car pair))
               (neoment-storage--invited-room-from-json (cdr pair))
               (neoment-client-invited-rooms client)))
    ;; Caches written before knocking existed have no `knocked_rooms'.
    (dolist (pair (alist-get 'knocked_rooms data))
      (let ((id (symbol-name (car pair))))
        (puthash id (if (stringp (cdr pair)) (cdr pair) id)
                 (neoment-client-knocked-rooms client))))
    ;; Caches written before image packs existed have no
    ;; `image_packs': the pack data stays unknown, as does a type it
    ;; does not name.
    (let ((packs (alist-get 'image_packs data)))
      (when (consp packs)
        (let ((neoment--client client))
          (dolist (entry '((user_emotes . "im.ponies.user_emotes")
                           (emote_rooms . "im.ponies.emote_rooms")))
            (when-let* ((pair (assq (car entry) packs)))
              (neoment-client-set-image-pack-data (cdr entry) (cdr pair)))))))
    ;; Caches written before ignoring existed have no `ignored_users':
    ;; the list stays unknown.
    (when-let* ((entry (assq 'ignored_users data)))
      (let ((ignored (neoment-client-normalize-ignored-users (cdr entry))))
        (setf (neoment-client-ignored-users client) ignored)
        (let ((invited (neoment-client-invited-rooms client)))
          (dolist (id (hash-table-keys invited))
            (when (member (neoment-invited-room-inviter (gethash id invited)) ignored)
              (remhash id invited))))))))

;;;; Session

(defconst neoment-storage-max-session-age (* 7 24 60 60)
  "Age in seconds after which a session without refresh token expires.")

(defun neoment-storage-session-json (&optional client)
  "Return the JSON form of the credentials of CLIENT."
  (let ((client (or client neoment--client)))
    `((user_id . ,(neoment-client-user-id client))
      (homeserver . ,(neoment-client-homeserver client))
      (device_id . ,(neoment-client-device-id client))
      (access_token . ,(neoment-client-access-token client))
      (refresh_token . ,(or (neoment-client-refresh-token client) :null))
      (expires_at . ,(or (neoment-client-expires-at client) :null))
      (refresh . ,(if (neoment-client-refresh client)
                      (neoment-storage--plist-to-alist (neoment-client-refresh client))
                    :null))
      (last_save . ,(truncate (float-time))))))

(defun neoment-storage-save-session (&optional client)
  "Save the session and the room cache of CLIENT.
Nothing is written when `neoment-save-session' is nil."
  (let ((client (or client neoment--client)))
    (when (and neoment-save-session client
               (neoment-client-access-token client))
      (neoment-storage-write-json (neoment-storage-cache-file)
                                  (neoment-storage-cache-json client))
      (neoment-storage-write-json (neoment-storage-session-file)
                                  (neoment-storage-session-json client))
      t)))

(defun neoment-storage-read-session ()
  "Return the saved session as a parsed alist, or nil."
  (neoment-storage-read-json (neoment-storage-session-file)))

(defun neoment-storage-restore-session ()
  "Restore the saved session into a new client.
Return non-nil on success."
  (let ((data (neoment-storage-read-session)))
    (cond
     ((not (alist-get 'access_token data)) nil)
     ((and (not (alist-get 'refresh_token data))
           (alist-get 'last_save data)
           (> (- (float-time) (alist-get 'last_save data))
              neoment-storage-max-session-age))
      (neoment-notify--message "Session data is expired, please log in again"
                               'warn)
      nil)
     (t
      (setq neoment--client nil)
      (neoment-client-reset (alist-get 'homeserver data))
      (let ((client neoment--client))
        (setf (neoment-client-device-id client)
              (or (alist-get 'device_id data) neoment-default-device-id)
              (neoment-client-access-token client) (alist-get 'access_token data)
              (neoment-client-refresh-token client) (alist-get 'refresh_token data)
              (neoment-client-expires-at client) (alist-get 'expires_at data)
              (neoment-client-refresh client)
              (and (alist-get 'refresh data)
                   (neoment-storage--alist-to-plist (alist-get 'refresh data)))
              (neoment-client-user-id client) (alist-get 'user_id data))
        (let ((cache (neoment-storage-read-json (neoment-storage-cache-file))))
          (when cache
            (neoment-storage-load-cache-json cache client))))
      (neoment-notify--message
       (format "Matrix session restored for %s" (neoment-user-id)))
      t))))

(defun neoment-storage-clear-session ()
  "Delete the saved session, the cache and the UI state.
The OAuth client ids are kept."
  (neoment-storage-delete (neoment-storage-session-file))
  (neoment-storage-delete (neoment-storage-cache-file))
  (neoment-storage-delete (neoment-storage-ui-state-file)))

;;;###autoload
(defun neoment-clear-cache ()
  "Delete the room cache file."
  (interactive)
  (let ((file (neoment-storage-cache-file)))
    (if (not (file-exists-p file))
        (neoment-notify--message "No cache file found to remove")
      (let ((size-kb (/ (file-attribute-size (file-attributes file)) 1024)))
        (delete-file file)
        (neoment-notify--message
         (format "Neoment cache removed (%dKB)" size-kb))))))

(provide 'neoment-storage)
;;; neoment-storage.el ends here

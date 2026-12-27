;;; neoment-preview.el --- Preview rooms without joining  -*- lexical-binding: t; -*-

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

;; A read-only preview of the recent timeline of a room the user has
;; not joined (a world-readable room).  The preview renders messages as
;; a room buffer does, sends nothing to the room and stores nothing:
;; its room struct is never one of the client's joined rooms and is
;; dropped when the buffer is killed.  `j' joins the room.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-events)
(require 'neoment-decrypt)
(require 'neoment-notify)
(require 'neoment-rooms)
(require 'neoment-room)
(require 'neoment-media)

(defvar-local neoment-preview--id nil
  "Id of the room previewed in the current buffer.")

(defvar-local neoment-preview--via nil
  "Servers to join the previewed room through.")

(defvar-local neoment-preview--join-rule nil
  "Join rule of the previewed room, or nil when unknown.")

(defvar-local neoment-preview--alias nil
  "Canonical alias of the previewed room, or nil.")

(defvar-local neoment-preview--load 0
  "Number of the latest load of the buffer.
A load whose number differs from it was superseded and is dropped.")

(defconst neoment-preview--cannot-preview
  "This room can't be previewed; join it to read messages"
  "Question asked when a room cannot be previewed.")

(defconst neoment-preview--not-on-server
  "Your homeserver isn't in this room yet, so it can't be previewed; join it to read messages"
  "Question asked when the homeserver refuses the messages of a room.
A homeserver serves the messages of a world-readable room only when it
already holds the room, that is when one of its users is or was in it:
Matrix has no preview over federation.")

(defconst neoment-preview--first-page-query
  '((filter . "{\"lazy_load_members\":true}"))
  "Query parameters of the first page of a preview, in place of `from'.")

;;;; Buffer

(defun neoment-preview--header-line ()
  "Return the header line of the current preview buffer."
  (let* ((room neoment-preview--room)
         (name (if room (neoment-room-name room) neoment-preview--id))
         (topic (and room (neoment-room-topic room))))
    (concat "Preview — not joined · " name
            (if (and (stringp topic) (not (string-empty-p topic)))
                (concat " - " (replace-regexp-in-string "\n" " " topic))
              "")
            " · j join, q close")))

(defvar-keymap neoment-preview-mode-map
  :doc "Keymap of `neoment-preview-mode'.
Only commands that do not write to the room are bound."
  :parent special-mode-map
  "n" #'neoment-room-next-message
  "p" #'neoment-room-previous-message
  "P" #'neoment-preview-load-previous
  "R" #'neoment-room-goto-replied
  "TAB" #'neoment-room-toggle-reply-quote
  "o" #'neoment-room-open-attachment
  "O" #'neoment-room-open-attachment-with
  "s" #'neoment-room-save-attachment
  "z" #'neoment-room-toggle-image-zoom
  "V" #'neoment-room-show-event
  "j" #'neoment-preview-join
  "g" #'revert-buffer
  "q" #'neoment-preview-quit
  "f" #'neoment-pick-room
  "F" #'neoment-pick-open-room
  "l" #'neoment-toggle-rooms-list
  "?" #'describe-mode)

(define-derived-mode neoment-preview-mode special-mode "Neoment Preview"
  "Major mode for the preview of a room the user has not joined.
Nothing is sent to the previewed room from this buffer.

\\{neoment-preview-mode-map}"
  (neoment-room--setup-display)
  (setq-local revert-buffer-function (lambda (&rest _) (neoment-preview-reload))
              header-line-format '(:eval (neoment-preview--header-line))
              neoment-room--render-function #'neoment-preview--render)
  (add-hook 'kill-buffer-hook #'neoment-preview--on-kill nil t))

(add-hook 'neoment-preview-mode-hook #'neoment-media--setup-room-buffer)

(defun neoment-preview--ensure-buffer ()
  "Signal a user error unless the current buffer is a preview buffer."
  (unless (and (eq major-mode 'neoment-preview-mode) neoment-preview--id)
    (user-error "Not in a preview buffer")))

(defun neoment-preview--buffers (&optional room-id)
  "Return the live preview buffers of ROOM-ID, or all of them when nil."
  (seq-filter (lambda (buffer)
                (and (eq (buffer-local-value 'major-mode buffer) 'neoment-preview-mode)
                     (or (null room-id)
                         (equal (buffer-local-value 'neoment-preview--id buffer)
                                room-id))))
              (buffer-list)))

(defun neoment-preview--render ()
  "Re-render the current preview buffer, keeping point.
Nothing is sent: no read marker or receipt."
  (when neoment-preview--room
    (let ((neoment--bubble-edges (neoment-faces-buffer-bubble-edges)))
      (neoment-room--rerender
       (neoment-room-render-room neoment-preview--room nil t)))))

(defun neoment-preview--room-changed (room-id)
  "Schedule a re-render of the preview buffers of ROOM-ID (all when nil)."
  (dolist (buffer (neoment-preview--buffers room-id))
    (neoment-ui-schedule buffer #'neoment-preview--render)))

(add-hook 'neoment-client-room-changed-functions #'neoment-preview--room-changed)

(defun neoment-preview--drop-room (room)
  "Forget the preview room struct ROOM: its registry entry and reply quotes.
The cached reply quotes stay when a tracked joined room of the same id
exists, since they are keyed by room id and are that room's too."
  (when room
    (neoment-client-remove-preview-room room)
    (let ((joined (neoment-has-room (neoment-room-id room))))
      (unless (and joined (neoment-room-is-tracked joined))
        (neoment-events-forget-room-replies room)))))

(defun neoment-preview--on-kill ()
  "Drop the previewed room when its preview buffer is killed."
  (neoment-preview--drop-room neoment-preview--room)
  (setq neoment-preview--room nil))

(defun neoment-preview-quit ()
  "Close the preview."
  (interactive)
  (kill-buffer (current-buffer)))

;;;; Loading

(defun neoment-preview--cannot-preview-error-p (err)
  "Return non-nil when ERR says the room cannot be previewed."
  (or (memql (plist-get err :status) '(403 404))
      (member (plist-get err :errcode) '("M_FORBIDDEN" "M_NOT_FOUND"))))

(defun neoment-preview-offer-join (room-id &optional via join-rule alias question)
  "Say that ROOM-ID cannot be previewed and offer to join or knock.
The choices are Join and Cancel, or Knock and Cancel when JOIN-RULE is
`knock'.  Joins and knocks go through the servers VIA; ALIAS names the
room.  QUESTION replaces the default `neoment-preview--cannot-preview'.
Callbacks of server replies defer `neoment-preview--offer-join-when-free'
instead, which skips the question while the minibuffer is busy."
  (let* ((knock (equal join-rule "knock"))
         (answer (car (read-multiple-choice
                       (or question neoment-preview--cannot-preview)
                       (if knock
                           '((?k "Knock") (?c "Cancel"))
                         '((?j "Join") (?c "Cancel")))))))
    (when (memq answer '(?j ?k))
      (neoment-rooms-join-or-knock room-id :alias alias :join-rule join-rule
                                   :via via :confirmed t
                                   :on-joined #'neoment-preview--kill-buffers))))

(defun neoment-preview--minibuffer-busy-p (name)
  "Return non-nil, saying so, when the minibuffer is busy.
For callbacks of server replies that would show a preview or ask a
question: when the minibuffer is active, a message naming the room NAME
says the preview was not opened and to preview it again."
  (when (active-minibuffer-window)
    (neoment-notify--message
     (format "Preview of %s not opened: minibuffer is busy; preview it again" name))
    t))

(defun neoment-preview--offer-join-when-free (room-id &optional via join-rule alias question)
  "Call `neoment-preview-offer-join' unless the minibuffer is busy.
ROOM-ID, VIA, JOIN-RULE, ALIAS and QUESTION are passed on.  For
callbacks of server replies, deferred so the check runs when the
question would be asked."
  (unless (neoment-preview--minibuffer-busy-p (or alias room-id))
    (neoment-preview-offer-join room-id via join-rule alias question)))

(defun neoment-preview--kill-buffers (room-id)
  "Kill the preview buffers of ROOM-ID."
  (dolist (buffer (neoment-preview--buffers room-id))
    (kill-buffer buffer)))

(defun neoment-preview--failed (target err)
  "Show that the preview of TARGET failed with ERR."
  (neoment-notify--error
   (format "Failed to preview room %s: %s" target (neoment-http-error-message err))))

(defun neoment-preview--non-empty (value)
  "Return VALUE when it is a non-empty string, else nil."
  (and (stringp value) (not (string-empty-p value)) value))

(defun neoment-preview--show (buffer room-id room via join-rule alias)
  "Show the preview ROOM of ROOM-ID in BUFFER.
When BUFFER is nil, a live preview buffer of ROOM-ID is reused, or a
new one created.  VIA, JOIN-RULE and ALIAS are kept for joining.
When the minibuffer is busy, a buffer that would have to be displayed is
not: a new one is not created (return nil), and a hidden one is
refreshed but stays hidden.  Return the buffer."
  ;; Another load of the same room may have created its preview while
  ;; this one was in flight: reuse that buffer.
  (let* ((buffer (or buffer (car (neoment-preview--buffers room-id))))
         (new (null buffer))
         (display (or new (not (get-buffer-window buffer t))))
         (busy (and display
                    (neoment-preview--minibuffer-busy-p (neoment-room-name room)))))
    (if (and new busy)
        (progn
          (neoment-preview--drop-room room)
          nil)
      (neoment-preview--install buffer room-id room via join-rule alias
                                (and display (not busy))))))

(defun neoment-preview--install (buffer room-id room via join-rule alias display)
  "Install the preview ROOM of ROOM-ID in BUFFER and render it.
BUFFER nil means a new one.  VIA, JOIN-RULE and ALIAS are kept for
joining.  When DISPLAY is non-nil, BUFFER is shown in the target window.
Return the buffer."
  (let ((buffer (or buffer
                    (generate-new-buffer
                     (format "*neoment-preview: %s*" (neoment-room-name room))))))
    (with-current-buffer buffer
      (unless (eq major-mode 'neoment-preview-mode)
        (neoment-preview-mode))
      ;; Only the registry entry of the replaced struct goes: the reply
      ;; quotes are keyed by room id, so forgetting them would drop the
      ;; new page's too.  A reload forgets the old ones before fetching.
      (let ((old neoment-preview--room))
        (unless (or (null old) (eq old room))
          (neoment-client-remove-preview-room old)))
      (setq neoment-preview--id room-id
            neoment-preview--room room
            neoment-preview--via via
            neoment-preview--join-rule join-rule
            neoment-preview--alias alias)
      (neoment-client-add-preview-room room)
      ;; Its first page was handled before.
      (neoment-decrypt-update-room room)
      (rename-buffer (format "*neoment-preview: %s*" (neoment-room-name room)) t))
    (when display
      (select-window (neoment-rooms-target-window))
      (switch-to-buffer buffer))
    (with-current-buffer buffer
      (neoment-preview--render)
      (goto-char (point-max))
      (dolist (window (get-buffer-window-list buffer nil t))
        (set-window-point window (point-max))))
    buffer))

(defun neoment-preview--fetch-messages (buffer room-id summary via join-rule alias)
  "Fetch the first page of ROOM-ID and show it in a preview.
BUFFER is the preview buffer being reloaded, or nil.  SUMMARY is the
room summary, or nil.  VIA, JOIN-RULE and ALIAS are kept for joining."
  (let* ((name (or (neoment-preview--non-empty (alist-get 'name summary))
                   alias room-id))
         (room (neoment-room--create :id room-id :name name :is-tracked t
                                     :aliases (and alias (list alias))
                                     :topic (or (neoment-preview--non-empty
                                                 (alist-get 'topic summary))
                                                "")))
         (load (and buffer (with-current-buffer buffer
                             (cl-incf neoment-preview--load)))))
    (neoment-room--fetch-history
     room
     (lambda (result)
       (let ((err (plist-get result :error)))
         (cond
          ((and buffer (not (neoment-ui-load-current-p
                             buffer 'neoment-preview--load load))))
          ((and err (neoment-preview--cannot-preview-error-p err))
           ;; A room the summary calls world readable is refused only
           ;; when the homeserver doesn't hold it; without that word the
           ;; refusal may have other causes, so the question stays general.
           (neoment--defer #'neoment-preview--offer-join-when-free
                           room-id via join-rule alias
                           (and (eq (alist-get 'world_readable summary) t)
                                neoment-preview--not-on-server)))
          (err (neoment-preview--failed (or alias room-id) err))
          (t (neoment-preview--show buffer room-id room via join-rule alias)))))
     neoment-preview--first-page-query)))

(defun neoment-preview--load-room (buffer target room-id via join-rule alias)
  "Preview ROOM-ID, named TARGET by the user, in BUFFER (nil: a new one).
The summary is requested first: it tells whether the room can be
previewed, and opens a joined room or a space instead.  VIA, JOIN-RULE
and ALIAS come from the opener; the summary fills in those missing."
  (if (and (null buffer) (neoment-room-is-member-p room-id))
      (progn
        (when (neoment-rooms-open-room-when-free room-id nil (or alias target))
          (neoment-notify--message (format "Room %s already joined. Opening..." target))))
    (neoment-api-room-summary
     room-id via
     (lambda (result)
       (let* ((summary (plist-get result :ok))
              (join-rule (or join-rule
                             (neoment-preview--non-empty (alist-get 'join_rule summary))))
              (alias (or alias (neoment-preview--non-empty
                                (alist-get 'canonical_alias summary)))))
         (cond
          ((and buffer (not (buffer-live-p buffer))))
          ((equal (alist-get 'room_type summary) "m.space")
           (neoment-rooms-open-room-when-free room-id t (or alias target)))
          ((and (null buffer) (equal (alist-get 'membership summary) "join"))
           (when (neoment-rooms-open-room-when-free room-id nil (or alias target))
             (neoment-notify--message (format "Room %s already joined. Opening..." target))))
          ((eq (alist-get 'world_readable summary) :false)
           (neoment--defer #'neoment-preview--offer-join-when-free
                           room-id via join-rule alias))
          (t (neoment-preview--fetch-messages buffer room-id summary via
                                              join-rule alias))))))))

(defun neoment-preview--reload-existing (buffer via join-rule alias)
  "Show the preview BUFFER and reload it.
VIA are added to its servers; JOIN-RULE and ALIAS replace its own
when non-nil."
  (select-window (neoment-rooms-target-window))
  (switch-to-buffer buffer)
  (setq neoment-preview--via (delete-dups (append neoment-preview--via via)))
  (when join-rule (setq neoment-preview--join-rule join-rule))
  (when alias (setq neoment-preview--alias alias))
  (neoment-preview-reload))

;;;###autoload
(defun neoment-preview-room (target &optional via join-rule alias)
  "Preview TARGET, a room id or alias, without joining it.
VIA are servers to reach the room through, and JOIN-RULE and ALIAS the
room's join rule and canonical alias, for a later join; the room
summary fills in those not given.  A room the user is a member of
opens, and a space opens in the space buffer."
  (interactive (list (read-string "Room id or alias: ")))
  (let ((target (string-trim target)))
    (cond
     ((not (neoment-logged-in-p))
      (neoment-notify--error "Not logged in"))
     ((string-empty-p target)
      (neoment-notify--error "Enter a room id or alias to preview"))
     ((string-prefix-p "@" target)
      (neoment-notify--error
       (format "Cannot preview the user %s; enter a room id or alias" target)))
     ((neoment-room--joined-id target)
      (neoment-notify--message (format "Room %s already joined. Opening..." target))
      (neoment-rooms-open-room (neoment-room--joined-id target)))
     (t
      (let ((existing (and (string-prefix-p "!" target)
                           (car (neoment-preview--buffers target)))))
        (if existing
            (neoment-preview--reload-existing existing via join-rule alias)
          (neoment-notify--message (format "Loading preview of %s..." target))
          (if (not (string-prefix-p "#" target))
              (neoment-preview--load-room nil target target via join-rule alias)
            (neoment-api-resolve-alias
             target
             (lambda (result)
               (let ((err (plist-get result :error)))
                 (cond
                  ((and err (or (eql (plist-get err :status) 404)
                                (equal (plist-get err :errcode) "M_NOT_FOUND")))
                   (neoment-notify--error (format "Room %s not found" target)))
                  (err (neoment-preview--failed target err))
                  (t
                   (let* ((room-id (car (plist-get result :ok)))
                          (via (delete-dups (append via (cdr (plist-get result :ok)))))
                          (existing (car (neoment-preview--buffers room-id))))
                     (cond
                      ((not existing)
                       (neoment-preview--load-room nil target room-id via join-rule
                                                   (or alias target)))
                      ((not (neoment-preview--minibuffer-busy-p (or alias target)))
                       (neoment-preview--reload-existing existing via join-rule
                                                         (or alias target)))))))))))))))))

;;;; Commands

(defun neoment-preview-reload ()
  "Drop the loaded messages and fetch the summary and the newest page again."
  (interactive)
  (neoment-preview--ensure-buffer)
  (let ((buffer (current-buffer)))
    (neoment-notify--message (format "Loading preview of %s..."
                                     (or neoment-preview--alias neoment-preview--id)))
    ;; The reply quotes are keyed by room id: drop the old ones before
    ;; the new page caches its own.
    (when neoment-preview--room
      (let ((joined (neoment-has-room neoment-preview--id)))
        (unless (and joined (neoment-room-is-tracked joined))
          (neoment-events-forget-room-replies neoment-preview--room))))
    (neoment-preview--load-room buffer
                                (or neoment-preview--alias neoment-preview--id)
                                neoment-preview--id neoment-preview--via
                                neoment-preview--join-rule neoment-preview--alias)))

(defun neoment-preview-load-previous ()
  "Load the previous page of the previewed room's timeline."
  (interactive)
  (neoment-preview--ensure-buffer)
  (let ((buffer (current-buffer))
        (room neoment-preview--room))
    (unless (eq (neoment-room-prev-batch room) 'end)
      (neoment-notify--message "Loading more messages..."))
    (neoment-room--fetch-history
     room
     (lambda (result)
       (let ((err (plist-get result :error)))
         (cond
          ((and err (equal (plist-get err :error) "No more messages to load")))
          (err
           (neoment-notify--error
            (concat "Error loading more messages: " (neoment-http-error-message err))))
          ((and (buffer-live-p buffer)
                (eq (buffer-local-value 'neoment-preview--room buffer) room))
           (neoment-notify--message "Messages loaded")
           (with-current-buffer buffer
             (neoment-preview--render)))))))))

(defun neoment-preview-join ()
  "Join the previewed room, as the room directory does.
On success the preview is closed and the room opens."
  (interactive)
  (neoment-preview--ensure-buffer)
  (neoment-rooms-join-or-knock neoment-preview--id
                               :alias neoment-preview--alias
                               :join-rule neoment-preview--join-rule
                               :via neoment-preview--via
                               :on-joined #'neoment-preview--kill-buffers))

(provide 'neoment-preview)
;;; neoment-preview.el ends here

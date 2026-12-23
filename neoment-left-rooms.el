;;; neoment-left-rooms.el --- Rooms the user left  -*- lexical-binding: t; -*-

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

;; A buffer listing the rooms the user left, was kicked from or was
;; banned from and has not forgotten.  The list comes from a one-off
;; sync with `include_leave', sent when the buffer is created or
;; reloaded, whose response is never applied to the client: left rooms
;; stay out of the room list.  From the room at point, the user can
;; forget the room for good or join it again.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'neoment-config)
(require 'neoment-faces)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-sync)
(require 'neoment-rooms)
(require 'neoment-room)

(defconst neoment-left-rooms-buffer-name "*neoment: left rooms*"
  "Name of the left rooms buffer.")

(defconst neoment-left-rooms--max-excluded 50
  "Most joined and invited rooms listed in the request's `not_rooms'.
With more, `not_rooms' is left out so the request URL stays short.")

(defconst neoment-left-rooms--no-room "No room under the cursor"
  "Message shown when no room is on the current line.")

(defconst neoment-left-rooms--other-session
  "This list belongs to another session; press g to reload"
  "Message shown when the list was loaded for another session.")

(defvar-local neoment-left-rooms--entries nil
  "Left room entries shown in the buffer, in order.
Each is a plist, see `neoment-left-rooms--entries'.")

(defvar-local neoment-left-rooms--loaded nil
  "Non-nil once a response listed the rooms of the buffer.")

(defvar-local neoment-left-rooms--loading nil
  "Non-nil while a left rooms request of the buffer is in flight.")

(defvar-local neoment-left-rooms--failed nil
  "Non-nil when the latest request of the buffer failed.
A string is the line shown in place of the rooms.")

(defvar-local neoment-left-rooms--load 0
  "Number of the latest load of the buffer.
A response whose load number differs from it was superseded and is
dropped.")

(defvar-local neoment-left-rooms--client nil
  "Client the rooms of the buffer were loaded for.")

;;;; Request

(defun neoment-left-rooms--excluded ()
  "Return the ids of the joined and invited rooms, sorted.
Return nil when there are more than `neoment-left-rooms--max-excluded'."
  (let ((ids (delete-dups
              (append (hash-table-keys (neoment-client-rooms neoment--client))
                      (hash-table-keys (neoment-client-invited-rooms neoment--client))))))
    (and (<= (length ids) neoment-left-rooms--max-excluded)
         (sort ids #'string<))))

;;;; Parsing

(defun neoment-left-rooms--non-empty (value)
  "Return VALUE when it is a non-empty string, else nil."
  (and (stringp value) (not (string-empty-p value)) value))

(defun neoment-left-rooms--member-event (events user-id)
  "Return the last `m.room.member' event of USER-ID in EVENTS, or nil."
  (seq-find (lambda (e)
              (and (equal (alist-get 'type e) "m.room.member")
                   (equal (alist-get 'state_key e) user-id)))
            (reverse events)))

(defun neoment-left-rooms--state-content (events type)
  "Return the content of the last state event of TYPE in EVENTS, or nil."
  (alist-get 'content (seq-find (lambda (e) (equal (alist-get 'type e) type))
                                (reverse events))))

(defun neoment-left-rooms--server (id)
  "Return the server part of the room or user ID, or nil when it has none."
  (and (stringp id) (string-match ":\\(.+\\)\\'" id) (match-string 1 id)))

(defun neoment-left-rooms--who (sender timeline state)
  "Return the name of SENDER from the TIMELINE and STATE events.
It is the non-empty display name of the sender's member event, else
SENDER."
  (or (neoment-left-rooms--non-empty
       (neoment-json-get (or (neoment-left-rooms--member-event timeline sender)
                             (neoment-left-rooms--member-event state sender))
                         'content 'displayname))
      sender))

(defun neoment-left-rooms--status (event user-id timeline state)
  "Return the status of the user's membership EVENT, as a string.
USER-ID is the user; TIMELINE and STATE are the room's events, which
name the sender.  A nil EVENT is `left'."
  (if (null event)
      "left"
    (let* ((membership (neoment-json-get event 'content 'membership))
           (sender (alist-get 'sender event))
           (own (equal sender user-id))
           (previous (or (neoment-json-get event 'unsigned 'prev_content 'membership)
                         (neoment-json-get event 'prev_content 'membership)))
           (who (and (not own) (neoment-left-rooms--who sender timeline state)))
           (reason (neoment-left-rooms--non-empty
                    (car (split-string (or (neoment-left-rooms--non-empty
                                            (neoment-json-get event 'content 'reason))
                                           "")
                                       "\n"))))
           (status
            (cond
             ((equal membership "ban") (concat "banned by " (or who sender)))
             ((or own (not (equal membership "leave")))
              (pcase previous
                ("invite" "invite rejected")
                ("knock" "knock withdrawn")
                (_ "left")))
             ((equal previous "invite") (concat "invite withdrawn by " who))
             ((equal previous "knock") (concat "knock declined by " who))
             ((equal previous "ban") (concat "unbanned by " who))
             (t (concat "kicked by " who)))))
      (if reason (concat status ": " reason) status))))

(defun neoment-left-rooms--entry (room-id data user-id)
  "Return the entry of the left room ROOM-ID from its sync DATA.
USER-ID is the user.  See `neoment-left-rooms--entries'."
  (let* ((timeline (neoment-json-get data 'timeline 'events))
         (state (neoment-json-get data 'state 'events))
         (event (or (neoment-left-rooms--member-event timeline user-id)
                    (neoment-left-rooms--member-event state user-id)))
         (timestamp (and event (numberp (alist-get 'origin_server_ts event))
                         (alist-get 'origin_server_ts event))))
    (list :room-id room-id
          :name (neoment-sync-room-name-from-state room-id state)
          :status (neoment-left-rooms--status event user-id timeline state)
          :timestamp timestamp
          :date (and timestamp
                     (format-time-string "%Y-%m-%d %H:%M" (/ timestamp 1000)
                                         neoment-room-time-zone))
          :space (equal (alist-get 'type (neoment-left-rooms--state-content
                                          state "m.room.create"))
                        "m.space")
          :join-rule (neoment-left-rooms--non-empty
                      (alist-get 'join_rule (neoment-left-rooms--state-content
                                             state "m.room.join_rules")))
          :via (delete-dups
                (delq nil (list (neoment-left-rooms--server room-id)
                                (and event (neoment-left-rooms--server
                                            (alist-get 'sender event)))))))))

(defun neoment-left-rooms--entries (response user-id)
  "Return the entries of the left rooms of the sync RESPONSE.
USER-ID is the user.  Only `rooms.leave' is read and no global state
is changed.  Each entry is a plist with :room-id, :name, :status,
:timestamp and :date of the user's membership event (nil when there
is none), :space, :join-rule and :via, the servers to join through.
Entries are sorted from the most recent membership event to the
oldest; rooms without one come last, ordered by room id."
  (let ((entries (mapcar (lambda (pair)
                           (let ((key (car pair)))
                             (neoment-left-rooms--entry
                              (if (symbolp key) (symbol-name key) key)
                              (cdr pair) user-id)))
                         (neoment-json-get response 'rooms 'leave))))
    (sort entries
          (lambda (a b)
            (let ((ta (plist-get a :timestamp))
                  (tb (plist-get b :timestamp)))
              (cond
               ((and ta tb (/= ta tb)) (> ta tb))
               ((and ta (not tb)) t)
               ((and tb (not ta)) nil)
               (t (string< (plist-get a :room-id) (plist-get b :room-id)))))))))

;;;; Rendering

(defun neoment-left-rooms--line (entry name-width width)
  "Return the line of ENTRY.
The name is padded or truncated to NAME-WIDTH columns, and the status
truncated so the line fits WIDTH columns."
  (let* ((name (truncate-string-to-width (plist-get entry :name) name-width
                                         nil ?\s "…"))
         (date (propertize (string-pad (or (plist-get entry :date) "") 16)
                           'face 'neoment-comment))
         (prefix (concat name "  " date "  "))
         (room (- width (string-width prefix))))
    (propertize
     (if (> room 0)
         (concat prefix (truncate-string-to-width (plist-get entry :status)
                                                  room nil nil "…"))
       (string-trim-right prefix))
     'neoment-left-rooms-room entry)))

(defun neoment-left-rooms-render (entries loading failed width)
  "Return the text of a left rooms buffer listing ENTRIES.
LOADING is non-nil while a request is in flight and FAILED non-nil
after a failed request; when FAILED is a string, it is the line shown
in place of the rooms.  WIDTH is the number of columns lines may use.
The last line is \"Loading…\" while loading."
  (let* ((name-width (min 40 (apply #'max 0 (mapcar (lambda (e)
                                                      (string-width (plist-get e :name)))
                                                    entries))))
         (lines (cond
                 (entries (mapcar (lambda (entry)
                                    (neoment-left-rooms--line entry name-width width))
                                  entries))
                 (loading nil)
                 ((stringp failed) (list failed))
                 (failed (list "Could not load left rooms; press g to try again"))
                 (t (list "No left rooms")))))
    (when loading
      (setq lines (append lines (list "Loading…"))))
    (string-join lines "\n")))

(defun neoment-left-rooms--header ()
  "Return the header line of the current left rooms buffer."
  (if neoment-left-rooms--loaded
      (format "Left rooms (%d)" (length neoment-left-rooms--entries))
    "Left rooms"))

(defun neoment-left-rooms--render-buffer (&optional line)
  "Render the current left rooms buffer, keeping point on the same room.
When the room at point is no longer listed, point goes to LINE, or to
the same line number when LINE is nil, or to the last line.  The
point of the window showing the buffer is the one kept."
  (let* ((window (get-buffer-window (current-buffer) t))
         (width (if window (window-body-width window) 80)))
    (when window (goto-char (window-point window)))
    (let ((entry (get-text-property (line-beginning-position)
                                    'neoment-left-rooms-room)))
      (neoment-ui-replace-text
       (neoment-left-rooms-render neoment-left-rooms--entries
                                  neoment-left-rooms--loading
                                  neoment-left-rooms--failed
                                  width)
       'neoment-left-rooms-room
       (lambda (value) (plist-get value :room-id))
       (and entry (plist-get entry :room-id))
       (or line (line-number-at-pos)))
      (forward-line 0))
    (when window (set-window-point window (point)))
    (force-mode-line-update)))

;;;; Loads

(defun neoment-left-rooms--error-message (err)
  "Return the message shown when the left rooms request failed with ERR."
  (concat "Failed to load left rooms: "
          (if (equal (plist-get err :errcode) "M_LIMIT_EXCEEDED")
              "The server is rate limiting requests; try again later"
            (neoment-http-error-message err))))

(defun neoment-left-rooms--handle (buffer load client result)
  "Handle the RESULT of the left rooms request of BUFFER for LOAD.
CLIENT is the client the request was sent for.  Nothing is done when
LOAD is no longer the latest load of BUFFER, BUFFER was killed, or
CLIENT is no longer the current client."
  (when (and (neoment-ui-load-current-p buffer 'neoment-left-rooms--load load)
             client (eq client neoment--client))
    (with-current-buffer buffer
      (setq neoment-left-rooms--loading nil
            neoment-left-rooms--client client)
      (if-let* ((err (plist-get result :error)))
          (progn
            (setq neoment-left-rooms--entries nil
                  neoment-left-rooms--loaded nil
                  neoment-left-rooms--failed t)
            (neoment-left-rooms--render-buffer 1)
            (neoment-notify--error (neoment-left-rooms--error-message err)))
        (setq neoment-left-rooms--entries
              (neoment-left-rooms--entries (plist-get result :ok)
                                           (neoment-client-user-id client))
              neoment-left-rooms--loaded t)
        (neoment-left-rooms--render-buffer 1)))))

(defun neoment-left-rooms--load (buffer)
  "Start a new load of BUFFER and send the left rooms request.
The rooms listed stay, with a Loading… line, until the response."
  (with-current-buffer buffer
    (let ((load (cl-incf neoment-left-rooms--load))
          (client neoment--client))
      (setq neoment-left-rooms--failed nil
            neoment-left-rooms--loading t)
      (neoment-left-rooms--render-buffer)
      (neoment-api-left-rooms
       (neoment-left-rooms--excluded)
       (lambda (result)
         (neoment-left-rooms--handle buffer load client result))))))

(defun neoment-left-rooms--ensure-buffer ()
  "Signal a user error unless the current buffer is the left rooms buffer."
  (unless (derived-mode-p 'neoment-left-rooms-mode)
    (user-error "Not in the left rooms buffer")))

(defun neoment-left-rooms-reload ()
  "Request the left rooms again and list them."
  (interactive)
  (neoment-left-rooms--ensure-buffer)
  (if (neoment-logged-in-p)
      (neoment-left-rooms--load (current-buffer))
    (neoment-notify--error "Not logged in")))

;;;; Actions

(defun neoment-left-rooms--entry-at-point ()
  "Return the left room entry on the current line, or nil."
  (get-text-property (line-beginning-position) 'neoment-left-rooms-room))

(defun neoment-left-rooms--checked-entry ()
  "Return the entry at point when it can be acted on, else nil.
Show why it cannot: no room on the line, no session, or a list
loaded for another session."
  (let ((entry (neoment-left-rooms--entry-at-point)))
    (cond
     ((null entry)
      (neoment-notify--error neoment-left-rooms--no-room) nil)
     ((not (neoment-logged-in-p))
      (neoment-notify--error "Not logged in") nil)
     ((not (eq neoment-left-rooms--client neoment--client))
      (neoment-notify--error neoment-left-rooms--other-session) nil)
     (t entry))))

(defun neoment-left-rooms--remove (buffer room-id)
  "Remove the line of ROOM-ID from BUFFER, if it is live and lists it.
Point stays on the same line number."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (when (seq-find (lambda (e) (equal (plist-get e :room-id) room-id))
                      neoment-left-rooms--entries)
        (setq neoment-left-rooms--entries
              (seq-remove (lambda (e) (equal (plist-get e :room-id) room-id))
                          neoment-left-rooms--entries))
        (neoment-left-rooms--render-buffer)))))

(defun neoment-left-rooms-forget ()
  "Forget the room on the current line for good, after a question.
The line is removed once the server forgot the room."
  (interactive)
  (when-let* ((entry (neoment-left-rooms--checked-entry)))
    (let ((room-id (plist-get entry :room-id))
          (name (plist-get entry :name))
          (client neoment--client)
          (buffer (current-buffer)))
      (when (and (yes-or-no-p (format "Forget the room %s for good? " name))
                 ;; The user may have logged out while the question was open.
                 (eq client neoment--client))
        (neoment-api-forget
         room-id
         (lambda (result)
           (if (plist-get result :error)
               (neoment-notify--error (neoment-sync-forget-text name result))
             (neoment-left-rooms--remove buffer room-id)
             (neoment-notify--message (neoment-sync-forget-text name result)))))))))

(defun neoment-left-rooms-join ()
  "Join the room on the current line again and open it.
A room whose join rule is `knock' is knocked on instead.  The line
is removed once the room was joined."
  (interactive)
  (when-let* ((entry (neoment-left-rooms--checked-entry)))
    (let ((room-id (plist-get entry :room-id))
          (buffer (current-buffer)))
      (neoment-rooms-join-or-knock
       room-id
       :confirmed t
       :name (plist-get entry :name)
       :join-rule (plist-get entry :join-rule)
       :via (plist-get entry :via)
       :is-space (plist-get entry :space)
       :on-joined (lambda (_joined) (neoment-left-rooms--remove buffer room-id))))))

;;;; Buffer

(defun neoment-left-rooms--kill-buffer ()
  "Kill the left rooms buffer, which belongs to the ended session.
A request in flight at the reset never answers, so the buffer would
otherwise stay loading, or list another account's rooms."
  (when-let* ((buffer (get-buffer neoment-left-rooms-buffer-name)))
    (kill-buffer buffer)))

(add-hook 'neoment-client-reset-hook #'neoment-left-rooms--kill-buffer)

(defvar-keymap neoment-left-rooms-mode-map
  :doc "Keymap of `neoment-left-rooms-mode'."
  :parent special-mode-map
  "f" #'neoment-left-rooms-forget
  "j" #'neoment-left-rooms-join
  "n" #'next-line
  "p" #'previous-line
  "g" #'neoment-left-rooms-reload
  "q" #'quit-window
  "?" #'describe-mode)

(define-derived-mode neoment-left-rooms-mode special-mode "Neoment Left Rooms"
  "Major mode for the list of rooms the user left.

\\{neoment-left-rooms-mode-map}"
  (setq-local buffer-undo-list t
              truncate-lines t
              revert-buffer-function (lambda (&rest _) (neoment-left-rooms-reload))
              header-line-format '(:eval (neoment-left-rooms--header)))
  (hl-line-mode 1))

;;;###autoload
(defun neoment-left-rooms ()
  "List the rooms the user left and has not forgotten.
The list opens next to the room list.  When its buffer exists, it is
shown again as it is; press `g' there to reload it."
  (interactive)
  (if (not (neoment-logged-in-p))
      (progn (neoment-notify--error "Not logged in") nil)
    (let* ((buffer (get-buffer neoment-left-rooms-buffer-name))
           (created (not (and buffer
                              (eq (buffer-local-value 'major-mode buffer)
                                  'neoment-left-rooms-mode)))))
      (when created
        (setq buffer (get-buffer-create neoment-left-rooms-buffer-name))
        (with-current-buffer buffer
          (neoment-left-rooms-mode)))
      (select-window (neoment-rooms-target-window))
      (switch-to-buffer buffer)
      (when created
        (neoment-left-rooms--load buffer))
      buffer)))

(provide 'neoment-left-rooms)
;;; neoment-left-rooms.el ends here

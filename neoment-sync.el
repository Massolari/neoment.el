;;; neoment-sync.el --- The sync loop  -*- lexical-binding: t; -*-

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

;; A continuous /sync long-poll loop.  Each request's callback
;; processes the response and schedules the next request, so there is
;; never more than one request in flight.  The encryption sections of a
;; response go to the encryption helper before its rooms are processed,
;; and the next request waits until the helper stored them, see
;; `neoment-crypto-call-when-stored'.  An event or room that fails
;; while it is applied is skipped and the rest of the response still
;; applies; the skips are reported in one warning per sync.  Any other
;; processing error is reported as a sync error.  Either way the sync
;; token advances to the response's `next_batch', so one bad response
;; never stops or stalls the loop.  A non-local exit out of processing,
;; such as quitting the debugger, keeps the token and schedules a retry.
;; Sync errors are retried after a delay that doubles with each
;; consecutive error (1 s, 2 s, 4 s, ...), capped at 60 s.  A
;; successful sync or `neoment-sync-start' resets the delay to 1 s.

;;; Code:

(require 'cl-lib)
(require 'neoment-config)
(require 'neoment-client)
(require 'neoment-crypto)
(require 'neoment-http)
(require 'neoment-events)
(require 'neoment-gap)
(require 'neoment-notify)
(require 'neoment-storage)

(defconst neoment-sync-filter
  "{\"room\":{\"state\":{\"lazy_load_members\":true},\"timeline\":{\"limit\":1,\"lazy_load_members\":true}}}"
  "Filter sent with every sync request.")

(defconst neoment-sync-client-timeout 45
  "Seconds after which a sync request is abandoned.")

(defconst neoment-sync-save-every 10
  "The session is saved after every this many successful syncs.")

(defvar neoment-sync--save-due nil
  "Non-nil when the session must be saved before the next request.")

(defvar neoment-sync-after-functions nil
  "Functions called with the list of changed room ids after each sync.")

(defvar neoment-sync-acknowledge-function #'neoment-sync--acknowledge
  "Function called with (TEXT ROOM-ID NAME) to show a removal notice.
TEXT is the notice to acknowledge.  ROOM-ID is the room the notice
offers to forget, or nil to offer nothing.  NAME is the name the room
had, as the room itself is already removed.")

(defvar neoment-sync--running nil
  "Non-nil while the sync loop should keep running.")

(defvar neoment-sync--in-flight nil
  "Non-nil while a sync request is in flight or waits to be sent.")

(defvar neoment-sync--cancel #'ignore
  "Function that ends the last sync request, if in flight or waiting.")

(defvar neoment-sync--generation 0
  "Counter bumped when the loop stops, to drop late responses.")

(defvar neoment-sync--status (list :kind 'stopped :last-sync nil :current-count 0)
  "Sync status: plist (:kind :last-sync :current-count).")

(defvar neoment-sync--error-count 0
  "Number of consecutive sync errors.")

(defvar neoment-sync--timer nil
  "Timer of the next scheduled sync.")

(defvar neoment-sync--status-client nil
  "The client `neoment-sync--status' belongs to.")

(defun neoment-sync-status ()
  "Return the sync status plist (:kind :last-sync :current-count).
The status starts over when the client changes."
  (unless (eq neoment-sync--status-client neoment--client)
    (setq neoment-sync--status-client neoment--client)
    (neoment-sync-reset))
  neoment-sync--status)

(defun neoment-sync--set-status (&rest props)
  "Update the sync status with PROPS."
  (setq neoment-sync--status (copy-sequence (neoment-sync-status)))
  (cl-loop for (k v) on props by #'cddr
           do (setq neoment-sync--status (plist-put neoment-sync--status k v))))

(defun neoment-sync--acknowledge (text room-id name)
  "Show TEXT in the minibuffer until the user acknowledges it.
When ROOM-ID is non-nil, offer to forget that room, called NAME."
  (let ((client neoment--client)
        ;; Ask in the minibuffer even after a mouse click, or when it is
        ;; already in use.
        (use-dialog-box nil)
        (enable-recursive-minibuffers t)
        ;; The notice can interrupt typing, which must not confirm.
        (use-short-answers nil))
    ;; Not `read-multiple-choice': on Emacs 29 it cannot be quit from a
    ;; timer, and its prompt can vanish while it still reads keys.
    (when (and (eq (prog1 (read-char-from-minibuffer
                           (concat text (if room-id " (o OK, f Forget room) " " (o OK) "))
                           `(?o ?\r ,@(and room-id '(?f))))
                     ;; The echoed answer would look like a notice still
                     ;; open, and hide the one below.
                     (message nil))
                   ?f)
               (yes-or-no-p (format "Forget the room %s for good? " name))
               ;; The user may have logged out while the notice was open.
               (eq client neoment--client))
      (neoment-api-forget
       room-id
       (lambda (result)
         (if (plist-get result :error)
             (neoment-notify--error (neoment-sync-forget-text name result))
           (neoment-notify--message (neoment-sync-forget-text name result))))))))

(defun neoment-sync-forget-text (name result)
  "Return the text telling the RESULT of forgetting the room called NAME."
  (if-let* ((err (plist-get result :error)))
      (format "Could not forget room %s: %s" name (neoment-http-error-message err))
    (concat "Forgot room " name)))

(defun neoment-sync--notify-removal (room-id name text)
  "Show TEXT, telling that another user removed the user from ROOM-ID.
NAME is the name the room had.  `neoment-forget-on-leave' decides whether
the notice offers to forget the room, or the room is forgotten first and
the notice tells the result."
  (cl-flet ((show (text room-id)
              (neoment--defer neoment-sync-acknowledge-function
                              (format "Room: %s\n\n%s\n\nPress OK to acknowledge."
                                      name text)
                              room-id name)))
    (if (eq neoment-forget-on-leave t)
        (neoment-api-forget
         room-id
         (lambda (result)
           (show (concat text "\n\n" (neoment-sync-forget-text name result)) nil)))
      (show text (and (eq neoment-forget-on-leave 'ask) room-id)))))

;;;; Processing

(defun neoment-sync--room-key (key)
  "Return KEY (a parsed JSON key) as a string."
  (if (symbolp key) (symbol-name key) key))

(defun neoment-sync-room-name-from-state (room-id events)
  "Return the display name of the room ROOM-ID from the state EVENTS.
EVENTS is a list of state events, such as a knocked room's
`knock_state' or a left room's state.  The name is the non-empty
`m.room.name', else the canonical alias or its first alternative
alias, else ROOM-ID."
  (let (name alias)
    (dolist (event events)
      (pcase (alist-get 'type event)
        ("m.room.name"
         (let ((value (neoment-json-get event 'content 'name)))
           (when (and (stringp value) (not (string-empty-p value)))
             (setq name value))))
        ("m.room.canonical_alias"
         (let* ((content (alist-get 'content event))
                (value (alist-get 'alias content))
                (alt (alist-get 'alt_aliases content))
                (first (and (sequencep alt) (> (length alt) 0) (elt alt 0))))
           (setq alias (cond ((and (stringp value) (not (string-empty-p value)))
                              value)
                             ((and (stringp first) (not (string-empty-p first)))
                              first)))))))
    (or name alias room-id)))

(defun neoment-sync--process-knocked (knocks)
  "Process the KNOCKS of a sync response.  Return the knocked room ids.
Knocked rooms are recorded in the client's knocked set only; they
do not become joined or invited rooms."
  (let (updated)
    (dolist (pair knocks)
      (let ((room-id (neoment-sync--room-key (car pair))))
        (neoment-events--guard room-id nil
          (neoment-client-set-knocked
           room-id
           (neoment-sync-room-name-from-state
            room-id (neoment-json-get (cdr pair) 'knock_state 'events)))
          (push room-id updated))))
    updated))

(defun neoment-sync--process-invited (invites)
  "Process the INVITES of a sync response.  Return changed room ids."
  (let (updated)
    (dolist (pair invites)
      (let ((room-id (neoment-sync--room-key (car pair))))
        (neoment-events--guard room-id nil
          (neoment-client-clear-knocked room-id)
          (let* ((held (neoment-has-invited-room room-id))
                 (room (neoment-get-invited-room room-id))
                 (changed nil))
            (dolist (event (neoment-json-get (cdr pair) 'invite_state 'events))
              (when (neoment-events--guard room event
                      (neoment-events-handle-invited room event))
                (setq changed t)))
            ;; An invite from an ignored user is dropped.
            (if (neoment-user-ignored-p (neoment-invited-room-inviter room))
                (progn (neoment-remove-room room-id)
                       (when held (push room-id updated)))
              (when changed (push room-id updated)))))))
    updated))

(defun neoment-sync--process-joined (joined)
  "Process the JOINED rooms of a sync response.  Return changed room ids.
A room whose processing fails is skipped but still counts as changed,
since part of it may already be applied."
  (let (updated)
    (dolist (pair joined)
      (let ((room-id (neoment-sync--room-key (car pair)))
            (done nil)
            (changed nil))
        (neoment-events--guard room-id nil
          (setq changed (neoment-sync--process-joined-room room-id (cdr pair))
                done t))
        (when (or changed (not done)) (push room-id updated))))
    updated))

(defun neoment-sync--process-joined-room (room-id data)
  "Apply the sync DATA of the joined room ROOM-ID.
Return non-nil when the room changed."
  (let* ((room (neoment-get-room room-id))
         (changed nil)
         (summary (alist-get 'summary data))
         (counts (alist-get 'unread_notifications data)))
    (remhash room-id (neoment-client-invited-rooms neoment--client))
    (neoment-client-clear-knocked room-id)
    ;; An initial sync carries the whole room state, so its packs are
    ;; all there: none until its state block says otherwise.
    (when (and (null (neoment-client-sync-token neoment--client))
               (not (neoment-room-image-packs-known-p room)))
      (setf (neoment-room-image-packs room) nil))
    ;; The stable marked unread type wins over the unstable one
    ;; when one batch holds both.
    (let* ((events (neoment-json-get data 'account_data 'events))
           (stable (seq-some (lambda (event)
                               (equal (alist-get 'type event) "m.marked_unread"))
                             events))
           (neoment-events--account-data t))
      (dolist (event events)
        (unless (and stable (equal (alist-get 'type event)
                                   "com.famedly.marked_unread"))
          (when (neoment-events--guard room event
                  (neoment-events-handle room event))
            (setq changed t)))))
    ;; Someone may have left in the events that are missing.
    (when (eq (neoment-json-get data 'timeline 'limited) t)
      (setf (neoment-room-members-complete room) nil))
    ;; The state block is the room state at the start of the
    ;; timeline, so apply it first and let timeline state win.
    ;; Its events add no timeline messages.
    (when (let ((neoment-events--state-block t))
            (neoment-events-handle-multiple
             room (neoment-json-get data 'state 'events)))
      (setq changed t))
    (let ((neoment-events--timeline-limited
           (eq (neoment-json-get data 'timeline 'limited) t)))
      (when (let ((neoment-events--segment 'live))
              (neoment-events-handle-multiple
               room (neoment-json-get data 'timeline 'events)))
        (setq changed t))
      ;; A window of the timeline that the live timeline reached joins it.
      (when (neoment-room--note-page
             room (neoment-events-timeline-ids
                   (neoment-json-get data 'timeline 'events))
             'live)
        (setq changed t))
      ;; Before the echo requests, whose errors must not lose the gap.
      (when (neoment-gap-note-timeline room (alist-get 'timeline data))
        (setq changed t))
      (when neoment-events--timeline-limited
        (neoment-events-recover-echoes room)))
    (when (alist-get 'm.joined_member_count summary)
      (setf (neoment-room-joined-member-count room)
            (alist-get 'm.joined_member_count summary)))
    (when summary
      (let ((old (neoment-room-summary room)))
        (setf (neoment-room-summary room)
              (list :heroes (if (assq 'm.heroes summary)
                                (alist-get 'm.heroes summary)
                              (plist-get old :heroes))
                    :joined (or (alist-get 'm.joined_member_count summary)
                                (plist-get old :joined))
                    :invited (or (alist-get 'm.invited_member_count summary)
                                 (plist-get old :invited))))))
    (when (neoment-events-handle-multiple
           room (neoment-json-get data 'ephemeral 'events))
      (setq changed t))
    (when counts
      (let ((old-n (neoment-room-unread-notifications room))
            (old-h (neoment-room-unread-highlights room))
            (new-n (or (alist-get 'notification_count counts) 0))
            (new-h (or (alist-get 'highlight_count counts) 0)))
        (unless (and (eql old-n new-n) (eql old-h new-h))
          (setq changed t))
        (setf (neoment-room-unread-notifications room) new-n
              (neoment-room-unread-highlights room) new-h)
        (neoment-notify-room-counts-changed
         room old-n old-h new-n new-h
         (and (not (eq (neoment-json-get data 'timeline 'limited) t))
              (seq-some #'neoment-events--encrypted-relation-p
                        (neoment-json-get data 'timeline 'events))))))
    changed))

(defun neoment-sync--removal-event (events user-id)
  "Return the last leave or ban of USER-ID in EVENTS, or nil."
  (seq-find (lambda (e)
              (and (equal (alist-get 'type e) "m.room.member")
                   (equal (alist-get 'state_key e) user-id)
                   (member (neoment-json-get e 'content 'membership)
                           '("leave" "ban"))))
            (reverse events)))

(defun neoment-sync--process-left (left initial)
  "Process the LEFT rooms of a sync response.
INITIAL is non-nil for the first sync.  Return the removed room ids."
  (let ((user (neoment-user-id))
        removed)
    (dolist (pair left)
      (let ((room-id (neoment-sync--room-key (car pair)))
            (data (cdr pair)))
        (neoment-events--guard room-id nil
          (when (and (neoment-room-knocked-p room-id)
                     (not (neoment-has-room room-id))
                     (not (neoment-has-invited-room room-id)))
            ;; A knock that never got a room: no room to remove, no
            ;; removal hooks and no dialog, only a message when
            ;; someone else declined it (or banned the user).
            (let ((event (or (neoment-sync--removal-event
                              (neoment-json-get data 'timeline 'events) user)
                             (neoment-sync--removal-event
                              (neoment-json-get data 'state 'events) user)))
                  (name (neoment-knocked-room-name room-id)))
              (neoment-client-clear-knocked room-id)
              (push room-id removed)
              (when (and (not initial) event
                         (not (equal (alist-get 'sender event) user)))
                (neoment-notify--message
                 (if (equal (neoment-json-get event 'content 'membership) "ban")
                     (format "Your knock on %s was declined and you were banned" name)
                   (format "Your knock on %s was declined" name))))))
          (when (or (neoment-has-room room-id) (neoment-has-invited-room room-id))
            (let ((event (or (neoment-sync--removal-event
                              (neoment-json-get data 'timeline 'events) user)
                             (neoment-sync--removal-event
                              (neoment-json-get data 'state 'events) user)))
                  (name (neoment-room-display-name room-id))
                  message)
              ;; Build the text while the room still holds its names.
              (when (and (not initial) event
                         (not (equal (alist-get 'sender event) user)))
                (setq message (neoment-events-member-message room-id event)))
              (neoment-remove-room room-id)
              (push room-id removed)
              (when message
                (neoment-sync--notify-removal
                 room-id name (neoment-message-content message))))))))
    removed))

(defun neoment-sync--process-account-data (events)
  "Process the global account data EVENTS.  Return changed room ids."
  (let (updated)
    (dolist (event events)
      (neoment-events--guard "global account data" event
        (pcase (alist-get 'type event)
          ("m.direct"
           (dolist (pair (alist-get 'content event))
             (dolist (room-id (cdr pair))
               (let ((room (neoment-has-room room-id)))
                 (when room
                   (setf (neoment-room-is-direct room) t)
                   (push room-id updated))))))
          ("m.push_rules"
           (setf (neoment-client-push-rules neoment--client)
                 (alist-get 'content event)))
          ("m.ignored_user_list"
           (neoment-client-set-ignored-users
            (neoment-ignored-users-from-content (alist-get 'content event))))
          ((and type (or "im.ponies.user_emotes" "im.ponies.emote_rooms"))
           (neoment-client-set-image-pack-data type (alist-get 'content event))))))
    updated))

(defun neoment-sync--process-presence (events)
  "Process the presence EVENTS."
  (dolist (event events)
    (neoment-events--guard "presence" event
      (when (equal (alist-get 'type event) "m.presence")
        (let ((content (alist-get 'content event)))
          (neoment-set-presence (alist-get 'sender event)
                                (list :presence (alist-get 'presence content)
                                      :last-active-ago (alist-get 'last_active_ago content)
                                      :status-msg (alist-get 'status_msg content)
                                      :currently-active
                                      (eq (alist-get 'currently_active content) t))))))))

(defun neoment-sync--skip-description (room event err)
  "Describe the failure ERR of EVENT in ROOM for the skip report."
  (let ((id (and (consp event)
                 (ignore-errors (alist-get 'event_id event)))))
    (format "%s%s: %s"
            (neoment-events--room-label room)
            (if (stringp id) (concat " " id) "")
            (neoment-events--error-text room event err))))

(cl-defun neoment-sync-process (data)
  "Apply the sync response DATA to the current client.
An event or room that fails is skipped, and all skips are reported
in one warning.  Return the ids of the rooms that changed.
The rest is dropped when the client is replaced meanwhile."
  (let* ((client neoment--client)
         (gc-cons-threshold (max gc-cons-threshold (* 64 1024 1024)))
         (initial (null (neoment-client-sync-token neoment--client)))
         (neoment-notify--initial-sync-p initial)
         (rooms (alist-get 'rooms data))
         (skipped nil)
         (neoment-events-skip-function
          (lambda (room event err)
            (push (neoment-sync--skip-description room event err) skipped)))
         updated)
    ;; Report the skips even when a later error aborts the sync, so
    ;; they are not lost behind the sync error.
    (unwind-protect
        (progn
          (neoment-notify-clear-candidates)
          (neoment-crypto-add-sync data)
          ;; Sending to the helper can run timers and sentinels.
          (unless (eq client neoment--client)
            (cl-return-from neoment-sync-process nil))
          (setq updated
                (append (neoment-sync--process-knocked (alist-get 'knock rooms))
                        (neoment-sync--process-invited (alist-get 'invite rooms))
                        (neoment-sync--process-joined (alist-get 'join rooms))
                        (neoment-sync--process-left (alist-get 'leave rooms) initial)
                        (neoment-sync--process-account-data
                         (neoment-json-get data 'account_data 'events))))
          ;; An initial sync carries all global account data, so no
          ;; ignored list in it means nobody is ignored.
          (when (and initial
                     (not (seq-some (lambda (event)
                                      (equal (alist-get 'type event)
                                             "m.ignored_user_list"))
                                    (neoment-json-get data 'account_data 'events))))
            (neoment-client-set-ignored-users nil))
          ;; Likewise no image pack data means none.
          (when initial
            (dolist (entry neoment-client-image-pack-data-types)
              (unless (seq-some (lambda (event)
                                  (equal (alist-get 'type event) (car entry)))
                                (neoment-json-get data 'account_data 'events))
                (neoment-client-set-image-pack-data (car entry) nil))))
          (neoment-sync--process-presence (neoment-json-get data 'presence 'events))
          (neoment-notify-clear-candidates))
      (when skipped
        (neoment-notify--message
         (format "Skipped %d event(s) that failed to process: %s"
                 (length skipped) (car (last skipped)))
         'warn)))
    (let ((next (alist-get 'next_batch data)))
      (when (stringp next)
        (setf (neoment-client-sync-token neoment--client) next)))
    (setf (neoment-client-synced-at neoment--client) (float-time))
    (neoment-crypto-track-rooms
     (mapcar (lambda (pair) (neoment-sync--room-key (car pair)))
             (alist-get 'join rooms)))
    (neoment-gap-fill)
    (delete-dups updated)))

;;;; The loop

(defun neoment-sync--schedule (delay)
  "Run the next sync after DELAY seconds."
  (when (timerp neoment-sync--timer)
    (cancel-timer neoment-sync--timer))
  (setq neoment-sync--timer (run-at-time delay nil #'neoment-sync--run)))

(defun neoment-sync--query ()
  "Return the query parameters of the next sync request."
  (let ((token (neoment-client-sync-token neoment--client)))
    `((filter . ,neoment-sync-filter)
      (full_state . ,(and (null token) "true"))
      (set_presence . ,(or (neoment-client-desired-presence neoment--client)
                           "online"))
      (since . ,token)
      (timeout . "30000"))))

(defun neoment-sync--send (client generation)
  "Send a sync request of CLIENT for the loop GENERATION.
The session is saved first when that is due."
  (when neoment-sync--save-due
    (setq neoment-sync--save-due nil)
    (condition-case err
        (neoment-storage-save-session)
      (error (neoment-notify--error
              (concat "Could not save the session: " (error-message-string err))))))
  (neoment-api-request
   'get "/_matrix/client/v3/sync"
   :query (neoment-sync--query)
   :timeout neoment-sync-client-timeout
   ;; A sync stopped while it waits for a token refresh is not sent.
   :send-function (lambda (send)
                    (when (= generation neoment-sync--generation)
                      (setq neoment-sync--cancel
                            (neoment-http-cancel-function (funcall send)))))
   :callback (lambda (result)
               (neoment-sync--handle client generation result))))

(defun neoment-sync--run ()
  "Send the next sync request, unless one is in flight.
It is sent once the encryption helper stored the earlier responses."
  (when (timerp neoment-sync--timer)
    (cancel-timer neoment-sync--timer))
  (setq neoment-sync--timer nil)
  (when (and neoment-sync--running (not neoment-sync--in-flight)
             (neoment-logged-in-p))
    (let ((client neoment--client)
          (generation neoment-sync--generation))
      (setq neoment-sync--in-flight t)
      (neoment-sync--set-status :kind 'syncing)
      (when-let* ((cancel (neoment-crypto-call-when-stored
                           (lambda ()
                             (when (= generation neoment-sync--generation)
                               (neoment-sync--send client generation))))))
        (setq neoment-sync--cancel cancel)))))

(defconst neoment-sync--retry-delay 1
  "Seconds to wait before retrying after the first sync error.")

(defconst neoment-sync--max-retry-delay 60
  "Most seconds to wait before retrying after a sync error.")

(defun neoment-sync--error-delay (count)
  "Return the seconds to wait after COUNT consecutive sync errors.
The delay doubles with each error, up to `neoment-sync--max-retry-delay'."
  ;; The `min' against `neoment-sync--max-retry-delay' does the real
  ;; capping; the exponent is only clamped to keep the numbers small.
  (min neoment-sync--max-retry-delay
       (* neoment-sync--retry-delay (expt 2 (1- (min count 30))))))

(defun neoment-sync--error (message)
  "Report the sync error MESSAGE and schedule a retry."
  (cl-incf neoment-sync--error-count)
  (neoment-notify--error
   (if (<= neoment-sync--error-count 3)
       (format "Error syncing: %s\nRetrying..." message)
     (format "Error syncing: %s" message)))
  (neoment-sync--schedule (neoment-sync--error-delay neoment-sync--error-count)))

(defun neoment-sync--handle (client generation result)
  "Handle the sync RESULT of CLIENT for the loop GENERATION."
  (when (and (= generation neoment-sync--generation)
             (eq client neoment--client))
    (setq neoment-sync--in-flight nil)
    (neoment-sync--set-status :kind 'stopped)
    (if (plist-get result :error)
        (neoment-sync--error (neoment-http-error-message (plist-get result :error)))
      (let ((scheduled nil))
        ;; A non-local exit, such as quitting the debugger that
        ;; `debug-on-error' opened inside an event guard, skips the
        ;; code below that schedules the next sync.  Schedule a retry
        ;; then, so the loop never dies.  The token is left alone.
        (unwind-protect
            (let ((updated nil) (failure nil))
              ;; Plain `condition-case', not `-unless-debug': the loop
              ;; must never die from an error here.  The token still
              ;; advances, so a response that always fails cannot
              ;; stall the loop.
              (condition-case err
                  (setq updated (neoment-sync-process (plist-get result :ok)))
                (error
                 (let ((next (ignore-errors
                               (alist-get 'next_batch (plist-get result :ok)))))
                   (when (stringp next)
                     (setf (neoment-client-sync-token client) next)))
                 (setq failure (error-message-string err))))
              (cond
               ;; The loop of a replaced client ended with it.
               ((not (eq client neoment--client)))
               (failure
                (neoment-sync--error failure)
                (setq scheduled t))
               (t
                (setq neoment-sync--error-count 0)
                (let ((count (1+ (or (plist-get neoment-sync--status :current-count) 0))))
                  (neoment-sync--set-status :last-sync (truncate (float-time))
                                            :current-count count)
                  (when (zerop (% count neoment-sync-save-every))
                    (setq neoment-sync--save-due t)))
                (run-hook-with-args 'neoment-sync-after-functions updated)
                (neoment-sync--schedule 0)
                (setq scheduled t))))
          (when (and (not scheduled)
                     neoment-sync--running
                     (not neoment-sync--in-flight)
                     (= generation neoment-sync--generation)
                     (eq client neoment--client))
            (neoment-sync--schedule neoment-sync--retry-delay)))))))

;;;###autoload
(defun neoment-sync-start (&optional silent)
  "Start the sync loop, and the encryption helper when it is installed.
With SILENT, do not show a message nor start the helper."
  (interactive)
  (setq neoment-sync--running t
        neoment-sync--error-count 0)
  (unless silent
    (neoment-notify--message "Synchronization started"))
  (neoment-sync--run)
  ;; Last, so that an error in it cannot stop sync.
  (unless silent
    (neoment-crypto-start)))

;;;###autoload
(defun neoment-sync-stop (&optional silent)
  "Stop the sync loop.
With SILENT, do not show a message."
  (interactive)
  (setq neoment-sync--running nil)
  (cl-incf neoment-sync--generation)
  (when (timerp neoment-sync--timer)
    (cancel-timer neoment-sync--timer))
  (setq neoment-sync--timer nil)
  (funcall neoment-sync--cancel)
  (setq neoment-sync--in-flight nil
        neoment-sync--save-due nil
        neoment-sync--error-count 0)
  (neoment-sync--set-status :kind 'stopped)
  (unless silent
    (neoment-notify--message "Synchronization stopped")))

(defun neoment-sync--client-reset ()
  "End the loop of the replaced client.
Its answers are dropped, so its request would count as in flight forever
and the loop of the new client would never send one."
  (neoment-sync-stop t))

(add-hook 'neoment-client-reset-hook #'neoment-sync--client-reset)

(defun neoment-sync-reset ()
  "Forget the sync status of the previous session."
  (setq neoment-sync--status (list :kind 'stopped :last-sync nil :current-count 0)))

(provide 'neoment-sync)
;;; neoment-sync.el ends here

;;; neoment-echo.el --- Local echoes of messages being sent  -*- lexical-binding: t; -*-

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

;; A new message is shown in the timeline before the server confirms it,
;; as a local echo.  Echoes are kept here, in memory only and apart from
;; the messages of the rooms, so that they never reach the saved cache,
;; the last message of a room, the read receipts or the pagination.
;;
;; An echo is removed when the event of its message arrives.  When the
;; session ends or the room is left before the server confirmed the
;; message, its text goes to the buffer `*neoment-unsent*'.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'neoment-client)

(cl-defstruct (neoment-echo (:constructor neoment-echo--create)
                            (:copier nil))
  "A message sent by the user whose event has not arrived yet."
  txn-id room-id room-name
  content                               ; the content sent
  message                               ; `neoment-message' whose id is `txn-id'
  (state 'sending)                      ; `sending', `sent' or `failed'
  error                                 ; text of the last failure
  event-id                              ; once the server confirmed it
  order                                 ; greater than that of earlier echoes
  missed)                               ; non-nil when a limited sync may have
                                        ; skipped the event

(defvar neoment-echo--list nil
  "The local echoes, in the order they were first sent.")

(defvar neoment-echo--event-ids (make-hash-table :test 'equal)
  "Event id of each replaced echo, by transaction id.
The cursor of a room buffer follows an echo to its event with it.")

(defvar neoment-echo--count 0
  "Number of echoes added so far.")

(defvar neoment-echo--confirmed (make-hash-table :test 'equal)
  "Order of the last sent of the confirmed messages, by room id.")

(defun neoment-echo-add (echo)
  "Add ECHO after the other echoes."
  (setf (neoment-echo-order echo) (cl-incf neoment-echo--count))
  (setq neoment-echo--list (append neoment-echo--list (list echo))))

(defun neoment-echo-remove (echo &optional event-id)
  "Remove ECHO.
EVENT-ID, if non-nil, is the id of the event that replaces it."
  (setq neoment-echo--list (delq echo neoment-echo--list))
  (when event-id
    (puthash (neoment-echo-txn-id echo) event-id neoment-echo--event-ids)))

(defun neoment-echo-confirm (echo)
  "Record that the server confirmed the message of ECHO.
Return nil when it had confirmed one first sent later to the same room."
  (let ((room-id (neoment-echo-room-id echo)))
    (when (>= (neoment-echo-order echo) (gethash room-id neoment-echo--confirmed 0))
      (puthash room-id (neoment-echo-order echo) neoment-echo--confirmed))))

(defun neoment-echo-in-room (room-id)
  "Return the echoes of ROOM-ID, in the order they were first sent."
  (seq-filter (lambda (echo) (equal (neoment-echo-room-id echo) room-id))
              neoment-echo--list))

(defun neoment-echo-find (txn-id)
  "Return the echo with the transaction id TXN-ID, or nil."
  (seq-find (lambda (echo) (equal (neoment-echo-txn-id echo) txn-id))
            neoment-echo--list))

(defun neoment-echo-replacement (txn-id)
  "Return the id of the event that replaced the echo TXN-ID, or nil."
  (gethash txn-id neoment-echo--event-ids))

;;;; End of the session or room

(defconst neoment-echo--unsent-buffer "*neoment-unsent*"
  "Name of the buffer holding the texts of messages that were not confirmed.")

(defun neoment-echo-drop-all ()
  "Forget every echo."
  (setq neoment-echo--list nil)
  (clrhash neoment-echo--event-ids)
  (clrhash neoment-echo--confirmed))

(defun neoment-echo--rescue (&optional room-id)
  "Drop the echoes of ROOM-ID, or all of them, keeping the unsent texts.
The text of each message that the server did not confirm is added to
the buffer `*neoment-unsent*', which is then displayed."
  (let* ((echoes (if room-id (neoment-echo-in-room room-id) neoment-echo--list))
         (unsent (seq-remove (lambda (echo) (eq (neoment-echo-state echo) 'sent))
                             echoes)))
    (if room-id
        (mapc #'neoment-echo-remove echoes)
      (neoment-echo-drop-all))
    (when unsent
      (let ((buffer (get-buffer-create neoment-echo--unsent-buffer)))
        (with-current-buffer buffer
          (save-excursion
            (goto-char (point-max))
            (dolist (echo unsent)
              (insert (format "Message to %s, not confirmed by the server:\n%s\n\n"
                              (neoment-echo-room-name echo)
                              (alist-get 'body (neoment-echo-content echo)))))))
        (neoment--defer #'display-buffer buffer)))))

(add-hook 'neoment-client-reset-hook #'neoment-echo--rescue)
(add-hook 'neoment-client-room-removed-functions #'neoment-echo--rescue)
;; Quitting discards unsent messages, and their callbacks never run.
(add-hook 'neoment-http-shutdown-hook #'neoment-echo-drop-all)

(provide 'neoment-echo)
;;; neoment-echo.el ends here

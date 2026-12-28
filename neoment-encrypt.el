;;; neoment-encrypt.el --- Encryption of messages  -*- lexical-binding: t; -*-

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

;; `neoment-encrypt-send-event' sends an event encrypted when its room is
;; encrypted, and in plaintext only when `neoment-api-send-event' allows
;; it.  There is no way back from the first to the second: whatever goes
;; wrong with an encrypted event is an error.
;;
;; An event for an encrypted room goes through these steps:
;;
;; - The refusal of `neoment-encrypt-refusal': a message whose file is not
;;   encrypted is not sent, and the rest only with a ready helper.
;; - The facts of the room, which are fetched when they are not known: its
;;   members, who get the key, its encryption settings and its history
;;   visibility.  They are fetched again when sync did not work lately.
;; - `neoment-crypto-encrypt', which sends the keys first.
;; - `neoment-api-send-encrypted'.
;;
;; `neoment-encrypt--messages' has every event before the last step, so
;; that it ends when the helper goes away.
;;
;; A message with the key of an encrypted file takes these steps in every
;; room, so in one that is not encrypted it ends at the second one.
;; `neoment-encrypt-file' makes such a file.
;;
;; No text of an event may be shown in a message or an error here.

;;; Code:

(require 'cl-lib)
(require 'neoment-client)
(require 'neoment-crypto)
(require 'neoment-decrypt)
(require 'neoment-http)

;;;; What can be sent

(defun neoment-encrypt--parts (type content)
  "Return the contents that can have a file in an event of TYPE with CONTENT.
That is CONTENT and, for an edit, its new content.  A sticker has none:
its image is already public on the server."
  (and (equal type "m.room.message")
       (list content (alist-get 'm.new_content content))))

(defun neoment-encrypt-plain-file-p (type content)
  "Return non-nil when an event of TYPE with CONTENT has an unencrypted file."
  (seq-some (lambda (part) (assq 'url part)) (neoment-encrypt--parts type content)))

(defun neoment-encrypt--file-key-p (type content)
  "Return non-nil when an event of TYPE with CONTENT holds the key of a file."
  (seq-some (lambda (part)
              (or (assq 'file part) (assq 'thumbnail_file (alist-get 'info part))))
            (neoment-encrypt--parts type content)))

(defun neoment-encrypt-plain-attachment-p (attachment)
  "Return non-nil when ATTACHMENT is the plist of an unencrypted file."
  (and attachment (not (plist-get attachment :encryption))))

(defun neoment-encrypt-refusal (room &optional plain-file)
  "Return why an event cannot be sent to ROOM because it is encrypted.
Return nil when it can be, or when ROOM is not known to be encrypted.
PLAIN-FILE is non-nil when it has a file that is not encrypted."
  (when (neoment-room-encrypted-p room)
    (if plain-file
        neoment-encrypted-room-message
      (pcase (neoment-crypto-status)
        ('ready nil)
        ('starting "This room is encrypted and encryption is still starting")
        (_ (if (neoment-encryption-installed-p)
               "This room is encrypted and encryption is off"
             (concat "This room is encrypted; sending needs the encryption helper"
                     (and (neoment-crypto-default-program-p)
                          " (M-x neoment-crypto-install)"))))))))

(defun neoment-encrypt-edit-refusal (room message)
  "Return why MESSAGE cannot be edited in ROOM because it was encrypted.
Return nil when it can be.  The text of a placeholder is not known.  The
edit of another encrypted message could be sent in plaintext when ROOM
is not known to be encrypted, and that of an encrypted attachment could
not be sent."
  (when (or (neoment-message-undecryptable message)
            (and (or (neoment-message-encrypted message)
                     (plist-get (neoment-message-attachment message) :encryption))
                 (not (neoment-room-encrypted-p room))))
    "Encrypted messages cannot be edited"))

;;;; Messages

(cl-defstruct (neoment-encrypt--message (:constructor neoment-encrypt--message-create)
                                        (:copier nil))
  "An event for an encrypted room.
CONTENT is a JSON text.  CALLBACK is called once, as in
`neoment-api-send-event', unless the session ends.  QUEUED is nil until
the event was given to `neoment-crypto-encrypt', then the `float-time' of
that, or t when the members are not fetched again for it."
  room type content txn-id callback queued)

(defvar neoment-encrypt--messages nil
  "The messages that are not encrypted yet, oldest first.")

(defun neoment-encrypt--forget (message)
  "Remove MESSAGE from those that wait.
Return nil when it already ended."
  (when (memq message neoment-encrypt--messages)
    (setq neoment-encrypt--messages (delq message neoment-encrypt--messages))
    t))

(defun neoment-encrypt--fail (message text)
  "End MESSAGE with the error TEXT, unless it already ended."
  (when (neoment-encrypt--forget message)
    (neoment-crypto--guard "sending a message"
                           (neoment-encrypt--message-callback message) (list :error text))))

(defun neoment-encrypt-send-event (room-id type content callback &optional txn-id)
  "Send an event of TYPE with CONTENT to ROOM-ID, encrypted when it must be.
CALLBACK and TXN-ID are as in `neoment-api-send-event'.  A file that is
not encrypted cannot be sent to an encrypted room, and the key of one
that is cannot be sent to any other room, as it would open the file for
the server."
  (let* ((txn-id (or txn-id (neoment-api-txn-id)))
         (encrypt (lambda ()
                    (neoment-encrypt--start room-id type content callback txn-id))))
    (if (or (neoment-room-encrypted-p (neoment-has-room room-id))
            (neoment-encrypt--file-key-p type content))
        (funcall encrypt)
      (neoment-api-send-event
       room-id type content
       (lambda (result)
         ;; Then nothing was sent, or the server refused the token.
         (if (equal (plist-get result :error) neoment-encrypted-room-message)
             (funcall encrypt)
           (funcall callback result)))
       txn-id))))

(defun neoment-encrypt--start (room-id type content callback txn-id)
  "Encrypt and send an event to ROOM-ID, never in plaintext.
TYPE, CONTENT, CALLBACK and TXN-ID are as in `neoment-encrypt-send-event'."
  (let* ((room (neoment-has-room room-id))
         (text (ignore-errors (neoment-json-encode content)))
         (message (neoment-encrypt--message-create
                   :room room :type type :txn-id txn-id :callback callback
                   :content (if (or (null text) (multibyte-string-p text))
                                text
                              (decode-coding-string text 'utf-8))))
         (refusal (if (null room)
                      "You are not in this room"
                    (neoment-encrypt-refusal
                     room (neoment-encrypt-plain-file-p type content)))))
    (setq neoment-encrypt--messages (append neoment-encrypt--messages (list message)))
    (cond
     (refusal (neoment-encrypt--fail message refusal))
     ((null text) (neoment-encrypt--fail message "the message could not be encoded"))
     (t
      (condition-case err
          (neoment-encrypt--prepare message)
        ((error quit)
         (neoment-encrypt--fail
          message (format "the message could not be prepared (%s)" (car err)))))))))

(defun neoment-encrypt--encrypt (message)
  "Encrypt and send MESSAGE, once everything about its room is known.
Go on with it when it already has its turn."
  (let ((room (neoment-encrypt--message-room message)))
    (if (neoment-encrypt--message-queued message)
        (neoment-crypto-encrypt-continue)
      (setf (neoment-encrypt--message-queued message)
            ;; Else events were left out while the members were fetched for
            ;; it, which are not older than the message.
            (or (not (eq (neoment-room-members-complete room) t))
                (float-time)))
      (neoment-crypto-encrypt
       (lambda () (neoment-encrypt--args message))
       (lambda (result)
         (let ((content (plist-get result :ok)))
           (if (null content)
               (neoment-encrypt--fail message (plist-get result :error))
             (when (neoment-encrypt--forget message)
               (neoment-api-send-encrypted
                room (neoment-room-id room) content
                (neoment-encrypt--message-callback message)
                (neoment-encrypt--message-txn-id message))))))))))

(defun neoment-encrypt--outdated-p (message)
  "Return non-nil when someone may have left since MESSAGE was queued."
  (let ((queued (neoment-encrypt--message-queued message)))
    (and (numberp queued)
         (not (and (eq (neoment-room-members-complete (neoment-encrypt--message-room message)) t)
                   (or (neoment-api--synced-p) (neoment-api--recent-p queued)))))))

(defun neoment-encrypt--args (message)
  "Return the arguments that encrypt MESSAGE for those now in its room.
When it may not be sent any more, return a text that says why, and `wait'
while its room is fetched again.  That is done once for MESSAGE, since a
busy room could else hold it back forever."
  (let* ((room (neoment-encrypt--message-room message))
         (visibility (neoment-room-history-visibility room)))
    (cond
     ((not (memq message neoment-encrypt--messages))
      "the message is no longer waiting")
     ((not (eq room (neoment-has-room (neoment-room-id room))))
      "You are not in this room")
     ((neoment-encrypt--outdated-p message)
      (setf (neoment-encrypt--message-queued message) t)
      (neoment-encrypt--prepare message)
      ;; The fetch may have ended already.
      (neoment-encrypt--args message))
     ((when-let* ((fetch (gethash room neoment-encrypt--fetches)))
        (assq message (neoment-encrypt--fetch-waiting fetch)))
      'wait)
     (t
      `((room_id . ,(neoment-room-id room))
        (users . ,(vconcat (hash-table-keys (neoment-room-members room))
                           ;; They will be able to read earlier messages.
                           (and (not (equal visibility "joined"))
                                (hash-table-keys (neoment-room-invited room)))))
        (settings . (,@(neoment-room-encryption-settings room)
                     (history_visibility . ,visibility)))
        (event_type . ,(neoment-encrypt--message-type message))
        (content . ,(neoment-encrypt--message-content message)))))))

;;;; Files

(defun neoment-encrypt-file (source target callback)
  "Encrypt the file SOURCE into the new file TARGET.
CALLBACK is called once from the command loop with a result as in
`neoment-crypto-encrypt-file', and never after the session ended."
  (neoment-decrypt-add-file
   (lambda (answer) (neoment-crypto-encrypt-file source target answer))
   callback
   (lambda () "the encryption helper stopped")))

;;;; Facts of the room

(cl-defstruct (neoment-encrypt--fetch (:constructor neoment-encrypt--fetch-create)
                                      (:copier nil))
  "A fetch of what is not known about an encrypted room."
  pending                               ; how many requests are in flight
  members                               ; non-nil when the members are asked for
  error                                 ; text of the first failure
  waiting)                              ; (MESSAGE . LATE), oldest first; LATE
                                        ; when the members asked for are too old

(defvar neoment-encrypt--fetches (make-hash-table :test 'eq)
  "The fetches in flight, by room struct.
An answer is used only while its fetch is still here.")

(defun neoment-encrypt--prepare (message)
  "Encrypt MESSAGE after what is not known about its room was fetched.
Messages of a room share the fetch and keep their order.  Without a
recent sync response, what is known may be old and is fetched again."
  (let* ((room (neoment-encrypt--message-room message))
         (fetch (gethash room neoment-encrypt--fetches))
         (complete
          (progn
            (unless (or fetch (neoment-api--synced-p))
              (setf (neoment-room-members-complete room) nil
                    (neoment-room-stale-facts room) (list 'settings 'visibility)))
            (neoment-room-members-complete room))))
    (cond
     (fetch
      ;; Someone may have left since the members were asked for.
      (setf (neoment-encrypt--fetch-waiting fetch)
            (append (neoment-encrypt--fetch-waiting fetch)
                    (list (cons message (null complete))))))
     ((and (eq complete t)
           (neoment-encrypt--known-settings room)
           (neoment-encrypt--known-visibility room))
      (neoment-encrypt--encrypt message))
     (t
      (neoment-encrypt--fetch-facts room message)))))

(defun neoment-encrypt--known-settings (room)
  "Return the encryption settings of ROOM, or nil when they must be fetched."
  (and (not (memq 'settings (neoment-room-stale-facts room)))
       (neoment-room-encryption-settings room)))

(defun neoment-encrypt--known-visibility (room)
  "Return the history visibility of ROOM, or nil when it must be fetched."
  (and (not (memq 'visibility (neoment-room-stale-facts room)))
       (neoment-room-history-visibility room)))

(defun neoment-encrypt--fetch-facts (room message)
  "Fetch what is not known about ROOM, for MESSAGE and later ones."
  (let* ((room-id (neoment-room-id room))
         (started (neoment--now-ms))
         (members (not (eq (neoment-room-members-complete room) t)))
         (requests
          (delq nil
                (list
                 (and members
                      (cons (lambda (answer)
                              (neoment-api-room-members room-id '("join" "invite") answer))
                            (lambda (result)
                              (neoment-encrypt--set-members room result started))))
                 (and (null (neoment-encrypt--known-settings room))
                      (cons (neoment-encrypt--state-request room-id "m.room.encryption")
                            (lambda (result)
                              (neoment-encrypt--set-settings room result))))
                 (and (null (neoment-encrypt--known-visibility room))
                      (cons (neoment-encrypt--state-request
                             room-id "m.room.history_visibility")
                            (lambda (result)
                              (neoment-encrypt--set-visibility room result)))))))
         (fetch (neoment-encrypt--fetch-create
                 :pending (length requests) :members members
                 :waiting (list (list message)))))
    (puthash room fetch neoment-encrypt--fetches)
    (when members
      (setf (neoment-room-members-complete room) 'fetching))
    (pcase-dolist (`(,send . ,apply) requests)
      (neoment-encrypt--fetch-fact room fetch send apply))))

(defun neoment-encrypt--state-request (room-id type)
  "Return a function that fetches the state TYPE of ROOM-ID for its argument."
  (lambda (answer)
    (neoment-api-request 'get (neoment-api-room-path room-id "state" type "")
                         :timeout 60 :callback answer)))

(defun neoment-encrypt--fetch-fact (room fetch send apply)
  "Call SEND with a function for its result, as a part of FETCH of ROOM.
APPLY stores the result in ROOM, and returns a text when it failed."
  (let* ((answered nil)
         (answer
          (lambda (result)
            (when (and (not answered)
                       (eq fetch (gethash room neoment-encrypt--fetches)))
              (setq answered t)
              (let ((failure
                     (if (eq room (neoment-has-room (neoment-room-id room)))
                         (neoment-crypto--guard "reading a room" apply result)
                       "You are not in this room")))
                (when failure
                  (setf (neoment-encrypt--fetch-error fetch)
                        (or (neoment-encrypt--fetch-error fetch)
                            (if (stringp failure) failure "the room could not be read")))))
              (when (zerop (cl-decf (neoment-encrypt--fetch-pending fetch)))
                (neoment-encrypt--fetched room fetch))))))
    (condition-case err
        (funcall send answer)
      ;; The request did not start, or `C-g' was pressed meanwhile.
      ((error quit)
       (funcall answer (list :error (list :error (symbol-name (car err)))))))))

(defun neoment-encrypt--failure (step result)
  "Return the text for STEP, which failed with RESULT.
The server's own text is not used."
  (format "%s failed: %s" step
          (neoment-crypto--error-text (plist-get result :error))))

(defun neoment-encrypt--set-members (room result started)
  "Set the joined and invited users of ROOM from RESULT, requested at STARTED."
  (if (or (plist-get result :error)
          ;; A list without the user is not the list of this room.
          (not (seq-some (lambda (event)
                           (and (equal (alist-get 'state_key event) (neoment-user-id))
                                (equal (neoment-json-get event 'content 'membership)
                                       "join")))
                         (plist-get result :ok))))
      (neoment-encrypt--failure "fetching the members" result)
    (neoment-room-apply-members room (plist-get result :ok) '("join" "invite") started)
    ;; Unless a sync response left out events meanwhile.
    (when (eq (neoment-room-members-complete room) 'fetching)
      (setf (neoment-room-members-complete room) t))
    nil))

(defun neoment-encrypt--set-settings (room result)
  "Set the encryption settings of ROOM from RESULT, unless they are known now."
  (cond
   ((neoment-encrypt--known-settings room) nil)
   ((or (plist-get result :error)
        (not (stringp (neoment-json-get (plist-get result :ok) 'algorithm))))
    (neoment-encrypt--failure "fetching the encryption settings" result))
   (t
    (setf (neoment-room-encryption-settings room)
          (neoment-encryption-settings-from-content (plist-get result :ok))
          (neoment-room-stale-facts room)
          (remq 'settings (neoment-room-stale-facts room)))
    nil)))

(defun neoment-encrypt--set-visibility (room result)
  "Set the history visibility of ROOM from RESULT, unless it is known now.
A room without one has the default."
  (let* ((err (plist-get result :error))
         (value (neoment-json-get (plist-get result :ok) 'history_visibility)))
    (cond
     ((neoment-encrypt--known-visibility room) nil)
     ((and err (not (and (eql (plist-get err :status) 404)
                         (equal (plist-get err :errcode) "M_NOT_FOUND"))))
      (neoment-encrypt--failure "fetching the history visibility" result))
     (t
      (setf (neoment-room-history-visibility room)
            (if (and (stringp value) (not (string-empty-p value))) value "shared")
            (neoment-room-stale-facts room)
            (remq 'visibility (neoment-room-stale-facts room)))
      nil))))

(defun neoment-encrypt--fetched (room fetch)
  "Go on with the messages that waited for FETCH of ROOM."
  (remhash room neoment-encrypt--fetches)
  (when (eq (neoment-room-members-complete room) 'fetching)
    (setf (neoment-room-members-complete room) nil))
  (let ((err (neoment-encrypt--fetch-error fetch))
        ;; They were not asked for, and events were left out meanwhile.
        (old (not (or (neoment-encrypt--fetch-members fetch)
                      (neoment-room-members-complete room)))))
    (pcase-dolist (`(,message . ,late) (neoment-encrypt--fetch-waiting fetch))
      (cond ((not (memq message neoment-encrypt--messages)))
            (err (neoment-encrypt--fail message err)
                 ;; It gives its turn to the next one.
                 (when (neoment-encrypt--message-queued message)
                   (neoment-crypto-encrypt-continue)))
            ((or late old) (neoment-encrypt--prepare message))
            (t (neoment-encrypt--encrypt message))))))

;;;; End of the helper and the session

(defun neoment-encrypt--status-changed ()
  "End every message when no helper is ready to encrypt it."
  (unless (eq (neoment-crypto-status) 'ready)
    (dolist (message (copy-sequence neoment-encrypt--messages))
      (neoment-encrypt--fail message "the encryption helper stopped"))))

(add-hook 'neoment-crypto-status-functions #'neoment-encrypt--status-changed)

(defun neoment-encrypt--clear ()
  "Forget every message and fetch, since the session ends.
No callback is called; `neoment-echo' keeps the texts."
  (setq neoment-encrypt--messages nil)
  (clrhash neoment-encrypt--fetches))

;; Before `neoment-crypto-stop', which would fail the messages.
(add-hook 'neoment-http-shutdown-hook #'neoment-encrypt--clear -50)
(add-hook 'neoment-client-reset-hook #'neoment-encrypt--clear -50)

(provide 'neoment-encrypt)
;;; neoment-encrypt.el ends here

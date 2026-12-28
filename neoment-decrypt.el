;;; neoment-decrypt.el --- Decryption of events and files  -*- lexical-binding: t; -*-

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

;; Gives encrypted events to the helper of `neoment-crypto' and the
;; answers to `neoment-events'.  There are two layers:
;;
;; - Requests: a list of events to decrypt, oldest first.  Only a few are
;;   at the helper at a time, and none before it stored every waiting sync
;;   response, whose keys they may need.  When the helper goes away, every
;;   request ends as `lost'.
;; - Jobs: the timeline events of a room that are not decrypted yet, in
;;   its `undecrypted' slot.  A job is asked for when the helper is ready,
;;   and again when the key of its session arrives.  The answer counts
;;   only while the job is still the one of its event.
;;
;; `neoment-decrypt-events' is for events that are in no timeline.
;; `neoment-decrypt-file' is for the files of messages.  They wait in a
;; list of their own, with those of `neoment-encrypt-file', and one is at
;; the helper at a time, so messages go between them.
;;
;; No text of an event may be shown in a message or an error here.

;;; Code:

(require 'cl-lib)
(require 'neoment-client)
(require 'neoment-crypto)
(require 'neoment-http)
(require 'neoment-notify)

(declare-function neoment-events--encrypted-p "neoment-events")
(declare-function neoment-events--event-id-p "neoment-events")
(declare-function neoment-events--redacted-p "neoment-events")
(declare-function neoment-events-apply-decrypted "neoment-events")
(declare-function neoment-events-decrypted-event "neoment-events")
(declare-function neoment-events-failed-event "neoment-events")

(defconst neoment-decrypt--max-sent 20
  "How many events are at the helper at the same time.")

(defconst neoment-decrypt--key-reasons
  '("missing_key" "withheld" "withheld_unverified" "unknown_index")
  "Reasons that a new key can change.")

(defun neoment-decrypt--decryptable-p (event)
  "Return non-nil when EVENT is an encrypted event to decrypt."
  (and (neoment-events--encrypted-p event)
       (neoment-events--event-id-p (alist-get 'event_id event))
       (not (assq 'state_key event))
       (not (neoment-events--redacted-p event))))

;;;; Requests

(cl-defstruct (neoment-decrypt--request (:constructor neoment-decrypt--request-create)
                                        (:copier nil))
  "An event to decrypt.
FUNCTION is called once with the decrypted type and content, with a
reason, or with `lost' when the helper went away.  It is often called in
the filter of the helper, so it must not ask anything."
  room-id event function
  id)                         ; of the request at the helper

(defvar neoment-decrypt--queue nil
  "The requests that were not sent yet, oldest first.")

(defvar neoment-decrypt--sent nil
  "The requests the helper did not answer yet, oldest first.")

(defvar neoment-decrypt--crashes (make-hash-table :test 'equal)
  "How often the helper crashed at an event, by event id.")

(defvar neoment-decrypt--session 0
  "Number of the session, increased when one ends.")

(defvar neoment-decrypt--status 'off
  "The last seen `neoment-crypto-status'.")

(defun neoment-decrypt--given-event (event)
  "Return what the helper needs of EVENT, or nil when something is missing.
Only strings and the timestamp are taken, so it can always be encoded."
  (let* ((strings (lambda (object keys)
                    (seq-filter (lambda (pair) (stringp (cdr pair)))
                                (mapcar (lambda (key)
                                          (cons key (neoment-json-get object key)))
                                        keys))))
         (fields (funcall strings event '(type event_id sender)))
         (content (funcall strings (alist-get 'content event)
                           '(algorithm ciphertext session_id sender_key device_id)))
         (ts (alist-get 'origin_server_ts event)))
    (and (numberp ts)
         (= (length fields) 3)
         (assq 'algorithm content) (assq 'ciphertext content) (assq 'session_id content)
         `(,@fields (origin_server_ts . ,ts) (content . ,content)))))

(defun neoment-decrypt--deliver (request result)
  "Call the function of REQUEST with RESULT."
  (neoment-crypto--guard "showing a decrypted message"
                         (neoment-decrypt--request-function request) result))

(defun neoment-decrypt--ask (room-id event function)
  "Decrypt EVENT of ROOM-ID and call FUNCTION with the result.
See `neoment-decrypt--request'."
  (let ((request (neoment-decrypt--request-create
                  :room-id room-id :event event :function function)))
    (if (not (eq (neoment-crypto-status) 'ready))
        (neoment-decrypt--deliver request 'lost)
      (setq neoment-decrypt--queue (nconc neoment-decrypt--queue (list request)))
      (neoment-decrypt--pump))))

(defun neoment-decrypt--pump ()
  "Send the next requests to the helper.
Keys that wait to be stored go first."
  (while (and neoment-decrypt--queue
              (eq (neoment-crypto-status) 'ready)
              (null (neoment-client-crypto-batches neoment--client))
              (< (length neoment-decrypt--sent) neoment-decrypt--max-sent))
    (let* ((request (pop neoment-decrypt--queue))
           (event (neoment-decrypt--request-event request))
           (given (neoment-decrypt--given-event event)))
      (if (or (null given)
              (>= (gethash (alist-get 'event_id event) neoment-decrypt--crashes 0) 2))
          (neoment-decrypt--deliver request "undecryptable")
        (setq neoment-decrypt--sent (append neoment-decrypt--sent (list request)))
        (setf (neoment-decrypt--request-id request)
              (neoment-crypto-decrypt (neoment-decrypt--request-room-id request) given
                                      (lambda (result)
                                        (neoment-decrypt--answered request result))))))))

(defun neoment-decrypt--answered (request result)
  "End REQUEST with the RESULT of the helper."
  (let* ((err (plist-get result :error))
         (code (plist-get err :code)))
    (if (member code neoment-crypto-fatal-codes)
        ;; The helper is killed next, which ends all requests.
        (neoment-decrypt--blame request)
      (setq neoment-decrypt--sent (delq request neoment-decrypt--sent))
      (remhash (alist-get 'event_id (neoment-decrypt--request-event request))
               neoment-decrypt--crashes)
      (let ((event (and (null err)
                        (ignore-errors
                          (neoment-json-decode (alist-get 'event (plist-get result :ok)))))))
        (neoment-decrypt--deliver
         request (cond ((neoment-json--alist-p event) event)
                       ((stringp code) code)
                       (t "undecryptable"))))
      (neoment-decrypt--pump))))

(defun neoment-decrypt--blame (request)
  "Note that the helper ended while it worked on REQUEST.
After the second time without an answer between, the event is not sent
again."
  (cl-incf (gethash (alist-get 'event_id (neoment-decrypt--request-event request))
                    neoment-decrypt--crashes 0)))

(defun neoment-decrypt--status-changed ()
  "Follow a change of `neoment-crypto-status' and send what waits."
  (let ((status (neoment-crypto-status))
        (old neoment-decrypt--status))
    (setq neoment-decrypt--status status)
    (unless (eq status old)
      (when-let* ((id neoment-crypto-crashed-request)
                  (request (seq-find (lambda (request)
                                       (eql id (neoment-decrypt--request-id request)))
                                     neoment-decrypt--sent)))
        (neoment-decrypt--blame request))
      (let ((requests (append neoment-decrypt--sent neoment-decrypt--queue)))
        (setq neoment-decrypt--sent nil
              neoment-decrypt--queue nil)
        ;; First, so that no job is left as asked for, whatever happens below.
        (neoment-decrypt--forget-asked)
        (when (eq old 'ready)
          (neoment-decrypt--end-files))
        (dolist (request requests)
          (neoment-decrypt--deliver request 'lost))))
    ;; The helper can be removed while encryption is off.
    (when (or (eq status 'off) (not (eq status old)))
      (neoment-decrypt--update-jobs))
    (neoment-decrypt--pump)))

(add-hook 'neoment-crypto-status-functions #'neoment-decrypt--status-changed)

;;;; Files

(cl-defstruct (neoment-decrypt--file (:constructor neoment-decrypt--file-create)
                                     (:copier nil))
  "A file to decrypt or encrypt, see `neoment-decrypt-add-file'."
  start callback lost
  id                          ; of the request at the helper
  err)                        ; the error after which the helper is killed

(defvar neoment-decrypt--files nil
  "The files that wait for the helper or are at it, oldest first.")

(defvar neoment-decrypt--sent-file nil
  "The one of `neoment-decrypt--files' that is at the helper, or nil.")

(defun neoment-decrypt-file (encryption source target callback)
  "Decrypt the file SOURCE into the new file TARGET.
ENCRYPTION is as in `neoment-events--media-source'.  CALLBACK is called
once from the command loop, with nil or an error plist (:error TEXT
:code CODE), and never after the session ended.  CODE is one of the
helper, \"crashed\" when the helper ended or stopped answering at this
file, or \"lost\" when it went away for another reason."
  (neoment-decrypt-add-file
   (lambda (answer) (neoment-crypto-decrypt-file encryption source target answer))
   (lambda (result) (funcall callback (plist-get result :error)))
   #'neoment-undecryptable-text))

(defun neoment-decrypt-add-file (start callback lost)
  "Call START once the helper has no other file.
START gets a function for the result of the helper, and returns the id of
its request.  CALLBACK is called once from the command loop with that
result, and never after the session ended.  Its :error is as in
`neoment-decrypt-file'; LOST is a function that returns the text of one
with the code \"lost\"."
  (let ((file (neoment-decrypt--file-create :start start :callback callback :lost lost)))
    (if (not (eq (neoment-crypto-status) 'ready))
        (neoment-decrypt--lose-file file)
      (setq neoment-decrypt--files (append neoment-decrypt--files (list file)))
      (neoment-decrypt--send-file))))

(defun neoment-decrypt-lost-error ()
  "Return the error of a file for which no helper is ready."
  (list :error (neoment-undecryptable-text) :code "lost"))

(defun neoment-decrypt--end-file (file result)
  "Call the callback of FILE with RESULT."
  (neoment-decrypt--call-later "handling a file"
                               (neoment-decrypt--file-callback file) result))

(defun neoment-decrypt--lose-file (file)
  "End FILE, for which no helper is ready."
  (neoment-decrypt--end-file
   file (list :error (list :error (funcall (neoment-decrypt--file-lost file))
                           :code "lost"))))

(defun neoment-decrypt--send-file ()
  "Give the next file to the helper, unless it has one."
  (when (and neoment-decrypt--files (null neoment-decrypt--sent-file))
    (let ((file (car neoment-decrypt--files)))
      (setq neoment-decrypt--sent-file file)
      (setf (neoment-decrypt--file-id file)
            (funcall (neoment-decrypt--file-start file)
                     (lambda (result) (neoment-decrypt--file-answered file result)))))))

(defun neoment-decrypt--file-answered (file result)
  "End FILE with the RESULT of the helper."
  (let ((err (plist-get result :error)))
    (if (member (plist-get err :code) neoment-crypto-fatal-codes)
        ;; The helper is killed next, which ends all requests.
        (setf (neoment-decrypt--file-err file) err)
      (setq neoment-decrypt--files (delq file neoment-decrypt--files)
            neoment-decrypt--sent-file nil)
      (neoment-decrypt--end-file file result)
      (neoment-decrypt--send-file))))

(defun neoment-decrypt--end-files ()
  "End all files, since the helper went away."
  (let* ((files neoment-decrypt--files)
         (sent neoment-decrypt--sent-file)
         (text (and sent
                    (or (plist-get (neoment-decrypt--file-err sent) :error)
                        (and neoment-crypto-crashed-request
                             (eql neoment-crypto-crashed-request
                                  (neoment-decrypt--file-id sent))
                             "The encryption helper crashed")))))
    (setq neoment-decrypt--files nil
          neoment-decrypt--sent-file nil)
    (dolist (file files)
      (if (and text (eq file sent))
          (neoment-decrypt--end-file
           file (list :error (list :error text :code "crashed")))
        (neoment-decrypt--lose-file file)))))

;;;; Jobs

(cl-defstruct (neoment-decrypt--job (:constructor neoment-decrypt--job-create)
                                    (:copier nil))
  "A timeline event that is not decrypted yet."
  event
  asked                       ; non-nil while there is a request for it
  reason                      ; of the last failure, see `neoment-undecryptable-text'
  notification)               ; message to notify about when it ends, or nil

(defun neoment-decrypt--job-target (job)
  "Return the id of the event that the event of JOB relates to, or nil."
  (neoment-json-get (neoment-decrypt--job-event job) 'content 'm.relates_to 'event_id))

(defun neoment-decrypt--final-p (job)
  "Return non-nil when trying JOB again cannot help."
  (let ((reason (neoment-decrypt--job-reason job)))
    (and reason (not (member reason neoment-decrypt--key-reasons)))))

(defun neoment-decrypt--held-p (room)
  "Return non-nil when the client holds ROOM, joined or previewed."
  (let ((room-id (neoment-room-id room)))
    (or (eq room (neoment-has-room room-id))
        (eq room (neoment-preview-room-get room-id)))))

(defun neoment-decrypt--current-p (room id job)
  "Return non-nil when JOB is still the one of the event ID of ROOM."
  (and (neoment-decrypt--held-p room)
       (eq job (gethash id (neoment-room-undecrypted room)))
       (or (not (neoment-room-is-tracked room))
           (eq (neoment-decrypt--job-event job)
               (gethash id (neoment-room-events room))))))

(defun neoment-decrypt--kept-p (room id job)
  "Return non-nil when an answer to JOB of the event ID can change ROOM.
A room that is not open keeps one message only."
  (or (neoment-room-is-tracked room)
      (neoment-room-get-message room id)
      (neoment-room-get-message room (neoment-decrypt--job-target job))))

(defun neoment-decrypt--jobs (room)
  "Return the jobs of ROOM as a list of (EVENT-ID . JOB)."
  (let ((jobs nil))
    (when-let* ((table (neoment-room-undecrypted room)))
      (maphash (lambda (id job) (push (cons id job) jobs)) table))
    (nreverse jobs)))

(defun neoment-decrypt--rooms ()
  "Return the joined and previewed rooms that have jobs."
  (and neoment--client
       (seq-filter #'neoment-room-undecrypted
                   (append (hash-table-values (neoment-client-rooms neoment--client))
                           (hash-table-values
                            (neoment-client-preview-rooms neoment--client))))))

(defun neoment-decrypt--forget-asked ()
  "Note that there is no request for any job."
  (dolist (room (neoment-decrypt--rooms))
    (pcase-dolist (`(,_ . ,job) (neoment-decrypt--jobs room))
      (setf (neoment-decrypt--job-asked job) nil))))

(defun neoment-decrypt-add (room event)
  "Decrypt EVENT of ROOM, which was just applied, when it is encrypted."
  (when (neoment-decrypt--decryptable-p event)
    (let ((id (alist-get 'event_id event))
          (job (neoment-decrypt--job-create :event event)))
      (when (neoment-decrypt--kept-p room id job)
        (neoment-decrypt--drop room id)
        (unless (neoment-room-undecrypted room)
          (setf (neoment-room-undecrypted room) (make-hash-table :test 'equal)))
        (puthash id job (neoment-room-undecrypted room))
        (neoment-decrypt--ask-job room id job)))))

(defun neoment-decrypt-forget (room id)
  "Drop the job of the event ID of ROOM, which was redacted.
Return the job."
  (when-let* ((table (neoment-room-undecrypted room))
              (job (gethash id table)))
    (remhash id table)
    job))

(defun neoment-decrypt--drop (room id)
  "Drop the job of the event ID of ROOM, sending its notification."
  (when-let* ((job (neoment-decrypt-forget room id)))
    (neoment-decrypt--notify room job)))

(defun neoment-decrypt--ask-job (room id job)
  "Ask for the decryption of JOB, the event ID of ROOM, when that can help.
The job of a room that the client does not hold yet waits for
`neoment-decrypt-update-room'."
  (cond
   ((not (neoment-decrypt--held-p room)))
   ((not (neoment-decrypt--current-p room id job))
    (neoment-decrypt--drop room id))
   ((and (eq (neoment-crypto-status) 'ready)
         (not (neoment-decrypt--job-asked job))
         (not (neoment-decrypt--final-p job)))
    (setf (neoment-decrypt--job-asked job) t)
    (neoment-decrypt--ask (neoment-room-id room) (neoment-decrypt--job-event job)
                          (lambda (result)
                            (neoment-decrypt--job-done room id job result))))))

(defun neoment-decrypt--job-done (room id job result)
  "Handle RESULT, the answer to JOB of the event ID of ROOM."
  (setf (neoment-decrypt--job-asked job) nil)
  (cond
   ;; Redacted, closed, opened again, or the session ended.
   ((not (neoment-decrypt--current-p room id job)))
   ((eq result 'lost)
    (neoment-decrypt--notify room job))
   ((stringp result)
    (neoment-decrypt--fail room id job result))
   (t
    (let ((applied "undecryptable"))
      (unwind-protect
          (setq applied (neoment-events-apply-decrypted
                         room (neoment-decrypt--job-event job) result))
        (if (memq applied '(t nil))
            (neoment-decrypt--drop room id)
          (neoment-decrypt--fail room id job applied)))
      (when (eq applied t)
        (neoment-client-mark-room-changed (neoment-room-id room)))))))

(defun neoment-decrypt--fail (room id job reason)
  "Record that JOB, the event ID of ROOM, was not decrypted for REASON."
  (setf (neoment-decrypt--job-reason job) reason)
  (when (neoment-decrypt--update-text room id job)
    (neoment-client-mark-room-changed (neoment-room-id room)))
  (neoment-decrypt--notify room job))

(defun neoment-decrypt--update-text (room id job)
  "Update the text of the message of JOB, the event ID of ROOM.
Return non-nil when it changed."
  (when-let* ((message (neoment-room-get-message room id))
              ((neoment-message-undecryptable message))
              (text (neoment-undecryptable-text (neoment-decrypt--job-reason job)))
              ((not (equal text (neoment-message-content message)))))
    (setf (neoment-message-content message) text)
    t))

(defun neoment-decrypt--update-jobs ()
  "Update every job, see `neoment-decrypt-update-room'."
  (mapc #'neoment-decrypt-update-room (neoment-decrypt--rooms)))

(defun neoment-decrypt-update-room (room)
  "Update the text of the jobs of ROOM and ask for those that can be tried now.
This is also for a ROOM that got events before the client held it."
  (let ((changed nil))
    (pcase-dolist (`(,id . ,job) (neoment-decrypt--jobs room))
      (when (neoment-decrypt--update-text room id job)
        (setq changed t))
      (neoment-decrypt--ask-job room id job))
    (when changed
      (neoment-client-mark-room-changed (neoment-room-id room)))))

(defun neoment-decrypt--keys-arrived (keys)
  "Try the jobs that wait for one of KEYS, a list of (ROOM-ID . SESSION-ID)."
  (pcase-dolist (`(,room-id . ,session-id) keys)
    (when-let* ((room (or (neoment-has-room room-id)
                          (neoment-preview-room-get room-id))))
      (pcase-dolist (`(,id . ,job) (neoment-decrypt--jobs room))
        (when (equal (neoment-json-get (neoment-decrypt--job-event job)
                                       'content 'session_id)
                     session-id)
          (neoment-decrypt--ask-job room id job))))))

(add-hook 'neoment-crypto-room-keys-functions #'neoment-decrypt--keys-arrived)

(defun neoment-decrypt--messages-removed (room messages)
  "Drop the jobs of ROOM for MESSAGES, which leave it, and their relations."
  (when-let* ((jobs (neoment-decrypt--jobs room))
              (ids (mapcar #'neoment-message-effective-id messages)))
    (pcase-dolist (`(,id . ,job) jobs)
      (when (or (member id ids) (member (neoment-decrypt--job-target job) ids))
        (neoment-decrypt--drop room id)))))

(add-hook 'neoment-client-messages-removing-functions #'neoment-decrypt--messages-removed)

(defun neoment-decrypt--room-untracked (room)
  "Drop the jobs that ROOM no longer needs once it is not open."
  (pcase-dolist (`(,id . ,job) (neoment-decrypt--jobs room))
    (unless (neoment-decrypt--kept-p room id job)
      (neoment-decrypt--drop room id))))

(add-hook 'neoment-client-room-untracked-functions #'neoment-decrypt--room-untracked)

;;;; Notifications

(defun neoment-decrypt--delay-notification (room message)
  "Keep the notification about MESSAGE of ROOM until it was decrypted.
Return nil when it is not being decrypted for the first time."
  (when-let* ((table (neoment-room-undecrypted room))
              (job (gethash (neoment-message-effective-id message) table))
              ((neoment-decrypt--job-asked job))
              ((null (neoment-decrypt--job-reason job))))
    (setf (neoment-decrypt--job-notification job) message)
    t))

(setq neoment-notify--delay-function #'neoment-decrypt--delay-notification)

(defun neoment-decrypt--notify (room job)
  "Send the notification that waited for JOB of ROOM, if any."
  (when-let* ((message (neoment-decrypt--job-notification job)))
    (setf (neoment-decrypt--job-notification job) nil)
    (neoment-notify-message room message)))

;;;; End of the session

(defun neoment-decrypt--clear ()
  "Forget the requests and the waiting notifications."
  (setq neoment-decrypt--queue nil
        neoment-decrypt--sent nil
        neoment-decrypt--files nil
        neoment-decrypt--sent-file nil)
  (cl-incf neoment-decrypt--session)
  (dolist (room (neoment-decrypt--rooms))
    (pcase-dolist (`(,_ . ,job) (neoment-decrypt--jobs room))
      (setf (neoment-decrypt--job-asked job) nil
            (neoment-decrypt--job-notification job) nil))))

(defun neoment-decrypt--reset ()
  "Forget the requests and what crashed the helper."
  (clrhash neoment-decrypt--crashes)
  (neoment-decrypt--clear))

;; Before `neoment-crypto-stop', which would end the requests as lost.
(add-hook 'neoment-http-shutdown-hook #'neoment-decrypt--clear -50)
(add-hook 'neoment-client-reset-hook #'neoment-decrypt--reset -50)

;;;; Events outside a timeline

(defun neoment-decrypt-events (room-id events callback)
  "Call CALLBACK once with EVENTS of ROOM-ID, decrypted where possible.
An encrypted edit bundled in one is decrypted too.  An event that is not
decrypted stays encrypted, with the reason.  CALLBACK is called at once
when nothing can be decrypted, else from the command loop, since it may
ask something.  It is never called after the session ended."
  (let* ((edit-of (lambda (event)
                    (neoment-json-get event 'unsigned 'm.relations 'm.replace)))
         (results (mapcar (lambda (event) (cons event (funcall edit-of event))) events))
         (left 1)
         (at-once t)
         (done (lambda ()
                 (when (zerop (cl-decf left))
                   (let ((events (mapcar (pcase-lambda (`(,event . ,edit))
                                           (if (eq edit (funcall edit-of event))
                                               event
                                             (neoment-decrypt--with-edit event edit)))
                                         results)))
                     (if at-once
                         (funcall callback events)
                       (neoment-decrypt--call-later
                        "showing a decrypted message" callback events))))))
         (decrypt
          (lambda (event store)
            (when (neoment-decrypt--decryptable-p event)
              (cl-incf left)
              (neoment-decrypt--ask
               room-id event
               (lambda (result)
                 (funcall store
                          (cond ((eq result 'lost) event)
                                ((stringp result) (neoment-events-failed-event event result))
                                ((neoment-events-decrypted-event event result))
                                (t (neoment-events-failed-event event 'unsupported))))
                 (funcall done)))))))
    (dolist (pair results)
      (let ((edit (cdr pair)))
        (funcall decrypt (car pair) (lambda (event) (setcar pair event)))
        (funcall decrypt edit (lambda (event) (setcdr pair event)))))
    (funcall done)
    (setq at-once nil)))

(defun neoment-decrypt--call-later (step function arg)
  "Call FUNCTION with ARG from the command loop, unless the session ends.
STEP is as in `neoment-crypto--guard'.
The filter of the helper must not wait for an answer of the user: other
requests would time out, and quitting would lose replies."
  (let ((client neoment--client)
        (session neoment-decrypt--session))
    (neoment--defer
     (lambda ()
       (when (and (eq client neoment--client)
                  (= session neoment-decrypt--session))
         (condition-case nil
             (neoment-crypto--guard step function arg)
           (quit nil)))))))

(defun neoment-decrypt--with-edit (event edit)
  "Return a copy of EVENT with the bundled edit EDIT."
  (let* ((event (copy-alist event))
         (unsigned (copy-alist (alist-get 'unsigned event)))
         (relations (copy-alist (alist-get 'm.relations unsigned))))
    (setf (alist-get 'm.replace relations) edit
          (alist-get 'm.relations unsigned) relations
          (alist-get 'unsigned event) unsigned)
    event))

(provide 'neoment-decrypt)
;;; neoment-decrypt.el ends here

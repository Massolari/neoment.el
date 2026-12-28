;;; neoment-crypto.el --- Encryption helper of Neoment  -*- lexical-binding: t; -*-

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

;; Runs `neoment-crypto', the program that holds the encryption keys,
;; while a session syncs.  Its source is in the crypto/ directory, and
;; `neoment-crypto-install' installs a built one.  Its version is
;; 0.PROTOCOL.N, so that a release names the protocol it speaks.
;;
;; Emacs sends one JSON object per line, (:id :command :args), and the
;; helper answers each with the same id and a result or an error; see
;; `neoment-crypto-request'.  The start is a sequence: `hello' checks the
;; protocol version, the passphrase of the key store is read from
;; `auth-source' (or created there), and `init' opens the store.
;;
;; `neoment-crypto--state' belongs to one process.  Every callback, timer
;; and sentinel holds its own state and does nothing when it is no longer
;; the current one.
;;
;; Once the key store is open, five things go through the helper:
;;
;; - The encryption sections of each sync response.  They wait in the
;;   `crypto-batches' of the client, one is sent at a time, and it leaves
;;   the queue only when the helper answered, so a crash loses nothing.
;;   The helper drops what it is given a second time.  The next sync
;;   request waits for that answer, for a while; see
;;   `neoment-crypto-call-when-stored'.
;; - The requests the helper wants to send to the server (key uploads and
;;   queries, for example).  `neoment-crypto--flush' runs one round at a
;;   time: it asks for them, sends them one after another and gives each
;;   answer back.  A kind of request that failed is left out for a while.
;; - The members of the encrypted rooms, whose devices the helper needs;
;;   see `neoment-crypto-track-rooms'.
;; - Encrypted events, which `neoment-decrypt' gives to
;;   `neoment-crypto-decrypt', and files, which it gives to
;;   `neoment-crypto-decrypt-file' and `neoment-crypto-encrypt-file'.
;; - Events to encrypt, which `neoment-encrypt' gives to
;;   `neoment-crypto-encrypt'.  Their keys must be sent first, so they take
;;   turns with the rounds of key requests.
;;
;; To-device events, keys and answers with keys pass through here, so no
;; error text or Lisp error of this file may show data: callbacks are made
;; by `neoment-crypto--callback'.

;;; Code:

(require 'auth-source)
(require 'cl-lib)
(require 'neoment-config)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-storage)

(defvar auth-source-ignore-non-existing-file) ; Emacs 31

(defconst neoment-crypto-protocol-version 6
  "Version of the protocol, the same as in crypto/src/protocol.rs.")

(defconst neoment-crypto--auth-host "neoment-crypto"
  "Host of the `auth-source' entries with the key store passphrases.")

(defconst neoment-crypto--max-restarts 5
  "How many times in a row a crashed helper is started again.")

(defconst neoment-crypto--stable-after 60
  "Seconds after which a ready helper no longer counts as crash looping.")

(defvar neoment-crypto--stop-timeout 2
  "Seconds the helper has to exit before it is killed.")

(defvar neoment-crypto--idle-delay 2
  "Seconds Emacs must be idle before the user can be asked something.")

(cl-defstruct (neoment-crypto--state (:constructor neoment-crypto--state-create))
  "State of the running helper."
  process stderr user-id device-id
  chunks                                ; pieces of a line, newest first
  (pending (make-hash-table))           ; id -> (CALLBACK . TIMER)
  (last-id 0)
  timer                                 ; of the next start step or restart
  ready-since                           ; nil until the key store is open
  (restarts 0)
  killed                                ; non-nil when Emacs killed it for an answer
  storing                               ; non-nil while a batch is on its way
  caught-up                             ; non-nil once no batch was waiting
  (tracked (make-hash-table :test 'equal)) ; user ids the helper was given
  round                                 ; start time of the running round
  again                                 ; non-nil to start another round after it
  (rounds 0)                            ; how many followed each other
  failed                                ; kinds that failed in this round
  (backoff (make-hash-table :test 'equal)) ; kind -> (FAILURES . END-TIME)
  warned                                ; kinds whose failure was shown
  flush-timer                           ; of the next round
  paused                                ; non-nil when only that may start it
  checked                               ; non-nil once the server's keys were compared
  encryptions                           ; events to encrypt, oldest first
  encrypting)                           ; the one whose turn the round is, or nil

(cl-defstruct (neoment-crypto--encryption (:constructor neoment-crypto--encryption-create)
                                          (:copier nil))
  "An event to encrypt, see `neoment-crypto-encrypt'."
  args callback
  done                                  ; kinds of requests answered for it
  (answers 0))                          ; how often the helper asked for requests

(defvar neoment-crypto--state nil
  "The current `neoment-crypto--state', or nil when no helper is used.")

(defvar neoment-crypto--inhibit-quit t
  "The `inhibit-quit' of the caller of `neoment-crypto--flush-now'.")

(defvar neoment-crypto--locked-store nil
  "Directory of the key store that another Emacs was last seen using.")

(defun neoment-crypto--current-p (state)
  "Return non-nil when STATE is the current helper."
  (eq state neoment-crypto--state))

;;;; Status

(defvar neoment-crypto-status-functions nil
  "Functions called without arguments when `neoment-crypto-status' changed.
They are also called when every waiting sync response was stored, and
when sync started without a helper.")

(defvar neoment-crypto-crashed-request nil
  "Id of the request that made the helper crash.
It is bound while `neoment-crypto-status-functions' are called for a
crash, and nil when the helper worked on none or Emacs killed it.")

(defvar neoment-crypto-room-keys-functions nil
  "Functions called with a list of (ROOM-ID . SESSION-ID) after a sync.
They are the sessions whose keys the helper stored.")

(defvar neoment-crypto--known-status 'off
  "What `neoment-crypto-status' was when its functions were last called.")

(defun neoment-crypto-status ()
  "Return `ready' when the key store is open, or `starting' or `off'.
The helper also starts while it waits for an answer of the user."
  (cond ((null neoment-crypto--state) 'off)
        ((neoment-crypto--state-ready-since neoment-crypto--state) 'ready)
        (t 'starting)))

(defun neoment-crypto--status-changed (&optional always)
  "Call `neoment-crypto-status-functions' when the status changed, or ALWAYS."
  (let ((status (neoment-crypto-status)))
    (when (or always (not (eq status neoment-crypto--known-status)))
      (setq neoment-crypto--known-status status)
      (neoment-crypto--guard "updating the encrypted messages"
                             #'run-hooks 'neoment-crypto-status-functions))))

;;;; Key store files

(defun neoment-crypto-store-directory (user-id device-id)
  "Return the key store directory of USER-ID and DEVICE-ID.
Both come from the server, so they are hashed instead of being used in
a file name."
  (expand-file-name
   (secure-hash 'sha256 (encode-coding-string (concat user-id "\n" device-id) 'utf-8))
   (neoment-storage-file "crypto")))

(defun neoment-crypto--state-directory (state)
  "Return the key store directory of STATE."
  (neoment-crypto-store-directory (neoment-crypto--state-user-id state)
                                  (neoment-crypto--state-device-id state)))

(defun neoment-crypto-delete-store (user-id device-id)
  "Delete the key store of USER-ID and DEVICE-ID.
Return non-nil unless it failed, which is reported.  No helper of this
Emacs may have the store open."
  (let ((directory (neoment-crypto-store-directory user-id device-id)))
    (condition-case err
        (progn (when (file-directory-p directory)
                 (delete-directory directory t))
               t)
      (error
       (neoment-notify--error
        (format "Could not delete the encryption keys in %s: %s"
                directory (error-message-string err)))
       nil))))

(defun neoment-crypto-store-locked-p (user-id device-id)
  "Return non-nil when another Emacs uses the keys of USER-ID and DEVICE-ID.
That is what the helper said the last time it tried to open them."
  (equal neoment-crypto--locked-store
         (neoment-crypto-store-directory user-id device-id)))

;;;; Requests

(defun neoment-crypto--failure (code message)
  "Return the result of a failed request, with CODE and MESSAGE."
  (list :error (list :error message :code code)))

(defun neoment-crypto--finish (state id result)
  "End the request ID of STATE with RESULT.
Return nil when there is no such request, which already ended."
  (let ((pending (neoment-crypto--state-pending state)))
    (when-let* ((request (gethash id pending)))
      (remhash id pending)
      (cancel-timer (cdr request))
      (neoment-http--safe-call (car request) result)
      t)))

(defun neoment-crypto--send (state command args callback &optional timeout)
  "Send COMMAND with ARGS to the helper of STATE.
CALLBACK and TIMEOUT are as in `neoment-crypto-request'.  Return the id
of the request, or nil when it could not be sent."
  (let* ((id (cl-incf (neoment-crypto--state-last-id state)))
         (line (ignore-errors
                 (concat (neoment-http--unibyte
                          (neoment-json-encode
                           `((id . ,id) (command . ,command) (args . ,args))))
                         "\n"))))
    (if (null line)
        (progn
          (neoment-http--safe-call
           callback (neoment-crypto--failure "bad_request" "The request could not be encoded"))
          nil)
      ;; Sending can run the filter, so the request is registered first.
      (puthash id
               (cons callback
                     (run-at-time (or timeout 30) nil #'neoment-crypto--finish state id
                                  (neoment-crypto--failure
                                   "timeout" "The encryption helper did not answer")))
               (neoment-crypto--state-pending state))
      ;; When the process is gone, its sentinel ends the request.
      (ignore-errors
        (process-send-string (neoment-crypto--state-process state) line))
      id)))

(defun neoment-crypto-request (command args callback &optional timeout)
  "Send COMMAND with the alist ARGS to the encryption helper.
CALLBACK is called once with (:ok RESULT) or (:error ERR), ERR being a
plist (:error MESSAGE :code CODE); the code is one of the helper, or
\"timeout\" after TIMEOUT seconds (default 30), \"exited\" when the
helper crashed, or \"not_running\" at once when no helper is ready.  It
is never called when the helper is stopped meanwhile."
  (let ((state neoment-crypto--state))
    (if (and state (neoment-crypto--state-ready-since state))
        (neoment-crypto--send state command args callback timeout)
      (neoment-http--safe-call
       callback (neoment-crypto--failure "not_running" "No encryption helper is ready")))))

(defun neoment-crypto--handle-line (state line)
  "Pass the reply in LINE to its request in STATE.
The text of LINE is never shown, since it could hold a secret."
  (let* ((reply (ignore-errors (neoment-json-decode (decode-coding-string line 'utf-8))))
         (reply (and (neoment-json--alist-p reply) reply))
         (id (alist-get 'id reply))
         (err (alist-get 'error reply)))
    (unless (or (neoment-crypto--finish
                 state id
                 (if err
                     (neoment-crypto--failure (neoment-json-get err 'code)
                                              (neoment-json-get err 'message))
                   (list :ok (alist-get 'result reply))))
                ;; A reply that came after its timeout.
                (and (natnump id) (<= 1 id (neoment-crypto--state-last-id state))))
      (message "[Neoment] The encryption helper sent something unexpected"))))

(defun neoment-crypto--filter (state string)
  "Handle the complete lines of STATE after the bytes STRING arrived."
  (when (neoment-crypto--current-p state)
    (let ((start 0) end lines)
      (while (setq end (string-search "\n" string start))
        (push (substring string start end) (neoment-crypto--state-chunks state))
        (push (apply #'concat (nreverse (neoment-crypto--state-chunks state))) lines)
        (setf (neoment-crypto--state-chunks state) nil)
        (setq start (1+ end)))
      (when (< start (length string))
        (push (substring string start) (neoment-crypto--state-chunks state)))
      ;; A callback can stop the helper.
      (dolist (line (nreverse lines))
        (when (neoment-crypto--current-p state)
          (neoment-crypto--handle-line state line))))))

;;;; Process

(defun neoment-crypto--launch (user-id device-id restarts)
  "Start a helper for USER-ID and DEVICE-ID.
RESTARTS is how many times in a row it was started again."
  (let ((state (neoment-crypto--state-create
                :user-id user-id :device-id device-id :restarts restarts)))
    (setq neoment-crypto--state state)
    (condition-case err
        (let ((program (expand-file-name (neoment-crypto-program-file)))
              (default-directory temporary-file-directory)
              (stderr (make-pipe-process
                       :name "neoment-crypto-stderr" :buffer " *neoment-crypto-stderr*"
                       :noquery t :sentinel #'ignore)))
          (setf (neoment-crypto--state-stderr state) stderr)
          ;; The helper inherits the umask, so its files are private too.
          (with-file-modes #o700
            (setf (neoment-crypto--state-process state)
                  (make-process
                   :name "neoment-crypto" :command (list program)
                   :connection-type 'pipe :coding 'binary :noquery t :stderr stderr
                   :filter (lambda (_process string)
                             (neoment-crypto--filter state string))
                   :sentinel (lambda (process _event)
                               (unless (process-live-p process)
                                 (neoment-crypto--exited state)))))))
      (error (neoment-crypto--fail state (format "could not run the encryption helper: %s"
                                                 (error-message-string err)))))
    (when (neoment-crypto--current-p state)
      (neoment-crypto--status-changed)
      (neoment-crypto--call state "hello" nil #'neoment-crypto--check-version))))

(defun neoment-crypto--release (state &optional keep-output)
  "Cancel the timers of STATE and end its process, waiting for its exit.
With KEEP-OUTPUT the buffer with its error output stays."
  (when-let* ((timer (neoment-crypto--state-timer state)))
    (cancel-timer timer))
  (when-let* ((timer (neoment-crypto--state-flush-timer state)))
    (cancel-timer timer))
  (maphash (lambda (_id request) (cancel-timer (cdr request)))
           (neoment-crypto--state-pending state))
  (clrhash (neoment-crypto--state-pending state))
  (when-let* ((process (neoment-crypto--state-process state)))
    ;; The helper exits at the end of its input.  No timer may run while
    ;; waiting, since the session can be ending.
    (ignore-errors (process-send-eof process))
    (let ((deadline (+ (float-time) neoment-crypto--stop-timeout)))
      (while (and (process-live-p process) (< (float-time) deadline))
        (accept-process-output process 0.02 nil 0)))
    (delete-process process))
  (when-let* ((stderr (neoment-crypto--state-stderr state)))
    (setf (neoment-crypto--state-stderr state) nil)
    (when keep-output
      (accept-process-output stderr 0.05 nil 0))
    (delete-process stderr)
    (unless keep-output
      (kill-buffer (process-buffer stderr)))))

(defun neoment-crypto-stop ()
  "Stop the encryption helper and forget its requests.
A scheduled restart is cancelled.  The keys are kept, and so are the
waiting batches, for the next helper."
  (when-let* ((state neoment-crypto--state))
    (setq neoment-crypto--state nil)
    (neoment-crypto--release state)
    (neoment-crypto--status-changed)))

(add-hook 'neoment-http-shutdown-hook #'neoment-crypto-stop)
(add-hook 'neoment-client-reset-hook #'neoment-crypto-stop)

(defun neoment-crypto--fail (state reason)
  "Stop the helper of STATE and say that encryption is off for REASON.
It is tried again when sync starts."
  (when (neoment-crypto--current-p state)
    (neoment-crypto-stop)
    (neoment-notify--error (concat "Encryption is off: " reason))
    (neoment-crypto--drop-batches)))

(defun neoment-crypto--exited (state)
  "Start the helper of STATE again, after a delay, since it crashed."
  (when (neoment-crypto--current-p state)
    (let ((ready-since (neoment-crypto--state-ready-since state))
          (restarts (neoment-crypto--state-restarts state))
          (status (process-exit-status (neoment-crypto--state-process state)))
          (requests (hash-table-values (neoment-crypto--state-pending state)))
          ;; It handles one request after the other.
          (crashed (and (not (neoment-crypto--state-killed state))
                        (car (sort (hash-table-keys (neoment-crypto--state-pending state))
                                   #'<)))))
      (neoment-crypto--release state t)
      (when (and ready-since
                 (>= (- (float-time) ready-since) neoment-crypto--stable-after))
        (setq restarts 0))
      (setf (neoment-crypto--state-ready-since state) nil)
      (cond
       ;; Emacs could not execute the program.
       ((memq status '(126 127))
        (neoment-crypto--fail state "could not run the encryption helper"))
       ((>= restarts neoment-crypto--max-restarts)
        (neoment-crypto--fail state "the encryption helper keeps crashing"))
       (t
        (setf (neoment-crypto--state-timer state)
              (run-at-time (expt 2 restarts) nil #'neoment-crypto--restart
                           state (1+ restarts)))
        (when (zerop restarts)
          (neoment-notify--message "The encryption helper crashed, starting it again" 'warn))
        (let ((neoment-crypto-crashed-request crashed))
          (neoment-crypto--status-changed))))
      (dolist (request requests)
        (neoment-http--safe-call
         (car request) (neoment-crypto--failure "exited" "The encryption helper crashed"))))))

(defun neoment-crypto--restart (state restarts)
  "Replace the crashed helper of STATE, for the RESTARTS time in a row."
  (when (neoment-crypto--current-p state)
    (neoment-crypto--launch (neoment-crypto--state-user-id state)
                            (neoment-crypto--state-device-id state)
                            restarts)))

;;;; Start sequence

(defun neoment-crypto-start ()
  "Start the encryption helper for the current session.
Nothing happens when one is already used or the program is not
installed; then the waiting batches are dropped."
  (when (and (neoment-logged-in-p)
             (null neoment-crypto--state))
    (let ((user-id (neoment-user-id)))
      (cond
       ((not (neoment-encryption-installed-p))
        (neoment-crypto--status-changed t))
       ;; It would break the format of ~/.authinfo.
       ((string-match-p "[\0- \x7f]" user-id)
        (neoment-notify--error "Encryption is off: the user ID has invalid characters"))
       (t (neoment-crypto--launch user-id (neoment-client-device-id neoment--client) 0)))))
  (unless neoment-crypto--state
    (neoment-crypto--drop-batches)))

(defun neoment-crypto--call (state command args next &optional codes)
  "Send COMMAND with ARGS, as a step of the start sequence of STATE.
NEXT is called with STATE and the result.  CODES is an alist
\(CODE . FUNCTION) of the errors that have their own handling: FUNCTION
is called with STATE.  Any other error turns encryption off."
  (neoment-crypto--send
   state command args
   (lambda (result)
     (when (neoment-crypto--current-p state)
       (let* ((err (plist-get result :error))
              (code (plist-get err :code))
              (handler (cdr (assoc code codes))))
         (cond ((null err) (funcall next state (plist-get result :ok)))
               (handler (funcall handler state))
               ;; `neoment-crypto--exited' starts it again.
               ((equal code "exited"))
               (t (neoment-crypto--fail state (neoment-http-error-message err)))))))))

(defun neoment-crypto--check-version (state result)
  "Go on with the start of STATE when RESULT has the right protocol version."
  (let ((version (neoment-json-get result 'protocol)))
    (if (equal version neoment-crypto-protocol-version)
        (neoment-crypto--when-free state #'neoment-crypto--open)
      (neoment-crypto-stop)
      (neoment-notify--error
       (concat (format "The encryption helper speaks protocol %s, but Neoment needs %s"
                       version neoment-crypto-protocol-version)
               (cond ((not (numberp version)) nil)
                     ((> version neoment-crypto-protocol-version) ": update Neoment")
                     ((neoment-crypto-default-program-p)
                      ": run M-x neoment-crypto-install"))))
      (neoment-crypto--drop-batches))))

(defun neoment-crypto--free-p ()
  "Return non-nil when the user can be asked something.
That is when no command runs, not even one that reads a key without the
minibuffer, no key sequence is unfinished, no question is open, and
nothing was typed for a while."
  (and (not (active-minibuffer-window))
       (not real-this-command)
       (zerop (length (this-command-keys-vector)))
       ;; Isearch, or a prefix argument.
       (not overriding-terminal-local-map)
       ;; Without a command, there is no idle time only after a question
       ;; that a timer asked, until the next key.
       (let ((idle (current-idle-time)))
         (or (null idle) (>= (float-time idle) neoment-crypto--idle-delay)))))

(defun neoment-crypto--when-free (state function)
  "Call FUNCTION, which may ask something, with STATE once the user is free."
  (setf (neoment-crypto--state-timer state)
        (run-at-time
         (/ neoment-crypto--idle-delay 4.0) nil
         (lambda ()
           (when (neoment-crypto--current-p state)
             (if (neoment-crypto--free-p)
                 ;; Timers inhibit quitting.
                 (let ((inhibit-quit nil))
                   (funcall function state))
               (neoment-crypto--when-free state function)))))))

(defun neoment-crypto--ask (prompt)
  "Ask PROMPT and return non-nil when the user answers a full \"yes\".
A single key could be one the user was typing."
  (let ((use-short-answers nil)
        (use-dialog-box nil))
    (condition-case nil
        (yes-or-no-p prompt)
      (quit nil))))

(defun neoment-crypto--open (state)
  "Open the key store of STATE with its passphrase, creating what is missing."
  (let ((passphrase (neoment-crypto--read-passphrase state)))
    (cond
     ((not (neoment-crypto--current-p state)))
     ((eq passphrase 'failed)
      (neoment-crypto--fail
       state "could not read the passphrase of the encryption keys with auth-source"))
     (passphrase (neoment-crypto--init state passphrase))
     ;; Without a passphrase, `init' only tells whether the keys are used.
     ((file-exists-p (expand-file-name "matrix-sdk-crypto.sqlite3"
                                       (neoment-crypto--state-directory state)))
      (neoment-crypto--init state nil))
     (t (neoment-crypto--generate-passphrase state)))))

(defun neoment-crypto--init (state passphrase &optional replace)
  "Open the key store of STATE with PASSPHRASE.
With REPLACE, delete the keys in it first."
  (let ((directory (neoment-crypto--state-directory state)))
    (condition-case err
        (neoment-storage--ensure-private-dir directory)
      (error (neoment-crypto--fail state (error-message-string err))))
    (when (neoment-crypto--current-p state)
      (neoment-crypto--call
       state "init" `((user_id . ,(neoment-crypto--state-user-id state))
                      (device_id . ,(neoment-crypto--state-device-id state))
                      (store_path . ,directory)
                      ,@(and passphrase `((passphrase . ,passphrase)))
                      ,@(and replace '((replace . t))))
       (lambda (state _result)
         (setq neoment-crypto--locked-store nil)
         (setf (neoment-crypto--state-ready-since state) (float-time))
         (neoment-crypto--send-batch state)
         (neoment-crypto--status-changed))
       `(("store_locked"
          . ,(lambda (state)
               (setq neoment-crypto--locked-store directory)
               (neoment-crypto--fail state "another Emacs is using the encryption keys")))
         ("store_passphrase"
          . ,(lambda (state)
               (neoment-crypto--when-free
                state (lambda (state)
                        (neoment-crypto--offer-new-keys state passphrase))))))))))

(defun neoment-crypto--offer-new-keys (state passphrase)
  "Ask whether to replace the keys of STATE, which cannot be read.
The new ones get PASSPHRASE, or a new passphrase when it is nil."
  (let ((replace (neoment-crypto--ask
                  (concat "The passphrase of the encryption keys is missing or wrong.  "
                          "New keys may need a logout and a new login.  "
                          "Delete the keys and start with new ones? "))))
    (cond
     ((not (neoment-crypto--current-p state)))
     ((not replace)
      (neoment-crypto--fail state "the passphrase of the encryption keys is missing or wrong"))
     (passphrase (neoment-crypto--init state passphrase t))
     (t (neoment-crypto--generate-passphrase state t)))))

;;;; Passphrase

(defun neoment-crypto--read-passphrase (state)
  "Return the passphrase of STATE from `auth-source', or nil without one.
Return `failed' when `auth-source' fails or the user quits."
  ;; Without the search cache an entry that was just saved is found.
  ;; `auth-source' still keeps the netrc files it read in memory,
  ;; obfuscated.
  (let ((auth-source-do-cache nil))
    (condition-case nil
        (auth-source-pick-first-password :host neoment-crypto--auth-host
                                         :user (neoment-crypto--state-user-id state))
      ((error quit) 'failed))))

(defun neoment-crypto--may-save-p ()
  "Return non-nil when the passphrase may be saved, asking if needed.
Neoment asks instead of `auth-source', whose question takes one key."
  (and auth-sources
       (if (eq auth-source-save-behavior 'ask)
           (neoment-crypto--ask
            (format "Save the passphrase of the encryption keys %s? "
                    ;; Not known when other kinds of source are used.
                    (if (cl-every #'stringp auth-sources)
                        (concat "to "
                                (or (and (bound-and-true-p
                                          auth-source-ignore-non-existing-file)
                                         (seq-find #'file-exists-p auth-sources))
                                    (car auth-sources)))
                      "with auth-source")))
         auth-source-save-behavior)))

(defun neoment-crypto--save-passphrase (state passphrase)
  "Save PASSPHRASE as that of STATE with `auth-source', without asking.
A failure is not signalled: read the passphrase back to know."
  (let* ((auth-source-do-cache nil)
         (auth-source-save-behavior t)
         ;; A default is used without asking, and unlike an argument of
         ;; the search it is never logged.
         (auth-source-creation-defaults `((secret . ,passphrase)))
         (create (lambda ()
                   (plist-get
                    (car (auth-source-search :host neoment-crypto--auth-host
                                             :user (neoment-crypto--state-user-id state)
                                             :max 1 :create t))
                    :save-function))))
    (condition-case nil
        (when-let* ((save (or (funcall create)
                              ;; No source has a file yet: let `auth-source'
                              ;; create the first one.
                              (let ((auth-source-ignore-non-existing-file nil))
                                (funcall create)))))
          (funcall save)
          ;; It knows changes by the file's time, which can be the same.
          (setq auth-source-netrc-cache nil))
      ((error quit) nil))))

(defun neoment-crypto--generate-passphrase (state &optional replace)
  "Save a new passphrase for STATE and open a new key store with it.
With REPLACE, the keys that are there are deleted."
  (neoment-crypto--call
   state "generate_passphrase" nil
   (lambda (state result)
     (let ((passphrase (neoment-json-get result 'passphrase)))
       (neoment-crypto--when-free
        state
        (lambda (state)
          (let ((save (neoment-crypto--may-save-p)))
            (when (neoment-crypto--current-p state)
              (when save
                (neoment-crypto--save-passphrase state passphrase))
              ;; Keys whose passphrase was not saved would be lost.
              (if (and (stringp passphrase) save
                       (equal passphrase (neoment-crypto--read-passphrase state)))
                  (when (neoment-crypto--current-p state)
                    (neoment-crypto--init state passphrase replace))
                (neoment-crypto--fail
                 state (concat "could not save the passphrase of the encryption keys "
                               "with auth-source")))))))))))

;;;; Steps after the start

(defconst neoment-crypto--pause 60
  "Seconds without key requests after a Lisp error.
After too many rounds, only the kinds of the last one are left out.")

(defun neoment-crypto--ready-p (state)
  "Return non-nil when STATE is the current helper and its key store is open."
  (and (neoment-crypto--current-p state)
       (neoment-crypto--state-ready-since state)))

(defun neoment-crypto--guard (step function &rest args)
  "Call FUNCTION with ARGS and return its value.
An error is shown as \"Encryption: STEP failed\" with its symbol only,
since its data could hold keys or messages.  Then return `failed'."
  (condition-case err
      (apply function args)
    (error
     (neoment-notify--error (format "Encryption: %s failed (%s)" step (car err)))
     'failed)))

(defun neoment-crypto--callback (state step function &optional in-round)
  "Return a callback of STEP that calls FUNCTION with the result.
It does nothing unless the helper of STATE is ready.  An error in
FUNCTION is handled as in `neoment-crypto--guard', and with IN-ROUND it
ends the round of key requests, or the event to encrypt that it was for."
  (lambda (result)
    (when (and (neoment-crypto--ready-p state)
               (eq (neoment-crypto--guard step function result) 'failed)
               in-round
               (neoment-crypto--ready-p state))
      (let ((running (neoment-crypto--state-encrypting state)))
        (setf (neoment-crypto--state-round state) nil
              (neoment-crypto--state-encrypting state) nil
              (neoment-crypto--state-rounds state) 0)
        (neoment-crypto--schedule-flush state neoment-crypto--pause t)
        (neoment-crypto--fail-encryptions
         state
         (if (neoment-crypto--state-checked state)
             (and running (list running))
           ;; They wait for the check in this round.
           (neoment-crypto--state-encryptions state))
         (concat step " failed"))
        (neoment-crypto--flush state)))))

(defconst neoment-crypto-fatal-codes '("timeout" "store_error" "not_initialized")
  "Error codes after which the helper is started again.")

(defun neoment-crypto--kill (state)
  "Kill the helper of STATE, which did not answer or could not store something.
It runs one command at a time, so later ones would fail too.  It is
started again as after a crash."
  (when-let* ((process (and (neoment-crypto--ready-p state)
                            (neoment-crypto--state-process state))))
    (setf (neoment-crypto--state-killed state) t)
    (delete-process process)))

(defun neoment-crypto--result-code (result)
  "Return the error code of RESULT, or nil when it is not an error."
  (when-let* ((err (plist-get result :error)))
    (or (plist-get err :code) "unknown")))

;;;; Sync

(defconst neoment-crypto--wait-limit 10
  "Seconds the next sync request waits for the helper at most.")

(defvar neoment-crypto--wait nil
  "The open wait of `neoment-crypto-call-when-stored', as (FUNCTION . TIMER).")

(defvar neoment-crypto--wait-ran-out nil
  "Non-nil after a wait reached its limit, until no batch is waiting.")

(defun neoment-crypto--end-wait (wait &optional ran-out)
  "Call the function of WAIT, unless it was called or cancelled.
RAN-OUT is non-nil when the limit passed."
  (when (and wait (eq wait neoment-crypto--wait))
    (setq neoment-crypto--wait nil
          neoment-crypto--wait-ran-out ran-out)
    (cancel-timer (cdr wait))
    ;; Its errors are not those of the helper's step that ended the wait.
    (neoment-http--safe-call (lambda (_) (funcall (car wait))) nil)))

(defun neoment-crypto-call-when-stored (function)
  "Call FUNCTION once the helper stored every earlier sync response.
Without a helper, or when nothing waits, that is at once and the value is
nil.  Else FUNCTION is called when the last batch was stored or dropped,
or after `neoment-crypto--wait-limit' seconds, and the value is a
function that cancels the call.  After that limit passed, FUNCTION is
called at once until no batch is waiting."
  (let ((waiting (and neoment-crypto--state neoment--client
                      (neoment-client-crypto-batches neoment--client))))
    (unless waiting
      (setq neoment-crypto--wait-ran-out nil))
    (if (or (not waiting) neoment-crypto--wait-ran-out)
        (progn (funcall function) nil)
      (let ((wait (list function)))
        (setcdr wait (run-at-time neoment-crypto--wait-limit nil
                                  #'neoment-crypto--end-wait wait t))
        (setq neoment-crypto--wait wait)
        (lambda ()
          (when (eq wait neoment-crypto--wait)
            (cancel-timer (cdr wait))
            (setq neoment-crypto--wait nil)))))))

(defun neoment-crypto--drop-batches ()
  "Forget the waiting batches, since encryption is off."
  (when neoment--client
    (setf (neoment-client-crypto-batches neoment--client) nil))
  (neoment-crypto--end-wait neoment-crypto--wait))

(defun neoment-crypto--sync-args (data)
  "Return the `receive_sync_changes' arguments of the sync response DATA.
Lists become vectors, so an empty one stays a list for the helper."
  (let ((lists (alist-get 'device_lists data))
        (fallback (assq 'device_unused_fallback_key_types data))
        (next (alist-get 'next_batch data)))
    `((to_device . ,(vconcat (neoment-json-get data 'to_device 'events)))
      (device_lists . ((changed . ,(vconcat (alist-get 'changed lists)))
                       (left . ,(vconcat (alist-get 'left lists)))))
      (one_time_keys_count . ,(alist-get 'device_one_time_keys_count data))
      ;; Missing means that the server knows no fallback keys.
      ,@(and fallback `((unused_fallback_key_types . ,(vconcat (cdr fallback)))))
      ,@(and (stringp next) `((next_batch . ,next))))))

(defun neoment-crypto--drop-unencodable (args)
  "Return ARGS of `receive_sync_changes' without what cannot be encoded.
That is nil when nothing had to be left out.  Any user can send an event
that is nested too deeply for `json-serialize'."
  (let* ((dropped nil)
         (keep (lambda (items)
                 (vconcat
                  (seq-filter (lambda (item)
                                ;; As deep as in the request.
                                (or (ignore-errors (neoment-json-encode `[[[[,item]]]]))
                                    (progn (setq dropped t) nil)))
                              items))))
         (lists (alist-get 'device_lists args))
         (kept `((to_device . ,(funcall keep (alist-get 'to_device args)))
                 (device_lists
                  . ((changed . ,(funcall keep (alist-get 'changed lists)))
                     (left . ,(funcall keep (alist-get 'left lists)))))
                 ,@(seq-remove (lambda (pair) (memq (car pair) '(to_device device_lists)))
                               args))))
    (and dropped kept)))

(defun neoment-crypto-add-sync (data)
  "Queue the encryption sections of the sync response DATA for the helper.
The sync token must still be the one of its request.  Nothing is queued
when no helper is used."
  (when neoment-crypto--state
    (neoment-crypto--guard
     "reading a sync response"
     (lambda ()
       (setf (neoment-client-crypto-batches neoment--client)
             (append (neoment-client-crypto-batches neoment--client)
                     (list (cons (neoment-client-sync-token neoment--client)
                                 (neoment-crypto--sync-args data)))))
       (neoment-crypto--send-batch neoment-crypto--state)))))

(defun neoment-crypto--send-batch (state)
  "Give the oldest waiting batch to the helper of STATE.
Nothing is sent while another one is on its way."
  (when (and (neoment-crypto--ready-p state)
             (not (neoment-crypto--state-storing state)))
    (if-let* ((batch (car (neoment-client-crypto-batches neoment--client))))
        (progn
          (setf (neoment-crypto--state-storing state) t)
          (neoment-crypto--send
           state "receive_sync_changes" (cdr batch)
           (neoment-crypto--callback
            state "storing a sync response"
            (lambda (result) (neoment-crypto--batch-done state batch result)))))
      (neoment-crypto--guard "asking for key requests"
                             #'neoment-crypto--all-stored state))))

(defun neoment-crypto--batch-done (state batch result)
  "Handle the RESULT of giving BATCH to the helper of STATE."
  (let* ((code (neoment-crypto--result-code result))
         (rest (and (equal code "bad_request")
                    (neoment-crypto--drop-unencodable (cdr batch))))
         (keys (alist-get 'room_keys (plist-get result :ok))))
    (setf (neoment-crypto--state-storing state) nil)
    (cond
     ((not (member code '(nil "bad_request")))
      (neoment-crypto--kill state))
     (rest
      (setcdr batch rest)
      (neoment-crypto--send-batch state))
     (t
      (setf (neoment-client-crypto-batches neoment--client)
            (delq batch (neoment-client-crypto-batches neoment--client)))
      (when code
        (neoment-notify--message
         "The encryption helper could not read a sync response, some keys may be missing"
         'warn))
      (when keys
        (neoment-crypto--guard
         "updating the encrypted messages"
         #'run-hook-with-args 'neoment-crypto-room-keys-functions
         (mapcar (lambda (key) (cons (alist-get 'room_id key) (alist-get 'session_id key)))
                 keys)))
      (neoment-crypto--send-batch state)))))

(defun neoment-crypto--all-stored (state)
  "Go on after the helper of STATE stored every waiting batch."
  (setq neoment-crypto--wait-ran-out nil)
  (neoment-crypto--end-wait neoment-crypto--wait)
  (when (neoment-crypto--ready-p state)
    (unless (neoment-crypto--state-caught-up state)
      (setf (neoment-crypto--state-caught-up state) t)
      (neoment-crypto-track-rooms
       (hash-table-keys (neoment-client-rooms neoment--client))))
    (neoment-crypto--status-changed t)
    (neoment-crypto--flush state)))

;;;; Decryption

(defun neoment-crypto-decrypt (room-id event callback)
  "Decrypt the encrypted EVENT of ROOM-ID and call CALLBACK with the result.
EVENT holds only what the helper needs.  The result is (:ok ((event .
TEXT))) or (:error ERR) as in `neoment-crypto-request'.  Without a ready
helper nothing happens, and CALLBACK is not called when the helper goes
away meanwhile; see `neoment-crypto-status-functions'.  Return the id of
the request, as in `neoment-crypto-crashed-request'."
  (neoment-crypto--send-or-kill
   "decrypt" `((room_id . ,room-id) (event . ,event)) "decrypting a message" callback))

(defun neoment-crypto-file-object (encryption mxc)
  "Return the `file' object of the file MXC with ENCRYPTION.
ENCRYPTION is as in `neoment-events--media-source'.  A nil MXC, for the
helper, gives an object without `url'."
  `(,@(and mxc `((url . ,mxc)))
    (v . "v2")
    (key . ((kty . "oct") (alg . "A256CTR") (ext . t)
            (key_ops . ["encrypt" "decrypt"])
            (k . ,(plist-get encryption :key))))
    (iv . ,(plist-get encryption :iv))
    (hashes . ((sha256 . ,(plist-get encryption :sha256))))))

(defun neoment-crypto-decrypt-file (encryption source target callback)
  "Decrypt the file SOURCE into the new file TARGET.
ENCRYPTION is as in `neoment-events--media-source'.  CALLBACK gets (:ok
nil) or (:error ERR).  The rest is as in `neoment-crypto-decrypt'."
  (neoment-crypto--send-or-kill
   "decrypt_attachment"
   `((file . ,(neoment-crypto-file-object encryption nil))
     (source . ,(expand-file-name source))
     (target . ,(expand-file-name target)))
   "decrypting a file" callback))

(defun neoment-crypto-encrypt-file (source target callback)
  "Encrypt the file SOURCE into the new file TARGET.
CALLBACK gets (:ok ((file . FILE))), FILE being the `file' object without
`url', or (:error ERR).  The rest is as in `neoment-crypto-decrypt'."
  (neoment-crypto--send-or-kill
   "encrypt_attachment"
   `((source . ,(expand-file-name source))
     (target . ,(expand-file-name target)))
   "encrypting a file" callback))

(defun neoment-crypto--send-or-kill (command args step callback)
  "Send COMMAND with ARGS for `neoment-crypto-decrypt' or a file.
The helper is killed when it cannot go on after the answer.
CALLBACK and the value are as there, and STEP as in
`neoment-crypto--callback'."
  (when-let* ((state neoment-crypto--state)
              ((neoment-crypto--ready-p state)))
    (neoment-crypto--send
     state command args
     (neoment-crypto--callback
      state step
      (lambda (result)
        (unwind-protect (funcall callback result)
          (when (member (neoment-crypto--result-code result) neoment-crypto-fatal-codes)
            (neoment-crypto--kill state))))))))

;;;; Tracked users

(defun neoment-crypto-track-rooms (room-ids)
  "Give the members of the encrypted ones of ROOM-IDS to the helper.
Only joined rooms count, and each user is given once.  Before the helper
caught up with sync this does nothing, since it then gets all rooms."
  (when-let* ((state neoment-crypto--state)
              ((neoment-crypto--ready-p state))
              ((neoment-crypto--state-caught-up state)))
    (neoment-crypto--guard
     "reading the members of a room"
     (lambda ()
       (let ((tracked (neoment-crypto--state-tracked state))
             (users nil))
         (dolist (room-id room-ids)
           (when-let* ((room (neoment-has-room room-id))
                       ((neoment-room-encrypted-p room)))
             (maphash (lambda (user _)
                        (unless (gethash user tracked)
                          (puthash user t tracked)
                          (push user users)))
                      (neoment-room-members room))))
         (when users
           (neoment-crypto--send
            state "update_tracked_users" `((users . ,(vconcat (nreverse users))))
            (neoment-crypto--callback
             state "naming the users of encrypted rooms"
             (lambda (result)
               (if (member (neoment-crypto--result-code result) '(nil "bad_request"))
                   (neoment-crypto--flush state)
                 (neoment-crypto--kill state)))))))))))

(defun neoment-crypto--room-changed (room-id)
  "Give the members of ROOM-ID to the helper when the room is encrypted.
A fetch may just have found that out."
  (when room-id
    (neoment-crypto-track-rooms (list room-id))))

(add-hook 'neoment-client-room-changed-functions #'neoment-crypto--room-changed)

;;;; Key requests

(defconst neoment-crypto--max-rounds 5
  "How many rounds of key requests may follow each other.")

(defconst neoment-crypto--retry-delays '(5 10 20 40 60)
  "Seconds before a kind of key request is sent again after each failure.
They are for failures that can pass.")

(defconst neoment-crypto--refused-delay 300
  "Seconds before a kind of key request is sent again after a refusal.")

(defconst neoment-crypto--request-kinds
  '(("keys_upload" "/_matrix/client/v3/keys/upload" "uploading the encryption keys")
    ("keys_query" "/_matrix/client/v3/keys/query" "looking up the devices of users")
    ("keys_claim" "/_matrix/client/v3/keys/claim" "claiming keys of other devices")
    ("signature_upload" "/_matrix/client/v3/keys/signatures/upload" "uploading signatures")
    ("to_device" nil "sending keys to other devices"))
  "Kinds of key requests, as (KIND PATH DESCRIPTION).")

(defun neoment-crypto--schedule-flush (state delay &optional pause)
  "Start a round of key requests for STATE in DELAY seconds.
With PAUSE nothing else starts one earlier."
  (when-let* ((timer (neoment-crypto--state-flush-timer state)))
    (cancel-timer timer))
  (setf (neoment-crypto--state-paused state) pause
        (neoment-crypto--state-flush-timer state)
        (run-at-time delay nil
                     (lambda ()
                       (setf (neoment-crypto--state-flush-timer state) nil
                             (neoment-crypto--state-paused state) nil)
                       (neoment-crypto--flush state)))))

(defun neoment-crypto--flush (state)
  "Send the requests the helper of STATE wants to make, one after another.
During a round, another one is started after it.  Batches that wait are
stored first, and then this is called again.  Events to encrypt come
before a round, except the first one, which checks the device."
  (when (neoment-crypto--ready-p state)
    (cond
     ((neoment-crypto--state-round state)
      (setf (neoment-crypto--state-again state) t))
     ((neoment-client-crypto-batches neoment--client))
     ((and (neoment-crypto--state-encryptions state)
           (neoment-crypto--state-checked state))
      (neoment-crypto--encrypt-next state))
     ((or (neoment-crypto--state-encryptions state)
          (not (neoment-crypto--state-paused state)))
      (when-let* ((timer (neoment-crypto--state-flush-timer state)))
        (cancel-timer timer)
        (setf (neoment-crypto--state-flush-timer state) nil
              (neoment-crypto--state-paused state) nil))
      (cl-incf (neoment-crypto--state-rounds state))
      (setf (neoment-crypto--state-round state) (float-time)
            (neoment-crypto--state-again state) nil
            (neoment-crypto--state-failed state) nil)
      (neoment-crypto--send
       state "outgoing_requests" nil
       (neoment-crypto--callback
        state "reading key requests"
        (lambda (result)
          (if (plist-get result :error)
              (neoment-crypto--kill state)
            (neoment-crypto--start-round
             state (alist-get 'requests (plist-get result :ok)))))
        t))))))

(defun neoment-crypto--start-round (state requests)
  "Send REQUESTS of STATE, except the kinds that are left out for a while.
The device is checked before the first ones, whatever they are.  When
that fails, uploads are left out as if one had failed, so the check is
made again after their delay, or at once for an event to encrypt."
  (let ((send (lambda ()
                (neoment-crypto--send-requests
                 state
                 (seq-remove (lambda (request)
                               (neoment-crypto--backing-off-p state (alist-get 'type request)))
                             requests)
                 nil))))
    (if (or (neoment-crypto--state-checked state)
            (and (neoment-crypto--backing-off-p state "keys_upload")
                 (null (neoment-crypto--state-encryptions state))))
        (funcall send)
      (let ((upload (seq-find (lambda (request) (equal (alist-get 'type request) "keys_upload"))
                              requests)))
        (neoment-crypto--check-device
         state
         (neoment-json-get (neoment-json-decode (alist-get 'body upload)) 'device_keys 'keys)
         send
         (lambda (err)
           (neoment-crypto--request-failed state "keys_upload" err)
           (funcall send)))))))

(defun neoment-crypto--send-requests (state requests succeeded)
  "Send REQUESTS of STATE, each after the answer to the one before.
SUCCEEDED holds the kinds of the earlier ones of the round that succeeded."
  (if requests
      (neoment-crypto--send-request
       state (car requests)
       (lambda (done &optional _reason)
         (neoment-crypto--send-requests state (cdr requests)
                                        (if done
                                            (cons (alist-get 'type (car requests)) succeeded)
                                          succeeded))))
    (neoment-crypto--end-round state succeeded)))

(defun neoment-crypto--end-round (state succeeded)
  "End the round of STATE, and start another one when there may be more to send.
SUCCEEDED holds the kinds of its requests that succeeded.  When those
never settle, they are left out for a while.  Events to encrypt fail when
the check of the device did."
  (when (and succeeded
             (>= (neoment-crypto--state-rounds state) neoment-crypto--max-rounds))
    (let ((backoff (neoment-crypto--state-backoff state)))
      (dolist (kind succeeded)
        (let ((entry (gethash kind backoff)))
          (puthash kind (cons (or (car entry) 0)
                              (max (or (cdr entry) 0) (+ (float-time) neoment-crypto--pause)))
                   backoff)))))
  (when (or (null succeeded)
            (>= (neoment-crypto--state-rounds state) neoment-crypto--max-rounds))
    (setf (neoment-crypto--state-rounds state) 0))
  (when (and (not (neoment-crypto--state-checked state))
             (member "keys_upload" (neoment-crypto--state-failed state)))
    (neoment-crypto--fail-encryptions state (neoment-crypto--state-encryptions state)
                                      "checking the encryption keys failed"))
  (if (or succeeded (neoment-crypto--state-again state)
          (neoment-crypto--state-encryptions state))
      (progn (setf (neoment-crypto--state-round state) nil)
             (neoment-crypto--flush state))
    (neoment-crypto--schedule-retry state)
    (setf (neoment-crypto--state-round state) nil)))

(defun neoment-crypto--backing-off-p (state kind)
  "Return non-nil when the round of STATE leaves out requests of KIND."
  (let ((entry (gethash kind (neoment-crypto--state-backoff state))))
    (and entry (> (cdr entry) (neoment-crypto--state-round state)))))

(defun neoment-crypto--schedule-retry (state)
  "Start a round for STATE when the first kind it left out may be sent again.
A delay that was already over needs none: nothing of its kind was asked
for."
  (let ((ends (seq-filter
               (lambda (end) (> end (neoment-crypto--state-round state)))
               (mapcar #'cdr (hash-table-values (neoment-crypto--state-backoff state))))))
    (when ends
      (neoment-crypto--schedule-flush
       state (max 0 (- (apply #'min ends) (float-time)))))))

(defun neoment-crypto--error-text (err)
  "Return a text for the HTTP error ERR of a key request.
Only its status and error code are used: the server's own text can repeat
the keys that were sent."
  (let ((case-fold-search nil)
        (status (plist-get err :status))
        (code (plist-get err :errcode)))
    (if (null status)
        "no usable answer"
      (concat (format "HTTP %s" status)
              (and (stringp code)
                   (string-match-p
                    "\\`\\(?:M_[A-Z0-9_]+\\|[a-z0-9_]+\\(?:\\.[A-Za-z0-9_]+\\)+\\)\\'" code)
                   (concat " " code))))))

(defun neoment-crypto--failure-text (kind err)
  "Return a text for a request of KIND that failed with ERR.
ERR is as in `neoment-crypto--request-failed'."
  (format "%s failed: %s"
          (nth 2 (assoc kind neoment-crypto--request-kinds))
          (if err (neoment-crypto--error-text err) "unusable answer")))

(defun neoment-crypto--request-failed (state kind err)
  "Make the rounds of STATE leave out KIND for a while, as one failed with ERR.
ERR is an HTTP error, or nil when the helper could not read the answer.
A failure that will not pass is shown, once for each KIND."
  (let* ((backoff (neoment-crypto--state-backoff state))
         (entry (gethash kind backoff))
         (transient (and err (neoment-http-transient-p err)))
         (retry-after (neoment-json-get (plist-get err :data) 'retry_after_ms))
         ;; Several failures in a round count as one.
         (count (+ (or (car entry) 0)
                   (if (member kind (neoment-crypto--state-failed state)) 0 1)))
         (delay (max (if transient
                         (nth (min (1- count) (1- (length neoment-crypto--retry-delays)))
                              neoment-crypto--retry-delays)
                       neoment-crypto--refused-delay)
                     (if (numberp retry-after) (/ retry-after 1000.0) 0))))
    (puthash kind (cons count (max (+ (float-time) delay) (or (cdr entry) 0))) backoff)
    (cl-pushnew kind (neoment-crypto--state-failed state) :test #'equal)
    (unless (or transient (member kind (neoment-crypto--state-warned state)))
      (push kind (neoment-crypto--state-warned state))
      (neoment-notify--message
       (concat "Encryption: " (neoment-crypto--failure-text kind err)) 'warn))))

(defun neoment-crypto--api (state step method path callback &rest args)
  "Send a METHOD request to PATH with ARGS, as STEP of a round of STATE.
CALLBACK gets the result.  Nothing is sent once the helper is gone, not
even after a token refresh."
  (apply #'neoment-api-request method path
         :timeout 60
         :send-function (lambda (send)
                          (when (neoment-crypto--ready-p state) (funcall send)))
         :callback (neoment-crypto--callback state step callback t)
         args))

(defun neoment-crypto--send-request (state request next)
  "Send REQUEST of the helper of STATE and give the answer back to it.
NEXT is called with t when that worked, and with nil and a text that says
why when not."
  (let-alist request
    (let* ((kind (assoc .type neoment-crypto--request-kinds))
           (step (nth 2 kind))
           (fail (lambda (err)
                   (neoment-crypto--request-failed state .type err)
                   (funcall next nil (neoment-crypto--failure-text .type err))))
           (send
            (lambda ()
              (neoment-crypto--api
               state step
               (if (nth 1 kind) 'post 'put)
               (or (nth 1 kind)
                   (concat "/_matrix/client/v3/sendToDevice/"
                           (neoment-api-encode .event_type) "/"
                           (neoment-api-encode .id)))
               (lambda (result)
                 (if-let* ((err (plist-get result :error)))
                     (funcall fail err)
                   (neoment-crypto--mark-sent state request (plist-get result :ok) next fail)))
               :body .body :as 'string))))
      (if kind
          (funcall send)
        ;; A kind this version does not know.
        (funcall next nil "the encryption helper asked for an unknown request")))))

(defun neoment-crypto--mark-sent (state request response next fail)
  "Give RESPONSE, the text the server answered REQUEST with, to the helper.
STATE, NEXT and FAIL are as in `neoment-crypto--send-request'."
  (let-alist request
    (neoment-crypto--send
     state "mark_request_as_sent" `((id . ,.id) (type . ,.type) (response . ,response))
     (neoment-crypto--callback
      state "storing the answer of the server"
      (lambda (result)
        (pcase (neoment-crypto--result-code result)
          ('nil
           ;; Another request of this kind may have failed just before.
           (unless (member .type (neoment-crypto--state-failed state))
             (remhash .type (neoment-crypto--state-backoff state)))
           (funcall next t))
          ;; Such as the page of a proxy.
          ("bad_request" (funcall fail nil))
          (_ (neoment-crypto--kill state))))
      t))))

;;;;; Check of the own device

(defun neoment-crypto--same-keys-p (a b)
  "Return non-nil when the alists of keys A and B are equal in any order."
  (and (= (length a) (length b))
       (cl-every (lambda (pair) (equal (cdr pair) (alist-get (car pair) b))) a)))

(defun neoment-crypto--check-device (state keys next fail)
  "Call NEXT when the keys of STATE fit those the server has for its device.
KEYS are the device keys the helper wants to upload, nil when it did so
before.  Other clients refuse new keys of a device that already had some.
STATE has such new keys when the key store was lost, or when the server
gave the session another id.  The other way round, a login can reuse the
id and the keys of a session that was removed: the server has forgotten
them, and the helper would never upload them again.  FAIL is called with
the error of a request, or nil for an unusable answer."
  (let ((step "checking the encryption keys")
        (user-id (neoment-crypto--state-user-id state))
        (device-id (neoment-crypto--state-device-id state)))
    (neoment-crypto--api
     state step 'get "/_matrix/client/v3/account/whoami"
     (lambda (result)
       (let ((id (neoment-json-get (plist-get result :ok) 'device_id)))
         (cond
          ((plist-get result :error) (funcall fail (plist-get result :error)))
          ((and (stringp id) (not (string-empty-p id)) (not (equal id device-id)))
           (neoment-crypto--change-device state id (null keys)))
          (t
           (neoment-crypto--api
            state step 'post "/_matrix/client/v3/keys/query"
            (lambda (result)
              (let* ((answer (plist-get result :ok))
                     (known (neoment-json-get answer 'device_keys
                                              (intern user-id) (intern device-id) 'keys)))
                (cond
                 ((plist-get result :error) (funcall fail (plist-get result :error)))
                 ((not (and (neoment-json--alist-p answer) (assq 'device_keys answer)))
                  (funcall fail nil))
                 ((and keys known (not (neoment-crypto--same-keys-p known keys)))
                  (neoment-crypto--fail
                   state (concat "the server has other encryption keys for this session, "
                                 "log out and log in again")))
                 ((not (or keys known))
                  (neoment-crypto--fail
                   state (concat "the server has no encryption keys for this session, "
                                 "log out and log in again")))
                 (t
                  (setf (neoment-crypto--state-checked state) t)
                  (remhash "keys_upload" (neoment-crypto--state-backoff state))
                  (funcall next)))))
            :json `((device_keys . ((,user-id . [,device-id]))))))))))))

(defun neoment-crypto--change-device (state device-id keep-keys)
  "Replace the helper of STATE by one for DEVICE-ID, the server's id.
The keys of the old id are deleted, since they were never uploaded,
unless KEEP-KEYS is non-nil.  The waiting batches are kept."
  (setf (neoment-client-device-id neoment--client) device-id)
  (neoment-storage-save-session)
  (neoment-crypto-stop)
  (unless keep-keys
    (neoment-crypto-delete-store (neoment-crypto--state-user-id state)
                                 (neoment-crypto--state-device-id state)))
  (neoment-crypto-start))

;;;; Encryption

(defconst neoment-crypto--max-answers 8
  "How often the helper may ask for requests to encrypt one event.")

(defun neoment-crypto-encrypt (args callback)
  "Encrypt an event after the earlier ones.
ARGS is a function that returns the arguments of the helper's `encrypt'
as an alist without `done', or a text that says why the event may not be
sent any more, or `wait' when it cannot tell them yet: the event then
keeps its turn until `neoment-crypto-encrypt-continue'.  It is called
again before each step, so that the event is encrypted for those who are
then in the room.  A quit in it ends the event.  CALLBACK gets (:ok
CONTENT), CONTENT being the JSON text of the encrypted content, or
\(:error TEXT).  It is not called when the helper goes away meanwhile; see
`neoment-crypto-status-functions'."
  (if-let* ((state neoment-crypto--state)
            ((neoment-crypto--ready-p state)))
      (progn
        (setf (neoment-crypto--state-encryptions state)
              (append (neoment-crypto--state-encryptions state)
                      (list (neoment-crypto--encryption-create
                             :args args :callback callback))))
        (neoment-crypto--flush-now state))
    (funcall callback (list :error "no encryption helper is ready"))))

(defun neoment-crypto-encrypt-continue ()
  "Go on with the events to encrypt, after a function returned `wait'."
  (when neoment-crypto--state
    (neoment-crypto--flush-now neoment-crypto--state)))

(defun neoment-crypto--flush-now (state)
  "Call `neoment-crypto--flush' with STATE from a command.
A quit between the start of a round and its request would leave a round
that never ends, so quitting is only possible in the functions for the
arguments of `neoment-crypto-encrypt', which may start requests.  The
rest does not wait, except for a helper that does not read, which is
killed when its request times out."
  (let* ((neoment-crypto--inhibit-quit inhibit-quit)
         (inhibit-quit t))
    (neoment-crypto--flush state)))

(defun neoment-crypto--finish-encryption (state entry result)
  "Remove ENTRY from the events to encrypt of STATE and pass on its RESULT."
  (setf (neoment-crypto--state-encryptions state)
        (delq entry (neoment-crypto--state-encryptions state)))
  (when (eq entry (neoment-crypto--state-encrypting state))
    (setf (neoment-crypto--state-encrypting state) nil
          (neoment-crypto--state-round state) nil))
  (neoment-crypto--guard "sending a message"
                         (neoment-crypto--encryption-callback entry) result))

(defun neoment-crypto--fail-encryptions (state entries text)
  "End each of ENTRIES, events to encrypt of STATE, with the error TEXT."
  (dolist (entry (copy-sequence entries))
    (neoment-crypto--finish-encryption state entry (list :error text))))

(defun neoment-crypto--encryption-args-now (state entry)
  "Return the arguments of ENTRY, an event to encrypt of STATE.
When it may not be sent any more, end it and return nil.  When it has to
wait, end only its round, so that sync responses are stored meanwhile."
  (let ((args (condition-case nil
                  (let ((inhibit-quit neoment-crypto--inhibit-quit))
                    (neoment-crypto--guard "sending a message"
                                           (neoment-crypto--encryption-args entry)))
                (quit "the message could not be prepared (quit)"))))
    (cond
     ((consp args) args)
     ((eq args 'wait)
      ;; Requests that were not sent have to be asked for again.
      (setf (neoment-crypto--encryption-done entry) nil
            (neoment-crypto--state-encrypting state) nil
            (neoment-crypto--state-round state) nil)
      nil)
     (t
      (neoment-crypto--fail-encryptions
       state (list entry) (if (stringp args) args "the message could not be read"))
      (neoment-crypto--flush state)
      nil))))

(defun neoment-crypto--encrypt-next (state)
  "Give the oldest event to encrypt to the helper of STATE.
This counts as a round of key requests, since the helper may not be asked
for the requests of one meanwhile."
  (let ((entry (car (neoment-crypto--state-encryptions state))))
    (setf (neoment-crypto--state-round state) (float-time)
          (neoment-crypto--state-encrypting state) entry
          (neoment-crypto--state-again state) nil
          (neoment-crypto--state-failed state) nil)
    (when-let* ((args (neoment-crypto--encryption-args-now state entry)))
      (neoment-crypto--send
       state "encrypt"
       `(,@args (done . ,(vconcat (neoment-crypto--encryption-done entry))))
       (neoment-crypto--callback
        state "encrypting a message"
        (lambda (result) (neoment-crypto--encrypted state entry result))
        t)))))

(defun neoment-crypto--encrypted (state entry result)
  "Handle the RESULT of giving ENTRY, an event to encrypt, to the helper of STATE."
  (let* ((code (neoment-crypto--result-code result))
         (answer (plist-get result :ok))
         (requests (neoment-json-get answer 'requests))
         (content (neoment-json-get answer 'content))
         (end (lambda (result)
                (neoment-crypto--finish-encryption state entry result)
                (neoment-crypto--flush state))))
    (cond
     ((member code neoment-crypto-fatal-codes)
      (neoment-crypto--kill state))
     ((equal code "unsupported_algorithm")
      (funcall end (list :error "the encryption algorithm of the room is not supported")))
     ((and (consp requests)
           (< (neoment-crypto--encryption-answers entry) neoment-crypto--max-answers))
      (cl-incf (neoment-crypto--encryption-answers entry))
      (neoment-crypto--send-keys state entry requests))
     ((and (stringp content) (null requests))
      (funcall end (list :ok content)))
     (t
      (funcall end (list :error "the encryption helper could not encrypt the message"))))))

(defun neoment-crypto--send-keys (state entry requests)
  "Send REQUESTS of STATE, one after another, that ENTRY needs.
Then ENTRY is given to the helper again, unless a sync response waits."
  (when (neoment-crypto--encryption-args-now state entry)
    (if requests
        (neoment-crypto--send-request
         state (car requests)
         (lambda (done &optional reason)
           (if done
               (progn
                 (cl-pushnew (alist-get 'type (car requests))
                             (neoment-crypto--encryption-done entry) :test #'equal)
                 (neoment-crypto--send-keys state entry (cdr requests)))
             (neoment-crypto--fail-encryptions state (list entry) reason)
             (neoment-crypto--flush state))))
      (setf (neoment-crypto--state-encrypting state) nil
            (neoment-crypto--state-round state) nil)
      (neoment-crypto--flush state))))

(provide 'neoment-crypto)
;;; neoment-crypto.el ends here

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
;; while a session syncs.  Its source is in the crypto/ directory.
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

;;; Code:

(require 'auth-source)
(require 'cl-lib)
(require 'neoment-config)
(require 'neoment-client)
(require 'neoment-http)
(require 'neoment-notify)
(require 'neoment-storage)

(defvar auth-source-ignore-non-existing-file) ; Emacs 31

(defconst neoment-crypto-protocol-version 1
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
  (restarts 0))

(defvar neoment-crypto--state nil
  "The current `neoment-crypto--state', or nil when no helper is used.")

(defvar neoment-crypto--locked-store nil
  "Directory of the key store that another Emacs was last seen using.")

(defun neoment-crypto--current-p (state)
  "Return non-nil when STATE is the current helper."
  (eq state neoment-crypto--state))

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
CALLBACK and TIMEOUT are as in `neoment-crypto-request'."
  (let ((id (cl-incf (neoment-crypto--state-last-id state))))
    ;; Sending can run the filter, so the request is registered first.
    (puthash id
             (cons callback
                   (run-at-time (or timeout 30) nil #'neoment-crypto--finish state id
                                (neoment-crypto--failure
                                 "timeout" "The encryption helper did not answer")))
             (neoment-crypto--state-pending state))
    ;; When the process is gone, its sentinel ends the request.
    (ignore-errors
      (process-send-string
       (neoment-crypto--state-process state)
       (concat (neoment-http--unibyte
                (neoment-json-encode `((id . ,id) (command . ,command) (args . ,args))))
               "\n")))))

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
        (let ((program (expand-file-name (executable-find neoment-crypto-program)))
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
      (neoment-crypto--call state "hello" nil #'neoment-crypto--check-version))))

(defun neoment-crypto--release (state &optional keep-output)
  "Cancel the timers of STATE and end its process, waiting for its exit.
With KEEP-OUTPUT the buffer with its error output stays."
  (when-let* ((timer (neoment-crypto--state-timer state)))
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
A scheduled restart is cancelled.  The keys are kept."
  (when-let* ((state neoment-crypto--state))
    (setq neoment-crypto--state nil)
    (neoment-crypto--release state)))

(add-hook 'neoment-http-shutdown-hook #'neoment-crypto-stop)
(add-hook 'neoment-client-reset-hook #'neoment-crypto-stop)

(defun neoment-crypto--fail (state reason)
  "Stop the helper of STATE and say that encryption is off for REASON.
It is tried again when sync starts."
  (when (neoment-crypto--current-p state)
    (neoment-crypto-stop)
    (neoment-notify--error (concat "Encryption is off: " reason))))

(defun neoment-crypto--exited (state)
  "Start the helper of STATE again, after a delay, since it crashed."
  (when (neoment-crypto--current-p state)
    (let ((ready-since (neoment-crypto--state-ready-since state))
          (restarts (neoment-crypto--state-restarts state))
          (status (process-exit-status (neoment-crypto--state-process state)))
          (requests (hash-table-values (neoment-crypto--state-pending state))))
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
          (neoment-notify--message "The encryption helper crashed, starting it again" 'warn))))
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
installed."
  (when (and (neoment-logged-in-p)
             (null neoment-crypto--state)
             neoment-crypto-program
             (executable-find neoment-crypto-program))
    (let ((user-id (neoment-user-id)))
      ;; It would break the format of ~/.authinfo.
      (if (string-match-p "[\0- \x7f]" user-id)
          (neoment-notify--error "Encryption is off: the user ID has invalid characters")
        (neoment-crypto--launch user-id (neoment-client-device-id neoment--client) 0)))))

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
       (format "The encryption helper speaks protocol %s, but Neoment needs %s"
               version neoment-crypto-protocol-version)))))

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
         (setf (neoment-crypto--state-ready-since state) (float-time)))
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

(provide 'neoment-crypto)
;;; neoment-crypto.el ends here

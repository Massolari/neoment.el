;;; test-helper.el --- Helpers for the Neoment tests  -*- lexical-binding: t; -*-

;;; Commentary:

;; Shared fixtures: a temporary `user-emacs-directory', a fresh client,
;; captured messages and a fake HTTP layer.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'auth-source)
(require 'neoment-config)

(setq load-prefer-newer t)

;; Typing in a compose buffer must not add requests to the tests that
;; check what is sent; the typing tests turn this on.
(setq neoment-send-typing-notifications nil)

;; The user's encryption helper and passphrases must never be used.
(setq neoment-crypto-program "neoment-crypto-not-installed")
(setq auth-sources nil)

(defvar neoment-test--messages nil
  "Messages captured by `neoment-test-with-messages'.")

(defmacro neoment-test-with-temp-dir (&rest body)
  "Run BODY with `user-emacs-directory' bound to a new temporary directory."
  (declare (indent 0))
  `(let* ((user-emacs-directory (file-name-as-directory
                                 (make-temp-file "neoment-test" t))))
     (unwind-protect (progn ,@body)
       (delete-directory user-emacs-directory t))))

(defvar neoment-test--message-levels nil
  "Messages captured by `neoment-test-with-messages', as (MSG . LEVEL).")

(defmacro neoment-test-with-messages (&rest body)
  "Run BODY capturing Neoment messages in `neoment-test--messages'.
The messages are in the order they were shown.  Each message and its
level are also recorded in `neoment-test--message-levels'."
  (declare (indent 0))
  `(let ((neoment-test--messages nil)
         (neoment-test--message-levels nil)
         (neoment-notifier (lambda (msg level)
                             (setq neoment-test--messages
                                   (append neoment-test--messages (list msg))
                                   neoment-test--message-levels
                                   (append neoment-test--message-levels
                                           (list (cons msg level)))))))
     ,@body))

(defun neoment-test-message-p (text)
  "Return non-nil when \"[Neoment] TEXT\" was shown."
  (member (concat "[Neoment] " text) neoment-test--messages))

(defun neoment-test-message-level (msg)
  "Return the level the full message MSG was last shown at, or nil."
  (cdr (assoc msg (reverse neoment-test--message-levels))))

(defvar neoment-test--requests nil
  "Requests captured by `neoment-test-with-http', newest last.")

(defmacro neoment-test-with-http (handler &rest body)
  "Run BODY with `neoment-http-request' replaced by HANDLER.
HANDLER is called with the request plist and returns the result
passed to the callback, or the symbol `pending' to keep the request
unanswered.  Requests are recorded in `neoment-test--requests'."
  (declare (indent 1))
  `(let ((neoment-test--requests nil)
         (handler ,handler))
     (cl-letf (((symbol-function 'neoment-http-request)
                (lambda (&rest args)
                  (setq neoment-test--requests
                        (append neoment-test--requests (list args)))
                  (let ((result (funcall handler args)))
                    (unless (eq result 'pending)
                      (funcall (plist-get args :callback) result)))
                  nil)))
       ,@body)))

(defun neoment-test-request-urls ()
  "Return the URLs of the captured requests."
  (mapcar (lambda (r) (plist-get r :url)) neoment-test--requests))

(defun neoment-test-new-client (&optional user-id)
  "Install a fresh logged-in client for USER-ID (default @me:s).
It counts as synced just now.
The local echoes and encryption fetches of earlier tests are forgotten."
  (require 'neoment-client)
  (require 'neoment-echo)
  (neoment-echo-drop-all)
  (when (fboundp 'neoment-api--forget-encryption-fetches)
    (neoment-api--forget-encryption-fetches))
  (setq neoment--client
        (neoment-client--create :homeserver "https://hs.example"
                                :user-id (or user-id "@me:s")
                                :access-token "TOKEN"
                                :synced-at (float-time))))

(defun neoment-test-set-member-name (room-id user-id name &optional timestamp)
  "Set NAME as the display name of USER-ID in the joined room ROOM-ID.
The room is created when missing.  TIMESTAMP defaults to 1."
  (neoment-room-set-member-name (neoment-get-room room-id) user-id name
                                (or timestamp 1)))

(defun neoment-test-event (type &rest props)
  "Build an event alist of TYPE from the plist PROPS.
PROPS keys are :id, :sender, :ts, :content, :state-key, :unsigned."
  (let ((event `((type . ,type)
                 (event_id . ,(or (plist-get props :id) (format "$%s" (random 100000000))))
                 (sender . ,(or (plist-get props :sender) "@alice:s"))
                 (origin_server_ts . ,(or (plist-get props :ts) 1000))
                 (content . ,(plist-get props :content)))))
    (when (plist-member props :state-key)
      (setq event (append event `((state_key . ,(plist-get props :state-key))))))
    (when (plist-get props :unsigned)
      (setq event (append event `((unsigned . ,(plist-get props :unsigned))))))
    event))

(defconst neoment-test-encryption
  '(:key "Voq2nkPme_x8no5-Tjq_laDAdxE6iDbxnlQXxwFPgE4"
    :iv "i0DovxYdJEcAAAAAAAAAAA"
    :sha256 "ANdt819a8bZl4jKy3Z+jcqtiNICa2y0AW4BBJ/iQRAU")
  "Encryption of the example file of matrix-sdk-crypto.")

(defun neoment-test-file (mxc)
  "Return the `file' object of MXC with `neoment-test-encryption'."
  `((url . ,mxc) (v . "v2")
    (key . ((kty . "oct") (alg . "A256CTR") (ext . t) (key_ops . ("encrypt" "decrypt"))
            (k . ,(plist-get neoment-test-encryption :key))))
    (iv . ,(plist-get neoment-test-encryption :iv))
    (hashes . ((sha256 . ,(plist-get neoment-test-encryption :sha256))))))

(declare-function neoment-compose-send "neoment-compose")

(defun neoment-test-send (body &rest args)
  "Send BODY to !r:s with the `neoment-compose-send' ARGS; return its echo.
The room counts as unencrypted when its encryption is unknown."
  (require 'neoment-compose)
  (neoment-room-set-encryption (neoment-get-room "!r:s") 'unencrypted)
  (apply #'neoment-compose-send "!r:s" body args)
  (car (last neoment-echo--list)))

(defun neoment-test-echo-event (echo id &rest props)
  "Return the event ID of the message of ECHO, as the server sends it.
PROPS are as in `neoment-test-event'; :no-txn leaves out the
transaction id."
  (apply #'neoment-test-event "m.room.message" :id id :sender "@me:s"
         :content (neoment-json-decode
                   (neoment-json-encode (neoment-echo-content echo)))
         :unsigned (unless (plist-get props :no-txn)
                     `((transaction_id . ,(neoment-echo-txn-id echo))))
         props))

(defun neoment-test-requests-to (path)
  "Return the captured requests whose URL contains PATH, oldest first."
  (seq-filter (lambda (request) (string-search path (plist-get request :url)))
              neoment-test--requests))

(defun neoment-test-answer-send (index result)
  "Answer the captured send request number INDEX, from 0, with RESULT."
  (funcall (plist-get (nth index (neoment-test-requests-to "/send/")) :callback)
           result))

(defun neoment-test-pending-reaction (room id ts)
  "Handle a reaction ID at TS in ROOM whose target is missing, so it is pending."
  (neoment-events-handle
   room (neoment-test-event "m.reaction" :id id :ts ts :sender "@bob:s"
                            :content '((m.relates_to . ((rel_type . "m.annotation")
                                                        (event_id . "$missing")
                                                        (key . "+"))))))
  (should (gethash "$missing" (neoment-room-pending-events room)))
  (should-not (gethash id (neoment-room-events room))))

(defun neoment-test-margin (line)
  "Return the left-margin string of LINE, or nil when it has none.
LINE is a rendered room line; its margin comes from a display property
on its first character."
  (let ((spec (and (> (length line) 0) (get-text-property 0 'display line))))
    (and (consp spec) (equal (car spec) '(margin left-margin))
         (cadr spec))))

(defun neoment-test-display (line)
  "Return LINE as a window shows it: its margin string, then its text.
The margin anchor character is left out.  The result has no properties."
  (let ((margin (neoment-test-margin line)))
    (substring-no-properties
     (if margin (concat margin (substring line 1)) line))))

(defun neoment-test-display-current-line ()
  "Return the current buffer line as a window shows it."
  (neoment-test-display (buffer-substring (line-beginning-position) (line-end-position))))

(defconst neoment-test-image-bytes
  '((png . "\x89PNG\r\n\x1a\n\0\0\0\rIHDR")
    (jpeg . "\xff\xd8\xff\xe0\0\x10JFIF\0\x01")
    (gif . "GIF89a\x01\0\x01\0\x80\0\0")
    (webp . "RIFF\x1a\0\0\0WEBPVP8 ")
    (unknown . "\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c"))
  "Leading bytes of image files of each type, for type detection tests.")

(defun neoment-test-write-image (file type)
  "Write the fixture bytes of image TYPE to FILE and return FILE."
  (let ((coding-system-for-write 'binary))
    (write-region (alist-get type neoment-test-image-bytes) nil file nil 'silent))
  file)

(provide 'test-helper)
;;; test-helper.el ends here

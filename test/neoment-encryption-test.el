;;; neoment-encryption-test.el --- Tests for encrypted rooms  -*- lexical-binding: t; -*-

;;; Commentary:

;; Issue #352: nothing is sent in plaintext to a room that is, or may
;; be, encrypted, and encrypted messages are shown as placeholders.

;;; Code:

(require 'test-helper)
(require 'neoment)
(require 'neoment-compose)
(require 'neoment-media)

(defconst neoment-encryption-test-refusal
  "This room is encrypted, but the file of this message is not")

(defconst neoment-encryption-test-unknown
  "Could not check whether the room is encrypted")

(defconst neoment-encryption-test-no-helper
  "This room is encrypted; sending needs the encryption helper"
  "The refusal of what would be encrypted, since no helper is installed here.")

(defconst neoment-encryption-test-text
  "Unable to decrypt: encryption support is not installed")

(defconst neoment-encryption-test-404
  '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Event not found"))
  "Answer of the server for a room without encryption.")

(defconst neoment-encryption-test-200
  '(:ok ((algorithm . "m.megolm.v1.aes-sha2")))
  "Answer of the server for an encrypted room.")

(defconst neoment-encryption-test-failures
  '((:error (:status 500 :errcode "M_UNKNOWN" :error "boom"))
    (:error (:status 403 :errcode "M_FORBIDDEN" :error "no"))
    (:error (:status 404 :error "nginx"))
    (:error (:status nil :error "Network error")))
  "Answers that leave the encryption of a room unknown.")

(defmacro neoment-encryption-test (encryption &rest body)
  "Run BODY in the room buffer of the tracked room `room' (!r:s, \"dev\").
Its encryption is ENCRYPTION.  Every request stays unanswered, see
`neoment-encryption-test-answer'."
  (declare (indent 1))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-room-time-zone "UTC0")
             (neoment-icons neoment-plain-icons)
             (neoment--bubble-edges neoment-faces-bubble-edges-nerd)
             (neoment-gap--in-flight nil)
             (neoment-sync-after-functions nil)
             (neoment-client-room-changed-functions nil)
             (neoment-desktop-notifications-enabled nil))
         (neoment-test-new-client)
         (neoment-events-reset-caches)
         (let ((room (neoment-get-room "!r:s")))
           (setf (neoment-room-name room) "dev"
                 (neoment-room-encryption room) ,encryption)
           (neoment-room-set-tracked room t)
           (dolist (u '(("@alice:s" . "Alice") ("@bob:s" . "Bob") ("@me:s" . "Me")))
             (puthash (car u) t (neoment-room-members room))
             (neoment-test-set-member-name "!r:s" (car u) (cdr u)))
           (neoment-test-with-http (lambda (_) 'pending)
             (save-window-excursion
               (let ((buffer (generate-new-buffer "neoment-encryption-test")))
                 (unwind-protect
                     (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore)
                               ((symbol-function 'neoment--defer) #'ignore))
                       (neoment-room--setup-buffer buffer "!r:s")
                       (switch-to-buffer buffer)
                       ,@body)
                   (dolist (b (buffer-list))
                     (when (memq (buffer-local-value 'major-mode b)
                                 '(neoment-room-mode neoment-compose-mode
                                   neoment-preview-mode neoment-room-info-mode))
                       (kill-buffer b))))))))))))

(defun neoment-encryption-test-fetches ()
  "Return the encryption requests sent."
  (neoment-test-requests-to "/state/m.room.encryption/"))

(defun neoment-encryption-test-answer (result &optional index)
  "Answer the encryption request INDEX, by default the last, with RESULT."
  (let ((fetches (neoment-encryption-test-fetches)))
    (funcall (plist-get (if index (nth index fetches) (car (last fetches))) :callback)
             result)))

(defun neoment-encryption-test-sends ()
  "Return the bodies, or types, of the room events sent, in order."
  (mapcar (lambda (request)
            (or (alist-get 'body (plist-get request :json))
                (plist-get request :url)))
          (neoment-test-requests-to "/send/")))

(defun neoment-encryption-test-event (id &rest props)
  "Return the encrypted event ID.
PROPS are as in `neoment-test-event', and :relates for `m.relates_to'."
  (apply #'neoment-test-event "m.room.encrypted" :id id
         :content `((algorithm . "m.megolm.v1.aes-sha2")
                    (ciphertext . "AwgAEnAC") (session_id . "S")
                    ,@(and (plist-get props :relates)
                           `((m.relates_to . ,(plist-get props :relates))))
                    ,@(plist-get props :extra))
         props))

(defun neoment-encryption-test-text-event (id body &rest props)
  "Return the message event ID with BODY, PROPS and :relates and :extra."
  (apply #'neoment-test-event "m.room.message" :id id
         :content `((msgtype . "m.text") (body . ,body)
                    ,@(and (plist-get props :relates)
                           `((m.relates_to . ,(plist-get props :relates))))
                    ,@(plist-get props :extra))
         props))

(defun neoment-encryption-test-edit (id target body &rest props)
  "Return the plaintext edit ID of TARGET with BODY and PROPS."
  (apply #'neoment-encryption-test-text-event id (concat "* " body)
         :relates `((rel_type . "m.replace") (event_id . ,target))
         :extra `((m.new_content . ((msgtype . "m.text") (body . ,body))))
         props))

(defun neoment-encryption-test-goto (id)
  "Render the current buffer and move to the message ID."
  (neoment-room-render-buffer)
  (goto-char (point-min))
  (let ((match (text-property-search-forward 'neoment-message id #'equal)))
    (should match)
    (goto-char (prop-match-beginning match))))

(defun neoment-encryption-test-press (key)
  "Run the command of KEY in the room buffer.
Every prompt fails the test."
  (cl-letf (((symbol-function 'completing-read)
             (lambda (&rest _) (ert-fail "Asked with completing-read")))
            ((symbol-function 'completing-read-multiple)
             (lambda (&rest _) (ert-fail "Asked with completing-read-multiple")))
            ((symbol-function 'read-file-name)
             (lambda (&rest _) (ert-fail "Asked for a file")))
            ((symbol-function 'read-string)
             (lambda (&rest _) (ert-fail "Asked for a string")))
            ((symbol-function 'y-or-n-p) (lambda (&rest _) (ert-fail "Asked y-or-n-p")))
            ((symbol-function 'neoment-media-clipboard-png)
             (lambda (&rest _) (ert-fail "Read the clipboard")))
            (neoment-room-picker-function (lambda (&rest _) (ert-fail "Asked for a room"))))
    (call-interactively
     (let ((map (get-text-property (point) 'keymap)))
       (or (and map (keymap-lookup map key))
           (keymap-lookup neoment-room-mode-map key))))))

(defun neoment-encryption-test-compose-buffers ()
  "Return the live compose buffers."
  (seq-filter (lambda (b) (eq (buffer-local-value 'major-mode b) 'neoment-compose-mode))
              (buffer-list)))

(defun neoment-encryption-test-should-refuse (&optional refusal)
  "Check that only the refusal was shown, and nothing was sent or opened.
REFUSAL is its text, by default `neoment-encryption-test-refusal'."
  (should (equal neoment-test--messages
                 (list (concat "[Neoment] " (or refusal neoment-encryption-test-refusal)))))
  (should-not neoment-test--requests)
  (should-not neoment-echo--list)
  (should-not (neoment-encryption-test-compose-buffers)))

;;;; 1. The check

(ert-deftest neoment-encryption-send-encrypted ()
  (neoment-encryption-test 'encrypted
    (dolist (type '("m.room.message" "m.sticker" "m.reaction" "m.poll.response"
                    "m.poll.end" "org.example.later"))
      (let (result)
        (neoment-api-send-event "!r:s" type nil (lambda (r) (setq result r)))
        (should (equal result (list :error neoment-encryption-test-refusal)))))
    (should-not neoment-test--requests)))

(ert-deftest neoment-encryption-send-unencrypted ()
  (neoment-encryption-test 'unencrypted
    (let (result)
      (neoment-api-send-event "!r:s" "m.room.message" '((body . "hi"))
                              (lambda (r) (setq result r)))
      (should (= (length neoment-test--requests) 1))
      (should (equal (neoment-encryption-test-sends) '("hi")))
      (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
      (should (equal result '(:ok "$1"))))))

(ert-deftest neoment-encryption-send-unknown-room ()
  (neoment-encryption-test 'unencrypted
    (let (result)
      (neoment-api-send-event "!other:s" "m.room.message" nil (lambda (r) (setq result r)))
      (should (equal result '(:error "You are not in this room")))
      (should-not neoment-test--requests))))

(ert-deftest neoment-encryption-send-unknown-not-encrypted ()
  (neoment-encryption-test nil
    (neoment-api-send-event "!r:s" "m.room.message" '((body . "one")) #'ignore)
    (neoment-api-send-event "!r:s" "m.room.message" '((body . "two")) #'ignore)
    (should (= (length neoment-test--requests) 1))
    (should (equal (plist-get (car neoment-test--requests) :timeout) 60))
    (neoment-encryption-test-answer neoment-encryption-test-404)
    (should (equal (neoment-encryption-test-sends) '("one" "two")))
    ;; Known now.
    (neoment-api-send-event "!r:s" "m.room.message" '((body . "three")) #'ignore)
    (should (equal (neoment-encryption-test-sends) '("one" "two" "three")))
    (should (= (length (neoment-encryption-test-fetches)) 1))
    ;; The same answer again sends nothing.
    (neoment-encryption-test-answer neoment-encryption-test-404)
    (should (= (length (neoment-encryption-test-sends)) 3))))

(ert-deftest neoment-encryption-send-unknown-refused ()
  (dolist (case (cons (cons neoment-encryption-test-200 neoment-encryption-test-refusal)
                      (mapcar (lambda (answer) (cons answer neoment-encryption-test-unknown))
                              neoment-encryption-test-failures)))
    (neoment-encryption-test nil
      (let (result)
        (neoment-api-send-event "!r:s" "m.room.message" nil (lambda (r) (setq result r)))
        (should-not result)
        (neoment-encryption-test-answer (car case))
        (should (equal result (list :error (cdr case))))
        (should-not (neoment-encryption-test-sends))
        (should (eq (neoment-room-encryption room)
                    (and (eq (car case) neoment-encryption-test-200) 'encrypted)))))))

(ert-deftest neoment-encryption-send-fetches-again-after-failure ()
  (neoment-encryption-test nil
    (dotimes (_ 2)
      (neoment-api-send-event "!r:s" "m.room.message" '((body . "hi")) #'ignore)
      (neoment-encryption-test-answer (car neoment-encryption-test-failures)))
    (should (= (length (neoment-encryption-test-fetches)) 2))
    (neoment-api-send-event "!r:s" "m.room.message" '((body . "hi")) #'ignore)
    (neoment-encryption-test-answer neoment-encryption-test-404)
    (should (equal (neoment-encryption-test-sends) '("hi")))))

(ert-deftest neoment-encryption-becomes-encrypted-while-fetching ()
  (neoment-encryption-test nil
    (let (result)
      (neoment-api-send-event "!r:s" "m.room.message" nil (lambda (r) (setq result r)))
      (neoment-events-handle room (neoment-test-event "m.room.encryption" :state-key ""))
      (neoment-encryption-test-answer neoment-encryption-test-404)
      (should (equal result (list :error neoment-encryption-test-refusal)))
      (should-not (neoment-encryption-test-sends)))))

(ert-deftest neoment-encryption-room-left-while-fetching ()
  (dolist (rejoin '(nil t))
    (neoment-encryption-test nil
      (let (result later)
        (neoment-api-send-event "!r:s" "m.room.message" nil (lambda (r) (setq result r)))
        (neoment-remove-room "!r:s")
        (when rejoin
          (neoment-get-room "!r:s")
          (neoment-api-send-event "!r:s" "m.room.message" '((body . "later"))
                                  (lambda (r) (setq later r))))
        (neoment-encryption-test-answer neoment-encryption-test-404)
        (should (equal result '(:error "You are not in this room")))
        (should-not later)
        (should (equal (neoment-encryption-test-sends) (and rejoin '("later"))))))))

(ert-deftest neoment-encryption-waiting-send-dropped ()
  (dolist (end (list (lambda () (neoment-client-reset "https://hs.example"))
                     #'neoment-http-shutdown))
    (neoment-encryption-test nil
      (let (called)
        (neoment-api-send-event "!r:s" "m.room.message" nil (lambda (_) (setq called t)))
        (funcall end)
        (neoment-encryption-test-answer neoment-encryption-test-404)
        (should-not called)
        (should-not (neoment-encryption-test-sends))))))

(ert-deftest neoment-encryption-request-cannot-start ()
  ;; The fetch cannot start: nobody waits for it, and the next send tries again.
  (neoment-encryption-test nil
    (let (result)
      (cl-letf (((symbol-function 'neoment-http-request)
                 (lambda (&rest _) (error "No curl"))))
        (neoment-api-send-event "!r:s" "m.room.message" nil (lambda (r) (setq result r))))
      (should (equal result (list :error neoment-encryption-test-unknown)))
      (should (zerop (hash-table-count neoment-api--encryption-requests)))))
  ;; Nor does the send after the wait.
  (neoment-encryption-test nil
    (let ((echo (car (last (progn (neoment-compose-send "!r:s" "hello")
                                  neoment-echo--list)))))
      (cl-letf (((symbol-function 'neoment-http-request)
                 (lambda (&rest _) (error "No curl"))))
        (neoment-encryption-test-answer neoment-encryption-test-404))
      (should (eq (neoment-echo-state echo) 'failed))
      (should (equal (neoment-echo-error echo) "No curl")))))

;; `C-g' while the fetch starts counts as a failed fetch.
(ert-deftest neoment-encryption-request-quit ()
  (neoment-encryption-test nil
    (cl-letf (((symbol-function 'neoment-http-request)
               (lambda (&rest _)
                 ;; Another send joins the fetch before the quit.
                 (neoment-compose-send "!r:s" "second")
                 (signal 'quit nil))))
      (neoment-compose-send "!r:s" "first"))
    (should (zerop (hash-table-count neoment-api--encryption-requests)))
    (should (equal (mapcar #'neoment-echo-state neoment-echo--list) '(failed failed)))
    (should (equal (mapcar #'neoment-echo-error neoment-echo--list)
                   (list neoment-encryption-test-unknown neoment-encryption-test-unknown)))
    ;; Both can be sent again, with one new fetch.
    (mapc #'neoment-compose-send-echo neoment-echo--list)
    (should (= (length (neoment-encryption-test-fetches)) 1))
    (neoment-encryption-test-answer neoment-encryption-test-404)
    (should (equal (sort (neoment-encryption-test-sends) #'string<) '("first" "second")))))

;; Without a recent sync response the room may be encrypted by now.

(defun neoment-encryption-test-synced (ago)
  "Make the last sync response arrive AGO seconds ago, or never when nil."
  (setf (neoment-client-synced-at neoment--client) (and ago (- (float-time) ago))))

(ert-deftest neoment-encryption-old-sync ()
  ;; Never, long ago, or in the future of a clock that was set back.
  (dolist (ago '(nil 70 7200 -3600))
    (neoment-encryption-test 'unencrypted
      (neoment-encryption-test-synced ago)
      (neoment-api-send-event "!r:s" "m.room.message" '((body . "one")) #'ignore)
      (neoment-api-send-event "!r:s" "m.room.message" '((body . "two")) #'ignore)
      (should (= (length neoment-test--requests) 1))
      (neoment-encryption-test-answer neoment-encryption-test-404)
      (should (equal (neoment-encryption-test-sends) '("one" "two")))
      (should (= (length (neoment-encryption-test-fetches)) 1))
      ;; A sync response ends the checks.
      (neoment-sync-process '((next_batch . "s")))
      (neoment-api-send-event "!r:s" "m.room.message" '((body . "three")) #'ignore)
      (should (= (length (neoment-encryption-test-fetches)) 1))
      (should (= (length (neoment-encryption-test-sends)) 3)))))

(ert-deftest neoment-encryption-recent-sync ()
  (dolist (ago '(0 50))
    (neoment-encryption-test 'unencrypted
      (neoment-encryption-test-synced ago)
      (neoment-api-send-event "!r:s" "m.room.message" '((body . "one")) #'ignore)
      (should-not (neoment-encryption-test-fetches))
      (should (equal (neoment-encryption-test-sends) '("one"))))))

(ert-deftest neoment-encryption-old-sync-refused ()
  (dolist (case (cons (cons neoment-encryption-test-200 neoment-encryption-test-refusal)
                      (mapcar (lambda (answer) (cons answer neoment-encryption-test-unknown))
                              neoment-encryption-test-failures)))
    (neoment-encryption-test 'unencrypted
      (neoment-encryption-test-synced 7200)
      (let (result)
        (neoment-api-send-event "!r:s" "m.room.message" '((body . "x"))
                                (lambda (r) (setq result r)))
        (neoment-encryption-test-answer (car case))
        (should (equal result (list :error (cdr case))))
        (should-not (neoment-encryption-test-sends))))))

(ert-deftest neoment-encryption-old-sync-keeps-encrypted ()
  (neoment-encryption-test 'encrypted
    (neoment-encryption-test-synced nil)
    (let (result)
      (neoment-api-send-event "!r:s" "m.room.message" nil (lambda (r) (setq result r)))
      (should (equal result (list :error neoment-encryption-test-refusal)))
      (should (neoment-room-encrypted-p room))
      (should-not neoment-test--requests))))

(ert-deftest neoment-encryption-restored-cache ()
  (neoment-encryption-test 'unencrypted
    (let ((json (neoment-json-decode
                 (neoment-json-encode (neoment-storage-cache-json)))))
      (neoment-test-new-client)
      (neoment-encryption-test-synced nil)
      (neoment-storage-load-cache-json json)
      (should (eq (neoment-room-encryption (neoment-has-room "!r:s")) 'unencrypted))
      (neoment-api-send-event "!r:s" "m.room.message" '((body . "x")) #'ignore)
      (should-not (neoment-encryption-test-sends))
      (neoment-encryption-test-answer neoment-encryption-test-200)
      (should-not (neoment-encryption-test-sends)))))

;; A request that waits for a token, or is sent again after a 401, is
;; checked again.

(defconst neoment-encryption-test-token
  '(:ok ((access_token . "NEW") (refresh_token . "R2") (expires_in_ms . 3600000)))
  "Answer of the server to a token refresh.")

(defun neoment-encryption-test-changes ()
  "Return the ways !r:s stops accepting plaintext, as (FUNCTION . REFUSAL)."
  (list (cons (lambda ()
                (neoment-events-handle (neoment-get-room "!r:s")
                                       (neoment-test-event "m.room.encryption"
                                                           :state-key "")))
              neoment-encryption-test-refusal)
        (cons (lambda () (neoment-remove-room "!r:s")) "You are not in this room")
        (cons (lambda ()
                (neoment-remove-room "!r:s")
                (neoment-room-set-encryption (neoment-get-room "!r:s") 'unencrypted))
              "You are not in this room")))

(defmacro neoment-encryption-test-token-wait (how path start &rest body)
  "Run START, whose request to PATH waits for a token, then BODY.
HOW is `stale' when the token is refreshed before the request, or `401'
when the request was refused for its token.  In BODY, (go) answers the
refresh."
  (declare (indent 3))
  `(let ((neoment-http-ensure-token-function #'neoment-token-ensure-fresh)
         (neoment-http-unknown-token-function #'neoment-token-handle-unknown-token)
         (neoment-token--waiters nil)
         (neoment-save-session nil))
     (setf (neoment-client-refresh-token neoment--client) "R")
     (when (eq ,how 'stale)
       (setf (neoment-client-expires-at neoment--client) (truncate (float-time))))
     ,start
     (when (eq ,how '401)
       (funcall (plist-get (car (neoment-test-requests-to ,path)) :callback)
                '(:error (:status 401 :errcode "M_UNKNOWN_TOKEN" :soft-logout t))))
     (cl-flet ((go ()
                 (setq neoment-test--requests
                       (neoment-test-requests-to "/v3/refresh"))
                 (should (= (length neoment-test--requests) 1))
                 (funcall (plist-get (car neoment-test--requests) :callback)
                          neoment-encryption-test-token)
                 (should-not neoment-token--waiters)))
       ,@body)))

(ert-deftest neoment-encryption-send-checked-after-token-wait ()
  (dolist (how '(stale 401))
    (pcase-dolist (`(,change . ,refusal) (neoment-encryption-test-changes))
      (neoment-encryption-test 'unencrypted
        (let (results)
          (neoment-encryption-test-token-wait how "/send/"
              (neoment-api-send-event "!r:s" "m.room.message" '((body . "hi"))
                                      (lambda (r) (push r results)))
            (funcall change)
            (go)
            (should-not (neoment-encryption-test-sends))
            (should (equal results (list (list :error refusal))))))))
    ;; Still unencrypted: sent.
    (neoment-encryption-test 'unencrypted
      (neoment-encryption-test-token-wait how "/send/"
          (neoment-api-send-event "!r:s" "m.room.message" '((body . "hi")) #'ignore)
        (go)
        (should (equal (neoment-encryption-test-sends) '("hi")))))))

;; The computer slept while a request waited for a token.

(defun neoment-encryption-test-checked (ago)
  "Make the last answer that !r:s is unencrypted AGO seconds old."
  (setf (neoment-room-encryption-checked-at (neoment-has-room "!r:s"))
        (and ago (- (float-time) ago))))

(ert-deftest neoment-encryption-send-old-sync-after-token-wait ()
  (dolist (how '(stale 401))
    (pcase-dolist (`(,synced ,checked ,sent)
                   '((7200 nil nil) (7200 7200 nil) (nil 70 nil) (7200 -3600 nil)
                     (7200 30 t) (30 7200 t)))
      (neoment-encryption-test 'unencrypted
        (let (results)
          (neoment-encryption-test-token-wait how "/send/"
              (neoment-api-send-event "!r:s" "m.room.message" '((body . "hi"))
                                      (lambda (r) (push r results)))
            (neoment-encryption-test-synced synced)
            (neoment-encryption-test-checked checked)
            (go)
            (should (equal (neoment-encryption-test-sends) (and sent '("hi"))))
            (should (equal results
                           (and (not sent)
                                (list (list :error neoment-encryption-test-unknown)))))))))))

(ert-deftest neoment-encryption-upload-old-sync-after-token-wait ()
  (dolist (how '(stale 401))
    (dolist (checked '(7200 30))
      (neoment-encryption-test 'unencrypted
        (let ((file (expand-file-name "a.txt" user-emacs-directory)))
          (write-region "hello" nil file nil 'silent)
          (neoment-encryption-test-token-wait how "/upload"
              (neoment-media--upload-and-compose file "!r:s" nil)
            (neoment-encryption-test-synced 7200)
            (neoment-encryption-test-checked checked)
            (go)
            (should (= (length (neoment-test-requests-to "/upload")) (if (= checked 30) 1 0)))
            (should (eq (= checked 7200)
                        (and (neoment-test-message-p neoment-encryption-test-unknown) t)))))))))

(ert-deftest neoment-encryption-send-after-check-without-sync ()
  ;; The check just made counts for the request that waits after it.
  (neoment-encryption-test 'unencrypted
    (neoment-encryption-test-synced nil)
    (neoment-api-send-event "!r:s" "m.room.message" '((body . "hi")) #'ignore)
    (neoment-encryption-test-token-wait '401 "/send/"
        (neoment-encryption-test-answer neoment-encryption-test-404)
      (should (equal (neoment-encryption-test-sends) '("hi")))
      (go)
      (should (equal (neoment-encryption-test-sends) '("hi"))))))

(ert-deftest neoment-encryption-echo-refused-after-token-wait ()
  (neoment-encryption-test 'unencrypted
    (neoment-encryption-test-token-wait 'stale "/send/"
        (neoment-compose-send "!r:s" "hello")
      (funcall (caar (neoment-encryption-test-changes)))
      (go)
      (let ((echo (car neoment-echo--list)))
        (should (eq (neoment-echo-state echo) 'failed))
        (should (equal (neoment-echo-error echo) neoment-encryption-test-no-helper))))))

;; Requests that are never encrypted.

(ert-deftest neoment-encryption-exempt-redaction ()
  (dolist (encryption '(encrypted nil))
    (neoment-encryption-test encryption
      (neoment-api-redact "!r:s" "$e" nil #'ignore)
      (should (= (length (neoment-test-requests-to "/redact/")) 1))
      (should (= (length neoment-test--requests) 1)))))

(ert-deftest neoment-encryption-exempt-state ()
  (neoment-encryption-test 'encrypted
    (neoment-api-send-state "!r:s" "m.room.topic" "" '((topic . "x")) #'ignore)
    (should (= (length (neoment-test-requests-to "/state/m.room.topic/")) 1))))

(ert-deftest neoment-encryption-exempt-receipt ()
  (neoment-encryption-test 'encrypted
    (neoment-api-send-receipt "!r:s" "m.read" "$e" "$root")
    (should (= (length (neoment-test-requests-to "/receipt/")) 1))))

(ert-deftest neoment-encryption-exempt-read-markers ()
  (neoment-encryption-test 'encrypted
    (neoment-api-set-read-markers "!r:s" '(:fully-read "$e"))
    (should (= (length (neoment-test-requests-to "/read_markers")) 1))))

(ert-deftest neoment-encryption-exempt-typing ()
  (neoment-encryption-test 'encrypted
    (neoment-api-set-typing "!r:s" t)
    (should (= (length (neoment-test-requests-to "/typing/")) 1))))

;;;; 2. Commands

(ert-deftest neoment-encryption-commands-refuse ()
  (dolist (key '("RET" "r" "e" "t" "S" "u" "U" "a" "A"))
    (ert-info ((concat "Key " key))
      (neoment-encryption-test 'encrypted
        (neoment-events-handle room (neoment-encryption-test-text-event
                                     "$m" "mine" :sender "@me:s"))
        (neoment-encryption-test-goto "$m")
        (neoment-encryption-test-press key)
        (neoment-encryption-test-should-refuse neoment-encryption-test-no-helper)))))

(ert-deftest neoment-encryption-permission-error-first ()
  (neoment-encryption-test 'encrypted
    (setf (neoment-room-power-levels room)
          (neoment-power-levels-from-content '((events_default . 50))))
    (neoment-encryption-test-press "RET")
    (should (equal neoment-test--messages
                   '("[Neoment] You do not have permission to post to this room")))))

(defun neoment-encryption-test-poll (room)
  "Add a poll of the user to ROOM."
  (neoment-events-handle
   room
   (neoment-test-event
    "m.poll.start" :id "$p" :sender "@me:s"
    :content '((m.poll . ((question . ((m.text . (((body . "Lunch?"))))))
                          (kind . "m.disclosed")
                          (answers . (((m.id . "a") (m.text . (((body . "Pizza")))))
                                      ((m.id . "b") (m.text . (((body . "Sushi")))))))))
               (m.text . (((body . "Lunch?"))))))))

(ert-deftest neoment-encryption-poll-commands-refuse ()
  (neoment-encryption-test 'encrypted
    (neoment-encryption-test-poll room)
    (let ((poll (neoment-room-get-message room "$p")))
      ;; On the poll and on an answer.
      (neoment-encryption-test-goto "$p")
      (neoment-encryption-test-press "Q")
      (neoment-encryption-test-should-refuse neoment-encryption-test-no-helper)
      (setq neoment-test--messages nil)
      (search-forward "Pizza")
      (neoment-encryption-test-press "RET")
      (neoment-encryption-test-should-refuse neoment-encryption-test-no-helper)
      (setq neoment-test--messages nil)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) (ert-fail "Asked"))))
        (neoment-room-poll-end))
      (neoment-encryption-test-should-refuse neoment-encryption-test-no-helper)
      (should-not (plist-get (neoment-message-poll poll) :responses))
      (should-not (plist-get (neoment-message-poll poll) :ends))
      (let ((transient--original-buffer (current-buffer)))
        (should-not (neoment-room--may-end-poll-p))))))

(ert-deftest neoment-encryption-vote-rolled-back ()
  (neoment-encryption-test nil
    (neoment-encryption-test-poll room)
    (neoment-encryption-test-goto "$p")
    (search-forward "Pizza")
    (neoment-encryption-test-press "RET")
    (let ((poll (neoment-room-get-message room "$p")))
      (should (plist-get (neoment-message-poll poll) :responses))
      (neoment-encryption-test-answer neoment-encryption-test-200)
      (should-not (plist-get (neoment-message-poll poll) :responses))
      (should-not (neoment-encryption-test-sends))
      (should (neoment-test-message-p
               (concat "Error sending vote: " neoment-encryption-test-no-helper))))))

(ert-deftest neoment-encryption-reactions ()
  (neoment-encryption-test 'encrypted
    (neoment-events-handle room (neoment-encryption-test-text-event "$m" "hello"))
    (neoment-events-handle
     room (neoment-test-event "m.reaction" :id "$bob" :sender "@bob:s"
                              :content '((m.relates_to . ((rel_type . "m.annotation")
                                                          (event_id . "$m") (key . "👍"))))))
    (neoment-events-handle
     room (neoment-test-event "m.reaction" :id "$own" :sender "@me:s"
                              :content '((m.relates_to . ((rel_type . "m.annotation")
                                                          (event_id . "$m") (key . "🎉"))))))
    (neoment-encryption-test-goto "$m")
    ;; Adding one from the bubble of another user.
    (search-forward "👍")
    (forward-char -1)
    (neoment-encryption-test-press "RET")
    (neoment-encryption-test-should-refuse neoment-encryption-test-no-helper)
    ;; With an own reaction, the prompt is shown, but a new key is refused.
    (setq neoment-test--messages nil)
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "new")))
      (neoment-room-react-text))
    (neoment-encryption-test-should-refuse neoment-encryption-test-no-helper)
    ;; Removing the own one from its bubble.
    (search-forward "🎉")
    (forward-char -1)
    (neoment-encryption-test-press "RET")
    (should (= (length (neoment-test-requests-to "/redact/%24own/")) 1))
    (should (= (length neoment-test--requests) 1))))

(ert-deftest neoment-encryption-thread-still-opens ()
  (neoment-encryption-test 'encrypted
    (neoment-events-handle room (neoment-encryption-test-event "$root"))
    (neoment-events-handle
     room (neoment-encryption-test-event
           "$reply" :ts 2000 :relates '((rel_type . "m.thread") (event_id . "$root"))))
    (neoment-encryption-test-goto "$root")
    (neoment-encryption-test-press "t")
    (should (equal neoment--thread-root-id "$root"))
    (should-not neoment-test--messages)))

(ert-deftest neoment-encryption-send-key-refuses ()
  (dolist (relation (list nil
                          (list :type 'replace
                                :message (neoment-message--create
                                          :id "$m" :sender "@me:s" :content ""))))
    (neoment-encryption-test 'unencrypted
      (let ((compose (neoment-compose-open "!r:s" :relation relation)))
        (insert "hello")
        (neoment-room-set-encryption room 'encrypted)
        (neoment-compose-send-and-close)
        (should (equal neoment-test--messages
                       (list (concat "[Neoment] " neoment-encryption-test-no-helper))))
        (should-not neoment-test--requests)
        (should-not neoment-echo--list)
        (with-current-buffer compose
          (should (equal (buffer-string) "hello"))
          (should-not buffer-read-only)
          (should-not neoment-compose--sending))))))

(defun neoment-encryption-test-compose (text &optional relation)
  "Send TEXT from a compose buffer with RELATION; return that buffer."
  (let ((compose (neoment-compose-open "!r:s" :relation relation)))
    (insert text)
    (neoment-compose-send-and-close)
    compose))

(ert-deftest neoment-encryption-unknown-new-message-sent ()
  (neoment-encryption-test nil
    (neoment-encryption-test-compose "hello")
    (let ((echo (car neoment-echo--list)))
      (should-not (neoment-encryption-test-compose-buffers))
      (should (= (length neoment-echo--list) 1))
      (should (string-search "hello (sending...)" (neoment-room-render "!r:s")))
      ;; `y' while the encryption is fetched.
      (neoment-encryption-test-goto (neoment-echo-txn-id echo))
      (neoment-encryption-test-press "y")
      (should (neoment-test-message-p "This message is already being sent"))
      (should (= (length neoment-test--requests) 1))
      (neoment-encryption-test-answer neoment-encryption-test-404)
      (should (equal (neoment-encryption-test-sends) '("hello")))
      (should (string-suffix-p (neoment-echo-txn-id echo)
                               (plist-get (car (neoment-test-requests-to "/send/")) :url))))))

(ert-deftest neoment-encryption-unknown-new-message-encrypted ()
  (neoment-encryption-test nil
    (neoment-encryption-test-compose "hello")
    (neoment-encryption-test-answer neoment-encryption-test-200)
    (should-not (neoment-encryption-test-sends))
    (should (string-search (concat "hello\nNot sent: " neoment-encryption-test-no-helper ".")
                           (neoment-room-render "!r:s")))
    (let ((echo (car neoment-echo--list)))
      (neoment-encryption-test-goto (neoment-echo-txn-id echo))
      (setq neoment-test--messages nil)
      (neoment-encryption-test-press "y")
      (should (equal neoment-test--messages
                     (list (concat "[Neoment] " neoment-encryption-test-no-helper))))
      (should (eq (neoment-echo-state echo) 'failed))
      (should (= (length neoment-test--requests) 1))
      (neoment-encryption-test-press "k")
      (should (equal (current-kill 0) "hello"))
      (should-not neoment-echo--list))))

(ert-deftest neoment-encryption-unknown-new-message-check-fails ()
  (neoment-encryption-test nil
    (neoment-encryption-test-compose "hello")
    (neoment-encryption-test-answer '(:error (:status nil :error "Network error")))
    (should (string-search (concat "Not sent: " neoment-encryption-test-unknown ".")
                           (neoment-room-render "!r:s")))
    (neoment-encryption-test-goto (neoment-echo-txn-id (car neoment-echo--list)))
    (neoment-encryption-test-press "y")
    (should (= (length (neoment-encryption-test-fetches)) 2))
    (neoment-encryption-test-answer neoment-encryption-test-404)
    (should (equal (neoment-encryption-test-sends) '("hello")))))

(ert-deftest neoment-encryption-unknown-edit ()
  (dolist (case (list (cons neoment-encryption-test-200 neoment-encryption-test-no-helper)
                      (cons (car neoment-encryption-test-failures)
                            neoment-encryption-test-unknown)))
    (neoment-encryption-test nil
      (let ((compose (neoment-encryption-test-compose
                      "new" (list :type 'replace :message (neoment-message--create
                                                           :id "$m" :sender "@me:s"
                                                           :content "")))))
        (with-current-buffer compose
          (should buffer-read-only)
          (neoment-compose-send-and-close))
        (should (neoment-test-message-p "This message is already being sent"))
        (should (= (length neoment-test--requests) 1))
        (neoment-encryption-test-answer (car case))
        (should-not (neoment-encryption-test-sends))
        (should (neoment-test-message-p (concat "Error sending message: " (cdr case))))
        (with-current-buffer compose
          (should-not buffer-read-only)
          (should (equal (buffer-string) "new")))))))

(ert-deftest neoment-encryption-unknown-edit-sent ()
  (neoment-encryption-test nil
    (let ((compose (neoment-encryption-test-compose
                    "new" (list :type 'replace :message (neoment-message--create
                                                         :id "$m" :sender "@me:s"
                                                         :content "")))))
      (neoment-encryption-test-answer neoment-encryption-test-404)
      (should (equal (neoment-encryption-test-sends) '("* new")))
      (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
      (should-not (buffer-live-p compose)))))

(ert-deftest neoment-encryption-logout-while-fetching ()
  (unwind-protect
      (neoment-encryption-test nil
        (neoment-encryption-test-compose "hello")
        (let ((edit (neoment-encryption-test-compose
                     "new" (list :type 'replace :message (neoment-message--create
                                                          :id "$m" :sender "@me:s"
                                                          :content "")))))
          (neoment-client-reset "https://hs.example")
          (neoment-encryption-test-answer neoment-encryption-test-404)
          (should-not (neoment-encryption-test-sends))
          (with-current-buffer "*neoment-unsent*"
            (should (string-search "hello" (buffer-string))))
          (with-current-buffer edit
            (should-not buffer-read-only)
            (should (equal (buffer-string) "new")))))
    (when (get-buffer "*neoment-unsent*") (kill-buffer "*neoment-unsent*"))))

;; Uploads

(defun neoment-encryption-test-upload (key)
  "Upload a file with KEY, `u' or `U', and return the file."
  (let ((file (expand-file-name "secret.txt" user-emacs-directory)))
    (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file))
              ((symbol-function 'make-temp-file) (lambda (&rest _) file))
              ((symbol-function 'neoment-media-clipboard-png) #'ignore))
      (write-region "secret" nil file nil 'silent)
      (call-interactively (keymap-lookup neoment-room-mode-map key)))
    file))

(defun neoment-encryption-test-upload-changes ()
  "Return `neoment-encryption-test-changes' with the refusals of an upload.
A file for an encrypted room would be encrypted."
  (mapcar (pcase-lambda (`(,change . ,refusal))
            (cons change (if (equal refusal neoment-encryption-test-refusal)
                             neoment-encryption-test-no-helper
                           refusal)))
          (neoment-encryption-test-changes)))

(ert-deftest neoment-encryption-upload-refused ()
  (dolist (key '("u" "U"))
    (dolist (case (cons (cons neoment-encryption-test-200 neoment-encryption-test-no-helper)
                        (mapcar (lambda (a) (cons a neoment-encryption-test-unknown))
                                neoment-encryption-test-failures)))
      (neoment-encryption-test nil
        (let ((file (neoment-encryption-test-upload key)))
          (should (= (length neoment-test--requests) 1))
          (neoment-encryption-test-answer (car case))
          (should (= (length neoment-test--requests) 1))
          (should (equal neoment-test--messages (list (concat "[Neoment] " (cdr case)))))
          (should-not (neoment-encryption-test-compose-buffers))
          ;; Only the temporary clipboard image is deleted.
          (should (eq (file-exists-p file) (equal key "u"))))))))

(ert-deftest neoment-encryption-upload-allowed ()
  (dolist (key '("u" "U"))
    (neoment-encryption-test nil
      (let ((file (neoment-encryption-test-upload key)))
        (should-not (neoment-test-requests-to "/upload"))
        (neoment-encryption-test-answer neoment-encryption-test-404)
        (let ((uploads (neoment-test-requests-to "/upload")))
          (should (= (length uploads) 1))
          (should (file-exists-p file))
          (funcall (plist-get (car uploads) :callback)
                   '(:ok ((content_uri . "mxc://s/up"))))
          (should (= (length (neoment-encryption-test-compose-buffers)) 1))
          (should (eq (file-exists-p file) (equal key "u"))))))))

(ert-deftest neoment-encryption-upload-after-old-sync ()
  (neoment-encryption-test 'unencrypted
    (neoment-encryption-test-synced 7200)
    (neoment-encryption-test-upload "u")
    (should-not (neoment-test-requests-to "/upload"))
    (neoment-encryption-test-answer neoment-encryption-test-200)
    (should-not (neoment-test-requests-to "/upload"))))

(ert-deftest neoment-encryption-upload-checked-after-token-wait ()
  (dolist (key '("u" "U"))
    (dolist (how '(stale 401))
      (pcase-dolist (`(,change . ,refusal) (neoment-encryption-test-upload-changes))
        (neoment-encryption-test 'unencrypted
          (let (file)
            (neoment-encryption-test-token-wait how "/upload"
                (setq file (neoment-encryption-test-upload key))
              (funcall change)
              (go)
              (should-not (neoment-test-requests-to "/upload"))
              (should (equal neoment-test--messages
                             (list (concat "[Neoment] " refusal))))
              (should-not (neoment-encryption-test-compose-buffers))
              (should (eq (file-exists-p file) (equal key "u"))))))))))

(ert-deftest neoment-encryption-avatar-upload-exempt ()
  ;; An upload without a guard, as for avatars, is sent whatever the rooms.
  (neoment-encryption-test 'encrypted
    (let ((file (expand-file-name "a.png" user-emacs-directory)))
      (write-region "x" nil file nil 'silent)
      (neoment-media-upload file #'ignore "image/png")
      (should (= (length (neoment-test-requests-to "/upload")) 1)))))

(ert-deftest neoment-encryption-changed-during-upload ()
  (dolist (key '("u" "U"))
    (pcase-dolist (`(,change . ,refusal) (neoment-encryption-test-upload-changes))
      (neoment-encryption-test 'unencrypted
        (let ((file (neoment-encryption-test-upload key)))
          (funcall change)
          (funcall (plist-get (car (neoment-test-requests-to "/upload")) :callback)
                   '(:ok ((content_uri . "mxc://s/up"))))
          (should (equal neoment-test--messages (list (concat "[Neoment] " refusal))))
          (should-not (neoment-encryption-test-compose-buffers))
          (should (eq (file-exists-p file) (equal key "u"))))))))

;; Forwarding

(defun neoment-encryption-test-forward ()
  "Forward the message $m of the room to !t:s; return the ids opened."
  (let ((opened nil))
    (cl-letf (((symbol-function 'neoment-room-open) (lambda (id &rest _) (push id opened)))
              (neoment-room-picker-function
               (lambda (items callback _prompt)
                 (should (string-search "!t:s" (format "%S" items)))
                 (funcall callback "!t:s"))))
      (neoment-encryption-test-goto "$m")
      (neoment-room-forward))
    opened))

(ert-deftest neoment-encryption-forward ()
  (dolist (encryption '(encrypted nil))
    (neoment-encryption-test 'unencrypted
      (let ((target (neoment-get-room "!t:s")))
        (setf (neoment-room-name target) "target"
              (neoment-room-encryption target) encryption)
        (puthash "@me:s" t (neoment-room-members target))
        (neoment-events-handle room (neoment-encryption-test-text-event "$m" "hello"))
        (if encryption
            (progn
              (should-not (neoment-encryption-test-forward))
              (neoment-encryption-test-should-refuse neoment-encryption-test-no-helper))
          (should (equal (neoment-encryption-test-forward) '("!t:s")))
          (neoment-encryption-test-answer neoment-encryption-test-200)
          (should-not (neoment-encryption-test-sends))
          (should (eq (neoment-echo-state (car (neoment-echo-in-room "!t:s")))
                      'failed)))))))

;;;; 3. Placeholders

(defun neoment-encryption-test-should-be-placeholder (message &optional sender ts)
  "Check that MESSAGE is the placeholder of an event of SENDER at TS."
  (should message)
  (should (neoment-message-undecryptable message))
  (should (equal (neoment-message-content message) neoment-encryption-test-text))
  (should-not (neoment-message-formatted-content message))
  (should-not (neoment-message-mentions message))
  (should-not (neoment-message-msgtype message))
  (should-not (neoment-message-attachment message))
  (should (equal (neoment-message-sender message) (or sender "@bob:s")))
  (should (equal (neoment-message-timestamp message) (or ts 2000))))

(defun neoment-encryption-test-sync (room-id timeline)
  "Process a sync with the TIMELINE of ROOM-ID."
  (neoment-sync-process
   `((next_batch . "s2")
     (rooms . ((join . ((,(intern room-id) . ((timeline . ,timeline))))))))))

(ert-deftest neoment-encryption-placeholder-from-sync-and-history ()
  (neoment-encryption-test 'encrypted
    (let ((event (neoment-encryption-test-event "$e" :sender "@bob:s" :ts 2000)))
      (neoment-encryption-test-sync "!r:s" `((events . (,event))))
      (neoment-encryption-test-should-be-placeholder (neoment-room-get-message room "$e"))
      ;; The same event in a history page adds nothing.
      (neoment-events-handle-history-page
       room `((chunk . (,event ,(neoment-encryption-test-event
                                 "$old" :sender "@bob:s" :ts 1500)))))
      (should (= (hash-table-count (neoment-room-messages room)) 2))
      (neoment-encryption-test-should-be-placeholder
       (neoment-room-get-message room "$old") nil 1500)
      (should (equal (alist-get 'ciphertext
                                (alist-get 'content (gethash "$e" (neoment-room-events room))))
                     "AwgAEnAC")))))

(ert-deftest neoment-encryption-placeholder-from-gap ()
  (neoment-encryption-test 'encrypted
    (setf (neoment-client-sync-token neoment--client) "s1"
          (neoment-room-prev-batch room) "h1")
    (neoment-encryption-test-sync
     "!r:s" `((events . (,(neoment-encryption-test-text-event "$1" "one" :ts 100)))))
    (neoment-encryption-test-sync
     "!r:s" `((limited . t) (prev_batch . "g1")
              (events . (,(neoment-encryption-test-text-event "$9" "nine" :ts 9000)))))
    (let ((page (car (neoment-test-requests-to "/messages"))))
      (should page)
      (funcall (plist-get page :callback)
               `(:ok ((chunk . (,(neoment-encryption-test-event "$e" :sender "@bob:s" :ts 2000)
                                ,(neoment-encryption-test-text-event "$1" "one" :ts 100)))
                      (end . "g2")))))
    (neoment-encryption-test-should-be-placeholder (neoment-room-get-message room "$e"))))

(defun neoment-encryption-test-window (event &rest after)
  "Go to EVENT, which is not loaded, answering with it and the events AFTER.
The room of the current buffer first gets a history page and a message."
  (let ((room (neoment-get-room "!r:s")))
    (setf (neoment-room-prev-batch room) "h1")
    (neoment-events-handle
     room (neoment-encryption-test-text-event "$live" "live" :ts 9000)))
  (neoment-room-goto-event "!r:s" (alist-get 'event_id event))
  (funcall (plist-get (car (last (neoment-test-requests-to "/context/"))) :callback)
           `(:ok ((event . ,event) (events_after . ,after) (start . "a") (end . "b")))))

(ert-deftest neoment-encryption-placeholder-from-context ()
  (neoment-encryption-test 'encrypted
    (neoment-encryption-test-window
     (neoment-encryption-test-event "$e" :sender "@bob:s" :ts 2000)
     (neoment-encryption-test-event "$d" :sender "@bob:s" :ts 2100))
    (neoment-encryption-test-should-be-placeholder (neoment-room-get-message room "$e"))
    (neoment-encryption-test-should-be-placeholder
     (neoment-room-get-message room "$d") nil 2100)))

(ert-deftest neoment-encryption-placeholder-from-thread-page ()
  (neoment-encryption-test 'encrypted
    (neoment-room-open-thread-buffer "!r:s" "$root")
    (let ((relates '((rel_type . "m.thread") (event_id . "$root"))))
      (funcall (plist-get (car (neoment-test-requests-to "/event/%24root")) :callback)
               `(:ok ,(neoment-encryption-test-event "$root" :sender "@bob:s" :ts 1000)))
      (funcall (plist-get (car (neoment-test-requests-to "/relations/%24root/")) :callback)
               `(:ok ((chunk . (,(neoment-encryption-test-event
                                  "$e" :sender "@bob:s" :ts 2000 :relates relates)))))))
    (neoment-encryption-test-should-be-placeholder (neoment-room-get-message room "$e"))
    (neoment-encryption-test-should-be-placeholder
     (neoment-room-get-message room "$root") nil 1000)
    (should (= (cl-count ?U (neoment-room-render "!r:s" "$root")) 2))
    (should-not (string-search "Unable" (neoment-room-render "!r:s")))))

(ert-deftest neoment-encryption-placeholder-in-preview-room ()
  (neoment-encryption-test nil
    (let ((preview (neoment-room--create :id "!p:s" :name "p" :is-tracked t)))
      (neoment-client-add-preview-room preview)
      (neoment-events-handle-history-page
       preview `((chunk . (,(neoment-encryption-test-event "$e" :sender "@bob:s" :ts 2000)))))
      (should (string-search neoment-encryption-test-text
                             (neoment-room-render-room preview nil t))))))

(ert-deftest neoment-encryption-placeholder-shows-no-content ()
  (neoment-encryption-test 'encrypted
    (neoment-events-handle
     room (neoment-encryption-test-event
           "$e" :sender "@bob:s" :ts 2000
           :extra '((msgtype . "m.image") (body . "secret") (url . "mxc://s/a")
                    (format . "org.matrix.custom.html") (formatted_body . "<b>secret</b>")
                    (m.mentions . ((user_ids . ("@me:s")))))))
    (neoment-encryption-test-should-be-placeholder (neoment-room-get-message room "$e"))
    (should-not (string-search "secret" (neoment-room-render "!r:s")))
    (should-not (string-search "secret" (format "%S" (neoment-rooms--preview-lines room 0))))))

(ert-deftest neoment-encryption-related-events-add-nothing ()
  (neoment-encryption-test 'encrypted
    (neoment-events-handle room (neoment-encryption-test-text-event "$m" "hello" :ts 1000))
    (neoment-events-handle room (neoment-encryption-test-event "$e" :ts 1100))
    (neoment-room-set-read-receipt room '(:event-id "$e" :ts 1100))
    (let ((activity (neoment-room-last-activity room))
          (unread (neoment-room-unread-activity room))
          (text (neoment-room-render "!r:s"))
          (ids nil))
      (dolist (target '("$m" "$e"))
        (dolist (type '("m.replace" "m.annotation" "m.reference"))
          (let ((id (concat target type)))
            (push id ids)
            (should-not
             (neoment-events-handle
              room (neoment-encryption-test-event
                    id :ts 3000 :relates `((rel_type . ,type) (event_id . ,target))
                    :extra '((m.new_content . ((msgtype . "m.text") (body . "new"))))))))))
      (should-not (neoment-events-handle
                   room (neoment-encryption-test-event "$s" :ts 3000 :state-key "")))
      (should (= (hash-table-count (neoment-room-messages room)) 2))
      (should (equal-including-properties (neoment-room-render "!r:s") text))
      (should (equal (neoment-room-last-activity room) activity))
      (should (equal (neoment-room-unread-activity room) unread))
      (dolist (id ids)
        (should (gethash id (neoment-room-events room)))
        ;; Redacting one changes no message.
        (should-not (neoment-events-handle
                     room (neoment-test-event "m.room.redaction" :ts 4000
                                              :content `((redacts . ,id))))))
      (should (equal-including-properties (neoment-room-render "!r:s") text)))))

(ert-deftest neoment-encryption-bundled-encrypted-edit-ignored ()
  (neoment-encryption-test 'encrypted
    (let* ((edit (neoment-encryption-test-event
                  "$x" :ts 3000 :relates '((rel_type . "m.replace") (event_id . "$m"))
                  :extra '((m.new_content . ((msgtype . "m.text") (body . "new"))))))
           (event (neoment-encryption-test-text-event
                   "$m" "hello" :unsigned `((m.relations . ((m.replace . ,edit))))))
           (quote (neoment-events--event-message-fields "!r:s" event)))
      (should (equal (neoment-message-content quote) "hello"))
      (should-not (neoment-message-edit-data quote))
      (neoment-events-handle room event)
      (should (equal (neoment-message-content (neoment-room-get-message room "$m"))
                     "hello")))))

(ert-deftest neoment-encryption-activity-and-thread-count ()
  (neoment-encryption-test 'encrypted
    (neoment-room-set-tracked room nil)
    (neoment-events-handle room (neoment-encryption-test-event "$e" :sender "@bob:s" :ts 2000))
    (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$e"))
    (should (equal (plist-get (neoment-room-unread-activity room) :event-id) "$e"))
    (neoment-encryption-test-should-be-placeholder (neoment-room-last-message room)))
  (neoment-encryption-test 'encrypted
    (neoment-events-handle room (neoment-encryption-test-event "$root" :ts 1000))
    (dolist (id '("$1" "$2"))
      (neoment-events-handle
       room (neoment-encryption-test-event
             id :ts 2000 :relates '((rel_type . "m.thread") (event_id . "$root")))))
    (should (eql (neoment-message-thread-replies-count (neoment-room-get-message room "$root"))
                 2))
    (should (= (cl-count ?U (neoment-room-render "!r:s")) 1))))

(ert-deftest neoment-encryption-plaintext-edit-ignored ()
  ;; Live, and before the encrypted message.
  (dolist (order '(after before))
    (neoment-encryption-test 'encrypted
      (let ((events (list (neoment-encryption-test-event "$e" :ts 2000)
                          (neoment-encryption-test-edit "$x" "$e" "fake" :ts 3000))))
        (dolist (event (if (eq order 'before) (reverse events) events))
          (neoment-events-handle-multiple room (list event)))
        (let ((message (neoment-room-get-message room "$e")))
          (neoment-encryption-test-should-be-placeholder message "@alice:s")
          (should-not (neoment-message-edit-data message))
          (should-not (neoment-message-edits message))))))
  ;; Bundled, for a message and for a quote.
  (neoment-encryption-test 'encrypted
    (let ((event (neoment-encryption-test-event
                  "$e" :ts 2000
                  :unsigned `((m.relations
                               . ((m.replace . ,(neoment-encryption-test-edit
                                                 "$x" "$e" "fake" :ts 3000))))))))
      (neoment-events-handle room event)
      (dolist (message (list (neoment-room-get-message room "$e")
                             (neoment-events--event-message-fields "!r:s" event)))
        (neoment-encryption-test-should-be-placeholder message "@alice:s")
        (should-not (neoment-message-edit-data message))))))

(defun neoment-encryption-test-reply (room &optional event)
  "Add to ROOM the reply $r to $e, which is not loaded, answered by EVENT."
  (neoment-events-handle
   room (neoment-encryption-test-text-event
         "$r" "answer" :ts 5000 :relates '((m.in_reply_to . ((event_id . "$e"))))))
  (funcall (plist-get (car (neoment-test-requests-to "/event/%24e")) :callback)
           (list :ok (or event (neoment-encryption-test-event "$e" :sender "@bob:s" :ts 2000)))))

(ert-deftest neoment-encryption-quote ()
  (neoment-encryption-test 'encrypted
    (neoment-encryption-test-reply room)
    (let ((quote (neoment-message-replying-to (neoment-room-get-message room "$r"))))
      (neoment-encryption-test-should-be-placeholder quote)
      (should (string-search "Bob:" (neoment-room-render "!r:s")))
      ;; An edit of it is ignored, a redaction is not.
      (neoment-events-handle room (neoment-encryption-test-edit
                                   "$x" "$e" "fake" :sender "@bob:s" :ts 3000))
      (neoment-encryption-test-should-be-placeholder quote)
      (should-not (neoment-message-edit-data quote))
      (neoment-events-handle room (neoment-test-event "m.room.redaction" :sender "@bob:s"
                                                      :content '((redacts . "$e"))))
      (should-not (neoment-message-undecryptable quote))
      (should (equal (neoment-message-content quote) "[Redacted]")))))

(ert-deftest neoment-encryption-quote-filled-both-ways ()
  (neoment-encryption-test 'encrypted
    (let ((quote (neoment-message--create :id "$e" :undecryptable t))
          (source (neoment-message--create :id "$e" :content "readable")))
      (neoment-events--fill-message quote source)
      (should-not (neoment-message-undecryptable quote))
      (setf (neoment-message-undecryptable source) t)
      (neoment-events--fill-message quote source)
      (should (neoment-message-undecryptable quote)))))

(ert-deftest neoment-encryption-redaction ()
  (dolist (tracked '(t nil))
    (neoment-encryption-test 'encrypted
      (neoment-room-set-tracked room tracked)
      (neoment-events-handle room (neoment-encryption-test-event "$e" :ts 2000))
      (should (neoment-events-handle
               room (neoment-test-event "m.room.redaction" :ts 3000
                                        :content '((redacts . "$e")))))
      (let ((message (neoment-room-get-message room "$e")))
        (should (neoment-message-was-redacted message))
        (should-not (neoment-message-undecryptable message))
        (should (equal (neoment-message-content message) "[Redacted]")))))
  ;; Redacted before it arrived.
  (neoment-encryption-test 'encrypted
    (neoment-events-handle
     room (neoment-test-event "m.room.encrypted" :id "$e"
                              :unsigned '((redacted_because . ((sender . "@alice:s")))))
     t)
    (let ((message (neoment-room-get-message room "$e")))
      (should (neoment-message-was-redacted message))
      (should-not (neoment-message-undecryptable message))
      (should (equal (neoment-message-content message) "[Redacted]")))))

(ert-deftest neoment-encryption-plaintext-reaction ()
  (neoment-encryption-test 'encrypted
    (neoment-events-handle room (neoment-encryption-test-event "$e"))
    (neoment-events-handle
     room (neoment-test-event "m.reaction" :id "$x"
                              :content '((m.relates_to . ((rel_type . "m.annotation")
                                                          (event_id . "$e") (key . "👍"))))))
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$e"))
                   '(("👍" ("$x" . "@alice:s")))))
    (should (string-search "👍" (neoment-room-render "!r:s")))))

(ert-deftest neoment-encryption-reference-follows-dropped-window ()
  (neoment-encryption-test 'encrypted
    (let ((load (lambda ()
                  (neoment-encryption-test-window
                   (neoment-encryption-test-event "$e" :ts 2000)
                   (neoment-encryption-test-event
                    "$v" :ts 2100
                    :relates '((rel_type . "m.reference") (event_id . "$e")))))))
      (funcall load)
      (should (neoment-room-detached room))
      (should (gethash "$v" (neoment-room-events room)))
      ;; One from outside the window, too.
      (neoment-events-handle
       room (neoment-encryption-test-event
             "$out" :ts 9000 :relates '((rel_type . "m.reference") (event_id . "$e"))))
      (neoment-room-goto-live)
      (should-not (neoment-room-get-message room "$e"))
      (should-not (gethash "$v" (neoment-room-events room)))
      (should-not (gethash "$out" (neoment-room-events room)))
      (funcall load)
      (should (neoment-room-get-message room "$e"))
      (should (gethash "$v" (neoment-room-events room)))
      (should (gethash "$out" (neoment-room-events room))))))

(defmacro neoment-encryption-test-with-helper (&rest body)
  "Run BODY with an encryption helper found in `exec-path'."
  (declare (indent 0))
  `(let ((exec-path (list user-emacs-directory))
         (neoment-crypto-program "neoment-crypto")
         (file (expand-file-name "neoment-crypto" user-emacs-directory)))
     (write-region "#!/bin/sh\n" nil file nil 'silent)
     (set-file-modes file #o700)
     ,@body))

(ert-deftest neoment-encryption-text-with-helper ()
  (neoment-encryption-test 'encrypted
    (neoment-events-handle room (neoment-encryption-test-event "$a" :ts 1000))
    (neoment-encryption-test-with-helper
      (neoment-events-handle room (neoment-encryption-test-event "$b" :ts 2000)))
    (should (equal (mapcar (lambda (id) (neoment-message-content
                                         (neoment-room-get-message room id)))
                           '("$a" "$b"))
                   (list neoment-encryption-test-text
                         "Unable to decrypt: encryption is off")))))

(ert-deftest neoment-encryption-storage ()
  (neoment-encryption-test 'encrypted
    (let* ((load (lambda (json)
                   (neoment-storage--message-from-json
                    (neoment-json-decode (neoment-json-encode json)))))
           (message (neoment-events-event-to-message
                     "!r:s" (neoment-encryption-test-event "$e")))
           (json (neoment-storage--message-to-json message)))
      (should (eq (neoment-message-undecryptable (funcall load json)) t))
      (should (equal (neoment-message-content (funcall load json))
                     neoment-encryption-test-text))
      ;; The helper was installed after the message was saved.
      (let ((loaded (neoment-encryption-test-with-helper (funcall load json))))
        (should (eq (neoment-message-undecryptable loaded) t))
        (should (equal (neoment-message-content loaded) "Unable to decrypt message")))
      ;; Also when it was saved with the hint to install it.
      (let* ((neoment-crypto-program "neoment-crypto")
             (exec-path nil)
             (json (neoment-storage--message-to-json
                    (neoment-events-event-to-message
                     "!r:s" (neoment-encryption-test-event "$hint")))))
        (should (equal (neoment-message-content (funcall load json))
                       (concat neoment-encryption-test-text " (M-x neoment-crypto-install)")))
        (neoment-encryption-test-with-helper
          (should (equal (neoment-message-content (funcall load json))
                         "Unable to decrypt message"))))
      ;; An older cache.
      (let ((old (funcall load (assq-delete-all 'is_undecryptable (copy-sequence json)))))
        (should-not (neoment-message-undecryptable old))
        (should (equal (neoment-message-id old) "$e")))
      ;; Decrypted text is not saved.
      (setf (neoment-message-undecryptable message) nil
            (neoment-message-content message) "hello")
      (let ((saved (neoment-storage--message-to-json message)))
        (should-not (string-search "hello" (neoment-json-encode saved)))
        (should (neoment-message-undecryptable (funcall load saved))))
      ;; A plaintext message is.
      (setf (neoment-message-encrypted message) nil)
      (should (equal (neoment-message-content
                      (funcall load (neoment-storage--message-to-json message)))
                     "hello"))
      (should-not (neoment-message-undecryptable
                   (funcall load (neoment-storage--message-to-json message)))))))

(defun neoment-encryption-test-faces (text)
  "Return the face of each placeholder text in the rendered TEXT."
  (let ((start 0) (faces nil))
    (while (setq start (string-search neoment-encryption-test-text text start))
      (let ((end (+ start (length neoment-encryption-test-text))))
        (push (get-text-property start 'face text) faces)
        (should (= (next-single-property-change start 'face text end) end))
        (setq start end)))
    (nreverse faces)))

(ert-deftest neoment-encryption-face ()
  (neoment-encryption-test 'encrypted
    (neoment-events-handle room (neoment-encryption-test-event "$root" :sender "@bob:s"
                                                               :ts 1000))
    (let ((text (neoment-room-render "!r:s")))
      (should (equal (neoment-encryption-test-faces text) '(neoment-undecryptable)))
      (should (seq-some (lambda (line)
                          (string-match-p "00:00:01 +Bob" (or (neoment-test-margin line) "")))
                        (split-string text "\n"))))
    ;; A thread buffer.
    (neoment-events-handle
     room (neoment-encryption-test-event
           "$t" :ts 2000 :relates '((rel_type . "m.thread") (event_id . "$root"))))
    (should (equal (neoment-encryption-test-faces (neoment-room-render "!r:s" "$root"))
                   '(neoment-undecryptable neoment-undecryptable))))
  ;; A quote, short and expanded.
  (neoment-encryption-test 'encrypted
    (neoment-encryption-test-reply room)
    (dolist (expanded '(nil ("$r")))
      (setq neoment-room--expanded-quotes expanded)
      (should (equal (neoment-encryption-test-faces (neoment-room-render "!r:s"))
                     '((neoment-undecryptable neoment-comment)))))))

(ert-deftest neoment-encryption-placeholder-commands-refuse ()
  (dolist (encryption '(encrypted nil))
    (neoment-encryption-test encryption
      (neoment-events-handle room (neoment-encryption-test-event "$e" :sender "@me:s"))
      (neoment-encryption-test-goto "$e")
      (neoment-encryption-test-press "e")
      (neoment-encryption-test-press "w")
      (should (equal neoment-test--messages
                     '("[Neoment] Encrypted messages cannot be edited"
                       "[Neoment] Encrypted messages cannot be forwarded")))
      (should-not neoment-test--requests)
      (should-not (neoment-encryption-test-compose-buffers)))))

(ert-deftest neoment-encryption-placeholder-commands-work ()
  (neoment-encryption-test 'encrypted
    (setf (neoment-room-power-levels room)
          (neoment-power-levels-from-content '((users . ((@me:s . 100))))))
    (neoment-events-handle room (neoment-encryption-test-event "$e" :sender "@bob:s"))
    (neoment-encryption-test-goto "$e")
    ;; Report, without quoting the fixed text.
    (let ((asked nil))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (push q asked) t))
                ((symbol-function 'read-string) (lambda (&rest _) "")))
        (call-interactively (keymap-lookup neoment-room-mode-map "!"))
        (should (equal asked '("Report the message from Bob (@bob:s) to your homeserver admins? ")))
        (should (= (length (neoment-test-requests-to "/report/%24e")) 1))
        ;; Redact.
        (call-interactively (keymap-lookup neoment-room-mode-map "d"))
        (should (= (length (neoment-test-requests-to "/redact/%24e/")) 1))
        ;; Pin.
        (setf (neoment-room-pinned-events room) nil)
        (call-interactively (keymap-lookup neoment-room-mode-map "x"))
        (should (neoment-test-requests-to "/state/m.room.pinned_events"))))
    ;; The raw event.
    (call-interactively (keymap-lookup neoment-room-mode-map "V"))
    (unwind-protect
        (should (string-search "AwgAEnAC" (with-current-buffer "*Event: $e*"
                                            (buffer-string))))
      (kill-buffer "*Event: $e*"))))

;;;; 4. Room list, notifications and indicators

(ert-deftest neoment-encryption-room-list-preview ()
  (neoment-encryption-test 'encrypted
    (neoment-events-handle room (neoment-encryption-test-text-event "$m" "hi" :ts 1000))
    (neoment-events-handle
     room (neoment-encryption-test-event "$e" :sender "@bob:s" :ts 2000
                                         :extra '((body . "secret"))))
    (dolist (room (list room
                        (neoment-storage--room-from-json
                         (neoment-json-decode
                          (neoment-json-encode (neoment-storage--room-to-json room))))))
      (dolist (style '(message sender_message sender_message_inline))
        (let* ((neoment-rooms-display-last-message style)
               (text (substring-no-properties
                      (string-join (neoment-rooms--preview-lines room 0) "\n"))))
          (should (string-suffix-p "Encrypted message" text))
          (should-not (string-match-p "secret\\|Unable\\|hi" text)))))))

(ert-deftest neoment-encryption-notification ()
  ;; A candidate of this sync, and the stored message.
  (dolist (candidate '(t nil))
    (neoment-encryption-test 'encrypted
      (let* ((sent nil)
             (neoment-desktop-notifications-enabled t)
             (neoment-notify--initial-sync-p nil)
             (neoment-notify--current-room-function (lambda () "!other:s"))
             (neoment-notify--client nil)
             (neoment-notify--candidates (make-hash-table :test 'equal))
             (neoment-notify--last-notified (make-hash-table :test 'equal))
             (neoment-desktop-notifications-handler
              (lambda (title body) (push (list title body) sent))))
        (neoment-notify-clear-candidates)
        (neoment-events-handle
         room (neoment-encryption-test-event "$e" :ts 2000 :extra '((body . "secret")))
         (not candidate))
        (should (eq (and (gethash "!r:s" neoment-notify--candidates) t) candidate))
        (neoment-notify-room-counts-changed room 0 0 1 0)
        (should (equal sent '(("[dev] Alice" "Encrypted message"))))))))

(ert-deftest neoment-encryption-header-line ()
  (neoment-encryption-test 'encrypted
    (setf (neoment-room-topic room) "Daily chat")
    (should (equal (neoment-room--header-line) "dev [encrypted] - Daily chat"))
    (cl-letf (((symbol-function 'neoment-room-call-active-p) (lambda (_) t)))
      (should (equal (neoment-room--header-line)
                     "dev [encrypted] [call in progress] - Daily chat"))
      (let ((neoment--thread-root-id "$root"))
        (should (equal (neoment-room--header-line)
                       "🧵 Thread in dev [encrypted] [call in progress]"))))
    (dolist (value '(unencrypted nil))
      (setf (neoment-room-encryption room) value)
      (should (equal (neoment-room--header-line) "dev - Daily chat")))))

(defun neoment-encryption-test-info-line (room-id)
  "Return the encryption line of the information about ROOM-ID, or nil."
  (seq-find (lambda (line) (string-prefix-p "Encryption:" line))
            (split-string (substring-no-properties (neoment-room-info-render room-id))
                          "\n")))

(ert-deftest neoment-encryption-info-line ()
  (neoment-encryption-test nil
    (pcase-dolist (`(,value . ,text) '((nil . "Unknown") (unencrypted . "Not encrypted")
                                       (encrypted . "Encrypted")))
      (setf (neoment-room-encryption room) value)
      (should (equal (neoment-encryption-test-info-line "!r:s")
                     (concat "Encryption: " text))))
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (should-not (neoment-encryption-test-info-line "!i:s"))))

(ert-deftest neoment-encryption-info-fetch ()
  (dolist (case (list (cons neoment-encryption-test-404 "Not encrypted")
                      (cons neoment-encryption-test-200 "Encrypted")
                      (cons (car neoment-encryption-test-failures) "Unknown")))
    (neoment-encryption-test nil
      (neoment-room-info-open "!r:s")
      (should (string-search "Encryption: Unknown\n" (buffer-string)))
      (neoment-encryption-test-answer (car case))
      (should (string-search (concat "Encryption: " (cdr case) "\n") (buffer-string)))
      (should-not neoment-test--messages)))
  (neoment-encryption-test 'encrypted
    (neoment-room-info-open "!r:s")
    (should-not (neoment-encryption-test-fetches))))

(ert-deftest neoment-encryption-info-follows-later-check ()
  ;; The fetch of the open buffer failed; that of a later send does not.
  (neoment-encryption-test nil
    (let ((neoment-client-room-changed-functions (list #'neoment--room-changed)))
      (neoment-room-info-open "!r:s")
      (neoment-encryption-test-answer (car neoment-encryption-test-failures))
      (should (string-search "Encryption: Unknown\n" (buffer-string)))
      (neoment-api-send-event "!r:s" "m.room.message" nil #'ignore)
      (neoment-encryption-test-answer neoment-encryption-test-404)
      (neoment-ui-flush)
      (should (string-search "Encryption: Not encrypted\n" (buffer-string))))))

(provide 'neoment-encryption-test)
;;; neoment-encryption-test.el ends here

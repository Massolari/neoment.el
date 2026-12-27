;;; neoment-encrypt-test.el --- Tests for encrypted messages  -*- lexical-binding: t; -*-

;;; Commentary:

;; Issues #362 to #364: what is sent to an encrypted room is encrypted, or
;; not sent at all.  The helper is replaced by a list of answers here;
;; neoment-crypto-test.el has the tests with a process and those of the
;; queue.

;;; Code:

(require 'test-helper)
(require 'neoment)
(require 'neoment-compose)
(require 'neoment-media)

(defconst neoment-encrypt-test-refusal
  "This room is encrypted, but the file of this message is not")

(defconst neoment-encrypt-test-stopped "the encryption helper stopped")

(defconst neoment-encrypt-test-left "You are not in this room")

(defconst neoment-encrypt-test-404
  '(:error (:status 404 :errcode "M_NOT_FOUND" :error "SECRET")))

(defconst neoment-encrypt-test-500
  '(:error (:status 500 :errcode "M_UNKNOWN" :error "SECRET")))

(defvar neoment-encrypt-test--http nil
  "Answers to HTTP requests, as (TEXT . RESULT), the first match counting.
TEXT is a part of the URL.")

(defvar neoment-encrypt-test--commands nil
  "The arguments of each `encrypt', oldest first.")

(defvar neoment-encrypt-test--answers nil
  "Answers to `encrypt', oldest first; then it gives a ciphertext.
The answer `pending' leaves its callback in `neoment-encrypt-test--open'.")

(defvar neoment-encrypt-test--open nil
  "Callback of the unanswered `encrypt', or nil.")

(defvar neoment-encrypt-test--shown nil
  "What was given to `message', newest first.")

(defun neoment-encrypt-test-members (membership &rest users)
  "Return the answer to `/members' with USERS who have MEMBERSHIP."
  `(:ok ((chunk . ,(mapcar (lambda (user)
                             (neoment-test-event
                              "m.room.member" :state-key user
                              :content `((membership . ,membership))))
                           users)))))

(defun neoment-encrypt-test-answer-http (request)
  "Return the result of the HTTP REQUEST."
  (let* ((url (concat (plist-get request :url)
                      (and (plist-get request :query)
                           (concat "?" (cdar (plist-get request :query))))))
         (found (seq-find (lambda (pair) (string-search (car pair) url))
                          neoment-encrypt-test--http)))
    (cond (found (cdr found))
          ((string-suffix-p "/members?join" url)
           (neoment-encrypt-test-members "join" "@me:s" "@alice:s" "@bob:s"))
          ((string-suffix-p "/members?invite" url)
           (neoment-encrypt-test-members "invite" "@dan:s"))
          ((string-search "/state/m.room.encryption/" url)
           '(:ok ((algorithm . "m.megolm.v1.aes-sha2"))))
          ((string-search "/state/m.room.history_visibility/" url)
           '(:ok ((history_visibility . "shared"))))
          ((string-match-p "/keys/\\|/sendToDevice/" url) '(:ok "{}"))
          (t 'pending))))

(defun neoment-encrypt-test-send-command (_state command args callback &rest _)
  "Answer COMMAND with ARGS through CALLBACK, as the helper."
  (let ((result (if (not (equal command "encrypt")) '(:ok nil)
                  (setq neoment-encrypt-test--commands
                        (append neoment-encrypt-test--commands (list args)))
                  (or (pop neoment-encrypt-test--answers)
                      `(:ok ((content . ,(format "{\"ciphertext\":\"C%d\"}"
                                                 (length neoment-encrypt-test--commands)))))))))
    (if (eq result 'pending)
        (setq neoment-encrypt-test--open callback)
      (funcall callback result))))

(defun neoment-encrypt-test-ready ()
  "Make a ready helper the current one."
  (setq neoment-crypto--state
        (neoment-crypto--state-create
         :user-id "@me:s" :device-id neoment-default-device-id
         :ready-since 1.0 :caught-up t :checked t)
        neoment-crypto--known-status 'ready))

(defmacro neoment-encrypt-test (&rest body)
  "Run BODY in the buffer of the tracked encrypted room `room' (!r:s, \"dev\").
Its helper is ready, and its facts are not known."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let* ((neoment--client nil)
              (neoment-crypto--state nil)
              (neoment-crypto--known-status 'off)
              (neoment-crypto--wait nil)
              (neoment-encrypt--messages nil)
              (neoment-encrypt--fetches (make-hash-table :test 'eq))
              (neoment-encrypt-test--http nil)
              (neoment-encrypt-test--commands nil)
              (neoment-encrypt-test--answers nil)
              (neoment-encrypt-test--open nil)
              (neoment-encrypt-test--shown nil)
              (neoment-room-time-zone "UTC0")
              (neoment-icons neoment-plain-icons)
              (neoment-gap--in-flight nil)
              (neoment-sync-after-functions nil)
              (neoment-client-room-changed-functions nil)
              (neoment-desktop-notifications-enabled nil))
         (neoment-test-new-client)
         (neoment-events-reset-caches)
         (neoment-encrypt-test-ready)
         (let ((room (neoment-get-room "!r:s")))
           (setf (neoment-room-name room) "dev"
                 (neoment-room-encryption room) 'encrypted)
           (neoment-room-set-tracked room t)
           (dolist (user '("@alice:s" "@bob:s" "@me:s"))
             (puthash user t (neoment-room-members room)))
           (cl-letf (((symbol-function 'neoment-crypto--send)
                      #'neoment-encrypt-test-send-command)
                     ((symbol-function 'run-at-time) (lambda (&rest _) (timer-create)))
                     ((symbol-function 'message)
                      (lambda (format-string &rest args)
                        (when format-string
                          (push (apply #'format format-string args)
                                neoment-encrypt-test--shown))))
                     ((symbol-function 'neoment-room-mark-read) #'ignore)
                     ((symbol-function 'neoment--defer) #'ignore))
             (neoment-test-with-http #'neoment-encrypt-test-answer-http
               (save-window-excursion
                 (let ((buffer (generate-new-buffer "neoment-encrypt-test")))
                   (unwind-protect
                       (progn
                         (neoment-room--setup-buffer buffer "!r:s")
                         (switch-to-buffer buffer)
                         ,@body)
                     (dolist (b (buffer-list))
                       (when (memq (buffer-local-value 'major-mode b)
                                   '(neoment-room-mode neoment-compose-mode))
                         (kill-buffer b)))))))))))))

(defun neoment-encrypt-test-send (body &rest args)
  "Send BODY to !r:s with the `neoment-compose-send' ARGS; return its echo."
  (apply #'neoment-compose-send "!r:s" body args)
  (car (last neoment-echo--list)))

(defun neoment-encrypt-test-sent ()
  "Return (PATH . BODY) of each room event sent, oldest first."
  (mapcar (lambda (request)
            (cons (cadr (split-string (plist-get request :url) "/send/"))
                  (or (plist-get request :body) (plist-get request :json))))
          (neoment-test-requests-to "/send/")))

(defun neoment-encrypt-test-requests ()
  "Return the requests, without the lookups of names, newest first."
  (seq-remove (lambda (request) (string-search "/profile/" (plist-get request :url)))
              neoment-test--requests))

(defun neoment-encrypt-test-printed ()
  "Return all that the requests hold but their callbacks, printed."
  (format "%S" (mapcar (lambda (request)
                         (cl-loop for (key value) on request by #'cddr
                                  unless (eq key :callback) collect (list key value)))
                       neoment-test--requests)))

(defun neoment-encrypt-test-reply (path result)
  "Answer the last request to PATH with RESULT."
  (funcall (plist-get (car (last (neoment-test-requests-to path))) :callback) result))

(defun neoment-encrypt-test-users (&optional command)
  "Return the users the last `encrypt', or COMMAND, was given, sorted."
  (sort (append (alist-get 'users (or command
                                      (car (last neoment-encrypt-test--commands))))
                nil)
        #'string<))

(defun neoment-encrypt-test-texts ()
  "Return the text of each `encrypt', oldest first."
  (mapcar (lambda (args)
            (alist-get 'body (neoment-json-decode (alist-get 'content args))))
          neoment-encrypt-test--commands))

(defun neoment-encrypt-test-failed (echo text)
  "Check that ECHO failed with TEXT and no event was sent."
  (should (eq (neoment-echo-state echo) 'failed))
  (should (equal (neoment-echo-error echo) text))
  (should-not (neoment-encrypt-test-sent))
  (should-not neoment-encrypt--messages))

(defun neoment-encrypt-test-member (user membership)
  "Process a sync response in which USER got MEMBERSHIP in !r:s."
  (neoment-encrypt-test-sync
   (neoment-test-event "m.room.member" :state-key user :sender user
                       :content `((membership . ,membership)))))

(defun neoment-encrypt-test-sync (event &optional limited section)
  "Process a sync response with EVENT, if any, in the timeline of !r:s.
With LIMITED it left out events.  SECTION is another section for EVENT."
  (neoment-sync-process
   `((next_batch . "s")
     (rooms . ((join . ((!r:s . ((timeline . ((limited . ,(if limited t :false))
                                              (events . ,(and event (not section)
                                                              (list event)))))
                                 ,@(and section
                                        `((,section . ((events . (,event))))))))))))))
  ;; The helper stored it at once.
  (should-not (neoment-client-crypto-batches neoment--client)))

(defun neoment-encrypt-test-press (key)
  "Run the command of KEY in the room buffer."
  (call-interactively
   (let ((map (get-text-property (point) 'keymap)))
     (or (and map (keymap-lookup map key))
         (keymap-lookup neoment-room-mode-map key)))))

(defun neoment-encrypt-test-goto (id)
  "Render the room buffer and move to the message ID."
  (neoment-room-render-buffer)
  (goto-char (point-min))
  (let ((match (text-property-search-forward 'neoment-message id #'equal)))
    (should match)
    (goto-char (prop-match-beginning match))))

(defun neoment-encrypt-test-compose-buffers ()
  "Return the live compose buffers."
  (seq-filter (lambda (b) (eq (buffer-local-value 'major-mode b) 'neoment-compose-mode))
              (buffer-list)))

;;;; Members and settings of a room

(ert-deftest neoment-encrypt-apply-members ()
  (neoment-encrypt-test
    (cl-flet ((event (user membership)
                (neoment-test-event "m.room.member" :state-key user
                                    :content `((membership . ,membership)
                                               (displayname . ,(concat "N" user))))))
      (dolist (user '("@old:s" "@away:s" "@guest:s"))
        (neoment-room-set-membership room user "join"))
      (neoment-room-set-membership room "@ban:s" "ban")
      (let ((started (neoment--now-ms)))
        ;; These are newer than the answer.
        (neoment-room-note-live-membership room "@new:s" "join")
        (neoment-room-note-live-membership room "@away:s" "leave")
        (neoment-room-apply-members
         room (list (event "@me:s" "join") (event "@away:s" "join")
                    (event "@guest:s" "invite") (event "@other:s" "leave"))
         '("join" "invite") started))
      (should (equal (neoment-room-members-list room) '("@me:s" "@new:s")))
      (should (equal (neoment-room-invited-list room) '("@guest:s")))
      ;; Not asked for.
      (should (equal (neoment-room-banned-list room) '("@ban:s")))
      (should (equal (neoment-display-name "@guest:s" "!r:s") "N@guest:s")))))

(ert-deftest neoment-encrypt-opened-room-members ()
  ;; The members fetched for an opened room do not bring back who left.
  (neoment-encrypt-test
    (neoment-room--fetch-members "!r:s")
    (neoment-encrypt-test-member "@bob:s" "leave")
    (neoment-encrypt-test-reply "/joined_members"
                                '(:ok ((joined . ((@bob:s . nil) (@carol:s . nil))))))
    (should-not (neoment-room-membership room "@bob:s"))
    (should (neoment-room-membership room "@carol:s"))))

(ert-deftest neoment-encrypt-settings-from-events ()
  (cl-flet ((event (msgs &rest props)
              (apply #'neoment-test-event "m.room.encryption"
                     :content `((algorithm . "A") (rotation_period_ms . 5)
                                (rotation_period_msgs . ,msgs))
                     props)))
    (dolist (section '(nil state))
      (neoment-encrypt-test
        (setf (neoment-room-encryption room) 'unencrypted)
        (neoment-encrypt-test-sync (event 2 :state-key "") nil section)
        (should (neoment-room-encrypted-p room))
        (should (equal (neoment-room-encryption-settings room)
                       '((algorithm . "A") (rotation_period_ms . 5)
                         (rotation_period_msgs . 2))))
        (should-not (string-match-p "rotation\\|members.complete"
                                    (neoment-json-encode (neoment-storage-cache-json))))
        ;; Old, or no state of the room.
        (neoment-events-handle-multiple room (list (event 3 :state-key "")) t)
        (neoment-events-handle room (event 4 :state-key "x"))
        (neoment-events-handle room (event 5))
        (should (= (alist-get 'rotation_period_msgs (neoment-room-encryption-settings room))
                   2)))))
  (dolist (value '("2" -1 1.5 :null t nil (1)))
    (should (equal (neoment-encryption-settings-from-content
                    `((algorithm . ,value) (rotation_period_ms . ,value)
                      (rotation_period_msgs . ,value)))
                   `((algorithm . ,(if (stringp value) value ""))))))
  (should (equal (neoment-encryption-settings-from-content "x") '((algorithm . "")))))

(ert-deftest neoment-encrypt-members-complete ()
  (neoment-encrypt-test
    (should-not (neoment-room-members-complete room))
    (setf (neoment-room-members-complete room) t)
    (neoment-encrypt-test-sync nil)
    (should (neoment-room-members-complete room))
    (neoment-encrypt-test-sync nil t)
    (should-not (neoment-room-members-complete room))))

;;;; Sending the encrypted event

(ert-deftest neoment-encrypt-send-encrypted ()
  (neoment-encrypt-test
    (let ((body "{\"ciphertext\":\"C\",\"é\":[]}") results)
      (neoment-api-send-encrypted room "!r:s" body (lambda (r) (push r results)) "T/1")
      (let ((request (car neoment-test--requests)))
        (should (eq (plist-get request :method) 'put))
        (should (string-suffix-p "/rooms/%21r%3As/send/m.room.encrypted/T%2F1"
                                 (plist-get request :url)))
        (should (equal (plist-get request :body) body))
        (should (= (plist-get request :timeout) 60)))
      (neoment-encrypt-test-reply "/send/" '(:ok ((event_id . "$1"))))
      (neoment-encrypt-test-reply "/send/" neoment-encrypt-test-500)
      (should (equal results (list neoment-encrypt-test-500 '(:ok "$1")))))))

(ert-deftest neoment-encrypt-send-encrypted-refused ()
  (neoment-encrypt-test
    (dolist (body '(nil "" "SECRET" "[]" "[\"ciphertext\"]" "{}" "{\"ciphertext\":1}"
                        "{\"body\":\"SECRET\"}" ((ciphertext . "C"))))
      (let (result)
        (neoment-api-send-encrypted room "!r:s" body (lambda (r) (setq result r)) "T")
        (should (equal result '(:error "The message was not encrypted")))))
    (neoment-remove-room "!r:s")
    (dolist (now (list nil (neoment-get-room "!r:s")))
      (let (result)
        (neoment-api-send-encrypted (or now room) (if now "!other:s" "!r:s")
                                    "{\"ciphertext\":\"C\"}" (lambda (r) (setq result r)) "T")
        (should (equal result (list :error neoment-encrypt-test-left)))))
    (should-not (neoment-encrypt-test-requests))))

(defmacro neoment-encrypt-test-token (how &rest body)
  "Run BODY with requests that wait for a token.
HOW is `stale' when they wait before they are sent, or `401' when they
are sent again after a refusal.  In BODY, (go) ends the wait."
  (declare (indent 1))
  `(let* ((waiting nil)
          (neoment-http-ensure-token-function
           (lambda (_client send _fail)
             (if (eq ,how 'stale) (push send waiting) (funcall send))))
          (neoment-http-unknown-token-function
           (lambda (_client _err _token retry _fail) (push retry waiting))))
     (cl-flet ((go ()
                 (let ((functions (reverse waiting)))
                   (should functions)
                   (setq waiting nil
                         neoment-http-ensure-token-function nil)
                   (mapc #'funcall functions))))
       ,@body)))

(defconst neoment-encrypt-test-401
  '(:error (:status 401 :errcode "M_UNKNOWN_TOKEN" :soft-logout t)))

(ert-deftest neoment-encrypt-send-encrypted-token-wait ()
  (dolist (how '(stale 401))
    (pcase-dolist (`(,change . ,stays)
                   (list (cons #'ignore t)
                         (cons (lambda () (neoment-remove-room "!r:s")) nil)
                         (cons (lambda ()
                                 (neoment-remove-room "!r:s")
                                 (neoment-get-room "!r:s"))
                               nil)))
      (neoment-encrypt-test
        (neoment-encrypt-test-token how
          (let (results)
            (neoment-api-send-encrypted room "!r:s" "{\"ciphertext\":\"C\"}"
                                        (lambda (r) (push r results)) "T")
            (when (eq how 401)
              (neoment-encrypt-test-reply "/send/" neoment-encrypt-test-401))
            (setq neoment-test--requests nil)
            (funcall change)
            (go)
            (if stays
                (should (equal (neoment-encrypt-test-sent)
                               '(("m.room.encrypted/T" . "{\"ciphertext\":\"C\"}"))))
              (should-not (neoment-encrypt-test-requests))
              (should (equal results
                             (list (list :error neoment-encrypt-test-left)))))))))))

;;;; Messages

(ert-deftest neoment-encrypt-message ()
  (neoment-encrypt-test
    (let ((echo (neoment-encrypt-test-send "héllo")))
      (should (eq (neoment-echo-state echo) 'sending))
      (should (equal (neoment-encrypt-test-sent)
                     (list (cons (concat "m.room.encrypted/" (neoment-echo-txn-id echo))
                                 "{\"ciphertext\":\"C1\"}"))))
      (should (= (length (neoment-encrypt-test-requests)) 5))
      (should-not (string-match-p "llo" (neoment-encrypt-test-printed)))
      (let ((args (car neoment-encrypt-test--commands)))
        (should (equal (alist-get 'room_id args) "!r:s"))
        (should (equal (alist-get 'event_type args) "m.room.message"))
        (should (equal (alist-get 'settings args)
                       '((algorithm . "m.megolm.v1.aes-sha2") (history_visibility . "shared"))))
        (should (multibyte-string-p (alist-get 'content args)))
        (should (equal (neoment-json-decode (alist-get 'content args))
                       (neoment-json-decode
                        (neoment-json-encode (neoment-echo-content echo))))))
      (should (equal (neoment-encrypt-test-texts) '("héllo")))
      ;; No file holds the text.
      (neoment-storage-save-session)
      (dolist (file (directory-files-recursively user-emacs-directory ""))
        (with-temp-buffer
          (insert-file-contents file)
          (should-not (string-search "héllo" (buffer-string)))))
      (neoment-encrypt-test-reply "/send/" '(:ok ((event_id . "$1"))))
      (should (eq (neoment-echo-state echo) 'sent))
      (should (equal (neoment-room-fully-read room) "$1"))
      ;; The own event comes back.
      (neoment-encrypt-test-sync
       (neoment-test-event "m.room.encrypted" :id "$1" :sender "@me:s"
                           :content '((algorithm . "m.megolm.v1.aes-sha2")
                                      (ciphertext . "C1") (session_id . "S"))
                           :unsigned `((transaction_id . ,(neoment-echo-txn-id echo)))))
      (should-not neoment-echo--list)
      (should (neoment-room-get-message room "$1"))
      (should-not neoment-test--messages))))

(ert-deftest neoment-encrypt-relations ()
  (neoment-encrypt-test
    (neoment-encrypt-test-send "a" :reply-to "$1" :reply-sender "@bob:s")
    (neoment-encrypt-test-send "b" :thread-root-id "$root")
    (should (equal (mapcar (lambda (args)
                             (alist-get 'm.relates_to
                                        (neoment-json-decode (alist-get 'content args))))
                           neoment-encrypt-test--commands)
                   (mapcar (lambda (echo)
                             (neoment-json-decode
                              (neoment-json-encode
                               (alist-get 'm.relates_to (neoment-echo-content echo)))))
                           neoment-echo--list)))
    (should (alist-get 'm.relates_to (neoment-echo-content (car neoment-echo--list))))
    (should (= (length (neoment-encrypt-test-sent)) 2))
    (should-not (string-match-p "\\$1\\|\\$root" (neoment-encrypt-test-printed)))))

(ert-deftest neoment-encrypt-members-fetched-once ()
  (neoment-encrypt-test
    (setq neoment-encrypt-test--http '(("/members" . pending)))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-send "two")
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (should-not neoment-encrypt-test--commands)
    (dolist (request (neoment-test-requests-to "/members"))
      (funcall (plist-get request :callback)
               (neoment-encrypt-test-members
                (cdar (plist-get request :query))
                (if (equal (cdar (plist-get request :query)) "join") "@me:s" "@dan:s"))))
    (should (equal (neoment-encrypt-test-texts) '("one" "two")))
    (should (equal (mapcar (lambda (request) (car (last (split-string (car request) "/"))))
                           (neoment-encrypt-test-sent))
                   (mapcar #'neoment-echo-txn-id neoment-echo--list)))
    ;; Alice and Bob left while Emacs was closed.
    (should (equal (neoment-encrypt-test-users) '("@dan:s" "@me:s")))
    (neoment-encrypt-test-send "three")
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (should (= (length (neoment-test-requests-to "/state/")) 2))))

(ert-deftest neoment-encrypt-order-with-late-facts ()
  ;; What is missing gets known while it is fetched: the order is kept.
  (neoment-encrypt-test
    (setf (neoment-room-members-complete room) t
          (neoment-room-history-visibility room) "shared")
    (setq neoment-encrypt-test--http '(("/state/m.room.encryption" . pending)))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-sync
     (neoment-test-event "m.room.encryption" :state-key ""
                         :content '((algorithm . "m.megolm.v1.aes-sha2")
                                    (rotation_period_msgs . 7))))
    (neoment-encrypt-test-send "two")
    (should-not neoment-encrypt-test--commands)
    (neoment-encrypt-test-reply "/state/" '(:ok ((algorithm . "old"))))
    (should (equal (neoment-encrypt-test-texts) '("one" "two")))
    ;; The live event is newer than the answer.
    (should (equal (alist-get 'settings (car neoment-encrypt-test--commands))
                   '((algorithm . "m.megolm.v1.aes-sha2") (rotation_period_msgs . 7)
                     (history_visibility . "shared"))))))

(ert-deftest neoment-encrypt-members-changed-during-fetch ()
  (neoment-encrypt-test
    (setq neoment-encrypt-test--http '(("/members" . pending)))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-member "@carol:s" "join")
    (neoment-encrypt-test-member "@bob:s" "leave")
    (let ((requests (neoment-test-requests-to "/members")))
      (funcall (plist-get (car requests) :callback)
               (neoment-encrypt-test-members "join" "@me:s" "@bob:s"))
      (funcall (plist-get (cadr requests) :callback)
               (neoment-encrypt-test-members "invite")))
    (should (equal (neoment-encrypt-test-users) '("@carol:s" "@me:s")))
    ;; Later events keep the list current.
    (neoment-encrypt-test-member "@carol:s" "leave")
    (neoment-encrypt-test-send "two")
    (should (equal (neoment-encrypt-test-users) '("@me:s")))
    (should (= (length (neoment-test-requests-to "/members")) 2))))

(ert-deftest neoment-encrypt-members-after-skipped-events ()
  (neoment-encrypt-test
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-sync nil)
    (neoment-encrypt-test-send "two")
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (neoment-encrypt-test-sync nil t)
    (setq neoment-encrypt-test--http
          (list (cons "/members?join" (neoment-encrypt-test-members "join" "@me:s"))))
    (neoment-encrypt-test-send "three")
    (should (= (length (neoment-test-requests-to "/members")) 4))
    (should (equal (neoment-encrypt-test-users) '("@dan:s" "@me:s")))))

(ert-deftest neoment-encrypt-skipped-events-during-fetch ()
  (neoment-encrypt-test
    (setq neoment-encrypt-test--http '(("/members" . pending)))
    (cl-flet ((answer (&rest users)
                (let ((requests (last (neoment-test-requests-to "/members") 2)))
                  (funcall (plist-get (car requests) :callback)
                           (apply #'neoment-encrypt-test-members "join" users))
                  (funcall (plist-get (cadr requests) :callback)
                           (neoment-encrypt-test-members "invite")))))
      (neoment-encrypt-test-send "one")
      (neoment-encrypt-test-sync nil t)
      ;; Sent after someone may have left: the list on its way is too old.
      (neoment-encrypt-test-send "two")
      (answer "@me:s" "@bob:s")
      (should (equal (neoment-encrypt-test-texts) '("one")))
      (should (= (length (neoment-test-requests-to "/members")) 4))
      (neoment-encrypt-test-send "three")
      (answer "@me:s")
      (should (equal (neoment-encrypt-test-texts) '("one" "two" "three")))
      (should (equal (mapcar #'neoment-encrypt-test-users neoment-encrypt-test--commands)
                     '(("@bob:s" "@me:s") ("@me:s") ("@me:s"))))
      (neoment-encrypt-test-send "four")
      (should (= (length (neoment-test-requests-to "/members")) 4)))
    (should-not neoment-encrypt--messages)))

(ert-deftest neoment-encrypt-skipped-events-during-other-fetch ()
  ;; The members were known and are not asked for by the running fetch.
  (neoment-encrypt-test
    (setf (neoment-room-members-complete room) t)
    (setq neoment-encrypt-test--http '(("/state/m.room.encryption" . pending)))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-sync nil t)
    (should-not (neoment-test-requests-to "/members"))
    (neoment-encrypt-test-reply "/state/m.room.encryption"
                                '(:ok ((algorithm . "m.megolm.v1.aes-sha2"))))
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (should (equal (neoment-encrypt-test-texts) '("one")))))

(ert-deftest neoment-encrypt-invited-members ()
  (pcase-dolist (`(,answer . ,invited)
                 `(((:ok ((history_visibility . "shared"))) . t)
                   ((:ok ((history_visibility . "invited"))) . t)
                   ((:ok ((history_visibility . "world_readable"))) . t)
                   ((:ok nil) . t)
                   (,neoment-encrypt-test-404 . t)
                   ((:ok ((history_visibility . "joined"))) . nil)))
    (neoment-encrypt-test
      (setq neoment-encrypt-test--http (list (cons "/m.room.history_visibility" answer)))
      (neoment-encrypt-test-send "one")
      (should (equal (neoment-encrypt-test-users)
                     `("@alice:s" "@bob:s" ,@(and invited '("@dan:s")) "@me:s")))))
  ;; A known one is not fetched.
  (neoment-encrypt-test
    (setf (neoment-room-history-visibility room) "joined")
    (neoment-encrypt-test-send "one")
    (should-not (neoment-test-requests-to "/m.room.history_visibility"))
    (should-not (member "@dan:s" (neoment-encrypt-test-users)))))

(ert-deftest neoment-encrypt-failed-fetch ()
  (pcase-dolist
      (`(,path ,answer ,text)
       `(("/members?join" ,neoment-encrypt-test-500
          "fetching the members failed: HTTP 500 M_UNKNOWN")
         ("/members?invite" (:error (:error "SECRET"))
          "fetching the members failed: no usable answer")
         ;; Without the user.
         ("/members?join" (:ok nil) "fetching the members failed: no usable answer")
         ("/members?join" (:ok ((chunk . (3)))) "the room could not be read")
         ("/m.room.encryption" ,neoment-encrypt-test-404
          "fetching the encryption settings failed: HTTP 404 M_NOT_FOUND")
         ("/m.room.encryption" ,neoment-encrypt-test-500
          "fetching the encryption settings failed: HTTP 500 M_UNKNOWN")
         ("/m.room.encryption" (:ok ((SECRET . "SECRET")))
          "fetching the encryption settings failed: no usable answer")
         ("/m.room.history_visibility" ,neoment-encrypt-test-500
          "fetching the history visibility failed: HTTP 500 M_UNKNOWN")
         ("/m.room.history_visibility" (:error (:status 404 :error "nginx"))
          "fetching the history visibility failed: HTTP 404")))
    (neoment-encrypt-test
      (setq neoment-encrypt-test--http (list (cons path answer)))
      (let ((echo (neoment-encrypt-test-send "one")))
        (neoment-encrypt-test-failed echo text)
        (should (string-search (concat "one\nNot sent: " text ".")
                               (neoment-room-render "!r:s")))
        (should (neoment-room-encrypted-p room))
        (should-not neoment-encrypt-test--commands)
        ;; Fetched again for the next try.
        (setq neoment-encrypt-test--http nil)
        (neoment-compose-send-echo echo)
        (should (equal (neoment-encrypt-test-texts) '("one")))
        (should (string-suffix-p (neoment-echo-txn-id echo)
                                 (caar (neoment-encrypt-test-sent))))))))

(ert-deftest neoment-encrypt-failed-fetch-fails-all ()
  (neoment-encrypt-test
    (setq neoment-encrypt-test--http '(("/members?join" . pending)))
    (let ((echoes (list (neoment-encrypt-test-send "one") (neoment-encrypt-test-send "two"))))
      (funcall (plist-get (car (neoment-test-requests-to "/members")) :callback)
               neoment-encrypt-test-500)
      (dolist (echo echoes)
        (neoment-encrypt-test-failed
         echo "fetching the members failed: HTTP 500 M_UNKNOWN")))))

(ert-deftest neoment-encrypt-fetch-cannot-start ()
  (dolist (condition '((error "SECRET") (quit)))
    (neoment-encrypt-test
      (cl-letf (((symbol-function 'neoment-http-request)
                 (lambda (&rest _) (signal (car condition) (cdr condition)))))
        (neoment-encrypt-test-send "one"))
      (neoment-encrypt-test-failed (car neoment-echo--list)
                                   "fetching the members failed: no usable answer")
      (should (zerop (hash-table-count neoment-encrypt--fetches)))
      (neoment-compose-send-echo (car neoment-echo--list))
      (should (= (length (neoment-encrypt-test-sent)) 1)))))

(ert-deftest neoment-encrypt-member-leaves-while-keys-are-sent ()
  (neoment-encrypt-test
    (setq neoment-encrypt-test--http '(("/keys/claim" . pending))
          neoment-encrypt-test--answers
          '((:ok ((requests . (((id . "1") (type . "keys_claim") (body . "{}"))))))))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-member "@bob:s" "leave")
    (neoment-encrypt-test-reply "/keys/claim" '(:ok "{}"))
    (should (equal (mapcar #'neoment-encrypt-test-users neoment-encrypt-test--commands)
                   '(("@alice:s" "@bob:s" "@dan:s" "@me:s") ("@alice:s" "@dan:s" "@me:s"))))
    (should (= (length (neoment-encrypt-test-sent)) 1))))

;; Without a recent sync response, what is known may be old.

(defun neoment-encrypt-test-know (room)
  "Make all facts of ROOM known: Alice, Bob and the user are its members."
  (setf (neoment-room-members-complete room) t
        (neoment-room-encryption-settings room) '((algorithm . "m.megolm.v1.aes-sha2"))
        (neoment-room-history-visibility room) "shared"))

(defun neoment-encrypt-test-synced (ago)
  "Make the last sync response arrive AGO seconds ago, or never when nil."
  (setf (neoment-client-synced-at neoment--client) (and ago (- (float-time) ago))))

(defun neoment-encrypt-test-answer-members (&rest joined)
  "Answer the last requests for the members with JOINED, and nobody invited."
  (let ((requests (last (neoment-test-requests-to "/members") 2)))
    (funcall (plist-get (car requests) :callback)
             (apply #'neoment-encrypt-test-members "join" joined))
    (funcall (plist-get (cadr requests) :callback)
             (neoment-encrypt-test-members "invite"))))

(ert-deftest neoment-encrypt-old-facts ()
  ;; Never synced after a restart, long ago, or a clock that was set back.
  (dolist (ago '(nil 70 7200 -3600))
    (neoment-encrypt-test
      (neoment-encrypt-test-know room)
      (neoment-encrypt-test-synced ago)
      (setq neoment-encrypt-test--http
            `(("/members?join" . ,(neoment-encrypt-test-members "join" "@me:s"))
              ("/m.room.encryption" . (:ok ((algorithm . "m.megolm.v1.aes-sha2")
                                            (rotation_period_msgs . 2))))
              ("/m.room.history_visibility" . (:ok ((history_visibility . "joined"))))))
      (neoment-encrypt-test-send "one")
      (should (= (length (neoment-encrypt-test-requests)) 5))
      ;; Neither those who left nor those invited get the key.
      (should (equal (neoment-encrypt-test-users) '("@me:s")))
      (should (equal (alist-get 'settings (car neoment-encrypt-test--commands))
                     '((algorithm . "m.megolm.v1.aes-sha2") (rotation_period_msgs . 2)
                       (history_visibility . "joined"))))
      (should (equal (neoment-room-history-visibility room) "joined"))
      (should (= (length (neoment-encrypt-test-sent)) 1))
      ;; With a sync response they are known again.
      (neoment-encrypt-test-sync nil)
      (neoment-encrypt-test-send "two")
      (should (= (length (neoment-encrypt-test-requests)) 6)))))

(ert-deftest neoment-encrypt-recent-facts ()
  (neoment-encrypt-test
    (neoment-encrypt-test-know room)
    (neoment-encrypt-test-synced 50)
    (neoment-encrypt-test-send "one")
    (should (= (length (neoment-encrypt-test-requests)) 1))))

(ert-deftest neoment-encrypt-old-facts-fetched-once ()
  (neoment-encrypt-test
    (neoment-encrypt-test-know room)
    (neoment-encrypt-test-synced 7200)
    (setq neoment-encrypt-test--http '(("/members" . pending)))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-send "two")
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (neoment-encrypt-test-answer-members "@me:s")
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (should (= (length (neoment-test-requests-to "/state/")) 2))
    (should (equal (neoment-encrypt-test-texts) '("one" "two")))
    (should (equal (neoment-encrypt-test-users) '("@me:s")))
    (should-not neoment-encrypt--messages)))

(ert-deftest neoment-encrypt-old-facts-failed-fetch ()
  (neoment-encrypt-test
    (neoment-encrypt-test-know room)
    (neoment-encrypt-test-synced nil)
    (setq neoment-encrypt-test--http
          (list (cons "/m.room.history_visibility" neoment-encrypt-test-500)))
    (let ((echo (neoment-encrypt-test-send "one")))
      (neoment-encrypt-test-failed
       echo "fetching the history visibility failed: HTTP 500 M_UNKNOWN")
      ;; What the room info and the cache show stays.
      (should (equal (neoment-room-history-visibility room) "shared"))
      ;; It is asked for again, also once sync works.
      (setq neoment-encrypt-test--http nil)
      (neoment-encrypt-test-sync nil)
      (neoment-compose-send-echo echo)
      (should (= (length (neoment-test-requests-to "/m.room.history_visibility")) 2))
      (should (= (length (neoment-encrypt-test-sent)) 1)))))

(ert-deftest neoment-encrypt-old-facts-live-event-wins ()
  (neoment-encrypt-test
    (neoment-encrypt-test-know room)
    (neoment-encrypt-test-synced nil)
    (setq neoment-encrypt-test--http '(("/state/" . pending)))
    (neoment-encrypt-test-send "one")
    ;; Also one with the value known before.
    (neoment-encrypt-test-sync
     (neoment-test-event "m.room.history_visibility" :state-key ""
                         :content '((history_visibility . "shared"))))
    (neoment-encrypt-test-sync
     (neoment-test-event "m.room.encryption" :state-key ""
                         :content '((algorithm . "m.megolm.v1.aes-sha2")
                                    (rotation_period_msgs . 7))))
    (neoment-encrypt-test-reply "/m.room.history_visibility"
                                '(:ok ((history_visibility . "joined"))))
    (neoment-encrypt-test-reply "/m.room.encryption" '(:ok ((algorithm . "old"))))
    (should (equal (alist-get 'settings (car neoment-encrypt-test--commands))
                   '((algorithm . "m.megolm.v1.aes-sha2") (rotation_period_msgs . 7)
                     (history_visibility . "shared"))))))

;; Messages wait for their turn while members leave unseen.

(ert-deftest neoment-encrypt-skipped-events-while-queued ()
  (neoment-encrypt-test
    (neoment-encrypt-test-know room)
    (setq neoment-encrypt-test--http '(("/members" . pending))
          neoment-encrypt-test--answers '(pending))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-send "two")
    (neoment-encrypt-test-sync nil t)
    ;; Sent later, but it fetches first.
    (neoment-encrypt-test-send "three")
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (funcall neoment-encrypt-test--open '(:ok ((content . "{\"ciphertext\":\"C\"}"))))
    (should (equal (neoment-encrypt-test-texts) '("one")))
    (neoment-encrypt-test-answer-members "@me:s")
    (should (equal (neoment-encrypt-test-texts) '("one" "two" "three")))
    (should (equal (mapcar #'neoment-encrypt-test-users neoment-encrypt-test--commands)
                   '(("@alice:s" "@bob:s" "@me:s") ("@me:s") ("@me:s"))))
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (should (= (length (neoment-encrypt-test-sent)) 3))
    (should-not neoment-encrypt--messages)
    (should-not (neoment-crypto--state-encryptions neoment-crypto--state))))

(ert-deftest neoment-encrypt-skipped-events-while-queued-limit ()
  ;; A busy room does not hold back a message forever.
  (neoment-encrypt-test
    (neoment-encrypt-test-know room)
    (setq neoment-encrypt-test--http '(("/members" . pending))
          neoment-encrypt-test--answers '(pending))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-send "two")
    (neoment-encrypt-test-sync nil t)
    (funcall neoment-encrypt-test--open '(:ok ((content . "{\"ciphertext\":\"C\"}"))))
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (neoment-encrypt-test-sync nil t)
    (neoment-encrypt-test-answer-members "@me:s")
    (should (equal (neoment-encrypt-test-texts) '("one" "two")))
    (should (equal (neoment-encrypt-test-users) '("@me:s")))
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (should-not (neoment-room-members-complete room))))

(ert-deftest neoment-encrypt-skipped-events-while-queued-failure ()
  (dolist (synchronous '(nil t))
    (neoment-encrypt-test
      (neoment-encrypt-test-know room)
      (setq neoment-encrypt-test--http
            (list (cons "/members" (if synchronous neoment-encrypt-test-500 'pending)))
            neoment-encrypt-test--answers '(pending))
      (neoment-encrypt-test-send "one")
      (let ((echo (neoment-encrypt-test-send "two")))
        (neoment-encrypt-test-sync nil t)
        (funcall neoment-encrypt-test--open '(:ok ((content . "{\"ciphertext\":\"C\"}"))))
        (unless synchronous
          (dolist (request (neoment-test-requests-to "/members"))
            (funcall (plist-get request :callback) neoment-encrypt-test-500)))
        (should (eq (neoment-echo-state echo) 'failed))
        (should (equal (neoment-echo-error echo)
                       "fetching the members failed: HTTP 500 M_UNKNOWN"))
        ;; The turn is free again.
        (should-not (neoment-crypto--state-encryptions neoment-crypto--state))
        (setq neoment-encrypt-test--http nil)
        (neoment-encrypt-test-send "three")
        (should (equal (neoment-encrypt-test-texts) '("one" "three")))))))

(ert-deftest neoment-encrypt-skipped-events-while-keys-are-sent ()
  (neoment-encrypt-test
    (neoment-encrypt-test-know room)
    (setq neoment-encrypt-test--http '(("/keys/claim" . pending))
          neoment-encrypt-test--answers
          '((:ok ((requests . (((id . "1") (type . "keys_claim") (body . "{}"))
                               ((id . "2") (type . "keys_claim") (body . "{}"))))))))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-sync nil t)
    (push (cons "/members?join" (neoment-encrypt-test-members "join" "@me:s"))
          neoment-encrypt-test--http)
    (push '("/members?invite" . pending) neoment-encrypt-test--http)
    (neoment-encrypt-test-reply "/keys/claim" '(:ok "{}"))
    (should (= (length neoment-encrypt-test--commands) 1))
    (neoment-encrypt-test-reply "/members" (neoment-encrypt-test-members "invite"))
    (should (equal (neoment-encrypt-test-users) '("@me:s")))
    ;; The second claim was not sent, so it may be asked for again.
    (should (= (length (neoment-test-requests-to "/keys/claim")) 1))
    (should (equal (alist-get 'done (car (last neoment-encrypt-test--commands))) []))
    (should (= (length (neoment-encrypt-test-sent)) 1))))

(ert-deftest neoment-encrypt-sleep-while-queued ()
  (neoment-encrypt-test
    (neoment-encrypt-test-know room)
    (setq neoment-encrypt-test--answers '(pending))
    (neoment-encrypt-test-send "one")
    (neoment-encrypt-test-send "two")
    (let* ((now (+ (float-time) 7200))
           (float-time (symbol-function 'float-time)))
      (cl-letf (((symbol-function 'float-time)
                 (lambda (&optional time) (if time (funcall float-time time) now))))
        (funcall neoment-encrypt-test--open '(:ok ((content . "{\"ciphertext\":\"C\"}"))))))
    (should (= (length (neoment-test-requests-to "/members")) 2))
    (should (equal (neoment-encrypt-test-texts) '("one" "two")))
    (should (= (length (neoment-encrypt-test-sent)) 2))))

(ert-deftest neoment-encrypt-quit-while-encrypting ()
  ;; `C-g' while the message is given to the helper.
  (neoment-encrypt-test
    (neoment-encrypt-test-know room)
    (let ((args (symbol-function 'neoment-encrypt--args)))
      (cl-letf (((symbol-function 'neoment-encrypt--args)
                 (lambda (message)
                   (if (string-search "one" (neoment-encrypt--message-content message))
                       (signal 'quit nil)
                     (funcall args message)))))
        (neoment-encrypt-test-failed (neoment-encrypt-test-send "one")
                                     "the message could not be prepared (quit)")
        (neoment-encrypt-test-send "two")))
    (should (equal (neoment-encrypt-test-texts) '("two")))
    (should (= (length (neoment-encrypt-test-sent)) 1))))

;; The room or the helper goes away at each step.

(defconst neoment-encrypt-test-steps
  '((facts (("/members" . pending)) nil)
    (encrypt nil (pending))
    (keys (("/keys/claim" . pending))
          ((:ok ((requests . (((id . "1") (type . "keys_claim") (body . "{}")))))))))
  "Where a message waits, as (STEP HTTP ANSWERS).")

(defun neoment-encrypt-test-go-on (step)
  "Answer what a message waits for in STEP, as if all was well."
  (pcase step
    ('facts
     (dolist (request (neoment-test-requests-to "/members"))
       (funcall (plist-get request :callback)
                (neoment-encrypt-test-members (cdar (plist-get request :query)) "@me:s"))))
    ('encrypt (funcall neoment-encrypt-test--open
                       '(:ok ((content . "{\"ciphertext\":\"C\"}")))))
    ('keys (neoment-encrypt-test-reply "/keys/claim" '(:ok "{}")))))

(ert-deftest neoment-encrypt-room-left ()
  (pcase-dolist (`(,step ,http ,answers) neoment-encrypt-test-steps)
    (dolist (rejoin '(nil encrypted unencrypted))
      (unwind-protect
          (neoment-encrypt-test
            (setq neoment-encrypt-test--http http
                  neoment-encrypt-test--answers (copy-sequence answers))
            (let ((echo (neoment-encrypt-test-send "SECRET")) results)
              (cl-letf (((symbol-function 'neoment-compose--echo-result)
                         (lambda (_ result) (push result results))))
                (neoment-remove-room "!r:s")
                (when rejoin
                  (setf (neoment-room-encryption (neoment-get-room "!r:s")) rejoin))
                (let ((count (length (neoment-encrypt-test-requests))))
                  (neoment-encrypt-test-go-on step)
                  (should (= (length (neoment-encrypt-test-requests)) count))))
              (should echo)
              (should (equal results (list (list :error neoment-encrypt-test-left))))
              (should-not neoment-encrypt--messages)
              (with-current-buffer "*neoment-unsent*"
                (should (string-search "SECRET" (buffer-string))))))
        (when (get-buffer "*neoment-unsent*") (kill-buffer "*neoment-unsent*"))))))

(ert-deftest neoment-encrypt-helper-gone ()
  (pcase-dolist (`(,step ,http ,answers) neoment-encrypt-test-steps)
    (dolist (end (list #'neoment-crypto-stop
                       (lambda () (neoment-crypto-stop) (neoment-encrypt-test-ready))
                       ;; It crashed and starts again.
                       (lambda ()
                         (setq neoment-crypto--state (neoment-crypto--state-create))
                         (neoment-crypto--status-changed))))
      (neoment-encrypt-test
        (setq neoment-encrypt-test--http http
              neoment-encrypt-test--answers (copy-sequence answers))
        (let ((echoes (list (neoment-encrypt-test-send "one")
                            (neoment-encrypt-test-send "two"))))
          (funcall end)
          (dolist (echo echoes)
            (neoment-encrypt-test-failed echo neoment-encrypt-test-stopped))
          ;; A late answer changes nothing.
          (let ((count (length (neoment-encrypt-test-requests))))
            (neoment-encrypt-test-go-on step)
            (should (= (length (neoment-encrypt-test-requests)) count)))
          (dolist (echo echoes)
            (neoment-encrypt-test-failed echo neoment-encrypt-test-stopped))
          ;; They can be sent again.
          (setq neoment-encrypt-test--http nil)
          (neoment-encrypt-test-ready)
          (mapc #'neoment-compose-send-echo echoes)
          (should (equal (mapcar #'car (neoment-encrypt-test-sent))
                         (mapcar (lambda (echo)
                                   (concat "m.room.encrypted/" (neoment-echo-txn-id echo)))
                                 echoes))))))))

(ert-deftest neoment-encrypt-session-ends ()
  (pcase-dolist (`(,step ,http ,answers) neoment-encrypt-test-steps)
    (dolist (end (list (lambda () (neoment-client-reset "https://hs.example"))
                       #'neoment-http-shutdown))
      (unwind-protect
          (neoment-encrypt-test
            (setq neoment-encrypt-test--http http
                  neoment-encrypt-test--answers (copy-sequence answers))
            (neoment-encrypt-test-send "SECRET")
            (funcall end)
            (let ((count (length (neoment-encrypt-test-requests))))
              (neoment-encrypt-test-go-on step)
              (should (= (length (neoment-encrypt-test-requests)) count)))
            (should-not neoment-encrypt--messages)
            (should (zerop (hash-table-count neoment-encrypt--fetches)))
            (should-not (string-search "not sent" (format "%S" neoment-test--messages)))
            (unless (eq end #'neoment-http-shutdown)
              (with-current-buffer "*neoment-unsent*"
                (should (string-search "SECRET" (buffer-string))))))
        (when (get-buffer "*neoment-unsent*") (kill-buffer "*neoment-unsent*"))))))

;;;; Rooms that turn out to be encrypted

(ert-deftest neoment-encrypt-unknown-room ()
  (neoment-encrypt-test
    (setf (neoment-room-encryption room) nil)
    (setq neoment-encrypt-test--http '(("/state/m.room.encryption" . pending)))
    (let ((echo (neoment-encrypt-test-send "SECRET")))
      (should (= (length (neoment-encrypt-test-requests)) 1))
      (setq neoment-encrypt-test--http nil)
      (neoment-encrypt-test-reply "/state/" '(:ok ((algorithm . "m.megolm.v1.aes-sha2"))))
      (should (eq (neoment-echo-state echo) 'sending))
      (should (equal (neoment-encrypt-test-sent)
                     (list (cons (concat "m.room.encrypted/" (neoment-echo-txn-id echo))
                                 "{\"ciphertext\":\"C1\"}")))))))

(ert-deftest neoment-encrypt-room-encrypted-during-token-wait ()
  (dolist (how '(stale 401))
    (dolist (status '(ready off))
      (neoment-encrypt-test
        (setf (neoment-room-encryption room) 'unencrypted)
        (neoment-encrypt-test-token how
          (let ((echo (neoment-encrypt-test-send "SECRET")))
            (when (eq how 401)
              (neoment-encrypt-test-reply "/send/" neoment-encrypt-test-401))
            (setq neoment-test--requests nil)
            (neoment-encrypt-test-sync
             (neoment-test-event "m.room.encryption" :state-key ""
                                 :content '((algorithm . "m.megolm.v1.aes-sha2"))))
            (when (eq status 'off) (neoment-crypto-stop))
            (go)
            (if (eq status 'off)
                (neoment-encrypt-test-failed
                 echo "This room is encrypted; sending needs the encryption helper")
              (should (eq (neoment-echo-state echo) 'sending))
              (should (equal (neoment-encrypt-test-sent)
                             (list (cons (concat "m.room.encrypted/"
                                                 (neoment-echo-txn-id echo))
                                         "{\"ciphertext\":\"C1\"}")))))
            (should-not (string-search "SECRET" (neoment-encrypt-test-printed)))))))))

(ert-deftest neoment-encrypt-unencrypted-room ()
  (neoment-encrypt-test
    (setf (neoment-room-encryption room) 'unencrypted)
    (neoment-encrypt-test-send "hello")
    (should (= (length (neoment-encrypt-test-requests)) 1))
    (should (string-search "/send/m.room.message/"
                           (plist-get (car neoment-test--requests) :url)))
    (should-not neoment-encrypt-test--commands)))

;;;; What may be sent

(ert-deftest neoment-encrypt-files-of-content ()
  (let ((edit '(m.relates_to . ((rel_type . "m.replace") (event_id . "$1")))))
    (pcase-dolist (`(,type . ,content)
                   `(("m.room.message" (msgtype . "m.text") (body . "x"))
                     ("m.room.message" (msgtype . "m.emote") (body . "x"))
                     ("m.room.message" (msgtype . "m.text")
                      (m.relates_to . ((m.in_reply_to . ((event_id . "$1"))))))
                     ("m.room.message" (msgtype . "m.text") ,edit
                      (m.new_content . ((msgtype . "m.text") (body . "x"))))
                     ("m.sticker" (body . "x") (url . "mxc://s/a"))
                     ("m.reaction" (m.relates_to . ((key . "x"))))
                     ("m.poll.response" (m.selections . ["a"]))
                     ("m.poll.end" (m.text . [((body . "x"))]))))
      (should-not (neoment-encrypt-plain-file-p type content))
      (should-not (neoment-encrypt--file-key-p type content)))
    (pcase-dolist (`(,source ,plain ,key)
                   '((((url . "mxc://s/a")) t nil)
                     (((file . ((url . "mxc://s/a")))) nil t)
                     (((file . ((url . "x"))) (info . ((thumbnail_file . ((url . "x")))))) nil t)
                     (((url . "x") (info . ((thumbnail_url . "x")))) t nil)
                     (((url . "x") (info . ((thumbnail_file . ((url . "x")))))) t t)))
      (dolist (content `(((msgtype . "m.image") ,@source)
                         ((msgtype . "m.text") ,edit
                          (m.new_content . ((msgtype . "m.image") ,@source)))))
        (should (eq (and (neoment-encrypt-plain-file-p "m.room.message" content) t) plain))
        (should (eq (and (neoment-encrypt--file-key-p "m.room.message" content) t) key))))))

(ert-deftest neoment-encrypt-attachment-refused ()
  (neoment-encrypt-test
    (dolist (attachment '((:url "mxc://s/a" :mimetype "image/png" :filename "SECRET.png")
                          (:url "mxc://s/a" :filename "SECRET.txt")))
      (let ((echo (neoment-encrypt-test-send "SECRET" :attachment attachment)))
        (neoment-encrypt-test-failed echo neoment-encrypt-test-refusal)))
    (dolist (content '(((url . "mxc://s/a")) ((m.new_content . ((url . "mxc://s/a"))))))
      (let (result)
        (neoment-encrypt-send-event "!r:s" "m.room.message" content
                                    (lambda (r) (setq result r)))
        (should (equal result (list :error neoment-encrypt-test-refusal)))))
    (should-not (neoment-encrypt-test-requests))
    (should-not neoment-encrypt-test--commands)
    ;; Sending it again.
    (setq neoment-test--messages nil)
    (neoment-encrypt-test-goto (neoment-echo-txn-id (car neoment-echo--list)))
    (neoment-encrypt-test-press "y")
    (should (equal neoment-test--messages
                   (list (concat "[Neoment] " neoment-encrypt-test-refusal))))
    (should (eq (neoment-echo-state (car neoment-echo--list)) 'failed))
    (should-not (neoment-encrypt-test-requests))))

(defun neoment-encrypt-test-attachment (&optional thumbnail)
  "Return the compose attachment of an encrypted file named SECRET.png.
THUMBNAIL is the encryption of its thumbnail, t for the one of the file."
  `( :type image :url "mxc://s/a" :filename "SECRET.png" :mimetype "image/png" :size 7
     :encryption ,neoment-test-encryption
     ,@(and thumbnail
            `(:thumbnail (:mxc-url "mxc://s/t" :encryption ,neoment-test-encryption)))))

(defun neoment-encrypt-test-hides-file ()
  "Check that no request, error or message holds a file, its key or caption."
  (let ((shown (format "%S %S %S %S" (neoment-encrypt-test-printed) neoment-test--messages
                       neoment-encrypt-test--shown
                       (mapcar #'neoment-echo-error neoment-echo--list))))
    (dolist (text (list "SECRET" "mxc://s/" (plist-get neoment-test-encryption :key)))
      (should-not (string-search text shown)))))

(ert-deftest neoment-encrypt-attachment-sent ()
  (dolist (edit '(nil t))
    (dolist (thumbnail '(nil t))
      (neoment-encrypt-test
        (neoment-encrypt-test-send "SECRET" :thread-root-id (and (not edit) "$root")
                                   :replace (and edit "$1")
                                   :attachment (neoment-encrypt-test-attachment thumbnail))
        (should (= (length (neoment-encrypt-test-sent)) 1))
        (should (string-prefix-p "m.room.encrypted/" (caar (neoment-encrypt-test-sent))))
        (should-not (neoment-test-requests-to "/upload"))
        (neoment-encrypt-test-hides-file)
        (let* ((content (neoment-json-decode
                         (alist-get 'content (car neoment-encrypt-test--commands))))
               (part (if edit (alist-get 'm.new_content content) content)))
          (should (equal (alist-get 'file part) (neoment-test-file "mxc://s/a")))
          (should-not (assq 'url part))
          (when edit (should-not (assq 'file content))))))))

(ert-deftest neoment-encrypt-attachment-shown ()
  (neoment-encrypt-test
    (let* ((echo (neoment-encrypt-test-send "a caption"
                                            :attachment (neoment-encrypt-test-attachment)))
           (attachment (neoment-message-attachment (neoment-echo-message echo))))
      (should (equal (plist-get attachment :mxc-url) "mxc://s/a"))
      (should (equal (plist-get attachment :encryption) neoment-test-encryption))
      (neoment-room-render-buffer)
      (should (string-search "Image: SECRET.png" (buffer-string)))
      (should (string-search "a caption" (buffer-string))))))

(ert-deftest neoment-encrypt-attachment-send-again ()
  (neoment-encrypt-test
    (let ((echo (neoment-encrypt-test-send "SECRET"
                                           :attachment (neoment-encrypt-test-attachment))))
      (neoment-encrypt-test-reply "/send/" '(:error (:error "Timeout")))
      (neoment-encrypt-test-goto (neoment-echo-txn-id echo))
      (neoment-encrypt-test-press "y")
      (should (equal (mapcar #'car (neoment-encrypt-test-sent))
                     (make-list 2 (concat "m.room.encrypted/" (neoment-echo-txn-id echo)))))
      (pcase-let ((`(,one ,two) neoment-encrypt-test--commands))
        (should (equal (alist-get 'content one) (alist-get 'content two))))
      (should-not (neoment-test-requests-to "/upload"))
      (neoment-encrypt-test-hides-file))))

;; The room is not known to be encrypted.
(ert-deftest neoment-encrypt-file-key-never-plaintext ()
  (dolist (status '(ready off))
    (dolist (encryption '(unencrypted nil left))
      (dolist (answer `(,neoment-encrypt-test-404 ,neoment-encrypt-test-500
                        (:ok ((algorithm . "m.megolm.v1.aes-sha2")))))
        (dolist (content
                 (let ((file `(file . ,(neoment-test-file "mxc://s/a")))
                       (preview `(info . ((thumbnail_file
                                           . ,(neoment-test-file "mxc://s/t"))))))
                   `((,file (body . "SECRET"))
                     ((url . "mxc://s/a") ,preview)
                     ((body . "SECRET") (m.new_content . (,file)))
                     ((body . "SECRET") (m.new_content . ((url . "mxc://s/a") ,preview))))))
          (ert-info ((format "%s %s %S %S" status encryption answer content))
            (neoment-encrypt-test
              (when (eq encryption 'left)
                (neoment-remove-room "!r:s")
                (setq room (neoment-get-room "!r:s")))
              (setf (neoment-room-encryption room) (and (not (eq encryption 'left)) encryption))
              (when (eq status 'off) (neoment-crypto-stop))
              (push (cons "/m.room.encryption" answer) neoment-encrypt-test--http)
              (let (results)
                (neoment-encrypt-send-event "!r:s" "m.room.message" content
                                            (lambda (result) (push result results)))
                (should-not (neoment-test-requests-to "/m.room.message/"))
                (neoment-encrypt-test-hides-file)
                (if (and (eq status 'ready) (plist-get answer :ok))
                    (should (string-prefix-p "m.room.encrypted/"
                                             (caar (neoment-encrypt-test-sent))))
                  (should-not (neoment-encrypt-test-sent))
                  (should (= (length results) 1))
                  (should (stringp (plist-get (car results) :error))))))))))))

(ert-deftest neoment-encrypt-attachment-after-rejoin ()
  (neoment-encrypt-test
    (let ((echo (neoment-encrypt-test-send "SECRET"
                                           :attachment (neoment-encrypt-test-attachment))))
      (neoment-encrypt-test-reply "/send/" '(:error (:error "Timeout")))
      (setf (neoment-room-encryption room) nil)
      (setq neoment-test--requests nil
            neoment-encrypt-test--http
            `(("/m.room.encryption" . ,neoment-encrypt-test-404)))
      (setf (neoment-room-encryption-settings room) nil)
      (neoment-encrypt-test-goto (neoment-echo-txn-id echo))
      (neoment-encrypt-test-press "y")
      (should-not (neoment-encrypt-test-sent))
      (should (eq (neoment-echo-state echo) 'failed))
      (should (string-search "HTTP 404" (neoment-echo-error echo)))
      (neoment-encrypt-test-hides-file))))

(ert-deftest neoment-encrypt-two-send-functions ()
  ;; Only the functions of neoment-http.el that check the room make a
  ;; path to send an event.
  (let ((directory (file-name-directory (locate-library "neoment-http.el")))
        (found nil))
    (dolist (file (directory-files directory t "\\`neoment.*\\.el\\'"))
      (with-temp-buffer
        (insert-file-contents file)
        (emacs-lisp-mode)
        (while (re-search-forward "\"send\"\\|/send\\(?:/\\|\"\\)" nil t)
          (push (list (file-name-nondirectory file)
                      (save-excursion
                        (beginning-of-defun)
                        (nth 1 (read (current-buffer)))))
                found))))
    (should (equal (reverse found)
                   '(("neoment-http.el" neoment-api-send-event)
                     ("neoment-http.el" neoment-api-send-encrypted))))))

(ert-deftest neoment-encrypt-one-plaintext-caller ()
  ;; Whatever else sends an event has to go through the pipeline.
  (let ((directory (file-name-directory (locate-library "neoment-http.el")))
        (found nil))
    (dolist (file (directory-files directory t "\\`neoment.*\\.el\\'"))
      (with-temp-buffer
        (insert-file-contents file)
        (emacs-lisp-mode)
        (while (re-search-forward "\\_<neoment-api-send-event\\_>" nil t)
          ;; Not the names in docstrings and comments.
          (unless (nth 8 (syntax-ppss))
            (push (file-name-nondirectory file) found)))))
    ;; The definition and the call.
    (should (equal (reverse found) '("neoment-encrypt.el" "neoment-http.el")))))

;;;; Never plaintext

(defconst neoment-encrypt-test-failures
  (let ((claim '(:ok ((requests . (((id . "1") (type . "keys_claim") (body . "{}")))))))
        (fails (lambda (path answer)
                 (lambda (_room) (push (cons path answer) neoment-encrypt-test--http)))))
    `(;; The helper.
      (off . ,(lambda (_) (neoment-crypto-stop)))
      (starting . ,(lambda (_) (setq neoment-crypto--state (neoment-crypto--state-create))))
      (other-answers
       . ,(lambda (_)
            (setq neoment-encrypt-test--answers
                  '((:ok ((content . "{\"body\":\"SECRET\"}")))
                    (:ok ((content . "SECRET")))))))
      (garbage . ,(lambda (_) (setq neoment-encrypt-test--answers '((:ok "SECRET") (:ok nil)))))
      ,@(mapcar (lambda (code)
                  (cons code (lambda (_)
                               (setq neoment-encrypt-test--answers
                                     (make-list 2 `(:error (:error "SECRET" :code ,code)))))))
                '("bad_request" "unsupported_algorithm" nil))
      (endless . ,(lambda (_) (setq neoment-encrypt-test--answers (make-list 40 claim))))
      (lisp-error
       . ,(lambda (_)
            (setq neoment-encrypt-test--answers
                  (make-list 2 '(:ok ((requests . (("SECRET" . "SECRET")))))))))
      (device-check
       . ,(lambda (_)
            (setf (neoment-crypto--state-checked neoment-crypto--state) nil)
            (push (cons "/whoami" neoment-encrypt-test-500) neoment-encrypt-test--http)))
      ;; Key requests.
      ,@(cl-loop
         for (kind path) in '(("keys_upload" "/keys/upload") ("keys_query" "/keys/query")
                              ("keys_claim" "/keys/claim") ("to_device" "/sendToDevice/"))
         append
         (cl-loop
          for answer in (list neoment-encrypt-test-500 '(:error (:error "SECRET")))
          collect
          (cons kind
                (let ((kind kind) (path path) (answer answer))
                  (lambda (_)
                    (setq neoment-encrypt-test--answers
                          (make-list 2 `(:ok ((requests . (((id . "1") (type . ,kind)
                                                            (event_type . "x")
                                                            (body . "{}"))))))))
                    (push (cons path answer) neoment-encrypt-test--http))))))
      ;; Facts of the room.
      (members . ,(funcall fails "/members" neoment-encrypt-test-500))
      (settings . ,(funcall fails "/m.room.encryption" neoment-encrypt-test-404))
      (visibility . ,(funcall fails "/m.room.history_visibility" neoment-encrypt-test-500))
      ;; The event itself.
      (send . ,(funcall fails "/send/" '(:error (:status 500 :error "no"))))
      (network . ,(funcall fails "/send/" '(:error (:error "Network error"))))
      ;; Known as something else before.
      (unknown . ,(lambda (room)
                    (setf (neoment-room-encryption room) nil)
                    (push (cons "/members" neoment-encrypt-test-500)
                          neoment-encrypt-test--http)))
      (old-sync . ,(lambda (room)
                     (setf (neoment-room-encryption room) 'unencrypted
                           (neoment-client-synced-at neoment--client) (- (float-time) 7200))
                     (neoment-crypto-stop)))))
  "Reasons a message fails, as (NAME . FUNCTION).
FUNCTION is called with the room before the message is sent.")

(ert-deftest neoment-encrypt-never-plaintext ()
  (pcase-dolist (`(,name . ,prepare) neoment-encrypt-test-failures)
    (ert-info ((format "%s" name))
      (neoment-encrypt-test
          (funcall prepare room)
          (let ((echo (neoment-encrypt-test-send "SECRET")))
            (cl-flet ((check ()
                        (should (eq (neoment-echo-state echo) 'failed))
                        (should-not neoment-encrypt--messages)
                        (should-not (neoment-test-requests-to "/m.room.message/"))
                        (unless (memq name '(send network))
                          (should-not (neoment-encrypt-test-sent)))
                        (dolist (shown (list (neoment-encrypt-test-printed)
                                             neoment-test--messages
                                             neoment-encrypt-test--shown
                                             (neoment-echo-error echo)))
                          (should-not (string-search "SECRET" (format "%S" shown))))))
              (check)
              (neoment-compose-send-echo echo)
              (check)))))))

(ert-deftest neoment-encrypt-unusable-content ()
  ;; It cannot be encoded.
  (neoment-encrypt-test
    (let (results)
      (dotimes (_ 2)
        (neoment-encrypt-send-event "!r:s" "m.room.message"
                                    '((msgtype . "m.text") (body . "SECRET\377"))
                                    (lambda (result) (push result results)) "T"))
      (should (equal results
                     (make-list 2 '(:error "the message could not be encoded"))))
      (should-not (neoment-encrypt-test-sent))
      (should-not neoment-encrypt-test--commands)
      (should-not neoment-encrypt--messages)
      (should-not (string-search "SECRET" (format "%S %S" neoment-test--messages
                                                  neoment-encrypt-test--shown))))))

;;;; Edits, stickers, reactions, votes and poll ends

(defconst neoment-encrypt-test-kinds
  '((edit "m.room.message" "m.replace" "$m" "Error sending message: ")
    (sticker "m.sticker" "m.thread" "$m" "Sticker not sent: ")
    (reaction "m.reaction" "m.annotation" "$m" "Error sending reaction: ")
    (vote "m.poll.response" "m.reference" "$p" "Error sending vote: ")
    (end "m.poll.end" "m.reference" "$p" "Error ending poll: "))
  "What is sent besides new messages, as (KIND TYPE REL-TYPE TARGET ERROR).
ERROR is the start of what is shown when it fails.")

(defun neoment-encrypt-test-add-targets (room)
  "Add to ROOM a message and a poll of the user, with a reaction and a vote."
  (neoment-events-handle-multiple
   room
   (list
    (neoment-test-event "m.room.message" :id "$m" :sender "@me:s"
                        :content '((msgtype . "m.text") (body . "mine")))
    (neoment-test-event "m.reaction" :id "$r" :sender "@bob:s"
                        :content '((m.relates_to . ((rel_type . "m.annotation")
                                                    (event_id . "$m") (key . "mxc://s/e")))
                                   (shortcode . "SECRET")))
    (neoment-test-event
     "m.poll.start" :id "$p" :sender "@me:s"
     :content '((m.poll . ((question . ((m.text . (((body . "Lunch?"))))))
                           (kind . "m.disclosed")
                           (answers . (((m.id . "SECRET")
                                        (m.text . (((body . "SECRET pizza")))))))))))
    (neoment-test-event "m.poll.response" :id "$v" :sender "@bob:s"
                        :content '((m.relates_to . ((rel_type . "m.reference")
                                                    (event_id . "$p")))
                                   (m.selections . ("SECRET")))))))

(defun neoment-encrypt-test-do (kind)
  "Do what sends an event of KIND, with SECRET in its content.
Return the compose buffer of an edit."
  (pcase kind
    ('edit
     (neoment-encrypt-test-goto "$m")
     (neoment-encrypt-test-press "e")
     (let ((compose (car (neoment-encrypt-test-compose-buffers))))
       (with-current-buffer compose
         (erase-buffer)
         (insert "SECRET")
         (neoment-compose-send-and-close))
       compose))
    ('sticker
     (neoment-compose-send-sticker "!r:s" '(:url "mxc://s/a" :body "SECRET")
                                   :thread-root-id "$m"))
    ('reaction
     (neoment-encrypt-test-goto "$m")
     (goto-char (prop-match-beginning (text-property-search-forward 'neoment-reaction)))
     (neoment-encrypt-test-press "RET"))
    ('vote
     (neoment-encrypt-test-goto "$p")
     (search-forward "SECRET pizza")
     (backward-char)
     (neoment-encrypt-test-press "RET"))
    ('end
     (neoment-encrypt-test-goto "$p")
     (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
       (neoment-room-poll-end)))))

(defmacro neoment-encrypt-test-each-kind (&rest body)
  "Run BODY as `neoment-encrypt-test' for each of `neoment-encrypt-test-kinds'.
`kind', `type', `rel-type', `target' and `prefix' are its parts."
  (declare (indent 0))
  `(pcase-dolist (`(,kind ,type ,rel-type ,target ,prefix) neoment-encrypt-test-kinds)
     (ignore type rel-type target prefix)
     (ert-info ((format "%s" kind))
       (neoment-encrypt-test
         (neoment-encrypt-test-add-targets room)
         ,@body))))

(defun neoment-encrypt-test-should-relate (content rel-type target)
  "Check that the relation of CONTENT is REL-TYPE to TARGET."
  (let ((relates (alist-get 'm.relates_to content)))
    (should (equal (alist-get 'rel_type relates) rel-type))
    (should (equal (alist-get 'event_id relates) target))
    (when (equal rel-type "m.annotation")
      (should (equal (alist-get 'key relates) "mxc://s/e")))))

(defun neoment-encrypt-test-should-be-encrypted (type rel-type target)
  "Check that one event of TYPE was sent, encrypted.
It has the relation REL-TYPE to TARGET."
  (let ((sent (neoment-encrypt-test-sent))
        (args (car neoment-encrypt-test--commands)))
    (should (= (length sent) 1))
    (should (string-prefix-p "m.room.encrypted/" (caar sent)))
    (should (= (length neoment-encrypt-test--commands) 1))
    (should (equal (alist-get 'event_type args) type))
    (should (string-search "SECRET" (alist-get 'content args)))
    (neoment-encrypt-test-should-relate (neoment-json-decode (alist-get 'content args))
                                        rel-type target)
    (neoment-encrypt-test-should-hide)))

(defun neoment-encrypt-test-should-hide ()
  "Check that no request and no message has the text SECRET."
  (dolist (shown (list (neoment-encrypt-test-printed) neoment-test--messages
                       neoment-encrypt-test--shown))
    (should-not (string-search "SECRET" (format "%S" shown)))))

(defun neoment-encrypt-test-shown-p (text)
  "Return non-nil when a message starting with TEXT was shown."
  (seq-some (lambda (message) (string-prefix-p (concat "[Neoment] " text) message))
            neoment-test--messages))

(defun neoment-encrypt-test-own-records (room key)
  "Return the records of the user in KEY of the poll of ROOM."
  (seq-filter (lambda (record) (equal (plist-get record :sender) "@me:s"))
              (plist-get (neoment-message-poll (neoment-room-get-message room "$p")) key)))

(ert-deftest neoment-encrypt-kinds ()
  (neoment-encrypt-test-each-kind
    (let* (;; The helper leaves the relation in the clear.
           (clear (neoment-json-encode
                   `((ciphertext . "C")
                     (m.relates_to . ((rel_type . ,rel-type) (event_id . ,target)
                                      (key . "mxc://s/e"))))))
           (compose (progn
                      (setq neoment-encrypt-test--answers `((:ok ((content . ,clear)))))
                      (neoment-encrypt-test-do kind))))
      (neoment-encrypt-test-should-be-encrypted type rel-type target)
      (should (equal (cdar (neoment-encrypt-test-sent)) clear))
      (when (eq kind 'vote)
        (should (neoment-encrypt-test-own-records room :responses)))
      (neoment-encrypt-test-reply "/send/" '(:ok ((event_id . "$new"))))
      (should-not (neoment-encrypt-test-shown-p prefix))
      (pcase kind
        ('edit (should-not (buffer-live-p compose)))
        ('vote (should (equal (plist-get (car (neoment-encrypt-test-own-records
                                               room :responses))
                                         :event-id)
                              "$new")))
        ('end (should (neoment-encrypt-test-own-records room :ends)))))))

(ert-deftest neoment-encrypt-kinds-never-plaintext ()
  (pcase-dolist (`(,name . ,prepare) neoment-encrypt-test-failures)
    (ert-info ((format "%s" name))
      (neoment-encrypt-test-each-kind
        (when (eq kind 'vote)
          ;; An earlier vote comes back.
          (neoment-events-handle
           room (neoment-test-event "m.poll.response" :id "$own" :sender "@me:s"
                                    :content '((m.relates_to . ((rel_type . "m.reference")
                                                                (event_id . "$p")))
                                               (m.selections . nil)))))
        (let ((compose nil) (attempt nil))
          (when (eq kind 'edit)
            ;; Opened while everything was well.
            (neoment-encrypt-test-goto "$m")
            (neoment-encrypt-test-press "e")
            (setq compose (car (neoment-encrypt-test-compose-buffers)))
            (with-current-buffer compose
              (erase-buffer)
              (insert "SECRET")))
          (funcall prepare room)
          (dotimes (_ (if (eq kind 'edit) 2 1))
            (setq neoment-test--messages nil)
            (if compose
                (with-current-buffer compose (neoment-compose-send-and-close))
              (neoment-encrypt-test-do kind))
            (should (or (neoment-encrypt-test-shown-p prefix)
                        (and (memq name '(off starting old-sync))
                             (neoment-encrypt-test-shown-p "This room is encrypted"))))
            (should-not neoment-encrypt--messages)
            (dolist (sent (neoment-encrypt-test-sent))
              (should (memq name '(send network)))
              (should (string-prefix-p "m.room.encrypted/" (car sent))))
            (neoment-encrypt-test-should-hide)
            (when compose
              (with-current-buffer compose
                (should-not buffer-read-only)
                (should (equal (buffer-string) "SECRET"))
                ;; The transaction id is used again.
                (if attempt
                    (should (equal attempt neoment-compose--attempt))
                  (setq attempt (copy-tree neoment-compose--attempt))))))
          (when (and compose (memq name '(send network)))
            (let ((sent (neoment-encrypt-test-sent)))
              (should (= (length sent) 2))
              (should (equal (caar sent) (caadr sent)))
              (should-not (equal (cdar sent) (cdadr sent)))))
          (when (eq kind 'vote)
            (should (equal (mapcar (lambda (record) (plist-get record :event-id))
                                   (neoment-encrypt-test-own-records room :responses))
                           '("$own"))))
          (should-not (neoment-encrypt-test-own-records room :ends)))))))

(ert-deftest neoment-encrypt-kinds-helper-crashes ()
  (neoment-encrypt-test-each-kind
    (setq neoment-encrypt-test--answers (list 'pending))
    (let ((compose (neoment-encrypt-test-do kind)))
      (should neoment-encrypt-test--open)
      (setq neoment-crypto--state (neoment-crypto--state-create))
      (neoment-crypto--status-changed)
      (should (neoment-test-message-p (concat prefix neoment-encrypt-test-stopped)))
      (should-not (neoment-encrypt-test-sent))
      (neoment-encrypt-test-should-hide)
      (should-not (neoment-encrypt-test-own-records room :responses))
      (should-not (neoment-encrypt-test-own-records room :ends))
      (when (eq kind 'edit)
        (with-current-buffer compose
          (should-not buffer-read-only)
          (should (equal (buffer-string) "SECRET")))))))

(ert-deftest neoment-encrypt-kinds-in-unknown-room ()
  (neoment-encrypt-test-each-kind
    (setf (neoment-room-encryption room) nil)
    (setq neoment-encrypt-test--http '(("/state/m.room.encryption" . pending)))
    (neoment-encrypt-test-do kind)
    (should-not (neoment-encrypt-test-sent))
    (setq neoment-encrypt-test--http nil)
    (neoment-encrypt-test-reply "/state/" '(:ok ((algorithm . "m.megolm.v1.aes-sha2"))))
    (neoment-encrypt-test-should-be-encrypted type rel-type target)))

(ert-deftest neoment-encrypt-kinds-encrypted-during-token-wait ()
  (dolist (how '(stale 401))
    (dolist (status '(ready off))
      (neoment-encrypt-test-each-kind
        (setf (neoment-room-encryption room) 'unencrypted)
        (neoment-encrypt-test-token how
          (neoment-encrypt-test-do kind)
          (when (eq how 401)
            (neoment-encrypt-test-reply "/send/" neoment-encrypt-test-401))
          (setq neoment-test--requests nil)
          (neoment-encrypt-test-sync
           (neoment-test-event "m.room.encryption" :state-key ""
                               :content '((algorithm . "m.megolm.v1.aes-sha2"))))
          (when (eq status 'off) (neoment-crypto-stop))
          (go)
          (if (eq status 'ready)
              (neoment-encrypt-test-should-be-encrypted type rel-type target)
            (should (neoment-encrypt-test-shown-p
                     (concat prefix "This room is encrypted; sending")))
            (should-not (neoment-encrypt-test-sent))
            (neoment-encrypt-test-should-hide)))))))

(ert-deftest neoment-encrypt-kinds-in-unencrypted-room ()
  (neoment-encrypt-test-each-kind
    (setf (neoment-room-encryption room) 'unencrypted)
    (neoment-encrypt-test-do kind)
    (let* ((sent (neoment-encrypt-test-sent))
           (content (neoment-json-encode (cdar sent))))
      (should (= (length sent) 1))
      (should (string-prefix-p (concat type "/") (caar sent)))
      (should (string-search "SECRET" content))
      (neoment-encrypt-test-should-relate (neoment-json-decode content) rel-type target))
    (should-not neoment-encrypt-test--commands)))

;;;; Commands

(defconst neoment-encrypt-test-not-ready
  '((missing . "This room is encrypted; sending needs the encryption helper (M-x neoment-crypto-install)")
    (missing-own . "This room is encrypted; sending needs the encryption helper")
    (starting . "This room is encrypted and encryption is still starting")
    (off . "This room is encrypted and encryption is off"))
  "What is shown when no helper is ready.")

(defmacro neoment-encrypt-test-status (status &rest body)
  "Run BODY as `neoment-encrypt-test' with STATUS, or a ready helper for `ready'."
  (declare (indent 1))
  `(neoment-encrypt-test
     (let ((neoment-crypto-program (pcase ,status
                                     ('missing "neoment-crypto")
                                     ('missing-own "neoment-no-such-program")
                                     (_ "sh"))))
       (pcase ,status
         ('ready nil)
         ('starting (setf (neoment-crypto--state-ready-since neoment-crypto--state) nil))
         (_ (setq neoment-crypto--state nil)))
       (cl-letf* ((find (symbol-function 'executable-find))
                  ((symbol-function 'executable-find)
                   (lambda (name &rest args)
                     (and (not (equal name "neoment-crypto")) (apply find name args)))))
         ,@body))))

(ert-deftest neoment-encrypt-commands ()
  (dolist (key '("RET" "r" "t"))
    (dolist (status '(ready missing missing-own starting off))
      (ert-info ((format "Key %s, %s" key status))
        (neoment-encrypt-test-status status
          (neoment-events-handle
           room (neoment-test-event "m.room.encrypted" :id "$m"
                                    :content '((algorithm . "m.megolm.v1.aes-sha2")
                                               (ciphertext . "x") (session_id . "S"))))
          (neoment-encrypt-test-goto "$m")
          (setq neoment-test--messages nil)
          (neoment-encrypt-test-press key)
          (if (eq status 'ready)
              (should (= (length (neoment-encrypt-test-compose-buffers)) 1))
            (should-not (neoment-encrypt-test-compose-buffers))
            (should (equal neoment-test--messages
                           (list (concat "[Neoment] "
                                         (alist-get status neoment-encrypt-test-not-ready))))))
          (should-not (neoment-encrypt-test-requests)))))))

(ert-deftest neoment-encrypt-commands-without-permission ()
  (dolist (key '("RET" "r" "t" "y"))
    (neoment-encrypt-test
      (neoment-events-handle room (neoment-test-event "m.room.message" :id "$m"
                                                      :content '((msgtype . "m.text")
                                                                 (body . "x"))))
      (setq neoment-encrypt-test--http (list (cons "/members" neoment-encrypt-test-500)))
      (let ((echo (neoment-encrypt-test-send "one"))
            (count (length (neoment-encrypt-test-requests))))
        (setf (neoment-room-power-levels room)
              (neoment-power-levels-from-content '((events_default . 50))))
        (neoment-encrypt-test-goto (if (equal key "y") (neoment-echo-txn-id echo) "$m"))
        (setq neoment-test--messages nil)
        (neoment-encrypt-test-press key)
        (should (equal neoment-test--messages
                       '("[Neoment] You do not have permission to post to this room")))
        (should (= (length (neoment-encrypt-test-requests)) count))))))

(ert-deftest neoment-encrypt-send-again ()
  (dolist (status '(ready missing starting off))
    (neoment-encrypt-test-status status
      ;; It failed before the room was encrypted.
      (setf (neoment-room-encryption room) 'unencrypted)
      (let ((echo (neoment-encrypt-test-send "SECRET")))
        (neoment-encrypt-test-reply "/send/" '(:error (:error "Network error")))
        (should (eq (neoment-echo-state echo) 'failed))
        (neoment-room-set-encryption room 'encrypted)
        (setq neoment-test--messages nil
              neoment-test--requests nil)
        (neoment-encrypt-test-goto (neoment-echo-txn-id echo))
        (neoment-encrypt-test-press "y")
        (should-not (string-search "SECRET" (neoment-encrypt-test-printed)))
        (if (eq status 'ready)
            (should (equal (mapcar #'car (neoment-encrypt-test-sent))
                           (list (concat "m.room.encrypted/" (neoment-echo-txn-id echo)))))
          (should-not (neoment-encrypt-test-requests))
          (should (eq (neoment-echo-state echo) 'failed))
          (should (equal neoment-test--messages
                         (list (concat "[Neoment] "
                                       (alist-get status neoment-encrypt-test-not-ready))))))))))

(ert-deftest neoment-encrypt-send-again-after-timeout ()
  (neoment-encrypt-test
    (let ((echo (neoment-encrypt-test-send "hello")))
      (neoment-encrypt-test-reply "/send/" '(:error (:error "Timeout")))
      (neoment-encrypt-test-goto (neoment-echo-txn-id echo))
      (neoment-encrypt-test-press "y")
      (let ((sent (neoment-encrypt-test-sent)))
        (should (= (length sent) 2))
        (should (equal (caar sent) (caadr sent)))
        ;; Encrypted anew.
        (should-not (equal (cdar sent) (cdadr sent)))))))

(ert-deftest neoment-encrypt-send-key ()
  (dolist (status '(ready missing starting off))
    (dolist (kind '(text edit attachment edit-attachment encrypted edit-encrypted))
      (ert-info ((format "%s %s" status kind))
        (neoment-encrypt-test-status status
          (setf (neoment-room-encryption room) 'unencrypted)
          (let ((compose
                 (neoment-compose-open
                  "!r:s"
                  :relation (and (memq kind '(edit edit-attachment edit-encrypted))
                                 (list :type 'replace
                                       :message (neoment-message--create
                                                 :id "$m" :sender "@me:s" :content "")))
                  :attachment (pcase kind
                                ((or 'attachment 'edit-attachment)
                                 '(:url "mxc://s/a" :mimetype "image/png"))
                                ((or 'encrypted 'edit-encrypted)
                                 (neoment-encrypt-test-attachment))))))
            (insert "SECRET")
            (neoment-room-set-encryption room 'encrypted)
            (setq neoment-test--messages nil)
            (neoment-compose-send-and-close)
            (should-not (string-search "SECRET" (neoment-encrypt-test-printed)))
            (if (and (eq status 'ready) (not (memq kind '(attachment edit-attachment))))
                (progn
                  (should (= (length (neoment-encrypt-test-sent)) 1))
                  (when (memq kind '(edit edit-encrypted))
                    (should (buffer-live-p compose))
                    (neoment-encrypt-test-reply "/send/" '(:ok ((event_id . "$1")))))
                  (should-not (buffer-live-p compose)))
              (should (equal neoment-test--messages
                             (list (concat "[Neoment] "
                                           (if (memq kind '(attachment edit-attachment))
                                               neoment-encrypt-test-refusal
                                             (alist-get status neoment-encrypt-test-not-ready))))))
              (should-not (neoment-encrypt-test-requests))
              (should-not neoment-echo--list)
              (with-current-buffer compose
                (should (equal (buffer-string) "SECRET"))
                (should-not buffer-read-only)))))))))

;; The new room struct has neither the encryption nor the message.
(ert-deftest neoment-encrypt-edit-after-rejoin ()
  (dolist (encrypted '(t partly nil))
    (ert-info ((format "%s" encrypted))
      (neoment-encrypt-test
        (neoment-encrypt-test-add-targets room)
        (setf (neoment-message-encrypted (neoment-room-get-message room "$m")) encrypted)
        (neoment-encrypt-test-goto "$m")
        (neoment-encrypt-test-press "e")
        (let ((compose (car (neoment-encrypt-test-compose-buffers))))
          (neoment-remove-room "!r:s")
          (should-not (neoment-room-encryption (neoment-get-room "!r:s")))
          (setq neoment-encrypt-test--http
                `(("/state/m.room.encryption" . ,neoment-encrypt-test-404))
                neoment-test--messages nil
                neoment-test--requests nil)
          (with-current-buffer compose
            (erase-buffer)
            (insert "SECRET")
            (neoment-compose-send-and-close))
          (if (null encrypted)
              (should (= (length (neoment-encrypt-test-sent)) 1))
            (should (equal neoment-test--messages
                           '("[Neoment] Encrypted messages cannot be edited")))
            (should-not (neoment-encrypt-test-requests))
            (with-current-buffer compose
              (should (equal (buffer-string) "SECRET"))
              (should-not buffer-read-only)))
          ;; Once the room is known to be encrypted, the edit can be sent.
          (when encrypted
            (setf (neoment-room-encryption (neoment-has-room "!r:s")) 'encrypted)
            (setq neoment-encrypt-test--http nil)
            (with-current-buffer compose (neoment-compose-send-and-close))
            (neoment-encrypt-test-should-be-encrypted
             "m.room.message" "m.replace" "$m")))))))

(ert-deftest neoment-encrypt-forward ()
  (dolist (status '(ready missing starting off))
    (dolist (attachment '(nil t))
      (neoment-encrypt-test-status status
        (let ((target (neoment-get-room "!t:s")) opened)
          (setf (neoment-room-name target) "target"
                (neoment-room-encryption target) 'encrypted)
          (puthash "@me:s" t (neoment-room-members target))
          (neoment-events-handle
           room (neoment-test-event
                 "m.room.message" :id "$m"
                 :content (if attachment
                              '((msgtype . "m.image") (body . "a.png") (url . "mxc://s/a"))
                            '((msgtype . "m.text") (body . "SECRET")))))
          (neoment-encrypt-test-goto "$m")
          (setq neoment-test--requests nil)
          (cl-letf (((symbol-function 'neoment-room-open) (lambda (id &rest _) (push id opened)))
                    (neoment-room-picker-function
                     (lambda (_items callback _prompt) (funcall callback "!t:s"))))
            (neoment-room-forward))
          (if (and (eq status 'ready) (not attachment))
              (progn
                (should (equal opened '("!t:s")))
                (should (equal (neoment-encrypt-test-texts) '("SECRET")))
                (should (string-search "/rooms/%21t%3As/send/m.room.encrypted/"
                                       (plist-get (car (neoment-test-requests-to "/send/"))
                                                  :url)))
                (should-not (string-search "SECRET" (neoment-encrypt-test-printed))))
            (should-not opened)
            (should-not neoment-echo--list)
            (should-not (neoment-encrypt-test-requests))
            (should (neoment-test-message-p
                     (if attachment neoment-encrypt-test-refusal
                       (alist-get status neoment-encrypt-test-not-ready))))))))))

(defvar neoment-encrypt-test--asked nil
  "Non-nil when a command asked for something.")

(defun neoment-encrypt-test-run (name)
  "Run the command NAME of `neoment-encrypt-test-senders', answering prompts."
  (setq neoment-encrypt-test--asked nil
        neoment-test--messages nil)
  (cl-letf* ((ask (lambda (value) (setq neoment-encrypt-test--asked t) value))
             ((symbol-function 'completing-read)
              (lambda (_ table &rest _)
                (funcall ask (if (hash-table-p table) (car (hash-table-keys table))
                               (caar table)))))
             ((symbol-function 'read-string) (lambda (&rest _) (funcall ask "+1")))
             ((symbol-function 'read-file-name) (lambda (&rest _) (funcall ask "x")))
             ((symbol-function 'neoment-media-clipboard-png)
              (lambda (&rest _) (funcall ask "x")))
             ((symbol-function 'y-or-n-p) (lambda (_) (funcall ask t)))
             ((symbol-function 'neoment-image-packs-ensure-rooms)
              (lambda (_ callback) (funcall callback)))
             ((symbol-function 'neoment-room--prompt-in)
              (lambda (_buffer _client function) (funcall function)))
             ((symbol-function 'neoment-room--choose-sticker)
              (lambda (&rest _)
                (neoment-compose-send-sticker
                 "!r:s" (funcall ask '(:url "mxc://s/a" :body "x"))))))
    (neoment-encrypt-test-goto (if (member name '("vote" "Q" "end")) "$p" "$m"))
    (pcase name
      ("bubble" (neoment-encrypt-test-do 'reaction))
      ("vote" (neoment-encrypt-test-do 'vote))
      ("end" (neoment-room-poll-end))
      (_ (neoment-encrypt-test-press name)))))

(defconst neoment-encrypt-test-senders
  '(("e" . nil) ("S" . "m.sticker") ("a" . "m.reaction") ("A" . "m.reaction")
    ("bubble" . "m.reaction") ("vote" . "m.poll.response") ("Q" . "m.poll.response")
    ("end" . "m.poll.end"))
  "Commands and the type of the event they send; `e' opens a buffer.")

(ert-deftest neoment-encrypt-sender-commands ()
  (dolist (status '(ready missing missing-own starting off))
    (pcase-dolist (`(,name . ,type) neoment-encrypt-test-senders)
      (ert-info ((format "%s, %s" name status))
        (neoment-encrypt-test-status status
          (neoment-encrypt-test-add-targets room)
          (neoment-encrypt-test-run name)
          (cond
           ((not (eq status 'ready))
            (should (equal neoment-test--messages
                           (list (concat "[Neoment] "
                                         (alist-get status neoment-encrypt-test-not-ready)))))
            (should-not neoment-encrypt-test--asked)
            (should-not (neoment-encrypt-test-compose-buffers))
            (should-not (neoment-encrypt-test-sent))
            (should-not (neoment-encrypt-test-own-records room :responses)))
           (type
            (should (equal (mapcar (lambda (args) (alist-get 'event_type args))
                                   neoment-encrypt-test--commands)
                           (list type)))
            (should (= (length (neoment-encrypt-test-sent)) 1)))
           (t (should (= (length (neoment-encrypt-test-compose-buffers)) 1))))
          ;; The menu entry "End poll".
          (when (equal name "vote")
            (let ((transient--original-buffer (current-buffer)))
              (should (eq (and (neoment-room--may-end-poll-p) t) (eq status 'ready))))))))))

(ert-deftest neoment-encrypt-sender-commands-without-permission ()
  (dolist (status '(ready off))
    (dolist (name (mapcar #'car neoment-encrypt-test-senders))
      (ert-info ((format "%s, %s" name status))
        (neoment-encrypt-test-status status
          (neoment-encrypt-test-add-targets room)
          (setf (neoment-room-power-levels room)
                (neoment-power-levels-from-content '((events_default . 50))))
          (neoment-encrypt-test-run name)
          (should (= (length neoment-test--messages) 1))
          (should (neoment-encrypt-test-shown-p "You do not have permission"))
          (should-not neoment-encrypt-test--asked)
          (should-not (neoment-encrypt-test-sent))))))
  ;; The permission to post was lost while an edit was written.
  (neoment-encrypt-test
    (neoment-encrypt-test-add-targets room)
    (neoment-encrypt-test-run "e")
    (setf (neoment-room-power-levels room)
          (neoment-power-levels-from-content '((events_default . 50))))
    (neoment-compose-send-and-close)
    (should (neoment-test-message-p "You do not have permission to post to this room"))
    (should-not (neoment-encrypt-test-sent))))

(ert-deftest neoment-encrypt-remove-reaction ()
  (dolist (status '(ready missing missing-own starting off))
    (neoment-encrypt-test-status status
      (neoment-events-handle-multiple
       room (list (neoment-test-event "m.room.message" :id "$m"
                                      :content '((msgtype . "m.text") (body . "x")))
                  (neoment-test-event "m.reaction" :id "$own" :sender "@me:s"
                                      :content '((m.relates_to . ((rel_type . "m.annotation")
                                                                  (event_id . "$m")
                                                                  (key . "+1")))))))
      (dolist (name '("bubble" "A"))
        (setq neoment-test--requests nil)
        (neoment-encrypt-test-run name)
        (should (= (length (neoment-test-requests-to "/redact/%24own/")) 1))
        (should (= (length (neoment-encrypt-test-requests)) 1))
        (should-not neoment-encrypt-test--commands)
        (should-not neoment-test--messages)))))

(defun neoment-encrypt-test-add-file (room id &rest fields)
  "Add the user's own image ID with the content FIELDS to ROOM."
  (neoment-events-handle
   room (neoment-test-event "m.room.message" :id id :sender "@me:s"
                            :content `((msgtype . "m.image") (body . "SECRET.png") ,@fields))))

(defconst neoment-encrypt-test-thumbnails
  `((plain . (thumbnail_url . "mxc://s/t"))
    (encrypted . (thumbnail_file . ,(neoment-test-file "mxc://s/t")))
    (nil . nil))
  "Thumbnails of an image, as (KIND . FIELD) of its `info'.")

(defun neoment-encrypt-test-info (thumbnail)
  "Return the `info' field with the THUMBNAIL field."
  `(info . ((size . 7) (w . 3) (h . 4) (mimetype . "image/png")
            ,@(and thumbnail `(,thumbnail (thumbnail_info . ((w . 1) (h . 2))))))))

(defun neoment-encrypt-test-given-file (kind)
  "Return the content with the file that the helper encrypted.
KIND is that of the thumbnail the original had."
  (let* ((content (neoment-json-decode
                   (alist-get 'content (car (last neoment-encrypt-test--commands)))))
         (part (or (alist-get 'm.new_content content) content)))
    (should (equal (alist-get 'file part) (neoment-test-file "mxc://s/a")))
    (should (equal (alist-get 'filename part) "SECRET.png"))
    (should (equal (neoment-json-encode (alist-get 'info part))
                   (neoment-json-encode
                    `((mimetype . "image/png") (size . 7) (w . 3) (h . 4)
                      ,@(and (eq kind 'encrypted)
                             `((thumbnail_file . ,(neoment-test-file "mxc://s/t"))
                               (thumbnail_info . ((w . 1) (h . 2)))))))))
    part))

(ert-deftest neoment-encrypt-edit-attachment ()
  (dolist (status '(ready off))
    (pcase-dolist (`(,kind . ,thumbnail) neoment-encrypt-test-thumbnails)
      (dolist (source `((url . "mxc://s/a") (file . ,(neoment-test-file "mxc://s/a"))))
        (neoment-encrypt-test-status status
          (neoment-encrypt-test-add-file room "$m" source '(filename . "SECRET.png")
                                         (neoment-encrypt-test-info thumbnail))
          (neoment-encrypt-test-goto "$m")
          (setq neoment-test--messages nil
                neoment-test--requests nil)
          (neoment-encrypt-test-press "e")
          (if (and (eq status 'ready) (eq (car source) 'file))
              (progn
                (insert "SECRET")
                (neoment-compose-send-and-close)
                (should (equal (alist-get 'body (neoment-encrypt-test-given-file kind))
                               "SECRET"))
                (should (= (length (neoment-encrypt-test-sent)) 1))
                (should-not (neoment-test-requests-to "/upload"))
                (neoment-encrypt-test-hides-file))
            (should-not (neoment-encrypt-test-compose-buffers))
            (should-not (neoment-encrypt-test-requests))
            (should (equal neoment-test--messages
                           (list (concat "[Neoment] "
                                         (if (eq (car source) 'url)
                                             neoment-encrypt-test-refusal
                                           (alist-get 'off neoment-encrypt-test-not-ready))))))))))))

(ert-deftest neoment-encrypt-edit-attachment-elsewhere ()
  ;; Sent in the clear with its key, or in a room joined again.
  (dolist (encryption '(unencrypted nil))
    (neoment-encrypt-test
      (neoment-encrypt-test-add-file room "$m" `(file . ,(neoment-test-file "mxc://s/a")))
      (setf (neoment-room-encryption room) encryption)
      (neoment-encrypt-test-goto "$m")
      (neoment-encrypt-test-press "e")
      (should (neoment-test-message-p "Encrypted messages cannot be edited"))
      (should-not (neoment-encrypt-test-compose-buffers)))))

(ert-deftest neoment-encrypt-forward-attachment ()
  (dolist (status '(ready off))
    (dolist (encryption '(encrypted unencrypted nil left))
      (pcase-dolist (`(,kind . ,thumbnail) neoment-encrypt-test-thumbnails)
        (ert-info ((format "%s %s %s" status encryption kind))
          (neoment-encrypt-test-status status
            (let ((target (neoment-get-room "!t:s")) opened)
              (setf (neoment-room-name target) "target"
                    (neoment-room-encryption target) (and (not (eq encryption 'left)) encryption))
              (neoment-encrypt-test-add-file room "$m" `(file . ,(neoment-test-file "mxc://s/a"))
                                             (neoment-encrypt-test-info thumbnail))
              (neoment-encrypt-test-goto "$m")
              (setq neoment-test--requests nil)
              (cl-letf (((symbol-function 'neoment-room-open)
                         (lambda (id &rest _) (push id opened)))
                        (neoment-room-picker-function
                         (lambda (_items callback _prompt)
                           (when (eq encryption 'left) (neoment-remove-room "!t:s"))
                           (funcall callback "!t:s"))))
                (neoment-room-forward))
              (if (and (eq status 'ready) (eq encryption 'encrypted))
                  (progn
                    (should (equal opened '("!t:s")))
                    (neoment-encrypt-test-given-file kind)
                    (should (= (length (neoment-encrypt-test-sent)) 1))
                    (should-not (neoment-test-requests-to "/upload"))
                    (neoment-encrypt-test-hides-file))
                (should-not opened)
                (should-not neoment-echo--list)
                (should-not (neoment-encrypt-test-requests))
                (should (neoment-test-message-p
                         (if (eq encryption 'encrypted)
                             (alist-get status neoment-encrypt-test-not-ready)
                           "This file is encrypted and can only be forwarded to an encrypted room")))))))))))

(ert-deftest neoment-encrypt-forward-sticker ()
  (neoment-encrypt-test
    (setf (neoment-room-encryption (neoment-get-room "!t:s")) 'encrypted)
    (neoment-events-handle
     room (neoment-test-event "m.sticker" :id "$m"
                              :content '((body . "x") (url . "mxc://s/a"))))
    (neoment-encrypt-test-goto "$m")
    (let ((neoment-room-picker-function
           (lambda (_items callback _prompt) (funcall callback "!t:s"))))
      (neoment-room-forward))
    (should (neoment-test-message-p neoment-encrypt-test-refusal))
    (should-not neoment-echo--list)))

(ert-deftest neoment-encrypt-upload-commands ()
  (dolist (status '(ready missing missing-own starting off))
    (dolist (name '("u" "U"))
      (neoment-encrypt-test-status status
        (cl-letf (((symbol-function 'neoment-media--upload-and-compose) #'ignore))
          (neoment-encrypt-test-add-targets room)
          (neoment-encrypt-test-run name)
          (should (eq (and neoment-encrypt-test--asked t) (eq status 'ready)))
          (unless (eq status 'ready)
            (should (equal neoment-test--messages
                           (list (concat "[Neoment] "
                                         (alist-get status neoment-encrypt-test-not-ready))))))
          (setf (neoment-room-power-levels room)
                (neoment-power-levels-from-content '((events_default . 50))))
          (neoment-encrypt-test-run name)
          (should-not neoment-encrypt-test--asked)
          (should (equal neoment-test--messages
                         '("[Neoment] You do not have permission to post to this room"))))))))

(provide 'neoment-encrypt-test)
;;; neoment-encrypt-test.el ends here

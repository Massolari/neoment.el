;;; neoment-decrypt-test.el --- Tests for decrypted events  -*- lexical-binding: t; -*-

;;; Commentary:

;; Issue #359: encrypted events are decrypted with the helper and shown
;; like those in plaintext.  The helper is replaced by a list of requests
;; here; neoment-crypto-test.el holds the tests with a process.

;;; Code:

(require 'test-helper)
(require 'neoment)
(require 'neoment-compose)
(require 'neoment-media)
(require 'neoment-preview)

(defvar neoment-decrypt-test--status 'ready
  "What `neoment-crypto-status' returns.")

(defvar neoment-decrypt-test--sent nil
  "The unanswered requests, oldest first, as (ROOM-ID EVENT CALLBACK).")

(defvar neoment-decrypt-test--given nil
  "The ids of all events given to the helper, oldest first.")

(defvar neoment-decrypt-test--deferred nil
  "What an answer of the helper left for the command loop, newest first.")

(defmacro neoment-decrypt-test (&rest body)
  "Run BODY in the buffer of the tracked encrypted room `room' (!r:s, \"dev\").
Desktop notifications are captured in `sent', newest first."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let* ((neoment--client nil)
              (sent nil)
              (neoment-crypto-program "sh")
              (neoment-decrypt-test--status 'ready)
              (neoment-decrypt-test--sent nil)
              (neoment-decrypt-test--given nil)
              (neoment-decrypt--queue nil)
              (neoment-decrypt--sent nil)
              (neoment-decrypt--status 'ready)
              (neoment-decrypt--crashes (make-hash-table :test 'equal))
              (neoment-decrypt--files nil)
              (neoment-decrypt--sent-file nil)
              (neoment-room-time-zone "UTC0")
              (neoment-icons neoment-plain-icons)
              (neoment-gap--in-flight nil)
              (neoment-sync-after-functions nil)
              (neoment-client-room-changed-functions nil)
              (neoment-desktop-notifications-enabled t)
              (neoment-desktop-notifications-handler
               (lambda (title body) (push (list title body) sent)))
              (neoment-notify--initial-sync-p nil)
              (neoment-notify--focused t)
              (neoment-notify--current-room-function (lambda () "!other:s"))
              (neoment-notify--client nil)
              (neoment-notify--candidates (make-hash-table :test 'equal))
              (neoment-notify--last-notified (make-hash-table :test 'equal)))
         (neoment-test-new-client)
         (setf (neoment-client-sync-token neoment--client) "s1")
         (neoment-events-reset-caches)
         (let ((room (neoment-get-room "!r:s")))
           (setf (neoment-room-name room) "dev"
                 (neoment-room-encryption room) 'encrypted)
           (neoment-room-set-tracked room t)
           (dolist (u '(("@alice:s" . "Alice") ("@bob:s" . "Bob") ("@me:s" . "Me")))
             (puthash (car u) t (neoment-room-members room))
             (neoment-test-set-member-name "!r:s" (car u) (cdr u)))
           (cl-letf (((symbol-function 'neoment-crypto-status)
                      (lambda () neoment-decrypt-test--status))
                     ((symbol-function 'neoment-crypto-decrypt)
                      (lambda (room-id event callback)
                        (setq neoment-decrypt-test--given
                              (append neoment-decrypt-test--given
                                      (list (alist-get 'event_id event)))
                              neoment-decrypt-test--sent
                              (append neoment-decrypt-test--sent
                                      (list (list room-id event callback))))
                        ;; Its id.
                        (length neoment-decrypt-test--given)))
                     ((symbol-function 'neoment-room-mark-read) #'ignore)
                     ((symbol-function 'neoment--defer)
                      (lambda (&rest call) (push call neoment-decrypt-test--deferred))))
             (neoment-test-with-http (lambda (_) 'pending)
               (save-window-excursion
                 (let ((buffer (generate-new-buffer "neoment-decrypt-test")))
                   (unwind-protect
                       (progn (neoment-room--setup-buffer buffer "!r:s")
                              (switch-to-buffer buffer)
                              ,@body)
                     (dolist (b (buffer-list))
                       (when (or (string-prefix-p "*Event: " (buffer-name b))
                                 (memq (buffer-local-value 'major-mode b)
                                       '(neoment-room-mode neoment-compose-mode
                                         neoment-preview-mode)))
                         (kill-buffer b)))))))))))))

(defmacro neoment-decrypt-test-then-deferred (&rest body)
  "Run BODY as the filter of the helper, then what it left for later."
  (declare (indent 0))
  `(let ((neoment-decrypt-test--deferred nil))
     ,@body
     (dolist (call (reverse neoment-decrypt-test--deferred))
       (apply (car call) (cdr call)))))

(defun neoment-decrypt-test-status (status &optional crashed)
  "Make STATUS the one of the helper; without one, no request is answered.
CRASHED is the id of the event the helper worked on when it crashed."
  (let ((neoment-crypto-crashed-request
         (and crashed (1+ (cl-position crashed neoment-decrypt-test--given
                                       :test #'equal :from-end t)))))
    (setq neoment-decrypt-test--status status)
    (unless (eq status 'ready) (setq neoment-decrypt-test--sent nil))
    (neoment-decrypt-test-then-deferred
      (run-hooks 'neoment-crypto-status-functions))))

(defun neoment-decrypt-test-event (id &rest props)
  "Return the encrypted event ID with PROPS.
They are as in `neoment-test-event', and :relates, :session and :extra."
  (apply #'neoment-test-event "m.room.encrypted" :id id
         :content `((algorithm . "m.megolm.v1.aes-sha2") (ciphertext . "AwgA")
                    (session_id . ,(or (plist-get props :session) "S"))
                    ,@(and (plist-get props :relates)
                           `((m.relates_to . ,(plist-get props :relates))))
                    ,@(plist-get props :extra))
         props))

(defun neoment-decrypt-test-text (body)
  "Return the decrypted message BODY."
  `((type . "m.room.message") (content . ((msgtype . "m.text") (body . ,body)))))

(defun neoment-decrypt-test-edit (body)
  "Return the decrypted edit to BODY."
  `((type . "m.room.message")
    (content . ((msgtype . "m.text") (body . ,(concat "* " body))
                (m.new_content . ((msgtype . "m.text") (body . ,body)))))))

(defun neoment-decrypt-test-relates (type target)
  "Return the relation of the rel_type TYPE to TARGET."
  `((rel_type . ,type) (event_id . ,target)))

(defconst neoment-decrypt-test-poll
  '((type . "m.poll.start")
    (content . ((m.poll . ((question . ((m.text . (((body . "Lunch?"))))))
                           (kind . "m.disclosed") (max_selections . 1)
                           (answers . (((m.id . "a") (m.text . (((body . "Pizza")))))
                                       ((m.id . "b") (m.text . (((body . "Sushi")))))))))))))

(defconst neoment-decrypt-test-vote
  '((type . "m.poll.response") (content . ((m.selections . ("a"))))))

(defun neoment-decrypt-test-answer (id result)
  "Answer the oldest request of the event ID with RESULT.
That is an error code, or the type and content."
  (let ((request (seq-find (lambda (r) (equal (alist-get 'event_id (nth 1 r)) id))
                           neoment-decrypt-test--sent)))
    (should request)
    (setq neoment-decrypt-test--sent (delq request neoment-decrypt-test--sent))
    (neoment-decrypt-test-then-deferred
      (funcall (nth 2 request)
               (if (stringp result)
                   `(:error (:code ,result :error "no"))
                 `(:ok ((event . ,(neoment-json-encode result)))))))))

(defun neoment-decrypt-test-waiting ()
  "Return the ids of the unanswered requests."
  (mapcar (lambda (r) (alist-get 'event_id (nth 1 r))) neoment-decrypt-test--sent))

(defun neoment-decrypt-test-content (room id)
  "Return the text of the message ID of ROOM."
  (neoment-message-content (neoment-room-get-message room id)))

(defun neoment-decrypt-test-add (room id result &rest props)
  "Add the encrypted event ID with PROPS to ROOM and answer with RESULT."
  (neoment-events-handle-multiple
   room (list (apply #'neoment-decrypt-test-event id props)))
  (when result (neoment-decrypt-test-answer id result)))

(defun neoment-decrypt-test-redact (room id)
  "Redact the event ID of ROOM."
  (neoment-events-handle-multiple
   room (list (neoment-test-event "m.room.redaction" :id (concat "$red" id) :ts 9000
                                  :content `((redacts . ,id))))))

(defun neoment-decrypt-test-jobs (room)
  "Return the event ids of the jobs of ROOM."
  (mapcar #'car (neoment-decrypt--jobs room)))

(defun neoment-decrypt-test-keys (session &optional room-id)
  "Report the key of SESSION of ROOM-ID."
  (run-hook-with-args 'neoment-crypto-room-keys-functions
                      (list (cons (or room-id "!r:s") session))))

(defun neoment-decrypt-test-sync (count timeline)
  "Process a sync of !r:s with TIMELINE and the notification COUNT."
  (neoment-sync-process
   `((next_batch . "s2")
     (rooms . ((join . ((!r:s . ((timeline . ,timeline)
                                 (unread_notifications
                                  . ((notification_count . ,count)
                                     (highlight_count . 0))))))))))))

;;;; Requests

(ert-deftest neoment-decrypt-requests-in-order ()
  (neoment-decrypt-test
    (let ((ids (mapcar (lambda (i) (format "$%d" i)) (number-sequence 1 25))))
      (dolist (id ids) (neoment-events-handle room (neoment-decrypt-test-event id)))
      (should (equal (neoment-decrypt-test-waiting) (seq-take ids 20)))
      (neoment-decrypt-test-answer "$1" (neoment-decrypt-test-text "one"))
      (should (= (length (neoment-decrypt-test-waiting)) 20))
      (dolist (id (cdr ids))
        (neoment-decrypt-test-answer id (neoment-decrypt-test-text id)))
      (should (equal neoment-decrypt-test--given ids))
      (should-not neoment-decrypt--queue)
      (should-not neoment-decrypt--sent)
      (should (equal (neoment-decrypt-test-content room "$25") "$25")))))

(ert-deftest neoment-decrypt-waits-for-sync-data ()
  (neoment-decrypt-test
    (setf (neoment-client-crypto-batches neoment--client) '((nil . x)))
    (neoment-events-handle room (neoment-decrypt-test-event "$e"))
    (should-not neoment-decrypt-test--sent)
    (setf (neoment-client-crypto-batches neoment--client) nil)
    (run-hooks 'neoment-crypto-status-functions)
    (should (equal (neoment-decrypt-test-waiting) '("$e")))))

(ert-deftest neoment-decrypt-sends-only-strings ()
  (neoment-decrypt-test
    (neoment-events-handle
     room (neoment-decrypt-test-event
           "$e" :unsigned '((age . 1))
           :extra '((sender_key . 1) (device_id . "D") (body . "secret"))))
    (should (equal (nth 1 (car neoment-decrypt-test--sent))
                   '((type . "m.room.encrypted") (event_id . "$e") (sender . "@alice:s")
                     (origin_server_ts . 1000)
                     (content . ((algorithm . "m.megolm.v1.aes-sha2") (ciphertext . "AwgA")
                                 (session_id . "S") (device_id . "D"))))))
    ;; Malformed events fail alone.
    (dolist (content '(((ciphertext . ("x")) (algorithm . "a") (session_id . "S"))
                       ((ciphertext . "x") (algorithm . "a")) nil))
      (neoment-events-handle
       room (neoment-test-event "m.room.encrypted" :id "$bad" :content content))
      (should (equal (neoment-decrypt-test-content room "$bad") "Unable to decrypt message"))
      (remhash "$bad" (neoment-room-events room)))
    (should (= (length neoment-decrypt-test--given) 1))))

(ert-deftest neoment-decrypt-lost-requests ()
  (dolist (status '(starting off))
    (neoment-decrypt-test
      (dolist (id '("$1" "$2"))
        (neoment-events-handle room (neoment-decrypt-test-event id)))
      (should (equal (neoment-decrypt-test-content room "$1") "Decrypting…"))
      (neoment-decrypt-test-status status)
      (should-not neoment-decrypt--sent)
      (dolist (id '("$1" "$2"))
        (should (equal (neoment-decrypt-test-content room id)
                       (if (eq status 'off)
                           "Unable to decrypt: encryption is off"
                         "Unable to decrypt yet: encryption is starting"))))
      (neoment-decrypt-test-status 'ready)
      (should (equal (neoment-decrypt-test-content room "$1") "Decrypting…"))
      (dolist (id '("$1" "$2"))
        (neoment-decrypt-test-answer id (neoment-decrypt-test-text id)))
      (should (equal (neoment-decrypt-test-content room "$2") "$2")))))

(ert-deftest neoment-decrypt-event-that-crashes ()
  (neoment-decrypt-test
    (dolist (id '("$bad" "$ok"))
      (neoment-events-handle room (neoment-decrypt-test-event id)))
    (dotimes (_ 2)
      (should (equal (neoment-decrypt-test-waiting) '("$bad" "$ok")))
      (neoment-decrypt-test-status 'starting "$bad")
      (neoment-decrypt-test-status 'ready))
    (should (equal (neoment-decrypt-test-waiting) '("$ok")))
    (should (equal (neoment-decrypt-test-content room "$bad") "Unable to decrypt message"))
    (neoment-decrypt-test-answer "$ok" (neoment-decrypt-test-text "ok"))
    ;; Forgotten with the client.
    (neoment-decrypt--reset)
    (should (zerop (hash-table-count neoment-decrypt--crashes)))))

(ert-deftest neoment-decrypt-crash-without-blame ()
  (neoment-decrypt-test
    (neoment-events-handle room (neoment-decrypt-test-event "$e"))
    ;; It worked on something else, or was killed for another answer.
    (neoment-decrypt-test-status 'starting)
    (should (zerop (hash-table-count neoment-decrypt--crashes)))
    (neoment-decrypt-test-status 'ready)
    ;; A timeout names its event, even behind others.
    (neoment-events-handle room (neoment-decrypt-test-event "$f"))
    (neoment-decrypt-test-answer "$f" "timeout")
    (neoment-decrypt-test-status 'starting)
    (should-not (gethash "$e" neoment-decrypt--crashes))
    (should (= (gethash "$f" neoment-decrypt--crashes) 1))
    ;; An answer clears it.
    (neoment-decrypt-test-status 'ready)
    (neoment-decrypt-test-answer "$f" "missing_key")
    (should-not (gethash "$f" neoment-decrypt--crashes))))

(ert-deftest neoment-decrypt-lost-requests-survive-quit ()
  (neoment-decrypt-test
    (neoment-decrypt--ask "!r:s" (neoment-decrypt-test-event "$x")
                          (lambda (_) (signal 'quit nil)))
    (neoment-events-handle room (neoment-decrypt-test-event "$1"))
    (condition-case nil (neoment-decrypt-test-status 'starting) (quit nil))
    (neoment-decrypt-test-status 'ready)
    (should (equal (neoment-decrypt-test-waiting) '("$1")))))

(ert-deftest neoment-decrypt-session-end ()
  (dolist (hook '(neoment-http-shutdown-hook neoment-client-reset-hook))
    (should (< (seq-position (default-value hook) (if (eq hook 'neoment-client-reset-hook)
                                                      #'neoment-decrypt--reset
                                                    #'neoment-decrypt--clear))
               (seq-position (default-value hook) #'neoment-crypto-stop)))
    (neoment-decrypt-test
      (neoment-decrypt-test-sync 1 `((events . (,(neoment-decrypt-test-event "$e")))))
      (let ((calls 0)
            (requests nil))
        (neoment-decrypt-events "!r:s" (list (neoment-decrypt-test-event "$x"))
                                (lambda (_) (cl-incf calls)))
        (setq requests neoment-decrypt-test--sent)
        (cl-letf (((symbol-function 'neoment-crypto-stop) #'ignore))
          (funcall (if (eq hook 'neoment-client-reset-hook)
                       #'neoment-decrypt--reset #'neoment-decrypt--clear)))
        (neoment-decrypt-test-status 'off)
        (should (zerop calls))
        (should-not sent)
        ;; Another account.
        (neoment-test-new-client "@other:s")
        (dolist (request requests)
          (funcall (nth 2 request)
                   `(:ok ((event . ,(neoment-json-encode (neoment-decrypt-test-text "x")))))))
        (should-not sent)
        (should-not neoment-test--messages)
        (should (zerop (hash-table-count (neoment-client-rooms neoment--client))))))))

;;;; Events outside a timeline

(ert-deftest neoment-decrypt-events-called-later ()
  (dolist (end '(nil quit logout other))
    (neoment-decrypt-test
      (let ((calls 0)
            (neoment-decrypt-test--deferred nil))
        (neoment-decrypt-events "!r:s" (list (neoment-decrypt-test-event "$x"))
                                (lambda (_) (cl-incf calls) (signal 'quit nil)))
        (setq neoment-decrypt-test--deferred nil)
        (funcall (nth 2 (car neoment-decrypt-test--sent))
                 `(:ok ((event . ,(neoment-json-encode (neoment-decrypt-test-text "x"))))))
        (should (zerop calls))
        (should (= (length neoment-decrypt-test--deferred) 1))
        (cl-letf (((symbol-function 'neoment-crypto-stop) #'ignore))
          (pcase end
            ('quit (neoment-decrypt--clear))
            ('logout (neoment-decrypt--reset))
            ('other (neoment-test-new-client "@other:s"))))
        (apply (caar neoment-decrypt-test--deferred) (cdar neoment-decrypt-test--deferred))
        (should (= calls (if end 0 1)))))))

(ert-deftest neoment-decrypt-events-outside ()
  (neoment-decrypt-test
    (let* ((results nil)
           (body (lambda (event) (neoment-json-get event 'content 'body)))
           (plain (neoment-test-event "m.room.message" :id "$p" :content '((body . "plain"))))
           (run (lambda (&rest events)
                  (setq results nil)
                  (neoment-decrypt-events "!r:s" events (lambda (r) (push r results))))))
      ;; None to decrypt.
      (funcall run plain)
      (should (equal results `((,plain))))
      ;; All and some.
      (funcall run (neoment-decrypt-test-event "$1") plain (neoment-decrypt-test-event "$2"))
      (should-not results)
      (neoment-decrypt-test-answer "$2" "missing_key")
      (neoment-decrypt-test-answer "$1" (neoment-decrypt-test-text "one"))
      (should (= (length results) 1))
      (should (equal (mapcar body (car results)) '("one" "plain" nil)))
      (should (equal (neoment-message-content
                      (neoment-events--event-message-fields "!r:s" (nth 2 (car results))))
                     "Unable to decrypt message (waiting for keys)"))
      ;; Not accepted.
      (funcall run (neoment-decrypt-test-event "$1"))
      (neoment-decrypt-test-answer "$1" '((type . "m.room.name") (content . ((name . "x")))))
      (should (equal (neoment-message-content
                      (neoment-events--event-message-fields "!r:s" (caar results)))
                     "Unsupported encrypted event"))
      ;; The helper dies.
      (funcall run (neoment-decrypt-test-event "$1") (neoment-decrypt-test-event "$2"))
      (neoment-decrypt-test-answer "$1" (neoment-decrypt-test-text "one"))
      (neoment-decrypt-test-status 'starting)
      (should (= (length results) 1))
      (should (equal (mapcar body (car results)) '("one" nil)))
      ;; It is off.
      (neoment-decrypt-test-status 'off)
      (funcall run (neoment-decrypt-test-event "$1"))
      (should (equal results `((,(neoment-decrypt-test-event "$1"))))))))

(ert-deftest neoment-decrypt-events-bundled-edit ()
  (neoment-decrypt-test
    (let* ((edit (neoment-decrypt-test-event
                  "$x" :ts 2000 :relates (neoment-decrypt-test-relates "m.replace" "$e")))
           (event (neoment-decrypt-test-event
                   "$e" :unsigned `((m.relations . ((m.replace . ,edit))))))
           (copy (copy-tree event))
           (result nil)
           (message (lambda () (neoment-events--event-message-fields "!r:s" (car result)))))
      (neoment-decrypt-events "!r:s" (list event) (lambda (r) (setq result r)))
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "old"))
      (neoment-decrypt-test-answer "$x" (neoment-decrypt-test-edit "new"))
      (should (equal (neoment-message-content (funcall message)) "new"))
      (should (equal (neoment-message-id (funcall message)) "$x"))
      (should (equal event copy))
      ;; Only one of them.
      (neoment-decrypt-events "!r:s" (list event) (lambda (r) (setq result r)))
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "old"))
      (neoment-decrypt-test-answer "$x" "missing_key")
      (should (equal (neoment-message-content (funcall message)) "old"))
      (neoment-decrypt-events "!r:s" (list event) (lambda (r) (setq result r)))
      (neoment-decrypt-test-answer "$e" "missing_key")
      (neoment-decrypt-test-answer "$x" (neoment-decrypt-test-edit "new"))
      (should (neoment-message-undecryptable (funcall message))))))

;;;; Applying

(ert-deftest neoment-decrypt-placeholder-filled ()
  (neoment-decrypt-test
    (neoment-events-handle room (neoment-test-event "m.room.message" :id "$root" :ts 500
                                                    :content '((body . "root"))))
    (neoment-events-handle
     room (neoment-decrypt-test-event
           "$e" :sender "@bob:s" :ts 2000
           :relates '((rel_type . "m.thread") (event_id . "$root")
                      (m.in_reply_to . ((event_id . "$root"))))))
    (neoment-events-handle
     room (neoment-test-event "m.reaction" :id "$r" :content
                              '((m.relates_to . ((rel_type . "m.annotation")
                                                 (event_id . "$e") (key . "👍"))))))
    (let* ((message (neoment-room-get-message room "$e"))
           (state (lambda ()
                    (list (neoment-message-id message) (neoment-message-sender message)
                          (neoment-message-timestamp message) (neoment-message-reactions message)
                          (neoment-message-replying-to message)
                          (neoment-message-thread-root-id message)
                          (neoment-message-thread-replies-count
                           (neoment-room-get-message room "$root"))
                          (neoment-room-last-activity room)
                          (neoment-room-unread-activity room))))
           (before (funcall state)))
      (neoment-decrypt-test-answer
       "$e" '((type . "m.room.message") (sender . "@eve:s") (state_key . "")
              (content . ((msgtype . "m.image") (body . "cat.png") (url . "mxc://s/a")
                          (m.relates_to . ((rel_type . "m.replace") (event_id . "$root")))
                          (m.mentions . ((user_ids . ("@me:s"))))))))
      (should (eq (neoment-room-get-message room "$e") message))
      (should (equal (funcall state) before))
      (should-not (neoment-message-undecryptable message))
      (should (eq (neoment-message-encrypted message) t))
      (should (equal (neoment-message-content message) "cat.png"))
      (should (equal (neoment-message-mentions message) '("@me:s")))
      (should (eq (plist-get (neoment-message-attachment message) :type) 'image))
      (should (equal (neoment-decrypt-test-content room "$root") "root"))
      (should-not (neoment-decrypt-test-jobs room)))))

(ert-deftest neoment-decrypt-accepted-types ()
  (neoment-decrypt-test
    (let* ((message (neoment-decrypt-test-text "hi"))
           (sticker '((type . "m.sticker") (content . ((body . "s") (url . "mxc://s/a")))))
           (reaction '((type . "m.reaction") (content . nil)))
           (end '((type . "m.poll.end") (content . ((x . 1)))))
           (types `((message . ,message) (sticker . ,sticker)
                    (poll . ,neoment-decrypt-test-poll) (reaction . ,reaction)
                    (vote . ,neoment-decrypt-test-vote) (end . ,end)
                    (name . ((type . "m.room.name") (state_key . "") (content . ((name . "x")))))
                    (redaction . ((type . "m.room.redaction") (redacts . "$t")
                                  (content . ((redacts . "$t") (body . "x")))))
                    (nested . ((type . "m.room.encrypted")
                               (content . ((ciphertext . "x") (body . "x")))))
                    (call . ((type . "m.call.invite") (content . ((call_id . "1") (body . "x")))))
                    (no-body . ((type . "m.room.message") (content . ((body . 1)))))
                    (no-content . ((type . "m.room.message") (content . "x")))
                    (number . ((type . 1) (content . ((body . "x"))))))))
      (pcase-dolist (`(,relates . ,accepted)
                     '((nil message sticker poll)
                       (((rel_type . "m.thread") (event_id . "$t")) message sticker poll)
                       (((m.in_reply_to . ((event_id . "$t")))) message sticker poll)
                       ;; Without a `body' it changes nothing, as in plaintext.
                       (((rel_type . "m.replace") (event_id . "$t")) message no-body)
                       (((rel_type . "m.annotation") (event_id . "$t") (key . "+")) reaction)
                       (((rel_type . "m.reference") (event_id . "$t")) vote end)
                       (((rel_type . "org.other") (event_id . "$t")) message sticker poll)))
        (pcase-dolist (`(,name . ,decrypted) types)
          (should (equal (list relates name
                               (and (neoment-events-decrypted-event
                                     (neoment-decrypt-test-event "$e" :relates relates)
                                     decrypted)
                                    t))
                         (list relates name (and (memq name accepted) t))))))
      ;; What is not accepted changes nothing.
      (neoment-events-handle room (neoment-test-event "m.room.message" :id "$t" :ts 500
                                                      :content '((body . "target"))))
      (dolist (name '(name redaction nested call no-body no-content))
        (let ((id (format "$%s" name)))
          (neoment-decrypt-test-add room id (alist-get name types) :ts 2000)
          (should (equal (neoment-decrypt-test-content room id) "Unsupported encrypted event"))
          (neoment-decrypt-test-add
           room (concat id "e") (alist-get name types) :ts 2000
           :relates (neoment-decrypt-test-relates "m.replace" "$t"))
          (should-not (neoment-room-get-message room (concat id "e")))))
      (should (equal (neoment-decrypt-test-content room "$t") "target"))
      (should (equal (neoment-room-name room) "dev"))
      (should-not neoment-test--messages)
      (let ((given (length neoment-decrypt-test--given)))
        (neoment-decrypt-test-keys "S")
        (should (= (length neoment-decrypt-test--given) given))))))

(ert-deftest neoment-decrypt-relation-in-the-clear ()
  (neoment-decrypt-test
    (neoment-decrypt-test-add room "$e" (neoment-decrypt-test-text "first"))
    (let ((edit (neoment-decrypt-test-edit "second")))
      (push `(m.relates_to . ,(neoment-decrypt-test-relates "m.replace" "$e"))
            (alist-get 'content edit))
      (neoment-decrypt-test-add room "$own" edit :ts 2000)
      (should (equal (neoment-decrypt-test-content room "$own") "* second"))
      (should (equal (neoment-decrypt-test-content room "$e") "first")))
    ;; The other way round, and a replacement in the clear is not shown.
    (neoment-decrypt-test-add
     room "$x" (neoment-decrypt-test-edit "third") :ts 3000
     :relates (neoment-decrypt-test-relates "m.replace" "$e")
     :extra '((m.new_content . ((body . "fake")))))
    (should (equal (neoment-decrypt-test-content room "$e") "third"))
    (should (neoment-message-edit-data (neoment-room-get-message room "$e")))))

(ert-deftest neoment-decrypt-plaintext-edits-refused ()
  (let ((plain (lambda (id ts)
                 (neoment-test-event
                  "m.room.message" :id id :ts ts
                  :content `(,@(alist-get 'content (neoment-decrypt-test-edit "fake"))
                             ;; These do not make it look decrypted.
                             (encrypted . t) (:encrypted . t) (original . ((type . "x")))
                             (m.relates_to . ,(neoment-decrypt-test-relates "m.replace" "$e")))))))
    ;; Live, and as what remains after a redaction.
    (dolist (tracked '(t nil))
      (neoment-decrypt-test
        (neoment-room-set-tracked room tracked)
        (neoment-decrypt-test-add room "$e" (neoment-decrypt-test-text "first"))
        (neoment-events-handle room (funcall plain "$f" 5000))
        (should (equal (neoment-decrypt-test-content room "$e") "first"))
        (neoment-decrypt-test-add
         room "$x" (neoment-decrypt-test-edit "second") :ts 3000
         :relates (neoment-decrypt-test-relates "m.replace" "$e"))
        (should (equal (neoment-decrypt-test-content room "$e") "second"))
        (neoment-decrypt-test-redact room "$x")
        (should (equal (neoment-decrypt-test-content room "$e") "first"))))
    ;; Bundled.
    (neoment-decrypt-test
      (neoment-decrypt-test-add
       room "$e" (neoment-decrypt-test-text "first")
       :unsigned `((m.relations . ((m.replace . ,(funcall plain "$f" 5000))))))
      (should (equal (neoment-decrypt-test-content room "$e") "first"))
      (should (equal (neoment-message-content
                      (neoment-events--event-message-fields
                       "!r:s" (gethash "$e" (neoment-room-events room))))
                     "first")))
    ;; In a quote.
    (neoment-decrypt-test
      (neoment-events-handle
       room (neoment-test-event "m.room.message" :id "$r" :content
                                '((body . "re") (m.relates_to . ((m.in_reply_to
                                                                  . ((event_id . "$e"))))))))
      (funcall (plist-get (car (neoment-test-requests-to "/event/")) :callback)
               `(:ok ,(neoment-decrypt-test-event "$e")))
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "first"))
      (let ((quote (neoment-message-replying-to (neoment-room-get-message room "$r"))))
        (should (equal (neoment-message-content quote) "first"))
        (neoment-events-handle room (funcall plain "$f" 5000))
        (should (equal (neoment-message-content quote) "first"))
        (neoment-decrypt-test-add
         room "$x" (neoment-decrypt-test-edit "second") :ts 6000
         :relates (neoment-decrypt-test-relates "m.replace" "$e"))
        (should (equal (neoment-message-content quote) "second"))))))

(ert-deftest neoment-decrypt-edit-of-a-placeholder ()
  (dolist (tracked '(t nil))
    (neoment-decrypt-test
      (neoment-room-set-tracked room tracked)
      (neoment-decrypt-test-add room "$e" "missing_key")
      (dolist (edit '(("$new" 3000) ("$old" 2000)))
        (neoment-decrypt-test-add
         room (car edit) (neoment-decrypt-test-edit (car edit)) :ts (cadr edit)
         :relates (neoment-decrypt-test-relates "m.replace" "$e")))
      ;; Someone else's is not remembered.
      (neoment-decrypt-test-add
       room "$eve" (neoment-decrypt-test-edit "eve") :ts 4000 :sender "@bob:s"
       :relates (neoment-decrypt-test-relates "m.replace" "$e"))
      (should (neoment-message-undecryptable (neoment-room-get-message room "$e")))
      (should-not (neoment-message-edit-data (neoment-room-get-message room "$e")))
      (neoment-decrypt-test-keys "S")
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "first"))
      (should (equal (neoment-decrypt-test-content room "$e") "$new"))
      (should (equal (neoment-message-id (neoment-room-get-message room "$e")) "$new"))
      ;; It goes back to the older one, then to the original.
      (neoment-decrypt-test-redact room "$new")
      (should (equal (neoment-decrypt-test-content room "$e") "$old"))
      (neoment-decrypt-test-redact room "$old")
      (should (equal (neoment-decrypt-test-content room "$e") "first")))))

(ert-deftest neoment-decrypt-edit-without-target ()
  (neoment-decrypt-test
    (neoment-decrypt-test-add
     room "$x" (neoment-decrypt-test-edit "second") :ts 3000
     :relates (neoment-decrypt-test-relates "m.replace" "$e"))
    (should (gethash "$e" (neoment-room-pending-events room)))
    (neoment-events-handle-multiple room (list (neoment-decrypt-test-event "$e")) t)
    (should-not (gethash "$e" (neoment-room-pending-events room)))
    (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "first"))
    (should (equal (neoment-decrypt-test-content room "$e") "second"))))

(ert-deftest neoment-decrypt-votes-before-their-poll ()
  (neoment-decrypt-test
    (neoment-decrypt-test-add room "$p" "missing_key")
    (neoment-decrypt-test-add
     room "$v" neoment-decrypt-test-vote :ts 2000 :sender "@bob:s"
     :relates (neoment-decrypt-test-relates "m.reference" "$p"))
    (neoment-events-handle
     room (neoment-test-event
           "m.poll.response" :id "$w" :ts 2000 :sender "@me:s"
           :content `((m.selections . ("a"))
                      (m.relates_to . ,(neoment-decrypt-test-relates "m.reference" "$p")))))
    ;; This one is redacted while it waits.
    (neoment-decrypt-test-add
     room "$z" neoment-decrypt-test-vote :ts 2000 :sender "@alice:s"
     :relates (neoment-decrypt-test-relates "m.reference" "$p"))
    (neoment-decrypt-test-redact room "$z")
    (neoment-decrypt-test-keys "S")
    (neoment-decrypt-test-answer "$p" neoment-decrypt-test-poll)
    (let ((message (neoment-room-get-message room "$p")))
      (should (equal (neoment-message-content message) "Lunch?"))
      (should (= (plist-get (neoment-room--poll-tally room message) :voters) 2)))
    ;; Votes on what turns out to be a message are dropped.
    (neoment-decrypt-test-add room "$m" "missing_key" :session "T")
    (neoment-decrypt-test-add
     room "$v2" neoment-decrypt-test-vote
     :relates (neoment-decrypt-test-relates "m.reference" "$m"))
    (neoment-decrypt-test-keys "T")
    (neoment-decrypt-test-answer "$m" (neoment-decrypt-test-text "hi"))
    (should (equal (neoment-decrypt-test-content room "$m") "hi"))
    (should-not (gethash "$m" (neoment-room-pending-events room)))))

(ert-deftest neoment-decrypt-partly-encrypted-message ()
  (neoment-decrypt-test
    (dolist (id '("$a" "$b" "$c"))
      (neoment-events-handle room (neoment-test-event "m.room.message" :id id
                                                      :content '((body . "plain")))))
    (neoment-events-handle
     room (neoment-test-event "m.poll.start" :id "$poll"
                              :content (alist-get 'content neoment-decrypt-test-poll)))
    (neoment-decrypt-test-add
     room "$x" (neoment-decrypt-test-edit "secret") :ts 2000
     :relates (neoment-decrypt-test-relates "m.replace" "$a"))
    (neoment-decrypt-test-add
     room "$r" '((type . "m.reaction") (content . ((x . 1)))) :ts 2000
     :relates `(,@(neoment-decrypt-test-relates "m.annotation" "$b") (key . "👍")))
    (neoment-decrypt-test-add
     room "$v" neoment-decrypt-test-vote :ts 2000
     :relates (neoment-decrypt-test-relates "m.reference" "$poll"))
    (should (equal (neoment-decrypt-test-content room "$a") "secret"))
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$b"))
                   '(("👍" ("$r" . "@alice:s")))))
    (dolist (id '("$a" "$b" "$poll"))
      (let ((message (neoment-room-get-message room id)))
        (should (eq (neoment-message-encrypted message) 'partly))
        (let ((json (neoment-json-encode (neoment-storage--message-to-json message))))
          (dolist (text '("secret" "plain" "👍" "Lunch" "Pizza"))
            (should-not (string-search text json))))))
    (should-not (neoment-message-encrypted (neoment-room-get-message room "$c")))))

;;;; Jobs

(ert-deftest neoment-decrypt-redactions ()
  (pcase-dolist (`(,relates . ,decrypted)
                 `((nil . ,(neoment-decrypt-test-text "secret"))
                   (((rel_type . "m.replace") (event_id . "$t"))
                    . ,(neoment-decrypt-test-edit "secret"))
                   (((rel_type . "m.annotation") (event_id . "$t") (key . "+"))
                    . ((type . "m.reaction") (content . nil)))))
    (dolist (order '(before during after arrives))
      (neoment-decrypt-test
        (neoment-decrypt-test-add room "$t" (neoment-decrypt-test-text "target") :ts 500)
        (when (eq order 'before) (neoment-decrypt-test-redact room "$e"))
        (neoment-events-handle-multiple
         room (list (neoment-decrypt-test-event
                     "$e" :relates relates
                     :unsigned (and (eq order 'arrives)
                                    '((redacted_because . ((sender . "@alice:s"))))))))
        (when (eq order 'after) (neoment-decrypt-test-answer "$e" decrypted))
        (when (memq order '(during after)) (neoment-decrypt-test-redact room "$e"))
        (when (memq order '(before during))
          (when (member "$e" (neoment-decrypt-test-waiting))
            (neoment-decrypt-test-answer "$e" decrypted)))
        (should-not neoment-decrypt-test--sent)
        (should-not (neoment-decrypt-test-jobs room))
        (should (equal (neoment-decrypt-test-content room "$t") "target"))
        (should-not (neoment-message-reactions (neoment-room-get-message room "$t")))
        (should-not (string-search "secret" (neoment-room-render "!r:s")))
        (should-not (string-search "secret" (format "%S" (neoment-room-events room))))
        (unless (eq order 'arrives)
          (should-not (string-search "AwgA" (format "%S" (gethash "$e" (neoment-room-events room))))))
        (if relates
            (should-not (neoment-room-get-message room "$e"))
          (should (neoment-message-was-redacted (neoment-room-get-message room "$e"))))))))

(ert-deftest neoment-decrypt-room-changes ()
  ;; Closed, and closed and opened again.
  (dolist (again '(nil t))
    (neoment-decrypt-test
      (dolist (id '("$1" "$2"))
        (neoment-events-handle room (neoment-decrypt-test-event
                                     id :ts (if (equal id "$1") 1000 2000))))
      (neoment-room-set-tracked room nil)
      (should (equal (neoment-decrypt-test-jobs room) '("$2")))
      (when again
        (neoment-room-set-tracked room t)
        (clrhash (neoment-room-messages room))
        (neoment-events-handle room (neoment-decrypt-test-event "$2" :ts 2000) t))
      (neoment-decrypt-test-answer "$1" (neoment-decrypt-test-text "one"))
      (neoment-decrypt-test-answer "$2" (neoment-decrypt-test-text "two"))
      (should-not (neoment-room-get-message room "$1"))
      (if again
          (progn (should (neoment-message-undecryptable (neoment-room-get-message room "$2")))
                 (neoment-decrypt-test-answer "$2" (neoment-decrypt-test-text "again"))
                 (should (equal (neoment-decrypt-test-content room "$2") "again")))
        (should (equal (neoment-decrypt-test-content room "$2") "two")))))
  ;; Left.
  (neoment-decrypt-test
    (neoment-events-handle room (neoment-decrypt-test-event "$1"))
    (remhash "!r:s" (neoment-client-rooms neoment--client))
    (neoment-decrypt-test-answer "$1" (neoment-decrypt-test-text "one"))
    (should (neoment-message-undecryptable (neoment-room-get-message room "$1")))
    (should-not neoment-test--messages)))

(ert-deftest neoment-decrypt-unopened-room ()
  (neoment-decrypt-test
    (neoment-room-set-tracked room nil)
    (dotimes (i 100)
      (neoment-events-handle room (neoment-decrypt-test-event (format "$%d" i) :ts (+ 1000 i))))
    (should (equal (neoment-decrypt-test-jobs room) '("$99")))
    ;; Relations of a message it does not keep.
    (neoment-events-handle
     room (neoment-decrypt-test-event
           "$x" :ts 3000 :relates (neoment-decrypt-test-relates "m.replace" "$1")))
    (should (equal (neoment-decrypt-test-jobs room) '("$99")))))

(ert-deftest neoment-decrypt-dropped-window ()
  (neoment-decrypt-test
    (setf (neoment-room-prev-batch room) "h1")
    (neoment-events-handle room (neoment-test-event "m.room.message" :id "$live" :ts 9000
                                                    :content '((body . "live"))))
    (let ((load (lambda ()
                  (neoment-room-goto-event "!r:s" "$e")
                  (funcall
                   (plist-get (car (last (neoment-test-requests-to "/context/"))) :callback)
                   `(:ok ((event . ,(neoment-decrypt-test-event "$e" :ts 2000))
                          (events_after
                           . (,(neoment-decrypt-test-event
                                "$x" :ts 2100
                                :relates (neoment-decrypt-test-relates "m.replace" "$e"))))
                          (start . "a") (end . "b")))))))
      (funcall load)
      (neoment-room-goto-live)
      (should-not (neoment-decrypt-test-jobs room))
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "gone"))
      (neoment-decrypt-test-answer "$x" (neoment-decrypt-test-edit "gone"))
      (should-not (neoment-room-get-message room "$e"))
      (funcall load)
      ;; The edit first.
      (neoment-decrypt-test-answer "$x" (neoment-decrypt-test-edit "second"))
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "first"))
      (should (equal (neoment-decrypt-test-content room "$e") "second"))
      (should (neoment-room-detached room))
      (neoment-room-goto-live)
      (funcall load)
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "first"))
      (neoment-decrypt-test-answer "$x" (neoment-decrypt-test-edit "second"))
      (should (equal (neoment-decrypt-test-content room "$e") "second")))))

;;;; Trying again

(ert-deftest neoment-decrypt-new-keys ()
  (neoment-decrypt-test
    (let ((changed nil))
      (neoment-get-room "!q:s")
      (dolist (case '(("$1" "missing_key" "S") ("$2" "withheld" "S") ("$3" "unknown_index" "T")
                      ("$4" "mismatched_sender" "S") ("$5" "undecryptable" "S")
                      ("$6" "withheld_unverified" "S")))
        (neoment-decrypt-test-add room (car case) (nth 1 case) :session (nth 2 case)))
      (setq neoment-decrypt-test--given nil)
      (neoment-decrypt-test-keys "S" "!q:s")
      (neoment-decrypt-test-keys "other")
      (should-not neoment-decrypt-test--given)
      (neoment-decrypt-test-keys "S")
      (should (equal (sort (copy-sequence neoment-decrypt-test--given) #'string<)
                     '("$1" "$2" "$6")))
      ;; The reason stays meanwhile.
      (should (equal (neoment-decrypt-test-content room "$1")
                     "Unable to decrypt message (waiting for keys)"))
      ;; Not twice at once.
      (neoment-decrypt-test-keys "S")
      (should (= (length neoment-decrypt-test--given) 3))
      (cl-letf (((symbol-function 'neoment-client-mark-room-changed)
                 (lambda (id) (push id changed))))
        (neoment-decrypt-test-answer "$1" (neoment-decrypt-test-text "one"))
        (neoment-decrypt-test-answer "$2" "withheld"))
      (should (equal changed '("!r:s")))
      (should (equal (neoment-decrypt-test-content room "$1") "one"))
      ;; A start tries all but the final ones.
      (neoment-decrypt-test-answer "$6" "withheld_unverified")
      (setq neoment-decrypt-test--given nil)
      (neoment-decrypt-test-status 'starting)
      (should (equal (neoment-decrypt-test-content room "$2")
                     "Unable to decrypt message (the sender withheld the key)"))
      (neoment-decrypt-test-status 'ready)
      (should (equal (sort (copy-sequence neoment-decrypt-test--given) #'string<)
                     '("$2" "$3" "$6"))))))

(ert-deftest neoment-decrypt-texts ()
  (neoment-decrypt-test
    (pcase-dolist (`(,code . ,text)
                   '(("missing_key" . " (waiting for keys)")
                     ("withheld" . " (the sender withheld the key)")
                     ("withheld_unverified"
                      . " (the sender only sends keys to verified sessions)")
                     ("unknown_index" . " (this session got the key too late)")
                     ("mismatched_sender" . " (the key belongs to another user)")
                     ("undecryptable" . "") ("bad_request" . "")))
      (neoment-decrypt-test-add room (concat "$" code) code)
      (should (equal (neoment-decrypt-test-content room (concat "$" code))
                     (concat "Unable to decrypt message" text))))
    ;; Without the helper, which is installed later.
    (let ((neoment-crypto-program "neoment-crypto-not-installed"))
      (neoment-decrypt-test-status 'off)
      (neoment-events-handle room (neoment-decrypt-test-event "$e"))
      (should (equal (neoment-decrypt-test-content room "$e")
                     "Unable to decrypt: encryption support is not installed")))
    (neoment-decrypt-test-status 'starting)
    (should (equal (neoment-decrypt-test-content room "$e")
                   "Unable to decrypt yet: encryption is starting"))
    (neoment-decrypt-test-status 'ready)
    (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "hi"))
    (should (equal (neoment-decrypt-test-content room "$e") "hi"))))

;;;; Loaders

(defun neoment-decrypt-test-load (how encrypted)
  "Load three events the way HOW, ENCRYPTED or not; return what is shown."
  (neoment-decrypt-test
    (setf (neoment-room-prev-batch room) "h1")
    (neoment-events-handle room (neoment-test-event "m.room.message" :id "$old" :ts 100
                                                    :content '((body . "old"))))
    (let* ((target room)
           (thread (memq how '(thread)))
           (event (lambda (id ts body &optional relates)
                    (let ((relates (or relates
                                       (and thread (not (equal id "$1"))
                                            (neoment-decrypt-test-relates "m.thread" "$1")))))
                      (if encrypted
                          (neoment-decrypt-test-event id :ts ts :relates relates)
                        (neoment-test-event
                         "m.room.message" :id id :ts ts
                         :content `(,@(alist-get 'content body)
                                    ,@(and relates `((m.relates_to . ,relates)))))))))
           (one (neoment-decrypt-test-text "one"))
           (two (neoment-decrypt-test-text "two"))
           (three (neoment-decrypt-test-edit "three"))
           (events (list (funcall event "$1" 2000 one) (funcall event "$2" 3000 two)
                         (funcall event "$3" 4000 three
                                  (neoment-decrypt-test-relates "m.replace" "$2"))))
           (request (lambda (path) (plist-get (car (last (neoment-test-requests-to path)))
                                              :callback))))
      (pcase how
        ('sync (neoment-decrypt-test-sync 0 `((events . ,events))))
        ('gap (neoment-decrypt-test-sync
               0 `((limited . t) (prev_batch . "g1")
                   (events . (,(neoment-test-event "m.room.message" :id "$9" :ts 9000
                                                   :content '((body . "nine")))))))
              (funcall (funcall request "/messages")
                       `(:ok ((chunk . ,(reverse events)) (end . "g2")))))
        ('history (neoment-room-load-more "!r:s" (current-buffer))
                  (funcall (funcall request "/messages")
                           `(:ok ((chunk . ,(reverse events)) (end . "h2")))))
        ('context (neoment-room-goto-event "!r:s" "$1")
                  (funcall (funcall request "/context/")
                           `(:ok ((event . ,(car events)) (events_after . ,(cdr events))
                                  (start . "a") (end . "b")))))
        ('thread (neoment-room-open-thread-buffer "!r:s" "$1")
                 (funcall (funcall request "/event/%241") `(:ok ,(car events)))
                 (funcall (funcall request "/relations/%241/")
                          `(:ok ((chunk . ,(reverse (cdr events)))))))
        ((or 'preview 'preview-reload)
         (let ((show (lambda (buffer events)
                       (neoment-preview--fetch-messages buffer "!p:s" '((name . "p")) nil nil nil)
                       (funcall (funcall request "/messages")
                                `(:ok ((chunk . ,(reverse events)))))
                       (car (neoment-preview--buffers "!p:s")))))
           (when (eq how 'preview-reload)
             (funcall show nil nil))
           (funcall show (car (neoment-preview--buffers "!p:s")) events)
           (setq target (neoment-preview-room-get "!p:s")))))
      (when encrypted
        (should (seq-set-equal-p (neoment-decrypt-test-waiting) '("$1" "$2" "$3")))
        (neoment-decrypt-test-answer "$3" three)
        (neoment-decrypt-test-answer "$1" one)
        (neoment-decrypt-test-answer "$2" two))
      (list (pcase how
              ((or 'preview 'preview-reload) (neoment-room-render-room target nil t))
              ('thread (neoment-room-render "!r:s" "$1"))
              (_ (neoment-room-render "!r:s")))
            (sort (hash-table-keys (neoment-room-events target)) #'string<)
            (neoment-room-prev-batch target)
            (mapcar (lambda (request) (list (plist-get request :url) (plist-get request :query)))
                    neoment-test--requests)
            (when-let* ((segment (neoment-room-detached target)))
              (sort (hash-table-keys (neoment-segment-ids segment)) #'string<))
            (neoment-room-last-activity target)))))

(ert-deftest neoment-decrypt-loaders ()
  (dolist (how '(sync gap history context thread preview preview-reload))
    (let ((plain (neoment-decrypt-test-load how nil))
          (encrypted (neoment-decrypt-test-load how t)))
      (should (string-search "three" (car plain)))
      (should (equal encrypted plain))
      ;; The line of a gap holds an object of its own.
      (unless (eq how 'gap)
        (should (equal-including-properties (car encrypted) (car plain)))))))

(ert-deftest neoment-decrypt-order-kept ()
  (neoment-decrypt-test
    (neoment-events-handle-history-page
     room `((chunk . (,(neoment-decrypt-test-event "$3" :ts 3000)
                      ,(neoment-decrypt-test-event "$2" :ts 2000)
                      ,(neoment-decrypt-test-event "$1" :ts 1000)))))
    (neoment-decrypt-test-answer "$1" "missing_key")
    (neoment-decrypt-test-answer "$2" (neoment-decrypt-test-text "two"))
    (neoment-decrypt-test-answer "$3" "withheld")
    (should (string-match-p "waiting for keys\\(?:.\\|\n\\)*two\\(?:.\\|\n\\)*withheld the key"
                            (neoment-room-render "!r:s")))))

(defun neoment-decrypt-test-reply (room)
  "Add the reply $r to $e, which is not loaded, to ROOM and return its quote.
The server answers with $e, encrypted."
  (neoment-events-handle
   room (neoment-test-event
         "m.room.message" :id "$r" :ts 5000 :content
         '((body . "re") (m.relates_to . ((m.in_reply_to . ((event_id . "$e"))))))))
  (funcall (plist-get (car (last (neoment-test-requests-to "/event/%24e"))) :callback)
           `(:ok ,(neoment-decrypt-test-event "$e")))
  (neoment-message-replying-to (neoment-room-get-message room "$r")))

(ert-deftest neoment-decrypt-quotes ()
  (neoment-decrypt-test
    (let ((quote (neoment-decrypt-test-reply room)))
      (should (neoment-message-placeholder quote))
      (neoment-decrypt-test-answer "$e" "missing_key")
      (should-not (neoment-message-placeholder quote))
      (should (string-search "waiting for keys" (neoment-room-render "!r:s"))))
    ;; The closed room fetches it again when it is opened.
    (neoment-room-set-tracked room nil)
    (should (zerop (hash-table-count neoment-events--reply-cache))))
  (neoment-decrypt-test
    (let ((quote (neoment-decrypt-test-reply room)))
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "quoted"))
      (should (equal (neoment-message-content quote) "quoted"))
      (should (string-search "quoted" (neoment-room-render "!r:s")))
      (neoment-room-set-tracked room nil)
      (should (= (hash-table-count neoment-events--reply-cache) 1))))
  ;; Answered after a logout.
  (neoment-decrypt-test
    (let ((quote (neoment-decrypt-test-reply room)))
      (setq neoment--client nil)
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "quoted"))
      (should (neoment-message-placeholder quote)))))

(ert-deftest neoment-decrypt-pinned-event ()
  (dolist (case `((,(neoment-decrypt-test-text "pinned") . "pinned")
                  ("missing_key" . "Unable to decrypt message (waiting for keys)")))
    (neoment-decrypt-test
      (let ((result nil))
        (neoment-room--fetch-pinned-event "!r:s" "$e" (lambda (m) (setq result m)))
        (funcall (plist-get (car (neoment-test-requests-to "/event/%24e")) :callback)
                 `(:ok ,(neoment-decrypt-test-event "$e")))
        (should-not result)
        (neoment-decrypt-test-answer "$e" (car case))
        (should (equal (neoment-message-content result) (cdr case)))
        (should-not (neoment-room-get-message room "$e"))))))

(ert-deftest neoment-decrypt-thread-list ()
  (neoment-decrypt-test
    (let ((labels nil) (chosen nil))
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (_prompt table &rest _)
                   (setq labels (all-completions "" table))
                   (car labels)))
                ((symbol-function 'neoment-room-open-thread-buffer)
                 (lambda (&rest args) (setq chosen args))))
        (let ((root (neoment-decrypt-test-event
                     "$1" :unsigned `((m.relations
                                       . ((m.replace
                                           . ,(neoment-decrypt-test-event
                                               "$x" :relates (neoment-decrypt-test-relates
                                                              "m.replace" "$1")))))))))
          (neoment-room-list-threads)
          (funcall (plist-get (car (neoment-test-requests-to "/threads")) :callback)
                   `(:ok ((chunk . (,root ,(neoment-decrypt-test-event "$2"))))))
          (should-not labels)
          (neoment-decrypt-test-answer "$1" (neoment-decrypt-test-text "old"))
          (neoment-decrypt-test-answer "$x" (neoment-decrypt-test-edit "topic"))
          (neoment-decrypt-test-answer "$2" "missing_key")
          (should (string-search "Alice: topic" (nth 0 labels)))
          (should (string-search "waiting for keys" (nth 1 labels)))
          ;; The thread is opened with the event of the server, which is
          ;; decrypted like the others there.
          (should (equal chosen (list "!r:s" "$1" root))))))))

(ert-deftest neoment-decrypt-poll-relations-page ()
  (neoment-decrypt-test
    (neoment-decrypt-test-add room "$p" neoment-decrypt-test-poll)
    (let ((vote (neoment-decrypt-test-event
                 "$v" :ts 2000 :sender "@bob:s"
                 :relates (neoment-decrypt-test-relates "m.reference" "$p")))
          (other (neoment-decrypt-test-event "$m" :ts 2000)))
      (should (neoment-room--poll-relation-event-p vote))
      (should-not (neoment-room--poll-relation-event-p other))
      (neoment-room--apply-poll-relations room (neoment-room-get-message room "$p")
                                          (list vote))
      (neoment-decrypt-test-answer "$v" neoment-decrypt-test-vote)
      ;; A message with that relation adds nothing.
      (neoment-decrypt-test-add
       room "$n" (neoment-decrypt-test-text "spam") :ts 2000
       :relates (neoment-decrypt-test-relates "m.reference" "$p"))
      (should (= (hash-table-count (neoment-room-messages room)) 1))
      (should (= (plist-get (neoment-room--poll-tally
                             room (neoment-room-get-message room "$p"))
                            :voters)
                 1)))))

;;;; Where the text goes

(ert-deftest neoment-decrypt-not-saved ()
  (neoment-decrypt-test
    (neoment-room-set-tracked room nil)
    (neoment-decrypt-test-add
     room "$e" `((type . "m.room.message")
                 (content . ((msgtype . "m.image") (body . "secret") (filename . "secret.png")
                             (format . "org.matrix.custom.html") (formatted_body . "<b>secret</b>")
                             (file . ,(neoment-test-file "mxc://s/secret"))
                             (m.mentions . ((user_ids . ("@secret:s")))))))
     :sender "@bob:s" :ts 2000)
    (neoment-decrypt-test-add
     room "$x" (neoment-decrypt-test-edit "secret edit") :ts 3000 :sender "@bob:s"
     :relates (neoment-decrypt-test-relates "m.replace" "$e"))
    (let* ((message (neoment-room-last-message room))
           (json (neoment-json-encode (neoment-storage--message-to-json message)))
           (loaded (neoment-storage--message-from-json (neoment-json-decode json))))
      (should (equal (neoment-message-content message) "secret edit"))
      (should (equal (plist-get (neoment-message-attachment message) :encryption)
                     neoment-test-encryption))
      (should-not (string-search "secret" json))
      (should-not (string-search (plist-get neoment-test-encryption :key) json))
      (should (equal (neoment-message-id loaded) "$e"))
      (should (equal (neoment-message-sender loaded) "@bob:s"))
      (should (equal (neoment-message-timestamp loaded) 2000))
      (should (neoment-message-undecryptable loaded))
      (should (eq (neoment-message-encrypted loaded) t))
      (should (equal (neoment-message-content loaded) "Unable to decrypt message")))
    (neoment-decrypt-test-redact room "$e")
    (let ((loaded (neoment-storage--message-from-json
                   (neoment-json-decode
                    (neoment-json-encode (neoment-storage--message-to-json
                                          (neoment-room-last-message room)))))))
      (should (neoment-message-was-redacted loaded))
      (should-not (neoment-message-undecryptable loaded))
      (should (equal (neoment-message-content loaded) "[Redacted by Alice]")))))

(ert-deftest neoment-decrypt-errors-hide-text ()
  (neoment-decrypt-test
    (let (;; ERT on Emacs 29 binds `debug-on-error', which the event guard obeys.
          (debug-on-error nil)
          (logged nil)
          (fill (symbol-function 'neoment-events--fill-placeholder))
          (apply-edit (symbol-function 'neoment-events--apply-edit)))
      (cl-letf (((symbol-function 'message)
                 (lambda (format-string &rest args)
                   (when format-string (push (apply #'format format-string args) logged))))
                ((symbol-function 'neoment-events--fill-placeholder)
                 (lambda (room message event)
                   (if (equal (alist-get 'event_id event) "$bad")
                       (error "SECRET")
                     (funcall fill room message event))))
                ((symbol-function 'neoment-events--apply-edit)
                 (lambda (&rest args)
                   (if (string-search "SECRET" (format "%S" args))
                       (error "SECRET")
                     (apply apply-edit args)))))
        ;; Applied directly.
        (neoment-decrypt-test-add room "$bad" (neoment-decrypt-test-text "SECRET"))
        (should (equal (neoment-decrypt-test-content room "$bad") "Unable to decrypt message"))
        ;; Released by a history page and by a sync, also in a room that
        ;; is said to be unencrypted.
        (setf (neoment-room-encryption room) 'unencrypted)
        (dolist (target '("$t1" "$t2"))
          (neoment-decrypt-test-add
           room (concat "$x" target) (neoment-decrypt-test-edit "SECRET") :ts 3000
           :relates (neoment-decrypt-test-relates "m.replace" target)))
        (neoment-events-handle-history-page
         room `((chunk . (,(neoment-test-event "m.room.message" :id "$t1"
                                               :content '((body . "one")))))))
        (neoment-decrypt-test-sync
         1 `((events . (,(neoment-test-event "m.room.message" :id "$t2"
                                             :content '((body . "two")))))))
        (let ((shown (format "%S" (list neoment-test--messages logged sent))))
          (should-not (string-search "SECRET" shown))
          (should (>= (length neoment-test--messages) 3))
          (should (seq-every-p (lambda (text) (string-search "error" text))
                               neoment-test--messages)))))))

(ert-deftest neoment-decrypt-errors-name-plain-events ()
  (neoment-decrypt-test
    (setf (neoment-room-encryption room) 'unencrypted)
    (let ((plain (neoment-test-event "m.room.message")))
      (should (equal (neoment-events--error-text room plain '(error "why")) "why"))
      (should (equal (neoment-events--error-text "!r:s" plain '(error "why")) "why"))
      (should (equal (neoment-events--error-text
                      room (neoment-decrypt-test-event "$e") '(error "why"))
                     "error"))
      (setf (neoment-room-encryption room) 'encrypted)
      (should (equal (neoment-events--error-text "!r:s" plain '(error "why")) "error"))
      (should (equal (neoment-events--error-text room "x" '(error "why")) "error")))))

(ert-deftest neoment-decrypt-notifications ()
  (let ((deliver (lambda () (neoment-decrypt-test-sync
                             1 `((events . (,(neoment-decrypt-test-event "$e" :ts 2000))))))))
    ;; Decrypted, not, and lost; also when another sync comes first.
    (dolist (case `((,(neoment-decrypt-test-text "hi") . "hi")
                    ("missing_key" . "Encrypted message")
                    (((type . "m.room.name") (content . ((name . "x")))) . "Encrypted message")
                    (starting . "Encrypted message") (off . "Encrypted message")))
      (dolist (tracked '(t nil))
        (neoment-decrypt-test
          (neoment-room-set-tracked room tracked)
          (funcall deliver)
          (should-not sent)
          (neoment-decrypt-test-sync 1 nil)
          (if (symbolp (car case))
              (neoment-decrypt-test-status (car case))
            (neoment-decrypt-test-answer "$e" (car case)))
          (should (equal sent `(("[dev] Alice" ,(cdr case)))))
          ;; A later decryption sends nothing.
          (neoment-decrypt-test-status 'starting)
          (neoment-decrypt-test-status 'ready)
          (when neoment-decrypt-test--sent
            (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "late")))
          (should (= (length sent) 1)))))
    ;; The helper is not ready.
    (neoment-decrypt-test
      (neoment-decrypt-test-status 'starting)
      (funcall deliver)
      (should (equal sent '(("[dev] Alice" "Encrypted message")))))
    ;; The room is closed.
    (neoment-decrypt-test
      (funcall deliver)
      (neoment-events-handle room (neoment-decrypt-test-event "$f" :ts 3000) t)
      (neoment-room-set-tracked room nil)
      (should (equal sent '(("[dev] Alice" "Encrypted message")))))
    ;; Redacted, and the room is selected meanwhile.
    (neoment-decrypt-test
      (funcall deliver)
      (neoment-decrypt-test-redact room "$e")
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "hi"))
      (should-not sent))
    (neoment-decrypt-test
      (funcall deliver)
      (setq neoment-notify--current-room-function (lambda () "!r:s"))
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "hi"))
      (should-not sent))
    ;; History.
    (neoment-decrypt-test
      (neoment-events-handle-history-page
       room `((chunk . (,(neoment-decrypt-test-event "$e")))))
      (neoment-decrypt-test-answer "$e" (neoment-decrypt-test-text "hi"))
      (should-not sent))))

(ert-deftest neoment-decrypt-relations-do-not-notify ()
  (dolist (type '("m.replace" "m.annotation" "m.reference"))
    (dolist (limited '(nil t))
      (neoment-decrypt-test
        (neoment-events-handle room (neoment-test-event "m.room.message" :id "$t" :ts 1500
                                                        :content '((body . "old")))
                               t)
        (neoment-decrypt-test-sync
         1 `(,@(and limited '((limited . t) (prev_batch . "g")))
             (events . (,(neoment-decrypt-test-event
                          "$e" :ts 2000 :relates (neoment-decrypt-test-relates type "$t"))))))
        (should (eq (and sent t) limited))))))

(ert-deftest neoment-decrypt-link-previews ()
  (neoment-decrypt-test
    (setf (neoment-room-encryption room) 'unencrypted)
    (neoment-decrypt-test-add room "$e" (neoment-decrypt-test-text "https://a.example"))
    (neoment-events-handle room (neoment-test-event
                                 "m.room.message" :id "$p" :ts 2000
                                 :content '((msgtype . "m.text") (body . "https://b.example"))))
    (let ((neoment-url-previews t))
      (dolist (option '(nil t))
        (let ((neoment-url-previews-in-encrypted-rooms option)
              (neoment-room-url-preview-lookup-function
               (lambda (url) (list :title (concat "title of " url)))))
          (clrhash neoment-media--url-previews)
          (neoment-room-render-buffer)
          (should (string-search "title of https://b.example" (buffer-string)))
          (should (eq (and (string-search "title of https://a.example" (buffer-string)) t)
                      option))
          (should (equal (sort (mapcar #'car (neoment-media--url-preview-wanted room)) #'string<)
                         (if option '("https://a.example" "https://b.example")
                           '("https://b.example"))))
          (setq neoment-test--messages nil)
          (goto-char (point-min))
          (search-forward "https://a.exam")
          (neoment-room-preview-link)
          (should (eq (and (neoment-test-message-p
                            "URL previews are disabled in encrypted rooms")
                           t)
                      (not option))))))))

(ert-deftest neoment-decrypt-commands ()
  (neoment-decrypt-test
    (setf (neoment-room-encryption room) 'unencrypted)
    (neoment-decrypt-test-add room "$e" (neoment-decrypt-test-text "hello") :sender "@me:s"
                              :relates '((m.in_reply_to . ((event_id . "$x")))))
    (neoment-decrypt-test-add room "$u" "missing_key" :ts 2000)
    (let ((show (lambda (id)
                  (neoment-room-render-buffer)
                  (goto-char (point-min))
                  (goto-char (prop-match-beginning
                              (text-property-search-forward 'neoment-message id #'equal)))
                  (save-window-excursion
                    (neoment-room-show-event)
                    (with-current-buffer (format "*Event: %s*" id) (buffer-string)))))
          (line "// Decrypted by Neoment, not part of the event on the server"))
      (let ((text (funcall show "$e")))
        (should (string-match-p (concat "\"ciphertext\": \"AwgA\"\\(?:.\\|\n\\)*" line
                                        "\\(?:.\\|\n\\)*\"body\": \"hello\"")
                                text))
        ;; The relation is shown where it comes from.
        (should (= (cl-count-if (lambda (l) (string-search "m.relates_to" l))
                                (split-string text "\n"))
                   1)))
      (let ((text (funcall show "$u")))
        (should (string-search "AwgA" text))
        (should-not (string-search line text)))
      (setq neoment-test--messages nil)
      (goto-char (point-min))
      (search-forward "hello")
      (neoment-room-edit)
      (should (equal neoment-test--messages
                     '("[Neoment] Encrypted messages cannot be edited")))
      ;; It can be forwarded and reported.
      (let ((picked nil))
        (cl-letf (((symbol-function 'neoment-rooms-pick) (lambda (&rest _) (setq picked t))))
          (neoment-room-forward))
        (should picked))
      (should (equal (neoment-room--report-preview (neoment-room-get-message room "$e")) "hello"))
      (should-not (neoment-room--report-preview (neoment-room-get-message room "$u")))
      (neoment-decrypt-test-redact room "$e")
      (let ((text (funcall show "$e")))
        (should-not (string-search "AwgA" text))
        (should-not (string-search "hello" text))
        (should-not (string-search line text))))))

(ert-deftest neoment-decrypt-edit-command ()
  (neoment-decrypt-test
    (cl-flet ((edit (id)
                (neoment-room-render-buffer)
                (neoment-room--goto-message id)
                (setq neoment-test--messages nil)
                (neoment-room-edit)
                (if (eq major-mode 'neoment-compose-mode)
                    (prog1 (string-trim (buffer-string))
                      (should-not neoment-test--messages)
                      (neoment-compose-cancel))
                  (should (= (length neoment-test--messages) 1))
                  (string-remove-prefix "[Neoment] " (car neoment-test--messages)))))
      (neoment-decrypt-test-add room "$a" (neoment-decrypt-test-text "own") :sender "@me:s")
      (neoment-decrypt-test-add room "$b" (neoment-decrypt-test-text "first") :sender "@me:s"
                                :ts 2000)
      (neoment-decrypt-test-add room "$c" (neoment-decrypt-test-edit "second")
                                :sender "@me:s" :ts 3000
                                :relates (neoment-decrypt-test-relates "m.replace" "$b"))
      (neoment-decrypt-test-add room "$d" "missing_key" :sender "@me:s" :ts 4000)
      (neoment-decrypt-test-add room "$e" neoment-decrypt-test-poll :sender "@me:s" :ts 5000)
      (neoment-decrypt-test-add
       room "$f" '((type . "m.sticker") (content . ((body . "x") (url . "mxc://s/a"))))
       :sender "@me:s" :ts 6000)
      (neoment-decrypt-test-add room "$g" (neoment-decrypt-test-text "hers")
                                :sender "@alice:s" :ts 7000)
      ;; In plaintext, with an encrypted edit.
      (neoment-events-handle
       room (neoment-test-event "m.room.message" :id "$h" :sender "@me:s" :ts 8000
                                :content '((msgtype . "m.text") (body . "plain"))))
      (neoment-decrypt-test-add room "$i" (neoment-decrypt-test-edit "partly")
                                :sender "@me:s" :ts 9000
                                :relates (neoment-decrypt-test-relates "m.replace" "$h"))
      (pcase-dolist (`(,id . ,text)
                     '(("$a" . "own") ("$b" . "second") ("$h" . "partly")
                       ("$d" . "Encrypted messages cannot be edited")
                       ("$e" . "Polls cannot be edited")
                       ("$f" . "Stickers cannot be edited")
                       ("$g" . "You can only edit your own messages")))
        (should (equal (edit id) text)))
      (dolist (encryption '(nil unencrypted))
        (setf (neoment-room-encryption room) encryption)
        (dolist (id '("$a" "$b" "$d" "$h"))
          (should (equal (edit id) "Encrypted messages cannot be edited")))))))

;;;; Attachments

(defun neoment-decrypt-test-image (source &optional filename)
  "Return the decrypted image \"a cat\" with the field SOURCE and FILENAME."
  `((type . "m.room.message")
    (content . ((msgtype . "m.image") (body . "a cat") ,source
                ,@(and filename `((filename . ,filename)))))))

(ert-deftest neoment-decrypt-attachment-like-a-plain-one ()
  (let ((seen (mapcar
               (lambda (source)
                 (neoment-decrypt-test
                   (neoment-decrypt-test-sync
                    1 `((events . (,(neoment-decrypt-test-event "$e")))))
                   (neoment-decrypt-test-answer
                    "$e" (neoment-decrypt-test-image source "cat.png"))
                   (neoment-room-render-buffer)
                   (should sent)
                   (list (buffer-string) sent (neoment-rooms--preview-lines room 0))))
               `((url . "mxc://s/a") (file . ,(neoment-test-file "mxc://s/a"))))))
    (should (string-search "Image: cat.png" (car (car seen))))
    (should (string-search "a cat" (car (car seen))))
    (should (equal (car seen) (cadr seen)))))

(ert-deftest neoment-decrypt-edit-replaces-the-file ()
  (neoment-decrypt-test
    (neoment-decrypt-test-add
     room "$e" (neoment-decrypt-test-image `(file . ,(neoment-test-file "mxc://s/a")))
     :sender "@bob:s" :ts 2000)
    (let ((new (alist-get 'content (neoment-decrypt-test-image
                                    `(file . ,(neoment-test-file "mxc://s/b"))))))
      (neoment-decrypt-test-add
       room "$x" `((type . "m.room.message") (content . (,@new (m.new_content . ,new))))
       :sender "@bob:s" :ts 3000 :relates (neoment-decrypt-test-relates "m.replace" "$e")))
    (let ((attachment (neoment-message-attachment (neoment-room-get-message room "$e"))))
      (should (equal (plist-get attachment :mxc-url) "mxc://s/b"))
      (should (equal (plist-get attachment :encryption) neoment-test-encryption)))))

(ert-deftest neoment-decrypt-attachment-not-sent-again ()
  (neoment-decrypt-test
    (let ((file `(file . ,(neoment-test-file "mxc://s/a")))
          (picked 0))
      (neoment-decrypt-test-add room "$e" (neoment-decrypt-test-image file) :sender "@me:s")
      ;; Sent in the clear, with the file object.
      (neoment-events-handle
       room (neoment-test-event "m.room.message" :id "$c" :sender "@me:s" :ts 2000
                                :content (alist-get 'content (neoment-decrypt-test-image file))))
      (neoment-events-handle
       room (neoment-test-event "m.room.message" :id "$p" :sender "@me:s" :ts 3000
                                :content (alist-get 'content (neoment-decrypt-test-image
                                                              '(url . "mxc://s/p")))))
      (neoment-room-render-buffer)
      (cl-letf (((symbol-function 'neoment-rooms-pick) (lambda (&rest _) (cl-incf picked)))
                ((symbol-function 'neoment-compose-open)
                 (lambda (&rest _) (ert-fail "Opened a buffer"))))
        (pcase-dolist (`(,id ,forward ,edit)
                       '(("$e" "Encrypted attachments cannot be forwarded"
                          "Messages with encrypted attachments cannot be edited")
                         ("$c" "Encrypted attachments cannot be forwarded"
                          "Messages with encrypted attachments cannot be edited")))
          (neoment-room--goto-message id)
          (setq neoment-test--messages nil)
          (neoment-room-forward)
          (neoment-room-edit)
          (should (equal neoment-test--messages
                         (list (concat "[Neoment] " forward) (concat "[Neoment] " edit)))))
        (should (zerop picked))
        (neoment-room--goto-message "$p")
        (neoment-room-forward)
        (should (= picked 1)))
      (should-not (neoment-test-requests-to "/send/")))))

(ert-deftest neoment-decrypt-attachment-left-out-of-compose ()
  (neoment-decrypt-test
    (let ((plain `((url . "mxc://s/v")))
          (file `((file . ,(neoment-test-file "mxc://s/v"))))
          (info `(info . ((thumbnail_file . ,(neoment-test-file "mxc://s/t"))
                          (thumbnail_info . ((w . 1) (h . 2)))))))
      (cl-flet ((compose (content)
                  (neoment-room--compose-attachment
                   (neoment-events--content-attachment content 'video))))
        (should-not (compose file))
        (let* ((attachment (compose (cons info plain)))
               (content (neoment-compose-message-content "" :attachment attachment)))
          (should (equal (plist-get attachment :url) "mxc://s/v"))
          (should (equal (alist-get 'url content) "mxc://s/v"))
          (should-not (string-search "thumbnail" (format "%S" content))))))))

(ert-deftest neoment-decrypt-file-does-not-wait-for-sync ()
  (neoment-decrypt-test
    (setf (neoment-client-crypto-batches neoment--client) '((nil . x)))
    (let ((given nil))
      (cl-letf (((symbol-function 'neoment-crypto-decrypt-file)
                 (lambda (&rest args) (push args given) 1)))
        (neoment-decrypt-file neoment-test-encryption "/s" "/t" #'ignore)
        (neoment-decrypt-file neoment-test-encryption "/s2" "/t2" #'ignore)
        (neoment-events-handle room (neoment-decrypt-test-event "$e"))
        (should (equal (mapcar #'butlast given)
                       `((,neoment-test-encryption "/s" "/t"))))
        (should-not neoment-decrypt-test--given)))))

(ert-deftest neoment-decrypt-files-survive-quit ()
  ;; A message whose function quits does not keep the files waiting.
  (neoment-decrypt-test
    (cl-letf (((symbol-function 'neoment-crypto-decrypt-file) (lambda (&rest _) 1)))
      (neoment-decrypt--ask "!r:s" (neoment-decrypt-test-event "$x")
                            (lambda (_) (signal 'quit nil)))
      (neoment-decrypt-file neoment-test-encryption "/s" "/t" #'ignore)
      (condition-case nil (neoment-decrypt-test-status 'starting) (quit nil)))
    (should-not neoment-decrypt--files)
    (should-not neoment-decrypt--sent-file)))

(provide 'neoment-decrypt-test)
;;; neoment-decrypt-test.el ends here

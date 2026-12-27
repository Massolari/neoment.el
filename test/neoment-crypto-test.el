;;; neoment-crypto-test.el --- Tests for the encryption helper  -*- lexical-binding: t; -*-

;;; Commentary:

;; Most tests run fake-crypto-helper.sh.  The last one runs the real
;; helper when crypto/target/debug/neoment-crypto was built, and fails
;; without it when NEOMENT_TEST_CRYPTO_HELPER is set, as in CI.
;;
;; Entries go to a netrc file in the temporary directory of each test.

;;; Code:

(require 'test-helper)
(require 'neoment)

(defvar auth-source-ignore-non-existing-file)

(defconst neoment-crypto-test-directory
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory of the tests.")

(defconst neoment-crypto-test-generated (make-string 64 ?1)
  "Passphrase the fake helper generates.")

(defun neoment-crypto-test-netrc ()
  "Return the name of the netrc file of the test."
  (expand-file-name "netrc" user-emacs-directory))

(defun neoment-crypto-test-add-entry (passphrase)
  "Replace the netrc file by an entry with PASSPHRASE for @me:s."
  (with-temp-file (neoment-crypto-test-netrc)
    (when passphrase
      (insert "machine neoment-crypto login @me:s password " passphrase "\n")))
  (auth-source-forget-all-cached))

(defmacro neoment-crypto-test (mode &rest body)
  "Run BODY logged in as @me:s, with the fake helper in MODE.
Emacs counts as idle, so the questions come at once.  The netrc file
exists and is empty, and entries are saved without a question.  Any
question of the client fails the test."
  (declare (indent 1))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let* ((neoment--client nil)
              (neoment-crypto--state nil)
              (neoment-crypto--idle-delay 0)
              (neoment-crypto--locked-store nil)
              (neoment-token--last nil)
              (neoment-token--waiters nil)
              (neoment-auth--cancel-functions nil)
              (neoment-crypto-program (expand-file-name "fake-crypto-helper.sh"
                                                        neoment-crypto-test-directory))
              (auth-sources (list (neoment-crypto-test-netrc)))
              (auth-source-save-behavior t)
              (process-environment
               (append (list (concat "FAKE_MODE=" ,mode)
                             (concat "FAKE_LOG=" (expand-file-name "log" user-emacs-directory)))
                       process-environment)))
         (neoment-crypto-test-add-entry nil)
         (neoment-test-new-client)
         (cl-letf (((symbol-function 'current-idle-time) (lambda () (seconds-to-time 1)))
                   ((symbol-function 'yes-or-no-p)
                    (lambda (&rest _) (ert-fail "Asked a question")))
                   ((symbol-function 'neoment-sync--run) #'ignore)
                   ((symbol-function 'neoment-rooms-open) #'ignore))
           (unwind-protect
               ;; A started helper sends key requests.
               (neoment-test-with-http (lambda (_) 'pending) ,@body)
             (neoment-crypto-stop)
             (auth-source-forget-all-cached)))))))

(defmacro neoment-crypto-test-wait (condition)
  "Wait until CONDITION is non-nil, and fail after 20 seconds."
  `(let ((deadline (+ (float-time) 20)))
     (while (not (or ,condition (> (float-time) deadline)))
       (accept-process-output nil 0.01))
     (should ,condition)))

(defun neoment-crypto-test-ready-p ()
  "Return non-nil when the current helper is ready."
  (and neoment-crypto--state (neoment-crypto--state-ready-since neoment-crypto--state)))

(defun neoment-crypto-test-start ()
  "Start the helper and wait until it is ready."
  (neoment-crypto-start)
  (neoment-crypto-test-wait (neoment-crypto-test-ready-p)))

(defun neoment-crypto-test-start-fails (text)
  "Start the helper and wait until encryption is off for the reason TEXT."
  (setq neoment-test--messages nil)
  (neoment-crypto-start)
  (neoment-crypto-test-wait (null neoment-crypto--state))
  (should (equal neoment-test--messages
                 (list (concat "[Neoment] Encryption is off: " text)))))

(defun neoment-crypto-test-process ()
  "Return the process of the current helper."
  (neoment-crypto--state-process neoment-crypto--state))

(defun neoment-crypto-test-processes ()
  "Return the live helper processes."
  (seq-filter (lambda (p) (and (string-prefix-p "neoment-crypto" (process-name p))
                               (process-live-p p)))
              (process-list)))

(defun neoment-crypto-test-log ()
  "Return the requests the fake helper got."
  (let ((file (expand-file-name "log" user-emacs-directory)))
    (when (file-exists-p file)
      (with-temp-buffer
        (insert-file-contents file)
        (mapcar #'neoment-json-decode (split-string (buffer-string) "\n" t))))))

(defun neoment-crypto-test-commands ()
  "Return the names of the commands the fake helper got.
`outgoing_requests' is left out: every helper that is ready gets it."
  (remove "outgoing_requests"
          (mapcar (lambda (request) (alist-get 'command request))
                  (neoment-crypto-test-log))))

(defun neoment-crypto-test-requests (command)
  "Return the arguments of each COMMAND the fake helper got."
  (mapcar (lambda (request) (alist-get 'args request))
          (seq-filter (lambda (request) (equal (alist-get 'command request) command))
                      (neoment-crypto-test-log))))

(defun neoment-crypto-test-store ()
  "Return the key store directory of @me:s."
  (neoment-crypto-store-directory "@me:s" neoment-default-device-id))

(defun neoment-crypto-test-store-key ()
  "Return the passphrase the fake helper made the key store with, or nil."
  (let ((file (expand-file-name "matrix-sdk-crypto.sqlite3" (neoment-crypto-test-store))))
    (when (file-exists-p file)
      (with-temp-buffer (insert-file-contents file) (buffer-string)))))

(defun neoment-crypto-test-netrc-text ()
  "Return the contents of the netrc file."
  (with-temp-buffer
    (insert-file-contents (neoment-crypto-test-netrc))
    (buffer-string)))

;;;; Requests

(defmacro neoment-crypto-test-lines (&rest body)
  "Run BODY with a ready `state' whose process only swallows its input.
\(request NAME) sends a request, whose results are added to `results' as
\(NAME . RESULT)."
  (declare (indent 0))
  `(neoment-crypto-test nil
     (let* ((results nil)
            (state (neoment-crypto--state-create
                    :ready-since (float-time)
                    :process (make-process :name "neoment-crypto" :noquery t
                                           :connection-type 'pipe :coding 'binary
                                           :command '("sh" "-c" "cat >/dev/null")
                                           :sentinel #'ignore))))
       (setq neoment-crypto--state state)
       (cl-flet ((request (name &optional timeout)
                   (neoment-crypto-request
                    "x" nil (lambda (result) (setq results (append results (list (cons name result)))))
                    timeout)))
         ,@body))))

(ert-deftest neoment-crypto-replies-in-reverse-order ()
  (neoment-crypto-test-lines
    (request 'a)
    (request 'b)
    ;; Both arrive at once.
    (neoment-crypto--filter state "{\"id\":2,\"result\":\"two\"}\n{\"id\":1,\"result\":\"one\"}\n")
    (should (equal results '((b :ok "two") (a :ok "one"))))
    (should (zerop (hash-table-count (neoment-crypto--state-pending state))))))

(ert-deftest neoment-crypto-reply-in-pieces ()
  (neoment-crypto-test-lines
    (request 'a)
    (let ((bytes (encode-coding-string "{\"id\":1,\"result\":\"é\\n漢\"}\n" 'utf-8)))
      (dotimes (i (length bytes))
        (should-not results)
        (neoment-crypto--filter state (substring bytes i (1+ i)))))
    (should (equal results '((a :ok "é\n漢"))))))

(ert-deftest neoment-crypto-junk-lines ()
  (neoment-crypto-test-lines
    (request 'a)
    (let (shown)
      (cl-letf (((symbol-function 'message)
                 (lambda (format-string &rest args)
                   (push (apply #'format format-string args) shown))))
        (dolist (line '("SECRET" "" "[1]" "3" "null" "{\"id\":9,\"result\":\"SECRET\"}"
                        "{\"id\":null,\"result\":1}" "\377\376" "{\"SECRET\":1}"))
          (neoment-crypto--filter state (concat line "\n"))))
      (should (= (length shown) 9))
      (should-not (seq-some (lambda (text) (string-search "SECRET" text)) shown)))
    (should-not results)
    (neoment-crypto--filter state "{\"id\":1,\"result\":{}}\n")
    (should (equal results '((a :ok nil))))))

(ert-deftest neoment-crypto-error-reply ()
  (neoment-crypto-test-lines
    (request 'a)
    (neoment-crypto--filter state "{\"id\":1,\"error\":{\"code\":\"bad\",\"message\":\"Went wrong\"}}\n")
    (let ((err (plist-get (cdar results) :error)))
      (should (equal (plist-get err :code) "bad"))
      (should (equal (neoment-http-error-message err) "Went wrong")))))

(ert-deftest neoment-crypto-timeout ()
  (neoment-crypto-test-lines
    (request 'a 0.01)
    (neoment-crypto-test-wait results)
    (should (equal (plist-get (plist-get (cdar results) :error) :code) "timeout"))
    (cl-letf (((symbol-function 'message) (lambda (&rest _) (ert-fail "Shown"))))
      (neoment-crypto--filter state "{\"id\":1,\"result\":{}}\n"))
    (should (= (length results) 1))))

(ert-deftest neoment-crypto-default-timeout ()
  (neoment-crypto-test-lines
    (let (delays)
      (cl-letf (((symbol-function 'run-at-time)
                 (lambda (delay &rest _) (push delay delays) (timer-create))))
        (request 'a))
      (should (equal delays '(30))))))

(ert-deftest neoment-crypto-not-running ()
  (neoment-crypto-test nil
    (dolist (state (list nil (neoment-crypto--state-create)))
      (setq neoment-crypto--state state)
      (let (results)
        (neoment-crypto-request "x" nil (lambda (r) (push r results)))
        (should (= (length results) 1))
        (should (equal (plist-get (plist-get (car results) :error) :code) "not_running"))))))

(ert-deftest neoment-crypto-callback-error ()
  (neoment-crypto-test-lines
    (neoment-crypto-request "x" nil (lambda (_) (error "Boom")))
    (request 'b)
    (neoment-crypto--filter state "{\"id\":1,\"result\":1}\n{\"id\":2,\"result\":2}\n")
    (should (equal results '((b :ok 2))))))

(ert-deftest neoment-crypto-stopped-by-callback ()
  (neoment-crypto-test-lines
    (neoment-crypto-request "x" nil (lambda (_) (neoment-crypto-stop)))
    (request 'b)
    (neoment-crypto--filter state "{\"id\":1,\"result\":1}\n{\"id\":2,\"result\":2}\n")
    (should-not results)))

(ert-deftest neoment-crypto-request-round-trip ()
  (neoment-crypto-test nil
    (neoment-crypto-test-start)
    (let (results (big (make-string 300000 ?é)))
      (neoment-crypto-request "echo" `((text . ,big)) (lambda (r) (push r results)))
      (neoment-crypto-request "fail" nil (lambda (r) (push r results)))
      (neoment-crypto-test-wait (= (length results) 2))
      (should (equal (neoment-json-get (plist-get (cadr results) :ok) 'args 'text) big))
      (should (equal (plist-get (plist-get (car results) :error) :code) "bad")))))

;;;; Start and stop

(ert-deftest neoment-crypto-start-sequence ()
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (should (equal (neoment-crypto-test-commands) '("hello" "init")))
    (should (equal (alist-get 'args (cadr (neoment-crypto-test-log)))
                   `((user_id . "@me:s") (device_id . ,neoment-default-device-id)
                     (store_path . ,(neoment-crypto-test-store))
                     (passphrase . "hunter2"))))
    (should-not neoment-test--messages)
    (should-not (process-query-on-exit-flag (neoment-crypto-test-process)))
    ;; Started again: the same helper.
    (let ((process (neoment-crypto-test-process)))
      (neoment-crypto-start)
      (should (eq process (neoment-crypto-test-process)))
      (neoment-crypto-stop)
      (should-not (process-live-p process))
      (should (zerop (process-exit-status process)))
      (should-not (neoment-crypto-test-processes)))
    (should-not neoment-test--messages)
    (should (file-directory-p (neoment-crypto-test-store)))))

(ert-deftest neoment-crypto-wrong-version ()
  (neoment-crypto-test "version"
    (neoment-crypto-start)
    (neoment-crypto-test-wait (null neoment-crypto--state))
    (should (equal neoment-test--messages
                   '("[Neoment] The encryption helper speaks protocol 5, but Neoment needs 6")))
    (should (equal (neoment-crypto-test-commands) '("hello")))
    (should-not (neoment-crypto-test-processes))))

(ert-deftest neoment-crypto-hello-timeout ()
  (neoment-crypto-test nil
    (let ((neoment-crypto-program (executable-find "cat")))
      ;; `cat' sends the request back, which is not a reply to it.
      (cl-letf* ((send (symbol-function 'neoment-crypto--send))
                 ((symbol-function 'neoment-crypto--send)
                  (lambda (state command args callback &optional _)
                    (funcall send state command args callback 0.2)))
                 ((symbol-function 'neoment-crypto--filter) #'ignore))
        (neoment-crypto-test-start-fails "The encryption helper did not answer")))
    (should-not (neoment-crypto-test-processes))))

(ert-deftest neoment-crypto-not-installed ()
  (neoment-crypto-test nil
    (dolist (program '("neoment-crypto-not-installed" nil))
      (let ((neoment-crypto-program program))
        (neoment-crypto-start)
        (should-not neoment-crypto--state)
        (should-not neoment-test--messages)
        (should (string-search "not installed" (neoment-undecryptable-text)))))))

(ert-deftest neoment-crypto-hand-written-entry ()
  ;; As in the README.
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "\"a long passphrase\"")
    (neoment-crypto-test-start)
    (should (equal (neoment-crypto-test-store-key) "a long passphrase"))))

(ert-deftest neoment-crypto-program-lookup ()
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "hunter2")
    (let ((exec-path (cons user-emacs-directory exec-path))
          (file (expand-file-name "my-helper" user-emacs-directory)))
      (copy-file neoment-crypto-program file)
      (setq neoment-crypto-program "my-helper")
      (neoment-crypto-test-start)
      (should (equal (process-command (neoment-crypto-test-process)) (list file))))))

(ert-deftest neoment-crypto-cannot-run ()
  (neoment-crypto-test nil
    (let ((neoment-crypto-program (expand-file-name "broken" user-emacs-directory)))
      ;; Executable, but its interpreter does not exist.
      (with-temp-file neoment-crypto-program (insert "#!/nonexistent/interpreter\n"))
      (set-file-modes neoment-crypto-program #o700)
      (neoment-crypto-start)
      (neoment-crypto-test-wait (null neoment-crypto--state))
      (should (= (length neoment-test--messages) 1))
      (should (string-search "could not run the encryption helper"
                             (car neoment-test--messages))))))

(ert-deftest neoment-crypto-stubborn-helper-is-killed ()
  (neoment-crypto-test "stubborn"
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (let ((neoment-crypto--stop-timeout 0.3)
          (process (neoment-crypto-test-process))
          (start (float-time)))
      (neoment-crypto-stop)
      (should-not (process-live-p process))
      (should (<= 0.3 (- (float-time) start) 1.5))))
  (should (= neoment-crypto--stop-timeout 2)))

(ert-deftest neoment-crypto-stop-runs-no-timer ()
  ;; A refresh answered while waiting must not save the session again.
  (neoment-crypto-test "stubborn"
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (neoment-storage-save-session)
    (let ((neoment-crypto--stop-timeout 0.3)
          (client neoment--client) ran timer)
      (setq timer (run-at-time 0 nil (lambda ()
                                       (setq ran t)
                                       (neoment-storage-save-session client))))
      (unwind-protect (neoment-auth-end-local-session)
        (cancel-timer timer))
      (should-not ran)
      (should-not (neoment-storage-read-session)))))

(ert-deftest neoment-crypto-old-events-change-nothing ()
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (let ((old neoment-crypto--state) called)
      (neoment-crypto-request "x" nil (lambda (_) (setq called t)))
      (neoment-crypto-stop)
      (neoment-crypto-test-start)
      (let ((new neoment-crypto--state))
        (neoment-crypto--filter old "{\"id\":3,\"result\":{}}\n")
        (neoment-crypto--exited old)
        (neoment-crypto--restart old 1)
        (neoment-crypto--fail old "nothing")
        (should (eq new neoment-crypto--state))
        (should (process-live-p (neoment-crypto-test-process)))
        (should-not called)
        (should-not neoment-test--messages)))))

;;;; Crashes

(ert-deftest neoment-crypto-crash-and-restart ()
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (let ((old neoment-crypto--state) result
          (run (symbol-function 'run-at-time)))
      (cl-letf (((symbol-function 'run-at-time)
                 (lambda (delay &rest args)
                   (apply run (if (equal delay 1) 0 delay) args))))
        (neoment-crypto-request "die" nil (lambda (r) (setq result r)))
        (neoment-crypto-test-wait (and (neoment-crypto-test-ready-p)
                                       (not (eq old neoment-crypto--state)))))
      (should (equal (plist-get (plist-get result :error) :code) "exited"))
      (should (equal neoment-test--messages
                     '("[Neoment] The encryption helper crashed, starting it again"))))))

(ert-deftest neoment-crypto-crash-loop ()
  (neoment-crypto-test "crash"
    (let ((run (symbol-function 'run-at-time)) delays)
      (cl-letf (((symbol-function 'run-at-time)
                 (lambda (delay repeat function &rest args)
                   (when (eq function #'neoment-crypto--restart)
                     (push delay delays)
                     (setq delay 0))
                   (apply run delay repeat function args))))
        (neoment-crypto-start)
        (neoment-crypto-test-wait (null neoment-crypto--state)))
      (should (equal (reverse delays) '(1 2 4 8 16)))
      (should (equal neoment-test--messages
                     '("[Neoment] The encryption helper crashed, starting it again"
                       "[Neoment] Encryption is off: the encryption helper keeps crashing"))))))

(ert-deftest neoment-crypto-crash-count ()
  ;; The count starts again after 60 seconds.
  (dolist (case '((59 . 4) (60 . 1)))
    (neoment-crypto-test nil
      (neoment-crypto-test-add-entry "hunter2")
      (neoment-crypto-test-start)
      (setf (neoment-crypto--state-restarts neoment-crypto--state) 2
            (neoment-crypto--state-ready-since neoment-crypto--state)
            (- 1000000.0 (car case)))
      (let (delays)
        (cl-letf (((symbol-function 'run-at-time)
                   (lambda (delay &rest _) (push delay delays) (timer-create)))
                  ((symbol-function 'float-time) (lambda (&rest _) 1000000.0)))
          ;; This runs its sentinel.
          (delete-process (neoment-crypto-test-process)))
        (should (equal delays (list (cdr case))))))))

(ert-deftest neoment-crypto-stop-cancels-restart ()
  (neoment-crypto-test "crash"
    (neoment-crypto-start)
    (neoment-crypto-test-wait neoment-test--messages)
    (let ((timer (neoment-crypto--state-timer neoment-crypto--state)))
      (should (memq timer timer-list))
      (neoment-client-reset "https://hs.example")
      (should-not (memq timer timer-list))
      (should-not neoment-crypto--state))))

;;;; Key store

(ert-deftest neoment-crypto-store-directory ()
  (neoment-crypto-test nil
    (let ((root (file-name-as-directory (neoment-storage-file "crypto"))) seen)
      (dolist (id (list "../../x" "/" "" "/etc" "dispositivo-é漢" "A" "a"))
        (let ((directory (neoment-crypto-store-directory "@me:s" id)))
          (should (equal (file-name-directory directory) root))
          (should (string-match-p "\\`[0-9a-f]\\{64\\}\\'" (file-name-nondirectory directory)))
          (should-not (member directory seen))
          (push directory seen)))
      (should-not (equal (neoment-crypto-store-directory "@a:s" "D")
                         (neoment-crypto-store-directory "@b:s" "D"))))))

(ert-deftest neoment-crypto-private-files ()
  (skip-unless (not (eq system-type 'windows-nt)))
  (neoment-crypto-test nil
    (with-file-modes #o755
      (neoment-crypto-test-start)
      (should (= (default-file-modes) #o755)))
    (should (= (file-modes (neoment-crypto-test-store)) #o700))
    (should (= (file-modes (file-name-directory (neoment-crypto-test-store))) #o700))
    ;; Made by the helper, so it depends on the umask it inherited.
    (should (= (file-modes (expand-file-name "matrix-sdk-crypto.sqlite3"
                                             (neoment-crypto-test-store)))
               #o600))))

(ert-deftest neoment-crypto-delete-store-fails ()
  (neoment-crypto-test nil
    (let ((directory (neoment-crypto-test-store)))
      (should (neoment-crypto-delete-store "@me:s" neoment-default-device-id))
      (should-not neoment-test--messages)
      (make-directory directory t)
      (cl-letf (((symbol-function 'delete-directory)
                 (lambda (&rest _) (signal 'file-error '("Removing" "denied")))))
        (neoment-auth-end-local-session))
      (should (= (length neoment-test--messages) 1))
      (should (string-search directory (car neoment-test--messages)))
      (should-not (neoment-logged-in-p)))))

(ert-deftest neoment-crypto-locked-store ()
  (neoment-crypto-test "locked"
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start-fails "another Emacs is using the encryption keys")))

(ert-deftest neoment-crypto-locked-store-not-replaced ()
  ;; Another Emacs opened the keys while the question was open.
  (neoment-crypto-test "locked-replace"
    (neoment-crypto-test-add-entry "old")
    (neoment-crypto-test-start)
    (neoment-crypto-stop)
    (neoment-crypto-test-add-entry "wrong")
    (neoment-crypto-test-answering t
      (neoment-crypto-test-start-fails "another Emacs is using the encryption keys"))
    (should (equal (neoment-crypto-test-store-key) "old")))
  ;; Without an entry, nothing is asked about keys that are used.
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "old")
    (neoment-crypto-test-start)
    (neoment-crypto-stop)
    (neoment-crypto-test-add-entry nil)
    (setenv "FAKE_MODE" "locked")
    (neoment-crypto-test-start-fails "another Emacs is using the encryption keys")
    (should-not (assq 'passphrase
                      (alist-get 'args (car (last (neoment-crypto-test-log))))))
    (should (equal (neoment-crypto-test-netrc-text) ""))
    (should (equal (neoment-crypto-test-store-key) "old"))))

(ert-deftest neoment-crypto-locked-store-kept-on-expiry ()
  (dolist (end '(expiry logout expiry-after-use))
    (neoment-crypto-test nil
      (neoment-crypto-test-add-entry "hunter2")
      (neoment-crypto-test-start)
      (neoment-crypto-stop)
      (setenv "FAKE_MODE" "locked")
      (neoment-crypto-test-start-fails "another Emacs is using the encryption keys")
      (when (eq end 'expiry-after-use)
        (setenv "FAKE_MODE" nil)
        (neoment-crypto-test-start))
      (if (eq end 'logout)
          (neoment-crypto-test-logout '(:ok nil))
        (neoment-auth-session-expired))
      (should-not (neoment-logged-in-p))
      (should (eq (file-exists-p (neoment-crypto-test-store)) (eq end 'expiry))))))

;;;; Passphrase

(defconst neoment-crypto-test-not-saved
  "could not save the passphrase of the encryption keys with auth-source")

(defconst neoment-crypto-test-unreadable
  "could not read the passphrase of the encryption keys with auth-source")

(defconst neoment-crypto-test-kept
  "the passphrase of the encryption keys is missing or wrong")

(defvar neoment-crypto-test--prompts nil
  "Questions answered by `neoment-crypto-test-answering', newest first.")

(defmacro neoment-crypto-test-answering (answer &rest body)
  "Run BODY, giving ANSWER to the questions of the client.
`auth-source' would save after a question of its own, which fails."
  (declare (indent 1))
  `(let ((auth-source-save-behavior 'ask)
         (use-short-answers t)
         (neoment-crypto-test--prompts nil))
     (cl-letf (((symbol-function 'auth-source-read-char-choice)
                (lambda (&rest _) (ert-fail "auth-source asked")))
               ((symbol-function 'yes-or-no-p)
                (lambda (prompt)
                  ;; It would take a single key.
                  (should-not use-short-answers)
                  (push prompt neoment-crypto-test--prompts)
                  ,answer)))
       ,@body)))

(ert-deftest neoment-crypto-first-use ()
  (neoment-crypto-test nil
    (neoment-crypto-test-answering t
      (neoment-crypto-test-start)
      (should (equal neoment-crypto-test--prompts
                     (list (format "Save the passphrase of the encryption keys to %s? "
                                   (neoment-crypto-test-netrc)))))
      (should (eq auth-source-save-behavior 'ask)))
    (should (equal (neoment-crypto-test-commands) '("hello" "generate_passphrase" "init")))
    (should (string-search (concat "machine neoment-crypto login @me:s password "
                                   neoment-crypto-test-generated)
                           (neoment-crypto-test-netrc-text)))
    (should (equal (neoment-crypto-test-store-key) neoment-crypto-test-generated))
    ;; Next time the entry is used.
    (neoment-crypto-stop)
    (neoment-crypto-test-start)
    (should (equal (last (neoment-crypto-test-commands) 2) '("hello" "init")))))

(ert-deftest neoment-crypto-passphrase-not-saved ()
  (neoment-crypto-test nil
    (neoment-crypto-test-answering nil
      (neoment-crypto-test-start-fails neoment-crypto-test-not-saved))
    (neoment-crypto-test-answering (signal 'quit nil)
      (neoment-crypto-test-start-fails neoment-crypto-test-not-saved))
    ;; These can save nothing, so nothing is asked.
    (let ((auth-source-save-behavior nil))
      (neoment-crypto-test-start-fails neoment-crypto-test-not-saved))
    (let ((auth-sources nil) (auth-source-save-behavior 'ask))
      (neoment-crypto-test-start-fails neoment-crypto-test-not-saved))
    (should (equal (neoment-crypto-test-netrc-text) ""))
    (should-not (member "init" (neoment-crypto-test-commands)))
    (should-not (file-exists-p (neoment-crypto-test-store)))
    ;; It is asked again the next time.
    (neoment-crypto-test-answering t
      (neoment-crypto-test-start))))

(ert-deftest neoment-crypto-creates-missing-file ()
  (neoment-crypto-test nil
    (delete-file (neoment-crypto-test-netrc))
    (neoment-crypto-test-start)
    (should (string-search neoment-crypto-test-generated (neoment-crypto-test-netrc-text)))
    (when (boundp 'auth-source-ignore-non-existing-file)
      (should auth-source-ignore-non-existing-file))))

(ert-deftest neoment-crypto-prefers-existing-file ()
  (skip-unless (boundp 'auth-source-ignore-non-existing-file))
  (neoment-crypto-test nil
    (let ((missing (expand-file-name "missing" user-emacs-directory)))
      (setq auth-sources (cons missing auth-sources))
      (neoment-crypto-test-answering t
        (neoment-crypto-test-start)
        (should (string-search (neoment-crypto-test-netrc)
                               (car neoment-crypto-test--prompts))))
      (should-not (file-exists-p missing))
      (should (string-search neoment-crypto-test-generated
                             (neoment-crypto-test-netrc-text))))))

(ert-deftest neoment-crypto-unreadable-source ()
  ;; A failure or `C-g' is not a missing entry: nothing is asked or made.
  (dolist (signal '((error "Decryption failed") (quit)))
    (neoment-crypto-test nil
      (make-directory (neoment-crypto-test-store) t)
      (write-region "old" nil (expand-file-name "matrix-sdk-crypto.sqlite3"
                                                (neoment-crypto-test-store))
                    nil 'silent)
      (cl-letf (((symbol-function 'auth-source-search)
                 (lambda (&rest _) (signal (car signal) (cdr signal)))))
        (neoment-crypto-test-start-fails neoment-crypto-test-unreadable))
      (should (equal (neoment-crypto-test-commands) '("hello")))
      (should (equal (neoment-crypto-test-store-key) "old")))))

(ert-deftest neoment-crypto-existing-keys-unreadable ()
  ;; The entry is missing or wrong, and the user answers no, quits or yes.
  (dolist (entry '(nil "wrong"))
    (dolist (answer '(nil quit t))
      (neoment-crypto-test nil
        (neoment-crypto-test-add-entry "old")
        (neoment-crypto-test-start)
        (neoment-crypto-stop)
        (neoment-crypto-test-add-entry entry)
        (let ((asked 0) (use-short-answers t))
          (cl-letf (((symbol-function 'yes-or-no-p)
                     (lambda (&rest _)
                       (cl-incf asked)
                       (should-not use-short-answers)
                       (if (eq answer 'quit) (signal 'quit nil) answer))))
            (if (eq answer t)
                (neoment-crypto-test-start)
              (neoment-crypto-test-start-fails neoment-crypto-test-kept)))
          (should (= asked 1)))
        (should (equal (neoment-crypto-test-store-key)
                       (if (eq answer t) (or entry neoment-crypto-test-generated) "old")))))))

(ert-deftest neoment-crypto-waits-for-minibuffer ()
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "hunter2")
    (let ((active t) (checked 0))
      (cl-letf (((symbol-function 'active-minibuffer-window)
                 (lambda () (cl-incf checked) active)))
        (neoment-crypto-start)
        (neoment-crypto-test-wait (> checked 9))
        (should (equal (neoment-crypto-test-commands) '("hello")))
        (setq active nil)
        (neoment-crypto-test-wait (neoment-crypto-test-ready-p))))))

(ert-deftest neoment-crypto-waits-until-free ()
  ;; What a terminal Emacs has while the user is busy: an unfinished key
  ;; sequence, a command that reads a key such as `query-replace', Isearch,
  ;; or a pause while typing.  Reading the passphrase may ask something.
  (pcase-dolist (`(,keys ,command ,map ,idle)
                 '(([?\C-x] nil nil 9) ([] query-replace nil 9)
                   ([] nil (keymap) 9) ([] nil nil 1)))
    (neoment-crypto-test nil
      (neoment-crypto-test-add-entry "hunter2")
      (let ((neoment-crypto--idle-delay 2) (busy t) (checks 0)
            (run (symbol-function 'run-at-time)))
        (cl-letf (((symbol-function 'this-command-keys-vector)
                   (lambda () (if busy keys [])))
                  ((symbol-function 'current-idle-time)
                   ;; None, as after a question of a timer.
                   (lambda () (and busy (seconds-to-time idle))))
                  ((symbol-function 'active-minibuffer-window)
                   (lambda () (cl-incf checks) nil))
                  ((symbol-function 'run-at-time)
                   (lambda (delay &rest args)
                     (apply run (if (equal delay 0.5) 0 delay) args))))
          (let ((real-this-command command)
                (overriding-terminal-local-map map))
            (neoment-crypto-start)
            (neoment-crypto-test-wait (> checks 5))
            (should (equal (neoment-crypto-test-commands) '("hello"))))
          (setq busy nil)
          (neoment-crypto-test-wait (neoment-crypto-test-ready-p)))))))

(ert-deftest neoment-crypto-session-ends-while-asked ()
  ;; While the question about saving is open.
  (neoment-crypto-test nil
    (neoment-crypto-test-answering (progn (neoment-auth-end-local-session) t)
      (neoment-crypto-start)
      (neoment-crypto-test-wait (null neoment-crypto--state))
      (accept-process-output nil 0.1))
    (should (equal (neoment-crypto-test-netrc-text) ""))
    (should-not (file-exists-p (neoment-crypto-test-store)))
    (should-not neoment-test--messages))
  ;; While the question about deleting is open.
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "old")
    (neoment-crypto-test-start)
    (neoment-crypto-stop)
    (neoment-crypto-test-add-entry nil)
    (cl-letf (((symbol-function 'yes-or-no-p)
               (lambda (&rest _) (neoment-client-reset "https://hs.example") t)))
      (neoment-crypto-start)
      (neoment-crypto-test-wait (null neoment-crypto--state))
      (accept-process-output nil 0.1))
    (should (equal (neoment-crypto-test-store-key) "old"))
    (should-not neoment-test--messages)))

(ert-deftest neoment-crypto-invalid-user-id ()
  (dolist (user-id '("@me:s password x" "@me\n:s" "@me\t:s"))
    (neoment-crypto-test nil
      (neoment-test-new-client user-id)
      (neoment-crypto-start)
      (should-not neoment-crypto--state)
      (should (equal neoment-test--messages
                     '("[Neoment] Encryption is off: the user ID has invalid characters"))))))

(ert-deftest neoment-crypto-passphrase-stays-hidden ()
  (neoment-crypto-test nil
    (let ((auth-source-debug t) shown environment)
      (cl-letf* ((make (symbol-function 'make-process))
                 ((symbol-function 'message)
                  (lambda (format-string &rest args)
                    (when format-string
                      (push (apply #'format format-string args) shown))))
                 ((symbol-function 'make-process)
                  (lambda (&rest args)
                    (setq environment process-environment)
                    (apply make args))))
        (neoment-crypto-test-start)
        (neoment-crypto-stop)
        (neoment-crypto-test-start))
      (should shown)
      (should (equal (process-command (neoment-crypto-test-process))
                     (list neoment-crypto-program)))
      (neoment-storage-save-session)
      (dolist (text (append shown environment neoment-test--messages
                            (list (prin1-to-string
                                   (neoment-storage-read-session)))))
        (should-not (string-search neoment-crypto-test-generated text))))
    ;; Nor is it kept by the search cache of `auth-source'.
    (should-not (string-search neoment-crypto-test-generated
                               (prin1-to-string (list password-data neoment-crypto--state))))))

;;;; Session

(defun neoment-crypto-test-login (&optional device-id)
  "Finish a password login, for which the server gives DEVICE-ID."
  (neoment-client-reset "https://hs.example")
  (neoment-test-with-http
      (lambda (_) `(:ok ((access_token . "T") (user_id . "@me:s")
                         ,@(and device-id `((device_id . ,device-id))))))
    (neoment-auth-login-password "me" "pw" #'neoment-auth-handle-login-result
                                 (lambda () t))))

(ert-deftest neoment-crypto-login-restore-and-sync ()
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-login "XYZ")
    (neoment-crypto-test-wait (neoment-crypto-test-ready-p))
    (should (equal (neoment-json-get (cadr (neoment-crypto-test-log)) 'args 'device_id) "XYZ"))
    ;; Sync off and on: the same helper.
    (let ((process (neoment-crypto-test-process)))
      (neoment-sync-stop)
      (neoment-sync-start)
      (should (eq process (neoment-crypto-test-process)))
      (should (process-live-p process))
      ;; Quit.
      (neoment-quit)
      (should-not (process-live-p process))
      (should-not (neoment-crypto-test-processes))
      (should-not neoment-crypto--state))
    ;; Restart.
    (setq neoment--client nil)
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-login))
    (neoment-crypto-test-wait (neoment-crypto-test-ready-p))
    (should (equal (alist-get 'device_id (car (last (neoment-crypto-test-requests "init"))))
                   "XYZ"))
    (should (equal (length (directory-files (neoment-storage-file "crypto") nil "[0-9a-f]")) 1))
    (should-not (seq-some (lambda (text) (string-search "crash" text)) neoment-test--messages))))

(ert-deftest neoment-crypto-start-error-does-not-stop-sync ()
  (neoment-crypto-test nil
    (let (synced)
      (cl-letf (((symbol-function 'neoment-sync--run) (lambda () (setq synced t)))
                ((symbol-function 'neoment-crypto-start) (lambda () (error "Boom"))))
        (should-error (neoment-sync-start)))
      (should synced))))

(ert-deftest neoment-crypto-silent-sync-start ()
  (neoment-crypto-test nil
    (neoment-sync-start t)
    (should-not neoment-crypto--state)))

(defmacro neoment-crypto-test-session (&rest body)
  "Run BODY with a ready helper, called `process', and a store of @other:s.
Afterwards the store of @other:s must still exist."
  (declare (indent 0))
  `(neoment-crypto-test nil
     (neoment-crypto-test-add-entry "hunter2")
     (let ((other (neoment-crypto-store-directory "@other:s" neoment-default-device-id))
           (neoment-http-ensure-token-function #'neoment-token-ensure-fresh)
           (neoment-http-unknown-token-function #'neoment-token-handle-unknown-token))
       (make-directory other t)
       (neoment-crypto-test-start)
       (let ((process (neoment-crypto-test-process)))
         ,@body)
       (should (file-directory-p other)))))

(defun neoment-crypto-test-should-delete (process)
  "Check that PROCESS ended and the key store of @me:s is gone."
  (should-not (process-live-p process))
  (should-not neoment-crypto--state)
  (should-not (file-exists-p (neoment-crypto-test-store))))

(defun neoment-crypto-test-should-keep (process running)
  "Check that the key store is kept, and that PROCESS runs when RUNNING."
  (should (eq (and (process-live-p process) t) running))
  (should (equal (neoment-crypto-test-store-key) "hunter2")))

(defun neoment-crypto-test-logout (result)
  "Log out, the server answering with RESULT."
  (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
    (neoment-test-with-http (lambda (_) result)
      (neoment-logout))))

(ert-deftest neoment-crypto-logout ()
  (neoment-crypto-test-session
    (neoment-crypto-test-logout '(:error (:status 500 :error "no")))
    (neoment-crypto-test-should-keep process t)
    (neoment-crypto-test-logout '(:ok nil))
    (neoment-crypto-test-should-delete process)))

(ert-deftest neoment-crypto-logout-without-program ()
  (neoment-crypto-test-session
    (neoment-crypto-stop)
    (let ((neoment-crypto-program "neoment-crypto-not-installed"))
      (neoment-crypto-test-logout '(:ok nil)))
    (neoment-crypto-test-should-delete process)))

(ert-deftest neoment-crypto-deactivation ()
  (neoment-crypto-test-session
    (dolist (result '((:error (:error "no")) (:ok nil)))
      (cl-letf (((symbol-function 'neoment-uia-request)
                 (lambda (_method _path _body callback) (funcall callback result))))
        (neoment-account--deactivate nil))
      (if (plist-get result :error)
          (neoment-crypto-test-should-keep process t)
        (neoment-crypto-test-should-delete process)))))

(ert-deftest neoment-crypto-session-removed ()
  ;; A request finds that the session is gone, or needs a new login.
  (dolist (soft '(nil t))
    (neoment-crypto-test-session
      (setf (neoment-client-refresh-token neoment--client) nil)
      (neoment-test-with-http
          (lambda (_) `(:error (:status 401 :errcode "M_UNKNOWN_TOKEN" :soft-logout ,soft)))
        (neoment-api-request 'get "/x" :callback #'ignore))
      (should-not (neoment-logged-in-p))
      (if soft
          (neoment-crypto-test-should-keep process nil)
        (neoment-crypto-test-should-delete process)))))

(ert-deftest neoment-crypto-refresh ()
  ;; (ERROR . DELETED) for each answer to a refresh.
  (pcase-dolist (`(,err . ,deleted)
                 '(((:status 400 :error "invalid_grant" :data ((error . "invalid_grant"))) . t)
                   ((:status 401 :errcode "M_UNKNOWN_TOKEN") . t)
                   ((:status 401 :errcode "M_UNKNOWN_TOKEN" :soft-logout t) . nil)
                   ((:status 400 :data ((error . "invalid_client"))) . nil)
                   ((:status 403) . nil)))
    (neoment-crypto-test-session
      (setf (neoment-client-refresh-token neoment--client) "R")
      (neoment-test-with-http (lambda (_) (list :error err))
        (neoment-token-refresh #'ignore))
      (should-not (neoment-logged-in-p))
      (if deleted
          (neoment-crypto-test-should-delete process)
        (neoment-crypto-test-should-keep process nil))))
  ;; A server error does not end the session, nor does a success.
  (dolist (result '((:error (:status 502)) (:ok ((access_token . "NEW")))))
    (neoment-crypto-test-session
      (setf (neoment-client-refresh-token neoment--client) "R")
      (neoment-test-with-http (lambda (_) result)
        (neoment-token-refresh #'ignore))
      (should (neoment-logged-in-p))
      (should (eq process (neoment-crypto-test-process)))
      (neoment-crypto-test-should-keep process t))))

(ert-deftest neoment-crypto-expired-token ()
  ;; (REFRESH . DELETED): what the server answers to the refresh after a
  ;; request was refused without a soft logout.  Every request is refused.
  (pcase-dolist (`(,refresh . ,deleted)
                 '(((:error (:status 401 :errcode "M_UNKNOWN_TOKEN")) . t)
                   ((:error (:status 403)) . nil)
                   ((:ok ((access_token . "NEW"))) . nil)))
    (neoment-crypto-test-session
      (setf (neoment-client-refresh-token neoment--client) "R")
      (neoment-test-with-http
          (lambda (args)
            (if (string-suffix-p "/refresh" (plist-get args :url))
                refresh
              '(:error (:status 401 :errcode "M_UNKNOWN_TOKEN"))))
        (neoment-api-request 'get "/x" :callback #'ignore)
        (neoment-api-request 'get "/x" :callback #'ignore)
        (should (= (length (neoment-test-requests-to "/refresh")) 1)))
      (should-not (neoment-logged-in-p))
      (if deleted
          (neoment-crypto-test-should-delete process)
        (neoment-crypto-test-should-keep process nil)))))

(ert-deftest neoment-crypto-login-after-soft-logout ()
  (neoment-crypto-test-session
    (neoment-auth-session-expired t)
    (neoment-crypto-test-login)
    (neoment-crypto-test-wait (neoment-crypto-test-ready-p))
    (neoment-crypto-test-should-keep process nil)))

(ert-deftest neoment-crypto-account-switch ()
  (neoment-crypto-test-session
    (neoment-client-reset "https://hs.example")
    (neoment-crypto-test-should-keep process nil)
    (should-not neoment-crypto--state)))

(ert-deftest neoment-crypto-other-session-removed ()
  (neoment-crypto-test-session
    (cl-letf (((symbol-function 'neoment-uia-request)
               (lambda (_method _path _body callback &rest _) (funcall callback '(:ok nil))))
              ((symbol-function 'y-or-n-p) (lambda (&rest _) t))
              ((symbol-function 'yes-or-no-p) (lambda (&rest _) t)))
      (neoment-test-with-http
          (lambda (_) `(:ok ((devices . (((device_id . "ABC"))
                                         ((device_id . ,neoment-default-device-id)))))))
        (save-window-excursion
          (neoment-devices)
          (unwind-protect
              (progn
                (goto-char (point-min))
                (search-forward "ABC")
                (setq neoment-test--messages nil)
                (call-interactively (key-binding "d"))
                (should neoment-test--messages))
            (kill-buffer)))))
    (neoment-crypto-test-should-keep process t)))

;;;; Sync responses, with the fake helper

(defun neoment-crypto-test-sync (next &rest sections)
  "Process a sync response with NEXT as `next_batch' and SECTIONS."
  (neoment-sync-process `((next_batch . ,next) ,@sections)))

(defun neoment-crypto-test-batches ()
  "Return the `next_batch' of each response the fake helper got."
  (mapcar (lambda (args) (alist-get 'next_batch args))
          (neoment-crypto-test-requests "receive_sync_changes")))

(defun neoment-crypto-test-waiting ()
  "Return (SINCE . NEXT-BATCH) of each waiting batch."
  (mapcar (lambda (batch) (cons (car batch) (alist-get 'next_batch (cdr batch))))
          (neoment-client-crypto-batches neoment--client)))

(defmacro neoment-crypto-test-fast (&rest body)
  "Run BODY with quick restarts and an answer timeout of 0.3 seconds."
  (declare (indent 0))
  `(let ((run (symbol-function 'run-at-time)))
     (cl-letf (((symbol-function 'run-at-time)
                (lambda (delay repeat function &rest args)
                  (apply run
                         (cond ((eq function #'neoment-crypto--restart) 0)
                               ((and (eq function #'neoment-crypto--finish)
                                     (equal delay 30))
                                0.3)
                               (t delay))
                         repeat function args))))
       ,@body)))

(ert-deftest neoment-crypto-sync-sections ()
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (let ((event '((type . "m.room.encrypted") (sender . "@bob:s")
                   (content . ((body . "é漢")))))
          sent)
      (cl-letf* ((send (symbol-function 'neoment-crypto--send))
                 ((symbol-function 'neoment-crypto--send)
                  (lambda (&rest args) (setq sent t) (apply send args)))
                 ((symbol-function 'neoment-sync--process-knocked)
                  (lambda (_) (should sent) nil)))
        (neoment-crypto-test-sync
         "s1" `(to_device . ((events . (,event))))
         '(device_lists . ((changed . ("@bob:s")) (left)))
         '(device_one_time_keys_count . ((signed_curve25519 . 20)))
         '(device_unused_fallback_key_types)))
      (neoment-crypto-test-sync "s2")
      (neoment-crypto-test-sync "s3")
      (should (equal (neoment-crypto-test-waiting) '((nil . "s1") ("s1" . "s2") ("s2" . "s3"))))
      (neoment-crypto-test-wait (null (neoment-crypto-test-waiting)))
      (should (equal (neoment-crypto-test-batches) '("s1" "s2" "s3")))
      (should (equal (car (neoment-crypto-test-requests "receive_sync_changes"))
                     `((to_device ,event)
                       (device_lists . ((changed "@bob:s") (left)))
                       (one_time_keys_count . ((signed_curve25519 . 20)))
                       (unused_fallback_key_types)
                       (next_batch . "s1"))))
      ;; Empty lists are not objects, and a missing list stays missing.
      (with-temp-buffer
        (insert-file-contents (expand-file-name "log" user-emacs-directory))
        (should (search-forward "\"left\":[]" nil t))
        (should (search-forward "\"unused_fallback_key_types\":[]" nil t))
        (should (search-forward "\"to_device\":[],\"device_lists\":{\"changed\":[]" nil t)))
      (should-not (assq 'unused_fallback_key_types
                        (cadr (neoment-crypto-test-requests "receive_sync_changes"))))
      (should-not neoment-test--messages))))

(ert-deftest neoment-crypto-sync-one-at-a-time ()
  (neoment-crypto-test "sync-hang"
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (dolist (next '("s1" "bad" "s3")) (neoment-crypto-test-sync next))
    (neoment-crypto-test-wait (= (length (neoment-crypto-test-batches)) 2))
    (accept-process-output nil 0.1)
    (should (equal (neoment-crypto-test-batches) '("s1" "bad")))
    (should (equal (neoment-crypto-test-waiting) '(("s1" . "bad") ("bad" . "s3"))))))

(ert-deftest neoment-crypto-sync-while-starting ()
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "hunter2")
    (let ((neoment-crypto--idle-delay 1000))
      (neoment-crypto-start)
      (neoment-crypto-test-sync "s1")
      (neoment-crypto-test-sync "s2")
      (neoment-crypto-test-wait (neoment-crypto--state-timer neoment-crypto--state))
      (should (= (length (neoment-crypto-test-waiting)) 2))
      (neoment-crypto-stop))
    ;; Kept without a helper, and given to the next one.
    (should (= (length (neoment-crypto-test-waiting)) 2))
    (neoment-crypto-test-start)
    (neoment-crypto-test-wait (equal (last (mapcar (lambda (r) (alist-get 'command r))
                                                   (neoment-crypto-test-log)))
                                     '("outgoing_requests")))
    (should (equal (neoment-crypto-test-commands)
                   '("hello" "hello" "init" "receive_sync_changes" "receive_sync_changes")))
    (should (equal (neoment-crypto-test-batches) '("s1" "s2")))
    (should-not (neoment-crypto-test-waiting))))

(ert-deftest neoment-crypto-sync-refused ()
  (neoment-crypto-test "sync-refuse"
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (dolist (next '("s1" "bad" "s3")) (neoment-crypto-test-sync next))
    (neoment-crypto-test-wait (null (neoment-crypto-test-waiting)))
    (should (equal (neoment-crypto-test-batches) '("s1" "bad" "s3")))
    (should (equal neoment-test--messages
                   '("[Neoment] The encryption helper could not read a sync response, some keys may be missing")))))

(defun neoment-crypto-test-nested (depth)
  "Return an event as parsed, with DEPTH lists in each other."
  (let ((value 1))
    (dotimes (_ depth) (setq value (list value)))
    `((type . "m.evil") (content . ((x . ,value))))))

(ert-deftest neoment-crypto-sync-nested-event ()
  ;; Around the limit of `json-serialize', which counts the request too.
  (dolist (depth '(3000 47 46 45 44 43))
    (neoment-crypto-test nil
      (neoment-crypto-test-add-entry "hunter2")
      (neoment-crypto-test-start)
      (let ((good '((type . "m.room.encrypted") (sender . "@bob:s")))
            (deep (neoment-crypto-test-nested depth)))
        (neoment-crypto-test-sync
         "s1" `(to_device . ((events . (,good ,deep ,good))))
         `(device_lists . ((changed . ("@bob:s" ,deep)))))
        (neoment-crypto-test-sync "s2")
        (neoment-crypto-test-wait (null (neoment-crypto-test-waiting)))
        (should (equal (neoment-crypto-test-batches) '("s1" "s2")))
        (let ((args (car (neoment-crypto-test-requests "receive_sync_changes"))))
          (should (= (seq-count (lambda (event) (equal event good)) (alist-get 'to_device args))
                     2))
          (should (member "@bob:s" (neoment-json-get args 'device_lists 'changed))))
        (should-not neoment-test--messages)))))

(ert-deftest neoment-crypto-sync-not-stored ()
  ;; An error, no answer, or a crash: the same batch goes to the next one.
  (dolist (mode '("sync-error" "sync-hang" "sync-die"))
    (neoment-crypto-test mode
      (neoment-crypto-test-add-entry "hunter2")
      (neoment-crypto-test-start)
      (let ((old neoment-crypto--state))
        (neoment-crypto-test-fast
          (neoment-crypto-test-sync "bad")
          (neoment-crypto-test-sync "s2")
          ;; The next one works.
          (setenv "FAKE_MODE" nil)
          (neoment-crypto-test-wait (null (neoment-crypto-test-waiting))))
        (should-not (eq old neoment-crypto--state))
        (should (equal (neoment-crypto-test-batches) '("bad" "bad" "s2")))
        (should (equal neoment-test--messages
                       '("[Neoment] The encryption helper crashed, starting it again")))))))

(ert-deftest neoment-crypto-sync-given-up ()
  (neoment-crypto-test "sync-hang"
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (neoment-crypto-test-fast
      (neoment-crypto-test-sync "bad")
      (neoment-crypto-test-sync "s2")
      (neoment-crypto-test-wait (null neoment-crypto--state)))
    (should (equal (neoment-crypto-test-batches) (make-list 6 "bad")))
    (should-not (neoment-crypto-test-waiting))
    (should (equal (cadr neoment-test--messages)
                   "[Neoment] Encryption is off: the encryption helper keeps crashing"))
    ;; Nothing is kept while encryption is off.
    (neoment-crypto-test-sync "s3")
    (should-not (neoment-crypto-test-waiting))))

(ert-deftest neoment-crypto-sync-dropped-without-helper ()
  (dolist (mode '("version" "locked"))
    (neoment-crypto-test mode
      (neoment-crypto-test-add-entry "hunter2")
      (neoment-crypto-start)
      (neoment-crypto-test-sync "s1")
      (should (neoment-crypto-test-waiting))
      (neoment-crypto-test-wait (null neoment-crypto--state))
      (should-not (neoment-crypto-test-waiting))))
  ;; The program was removed after the user quit.
  (neoment-crypto-test nil
    (let ((neoment-crypto--idle-delay 1000))
      (neoment-crypto-start)
      (neoment-crypto-test-sync "s1")
      (neoment-quit)
      (should (neoment-crypto-test-waiting))
      (let ((neoment-crypto-program nil))
        (neoment-crypto-start))
      (should-not (neoment-crypto-test-waiting)))))

(ert-deftest neoment-crypto-sync-kept-after-error ()
  (neoment-crypto-test "sync-hang"
    (neoment-crypto-test-add-entry "hunter2")
    (neoment-crypto-test-start)
    (dolist (exit (list (lambda (_) (error "Boom")) (lambda (_) (throw 'out nil))))
      (cl-letf (((symbol-function 'neoment-sync--process-joined) exit))
        (catch 'out
          (ignore-errors (neoment-crypto-test-sync "bad")))))
    (should (equal (neoment-crypto-test-waiting) '((nil . "bad") (nil . "bad"))))))

;;;; Without a process

(defvar neoment-crypto-test--now 0.0
  "The time of `neoment-crypto-test-clock'.")

(defvar neoment-crypto-test--timers nil
  "Timers of `neoment-crypto-test-clock', as (TIMER TIME FUNCTION . ARGS).")

(defvar neoment-crypto-test--sent nil
  "Commands of `neoment-crypto-test-steps', as (COMMAND . ARGS), newest first.")

(defvar neoment-crypto-test--open nil
  "Callbacks of the commands that wait for an answer, newest first.")

(defvar neoment-crypto-test--outgoing nil
  "What the helper answers to each `outgoing_requests', oldest first.")

(defmacro neoment-crypto-test-clock (&rest body)
  "Run BODY with a clock that only `neoment-crypto-test-advance' moves."
  (declare (indent 0))
  `(let ((neoment-crypto-test--now 1000000.0)
         (neoment-crypto-test--timers nil))
     (cl-letf (((symbol-function 'float-time) (lambda (&rest _) neoment-crypto-test--now))
               ((symbol-function 'run-at-time)
                (lambda (delay _repeat &rest call)
                  (let ((timer (timer-create)))
                    (push `(,timer ,(+ neoment-crypto-test--now delay) ,@call)
                          neoment-crypto-test--timers)
                    timer)))
               ((symbol-function 'cancel-timer)
                (lambda (timer)
                  (setq neoment-crypto-test--timers
                        (assq-delete-all timer neoment-crypto-test--timers)))))
       ,@body)))

(defun neoment-crypto-test-advance (seconds)
  "Let SECONDS pass, running the timers in order."
  (let ((end (+ neoment-crypto-test--now seconds)) next)
    (while (setq next (car (seq-sort-by #'cadr #'<
                                        (seq-filter (lambda (timer) (<= (cadr timer) end))
                                                    (reverse neoment-crypto-test--timers)))))
      (setq neoment-crypto-test--now (cadr next)
            neoment-crypto-test--timers (delq next neoment-crypto-test--timers))
      (apply (nth 2 next) (nthcdr 3 next)))
    (setq neoment-crypto-test--now end)))

(defun neoment-crypto-test-answer (command args)
  "Answer COMMAND with ARGS as a working helper."
  (pcase command
    ("outgoing_requests"
     `(:ok ((requests . ,(pop neoment-crypto-test--outgoing)))))
    ((and "mark_request_as_sent" (guard (equal (alist-get 'response args) "junk")))
     '(:error (:error "bad" :code "bad_request")))
    (_ '(:ok nil))))

(defun neoment-crypto-test-new-state ()
  "Make a ready helper without a process the current one."
  (setq neoment-crypto--state
        (neoment-crypto--state-create
         :user-id "@me:s" :device-id neoment-default-device-id
         :ready-since 1.0 :caught-up t :checked t)))

(defmacro neoment-crypto-test-steps (answer http &rest body)
  "Run BODY with a ready helper that has no process, and a stubbed clock.
ANSWER is called with each command and its arguments and returns the
result, or `pending'.  HTTP is as in `neoment-test-with-http'.  The sync
loop is the real one."
  (declare (indent 2))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-crypto--state nil)
             (neoment-crypto--wait nil)
             (neoment-crypto--wait-ran-out nil)
             (neoment-crypto--locked-store nil)
             (neoment-crypto-test--sent nil)
             (neoment-crypto-test--open nil)
             (neoment-crypto-test--outgoing nil)
             (neoment-token--waiters nil)
             (neoment-token--last nil)
             (neoment-auth--cancel-functions nil)
             (neoment-sync--running nil)
             (neoment-sync--in-flight nil)
             (neoment-sync--save-due nil)
             (neoment-sync--cancel #'ignore)
             (neoment-sync--timer nil)
             (neoment-sync--error-count 0)
             (neoment-sync--status-client nil)
             (neoment-sync-after-functions nil)
             (neoment-gap--in-flight nil)
             (neoment-http-ensure-token-function #'neoment-token-ensure-fresh)
             (neoment-http-unknown-token-function #'neoment-token-handle-unknown-token))
         (neoment-test-new-client)
         (neoment-crypto-test-new-state)
         (neoment-crypto-test-clock
           (cl-letf (((symbol-function 'neoment-rooms-open) #'ignore)
                     ((symbol-function 'neoment-crypto--send)
                      (lambda (_state command args callback &rest _)
                        (push (cons command args) neoment-crypto-test--sent)
                        (let ((result (funcall ,answer command args)))
                          (if (eq result 'pending)
                              (push callback neoment-crypto-test--open)
                            (funcall callback result))))))
             (neoment-test-with-http ,http
               ,@body)))))))

(defun neoment-crypto-test-sent (command)
  "Return the arguments of each COMMAND sent, oldest first."
  (nreverse (cl-loop for (name . args) in neoment-crypto-test--sent
                     when (equal name command) collect args)))

(defun neoment-crypto-test-paths ()
  "Return the paths of the HTTP requests, oldest first."
  (mapcar (lambda (url) (string-remove-prefix "https://hs.example/_matrix/client/v3" url))
          (neoment-test-request-urls)))

(defun neoment-crypto-test-reply (result &optional request)
  "Answer REQUEST, by default the newest HTTP request, with RESULT."
  (funcall (plist-get (or request (car (last neoment-test--requests))) :callback) result))

(defun neoment-crypto-test-request (kind &optional id body)
  "Return a request of KIND with ID and BODY, as the helper names it."
  `((id . ,(or id "1")) (type . ,kind) (body . ,(or body "{}"))))

(defun neoment-crypto-test-flush ()
  "Ask for key requests."
  (neoment-crypto--flush neoment-crypto--state))

;;;; Nothing secret in messages

(ert-deftest neoment-crypto-lisp-error-has-no-data ()
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
    (let (shown)
      (cl-letf (((symbol-function 'message)
                 (lambda (format-string &rest args)
                   (when format-string (push (apply #'format format-string args) shown)))))
        ;; While a sync response is read, and while an answer is handled.
        (cl-letf (((symbol-function 'neoment-crypto--sync-args)
                   (lambda (data) (signal 'wrong-type-argument (list 'listp data)))))
          (neoment-sync-process '((next_batch . "SECRET"))))
        (funcall (neoment-crypto--callback neoment-crypto--state "testing"
                                           (lambda (result) (error "Bad: %S" result)))
                 "SECRET"))
      (should-not shown)
      (should (equal neoment-test--messages
                     '("[Neoment] Encryption: reading a sync response failed (wrong-type-argument)"
                       "[Neoment] Encryption: testing failed (error)")))
      (should-not (neoment-client-crypto-batches neoment--client)))))

(ert-deftest neoment-crypto-lisp-error-in-round ()
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) '(:ok "{}"))
    (setq neoment-crypto-test--outgoing
          (list '(((id . 5) (type . "to_device") (event_type . SECRET) (body . "{}")))))
    (neoment-crypto-test-flush)
    (should (= (length neoment-test--messages) 1))
    (should-not (string-search "SECRET" (car neoment-test--messages)))
    (should (zerop (neoment-crypto--state-rounds neoment-crypto--state)))
    ;; The next round is a minute later.
    (neoment-crypto-test-flush)
    (should (= (length (neoment-crypto-test-sent "outgoing_requests")) 1))
    (neoment-crypto-test-advance 60)
    (should (= (length (neoment-crypto-test-sent "outgoing_requests")) 2))))

(ert-deftest neoment-crypto-http-error-text ()
  (pcase-dolist (`(,code . ,text)
                 '(("M_UNKNOWN" . "HTTP 400 M_UNKNOWN") ("org.matrix.msc1_X" . "HTTP 400 org.matrix.msc1_X")
                   ("SECRET" . "HTTP 400") ("M_UNKNOWN SECRET" . "HTTP 400")
                   ("M_secret" . "HTTP 400") (nil . "HTTP 400")
                   (("SECRET") . "HTTP 400")))
    (neoment-crypto-test-steps #'neoment-crypto-test-answer
        (lambda (_) `(:error (:status 400 :errcode ,code :error "SECRET" :data ((error . "SECRET")))))
      (setq neoment-crypto-test--outgoing
            (list (list (neoment-crypto-test-request "keys_upload"))))
      (neoment-crypto-test-flush)
      (should (equal neoment-test--messages
                     (list (concat "[Neoment] Encryption: uploading the encryption keys failed: "
                                   text)))))))

(ert-deftest neoment-crypto-unencodable-request ()
  (neoment-crypto-test-lines
    (let (result)
      (neoment-crypto-request "x" '((text . "\377")) (lambda (r) (setq result r)))
      (should (equal (neoment-crypto--result-code result) "bad_request"))
      (should-not (string-search "377" (prin1-to-string result)))
      (should (zerop (hash-table-count (neoment-crypto--state-pending state)))))))

;;;; The next sync request

(defun neoment-crypto-test-syncs ()
  "Return the `since' of each sync request sent, oldest first."
  (mapcar (lambda (request) (alist-get 'since (plist-get request :query)))
          (neoment-test-requests-to "/v3/sync")))

(defun neoment-crypto-test-hold (command args)
  "Answer COMMAND with ARGS, but keep sync responses waiting."
  (if (equal command "receive_sync_changes")
      'pending
    (neoment-crypto-test-answer command args)))

(ert-deftest neoment-crypto-next-sync-waits ()
  (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
    (neoment-sync-start)
    (should (equal (neoment-crypto-test-syncs) '(nil)))
    (neoment-crypto-test-reply '(:ok ((next_batch . "s1"))))
    (neoment-crypto-test-advance 9)
    (should neoment-sync--in-flight)
    ;; Starting again sends no request of its own.
    (neoment-sync-start)
    (should (equal (neoment-crypto-test-syncs) '(nil)))
    (funcall (pop neoment-crypto-test--open) '(:ok nil))
    (should (equal (neoment-crypto-test-syncs) '(nil "s1")))
    (neoment-crypto-test-advance 10)
    (should (equal (neoment-crypto-test-syncs) '(nil "s1")))
    (should-not neoment-crypto-test--timers)))

(ert-deftest neoment-crypto-next-sync-limit ()
  (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
    (neoment-sync-start)
    (neoment-crypto-test-reply '(:ok ((next_batch . "s1"))))
    (neoment-crypto-test-advance 9.9)
    (should (equal (neoment-crypto-test-syncs) '(nil)))
    (neoment-crypto-test-advance 0.1)
    (should (equal (neoment-crypto-test-syncs) '(nil "s1")))
    ;; No second wait while something waits.
    (neoment-crypto-test-reply '(:ok ((next_batch . "s2"))))
    (neoment-crypto-test-advance 0)
    (should (equal (neoment-crypto-test-syncs) '(nil "s1" "s2")))
    ;; Both are stored, which allows a wait again.
    (funcall (pop neoment-crypto-test--open) '(:ok nil))
    (funcall (pop neoment-crypto-test--open) '(:ok nil))
    (should-not (neoment-client-crypto-batches neoment--client))
    (neoment-crypto-test-reply '(:ok ((next_batch . "s3"))))
    (neoment-crypto-test-advance 5)
    (should (equal (neoment-crypto-test-syncs) '(nil "s1" "s2")))))

(ert-deftest neoment-crypto-next-sync-encryption-off ()
  (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
    (neoment-sync-start)
    (neoment-crypto-test-reply '(:ok ((next_batch . "s1"))))
    (neoment-crypto-test-advance 1)
    (neoment-crypto--fail neoment-crypto--state "testing")
    (should (equal (neoment-crypto-test-syncs) '(nil "s1")))
    ;; Without a helper there is no wait.
    (neoment-crypto-test-reply '(:ok ((next_batch . "s2"))))
    (neoment-crypto-test-advance 0)
    (should (equal (neoment-crypto-test-syncs) '(nil "s1" "s2")))))

(ert-deftest neoment-crypto-next-sync-stopped ()
  (dolist (end (list (lambda () (neoment-sync-stop)) #'neoment-auth-end-local-session
                     #'neoment-auth-session-expired (lambda () (neoment-client-reset "https://hs.example"))))
    (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
      (neoment-sync-start)
      (neoment-crypto-test-reply '(:ok ((next_batch . "s1"))))
      (neoment-crypto-test-advance 1)
      (funcall end)
      (should-not neoment-sync--in-flight)
      (should-not neoment-crypto--wait)
      (dolist (callback neoment-crypto-test--open) (funcall callback '(:ok nil)))
      (neoment-crypto-test-advance 100)
      (should (equal (neoment-crypto-test-syncs) '(nil)))
      (should-not neoment-crypto-test--timers))))

(ert-deftest neoment-crypto-client-reset-ends-sync ()
  ;; While a request is in flight, and during the wait.
  (dolist (waits '(nil t))
    (neoment-crypto-test-steps #'neoment-crypto-test-hold
        (lambda (args)
          (if (string-suffix-p "/login" (plist-get args :url))
              '(:ok ((access_token . "T") (user_id . "@other:s")))
            'pending))
      (neoment-sync-start)
      (let ((old (car neoment-test--requests)))
        (when waits
          (neoment-crypto-test-reply '(:ok ((next_batch . "s1"))))
          (neoment-crypto-test-advance 0))
        (neoment-client-reset "https://hs2.example")
        (should-not neoment-sync--running)
        (should-not neoment-crypto-test--timers)
        (neoment-auth-login-password "other" "pw" #'neoment-auth-handle-login-result
                                     (lambda () t))
        (let* ((requests (neoment-test-requests-to "hs2.example/_matrix/client/v3/sync"))
               (headers (plist-get (car requests) :headers)))
          (should (= (length requests) 1))
          (should (equal (alist-get "Authorization" headers nil nil #'equal) "Bearer T")))
        (unless waits (neoment-crypto-test-reply '(:ok ((next_batch . "old"))) old))
        (dolist (callback neoment-crypto-test--open) (funcall callback '(:ok nil)))
        (neoment-crypto-test-advance 100)
        (should-not (neoment-client-sync-token neoment--client))
        (should-not (neoment-client-crypto-batches neoment--client))
        (should (= (length (neoment-crypto-test-syncs)) 2))))))

(ert-deftest neoment-crypto-restored-session-syncs ()
  (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
    (neoment-storage-save-session)
    (neoment-sync-start)
    (neoment-login)
    (should neoment-sync--running)
    (should (= (length (neoment-crypto-test-syncs)) 2))))

(ert-deftest neoment-crypto-tenth-sync-saves-once ()
  (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
    (neoment-sync-start)
    (let ((saves nil))
      (cl-letf (((symbol-function 'neoment-storage-save-session)
                 (lambda (&rest _)
                   (push (alist-get 'sync_token (neoment-storage-cache-json)) saves))))
        (dotimes (i 12)
          (neoment-crypto-test-reply `(:ok ((next_batch . ,(format "s%d" (1+ i))))))
          (neoment-crypto-test-advance 1)
          (should (length= saves (if (> i 9) 1 0)))
          (funcall (pop neoment-crypto-test--open) '(:ok nil)))
        (should (equal saves '("s10")))))))

(ert-deftest neoment-crypto-save-fails-after-wait ()
  ;; It is no error of encryption, which goes on, and so does sync.
  (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
    (neoment-crypto-test-room "!a:s" 'encrypted "@bob:s")
    (setf (neoment-crypto--state-caught-up neoment-crypto--state) nil)
    (neoment-sync-start t)
    (cl-letf (((symbol-function 'neoment-storage-save-session)
               (lambda (&rest _) (error "Disk full"))))
      (neoment-crypto-test-reply '(:ok ((next_batch . "s1"))))
      (neoment-crypto-test-advance 0)
      (setq neoment-sync--save-due t)
      (funcall (pop neoment-crypto-test--open) '(:ok nil)))
    (should (equal neoment-test--messages
                   '("[Neoment] Could not save the session: Disk full")))
    (should (equal (neoment-crypto-test-syncs) '(nil "s1")))
    (should (equal (neoment-crypto-test-tracked) '(("@bob:s"))))
    (should (neoment-crypto-test-sent "outgoing_requests"))))

(ert-deftest neoment-crypto-error-after-wait ()
  (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
    (neoment-crypto-test-sync "s1")
    (neoment-crypto-call-when-stored (lambda () (error "Boom")))
    (funcall (pop neoment-crypto-test--open) '(:ok nil))
    (should-not neoment-test--messages)
    (should (neoment-crypto-test-sent "outgoing_requests"))))

(ert-deftest neoment-crypto-client-replaced-while-sending ()
  ;; Sending to the helper can run a timer that ends the session.
  (dolist (fails '(nil t))
    (neoment-crypto-test-steps
        (lambda (&rest _)
          (neoment-client-reset "https://hs2.example")
          (when fails (error "Boom"))
          'pending)
        (lambda (_) 'pending)
      (let (updates)
        (add-hook 'neoment-sync-after-functions (lambda (ids) (push ids updates)))
        (cl-letf (((symbol-function 'neoment-sync--process-presence)
                   (lambda (_) (ert-fail "Went on")))
                  ((symbol-function 'neoment-sync--schedule)
                   (lambda (_) (ert-fail "Scheduled"))))
          (neoment-sync-start t)
          (neoment-crypto-test-reply
           '(:ok ((next_batch . "s1") (rooms . ((join . ((!old:s . nil)))))))))
        (should-not updates))
      (should-not (neoment-client-sync-token neoment--client))
      (should (zerop (hash-table-count (neoment-client-rooms neoment--client))))
      (should-not (neoment-client-crypto-batches neoment--client)))))

(ert-deftest neoment-crypto-client-replaced-before-error ()
  ;; The token of a response that fails stays out of the new client.
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
    (neoment-sync-start t)
    (cl-letf (((symbol-function 'neoment-sync-process)
               (lambda (_) (neoment-client-reset "https://hs2.example") (error "Boom"))))
      (neoment-crypto-test-reply '(:ok ((next_batch . "s1")))))
    (should-not (neoment-client-sync-token neoment--client))
    (should-not neoment-crypto-test--timers)
    (should-not neoment-test--messages)))

(ert-deftest neoment-crypto-saved-token ()
  (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
    (cl-flet ((saved ()
                (neoment-storage-save-session)
                (with-temp-buffer
                  (insert-file-contents (neoment-storage-cache-file))
                  (should-not (string-search "SECRET" (buffer-string))))
                (alist-get 'sync_token (neoment-storage-read-json (neoment-storage-cache-file)))))
      (neoment-crypto-test-sync "s1" '(to_device . ((events . (((type . "SECRET")))))))
      (should (equal (neoment-client-sync-token neoment--client) "s1"))
      (should-not (saved))
      (should (eq (alist-get 'sync_token (neoment-storage-cache-json)) :null))
      (neoment-crypto-test-sync "s2")
      (should-not (saved))
      (funcall (pop neoment-crypto-test--open) '(:ok nil))
      (should (equal (saved) "s1"))
      (funcall (pop neoment-crypto-test--open) '(:ok nil))
      (should (equal (saved) "s2"))
      ;; Encryption goes off while one waits.
      (neoment-crypto-test-sync "s3")
      (should (equal (saved) "s2"))
      (neoment-crypto--fail neoment-crypto--state "testing")
      (should (equal (saved) "s3")))))

(ert-deftest neoment-crypto-sync-filter-keeps-sections ()
  ;; Another part of the filter could drop what the helper needs.
  (should (equal (mapcar #'car (neoment-json-decode neoment-sync-filter)) '(room))))

;;;; Key requests

(ert-deftest neoment-crypto-key-request-kinds ()
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
    (setq neoment-crypto-test--outgoing
          (list (list (neoment-crypto-test-request "keys_upload" "1" "{\"one_time_keys\":{}}")
                      (neoment-crypto-test-request "keys_claim" "2")
                      `(,@(neoment-crypto-test-request "to_device" "a/b" "{\"messages\":{}}")
                        (event_type . "m.x y/z"))
                      (neoment-crypto-test-request "signature_upload" "4")
                      (neoment-crypto-test-request "unknown" "5")
                      (neoment-crypto-test-request "keys_query" "6" "{\"device_keys\":{\"@bob:s\":[]}}"))))
    (neoment-crypto-test-flush)
    (dotimes (i 5)
      (should (= (length neoment-test--requests) (1+ i)))
      (should (= (length (neoment-crypto-test-sent "mark_request_as_sent")) i))
      (neoment-crypto-test-reply `(:ok ,(format "{\"n\":%d,\"list\":[]}" i))))
    (should (equal (neoment-crypto-test-paths)
                   '("/keys/upload" "/keys/claim" "/sendToDevice/m.x%20y%2Fz/a%2Fb"
                     "/keys/signatures/upload" "/keys/query")))
    (should (equal (mapcar (lambda (r) (plist-get r :method)) neoment-test--requests)
                   '(post post put post post)))
    (should (equal (mapcar (lambda (r) (plist-get r :body)) neoment-test--requests)
                   '("{\"one_time_keys\":{}}" "{}" "{\"messages\":{}}" "{}"
                     "{\"device_keys\":{\"@bob:s\":[]}}")))
    (dolist (request neoment-test--requests)
      (should (= (plist-get request :timeout) 60))
      (should (eq (plist-get request :as) 'string)))
    (should (equal (neoment-crypto-test-sent "mark_request_as_sent")
                   (cl-loop for (id kind) in '(("1" "keys_upload") ("2" "keys_claim")
                                               ("a/b" "to_device") ("4" "signature_upload")
                                               ("6" "keys_query"))
                            for i from 0
                            collect `((id . ,id) (type . ,kind)
                                      (response . ,(format "{\"n\":%d,\"list\":[]}" i))))))
    ;; They succeeded, so the helper is asked once more.
    (should (= (length (neoment-crypto-test-sent "outgoing_requests")) 2))
    (should-not neoment-crypto-test--timers)
    (should-not neoment-test--messages)))

(ert-deftest neoment-crypto-one-round ()
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
    (setq neoment-crypto-test--outgoing
          (list (list (neoment-crypto-test-request "keys_query"))))
    (neoment-crypto-test-flush)
    (neoment-crypto-test-sync "s1")
    (neoment-crypto-test-sync "s2")
    (should (= (length neoment-test--requests) 1))
    (should (= (length (neoment-crypto-test-sent "outgoing_requests")) 1))
    ;; Asked again although the request failed.
    (neoment-crypto-test-reply '(:error (:status 502)))
    (should (= (length (neoment-crypto-test-sent "outgoing_requests")) 2))))

(ert-deftest neoment-crypto-five-rounds ()
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) '(:ok "{}"))
    (setq neoment-crypto-test--outgoing
          (make-list 20 (list (neoment-crypto-test-request "keys_query"))))
    (neoment-crypto-test-flush)
    (should (= (length neoment-test--requests) 5))
    (neoment-crypto-test-advance 59)
    (neoment-crypto-test-sync "s1")
    (should (= (length neoment-test--requests) 5))
    (neoment-crypto-test-advance 1)
    (should (= (length neoment-test--requests) 10))))

(ert-deftest neoment-crypto-five-rounds-of-one-kind ()
  ;; Only the kind that never settles waits, also when more was asked for.
  (neoment-crypto-test-steps
      (lambda (command args)
        (if (equal command "outgoing_requests")
            `(:ok ((requests . (,@(pop neoment-crypto-test--outgoing)
                                ,(neoment-crypto-test-request "keys_query")))))
          (neoment-crypto-test-answer command args)))
      (lambda (_) '(:ok "{}"))
    (setq neoment-crypto-test--outgoing
          (list nil nil nil nil nil (list (neoment-crypto-test-request "keys_upload"))))
    (neoment-crypto-test-flush)
    (should (equal (neoment-crypto-test-paths)
                   (append (make-list 5 "/keys/query") '("/keys/upload"))))
    (setq neoment-crypto-test--outgoing
          (list (list (neoment-crypto-test-request "keys_claim"))))
    (neoment-crypto-test-advance 30)
    (neoment-crypto-test-sync "s1")
    (should (equal (last (neoment-crypto-test-paths) 2) '("/keys/upload" "/keys/claim")))
    (neoment-crypto-test-advance 29)
    (should (= (length neoment-test--requests) 7))
    (neoment-crypto-test-advance 1)
    (should (= (length neoment-test--requests) 12))))

(ert-deftest neoment-crypto-round-ends-with-helper ()
  (dolist (end (list #'neoment-crypto-stop #'neoment-auth-end-local-session
                     (lambda () (setq neoment-crypto--state nil)
                       (neoment-crypto-test-new-state))
                     (lambda () (neoment-client-reset "https://hs.example")
                       (neoment-crypto-test-new-state))
                     ;; Crashed, and not started again yet.
                     (lambda ()
                       (setf (neoment-crypto--state-ready-since neoment-crypto--state) nil))))
    (dolist (result '((:ok "{}") (:error (:status 502)) (:error (:status 403))))
      (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
        (setq neoment-crypto-test--outgoing
              (list (list (neoment-crypto-test-request "keys_query")
                          (neoment-crypto-test-request "keys_query" "2"))))
        (neoment-crypto-test-flush)
        (funcall end)
        (setq neoment-crypto-test--sent nil)
        (neoment-crypto-test-reply result)
        (neoment-crypto-test-advance 1000)
        (should (= (length neoment-test--requests) 1))
        (should-not neoment-crypto-test--sent)
        (should-not neoment-test--messages)))))

(ert-deftest neoment-crypto-round-and-token-refresh ()
  (dolist (stops '(nil t))
    (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
      (setf (neoment-client-refresh-token neoment--client) "R"
            (neoment-client-expires-at neoment--client) (truncate (float-time)))
      (setq neoment-crypto-test--outgoing
            (list (list (neoment-crypto-test-request "keys_upload"))))
      (neoment-crypto-test-flush)
      (should (equal (neoment-crypto-test-paths) '("/refresh")))
      (when stops
        (neoment-crypto-stop)
        (neoment-crypto-test-new-state))
      (neoment-crypto-test-reply '(:ok ((access_token . "NEW") (expires_in_ms . 300000))))
      (should (equal (neoment-crypto-test-paths)
                     (if stops '("/refresh") '("/refresh" "/keys/upload")))))))

(ert-deftest neoment-crypto-round-and-rejected-token ()
  ;; The session ends: nothing is sent again and nothing is shown twice.
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
    (setq neoment-crypto-test--outgoing
          (list (list (neoment-crypto-test-request "keys_upload")
                      (neoment-crypto-test-request "keys_query"))))
    (neoment-crypto-test-flush)
    (neoment-crypto-test-reply '(:error (:status 401 :errcode "M_UNKNOWN_TOKEN")))
    (should-not (neoment-logged-in-p))
    (should (= (length neoment-test--requests) 1))
    (should-not (seq-some (lambda (text) (string-search "Encryption" text))
                          neoment-test--messages))))

(ert-deftest neoment-crypto-key-request-backoff ()
  (neoment-crypto-test-steps
      (lambda (command args)
        (if (equal command "outgoing_requests")
            `(:ok ((requests . (,(neoment-crypto-test-request "keys_upload")))))
          (neoment-crypto-test-answer command args)))
      (lambda (_) 'pending)
    (neoment-crypto-test-flush)
    (let ((sent 1))
      (dolist (delay '(5 10 20 40 60 60))
        (neoment-crypto-test-reply (if (= sent 2) '(:error (:error "No route"))
                                     '(:error (:status 502))))
        (neoment-crypto-test-advance (- delay 0.5))
        (should (= (length neoment-test--requests) sent))
        (neoment-crypto-test-advance 0.5)
        (should (= (length neoment-test--requests) (cl-incf sent))))
      ;; A longer delay the server asks for, then a shorter one.
      (neoment-crypto-test-reply '(:error (:status 429 :data ((retry_after_ms . 90500)))))
      (neoment-crypto-test-advance 90)
      (should (= (length neoment-test--requests) sent))
      (neoment-crypto-test-advance 1)
      (should (= (length neoment-test--requests) (cl-incf sent)))
      (neoment-crypto-test-reply '(:error (:status 429 :data ((retry_after_ms . 1000)))))
      (neoment-crypto-test-advance 59)
      (should (= (length neoment-test--requests) sent))
      (neoment-crypto-test-advance 1)
      (should (= (length neoment-test--requests) (cl-incf sent)))
      (should-not neoment-test--messages)
      ;; A success forgets the failures.
      (neoment-crypto-test-reply '(:ok "{}"))
      (should (= (length neoment-test--requests) (cl-incf sent)))
      (neoment-crypto-test-reply '(:error (:status 502)))
      (neoment-crypto-test-advance 5)
      (should (= (length neoment-test--requests) (cl-incf sent)))
      (neoment-crypto-test-reply '(:error (:status 502)))
      (should neoment-crypto-test--timers)
      (neoment-crypto-stop)
      (should-not neoment-crypto-test--timers))))

(ert-deftest neoment-crypto-key-request-refused ()
  ;; An error that does not pass, and an answer the helper cannot read.
  (pcase-dolist (`(,result . ,text) '(((:error (:status 403 :errcode "M_FORBIDDEN"))
                                       . "HTTP 403 M_FORBIDDEN")
                                      ((:ok "junk") . "unusable answer")))
    (neoment-crypto-test-steps
        (lambda (command args)
          (if (equal command "outgoing_requests")
              `(:ok ((requests . (,(neoment-crypto-test-request "keys_query")))))
            (neoment-crypto-test-answer command args)))
        (lambda (_) result)
      (neoment-crypto-test-flush)
      (neoment-crypto-test-advance 299)
      (should (= (length neoment-test--requests) 1))
      (neoment-crypto-test-advance 1)
      (should (= (length neoment-test--requests) 2))
      (neoment-crypto-test-advance 300)
      (should (= (length neoment-test--requests) 3))
      (should (equal neoment-test--messages
                     (list (concat "[Neoment] Encryption: looking up the devices of users failed: "
                                   text)))))))

(ert-deftest neoment-crypto-backoff-of-one-kind ()
  (neoment-crypto-test-steps
      (lambda (command args)
        (if (equal command "outgoing_requests")
            `(:ok ((requests . (,(neoment-crypto-test-request "keys_upload")
                                ,@(pop neoment-crypto-test--outgoing)))))
          (neoment-crypto-test-answer command args)))
      (lambda (args)
        (if (string-suffix-p "/upload" (plist-get args :url)) '(:error (:status 502)) '(:ok "{}")))
    (setq neoment-crypto-test--outgoing
          (list (list (neoment-crypto-test-request "keys_query"))))
    (neoment-crypto-test-flush)
    (should (equal (neoment-crypto-test-paths) '("/keys/upload" "/keys/query")))
    (dotimes (i 10)
      (when (= i 5)
        (setq neoment-crypto-test--outgoing
              (list (list (neoment-crypto-test-request "keys_claim")))))
      (neoment-crypto-test-sync (format "s%d" i))
      (neoment-crypto-test-advance 0.4))
    (should (equal (neoment-crypto-test-paths) '("/keys/upload" "/keys/query" "/keys/claim")))
    (neoment-crypto-test-advance 1)
    (should (equal (last (neoment-crypto-test-paths)) '("/keys/upload")))
    (should (= (length neoment-test--requests) 4))))

(ert-deftest neoment-crypto-failures-of-one-round ()
  ;; One of three failed: its delay counts once and is not reset.
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
    (setq neoment-crypto-test--outgoing
          (list (mapcar (lambda (id) (neoment-crypto-test-request "keys_query" id)) '("1" "2" "3"))
                (list (neoment-crypto-test-request "keys_query" "4"))
                (list (neoment-crypto-test-request "keys_query" "5"))))
    (neoment-crypto-test-flush)
    (neoment-crypto-test-reply '(:error (:status 502)))
    (neoment-crypto-test-reply '(:error (:status 502)))
    (neoment-crypto-test-reply '(:ok "{}"))
    (should (= (length neoment-test--requests) 3))
    (neoment-crypto-test-advance 5)
    (should (= (length neoment-test--requests) 4))))

;;;; Check before the first upload

(defconst neoment-crypto-test-upload
  "{\"device_keys\":{\"keys\":{\"ed25519:D\":\"A\",\"curve25519:D\":\"B\"}},\"one_time_keys\":{}}"
  "Body of a first upload.")

(defun neoment-crypto-test-check (whoami query)
  "Return an HTTP handler for the check, answering with WHOAMI and QUERY."
  (lambda (args)
    (pcase (car (last (split-string (plist-get args :url) "/")))
      ("whoami" whoami)
      ("query" query)
      ("upload" '(:ok "{}"))
      (_ 'pending))))

(defun neoment-crypto-test-known-keys (&rest keys)
  "Return the answer to a query that knows KEYS for the device."
  `(:ok ((device_keys . ((@me:s . ((,(intern neoment-default-device-id)
                                    . ((keys . ,keys))))))))))

(defmacro neoment-crypto-test-first-upload (whoami query &rest body)
  "Run BODY after an upload, WHOAMI and QUERY being the answers to its check."
  (declare (indent 2))
  `(neoment-crypto-test-steps #'neoment-crypto-test-answer
       (neoment-crypto-test-check ,whoami ,query)
     (setf (neoment-crypto--state-checked neoment-crypto--state) nil)
     (setq neoment-crypto-test--outgoing
           (list (list (neoment-crypto-test-request "keys_upload" "1" neoment-crypto-test-upload))
                 (list (neoment-crypto-test-request "keys_upload" "2" neoment-crypto-test-upload))))
     (neoment-crypto-test-flush)
     ,@body))

(ert-deftest neoment-crypto-check-passes ()
  (dolist (whoami `((:ok ((user_id . "@me:s"))) (:ok ((device_id . "")))
                    (:ok ((device_id . ,neoment-default-device-id)))))
    (dolist (query (list '(:ok ((device_keys . nil)))
                         (neoment-crypto-test-known-keys '(curve25519:D . "B") '(ed25519:D . "A"))))
      (neoment-crypto-test-first-upload whoami query
        ;; Checked once, though there were two uploads.
        (should (equal (neoment-crypto-test-paths)
                       '("/account/whoami" "/keys/query" "/keys/upload" "/keys/upload")))
        (should (equal (neoment-json-encode (plist-get (cadr neoment-test--requests) :json))
                       (format "{\"device_keys\":{\"@me:s\":[\"%s\"]}}" neoment-default-device-id)))
        (should-not neoment-test--messages)))))

(ert-deftest neoment-crypto-check-other-keys ()
  (dolist (keys '(((ed25519:D . "X") (curve25519:D . "B")) ((ed25519:D . "A"))))
    (neoment-crypto-test-first-upload '(:ok nil) (apply #'neoment-crypto-test-known-keys keys)
      (should (equal (neoment-crypto-test-paths) '("/account/whoami" "/keys/query")))
      (should-not neoment-crypto--state)
      (should (equal neoment-test--messages
                     '("[Neoment] Encryption is off: the server has other encryption keys for this session, log out and log in again"))))))

(ert-deftest neoment-crypto-check-fails ()
  (dolist (answers '(((:error (:status 502)) nil) ((:ok nil) (:error (:error "No route")))))
    (neoment-crypto-test-first-upload (car answers) (cadr answers)
      (let ((count (length neoment-test--requests)))
        (should-not (member "/keys/upload" (neoment-crypto-test-paths)))
        (neoment-crypto-test-advance 4)
        (should (= (length neoment-test--requests) count))
        (neoment-crypto-test-advance 1)
        (should (= (length neoment-test--requests) (* 2 count))))
      (should-not (member "/keys/upload" (neoment-crypto-test-paths)))
      (should-not neoment-test--messages))))

(ert-deftest neoment-crypto-check-other-device ()
  (neoment-crypto-test nil
    (neoment-crypto-test-add-entry "hunter2")
    (let ((old (neoment-crypto-test-store)))
      (neoment-crypto-test-start)
      (neoment-crypto-test-wait (neoment-crypto--state-caught-up neoment-crypto--state))
      (setf (neoment-client-crypto-batches neoment--client)
            '(("s0" . ((to_device . []) (next_batch . "s1")))))
      (neoment-test-with-http (neoment-crypto-test-check '(:ok ((device_id . "XYZ"))) nil)
        (setf (neoment-crypto--state-round neoment-crypto--state) (float-time))
        (neoment-crypto--start-round
         neoment-crypto--state
         (list (neoment-crypto-test-request "keys_upload" "1" neoment-crypto-test-upload)))
        (should (equal (neoment-crypto-test-paths) '("/account/whoami"))))
      (should (equal (alist-get 'device_id (neoment-storage-read-session)) "XYZ"))
      (neoment-crypto-test-wait (null (neoment-crypto-test-waiting)))
      (should (equal (neoment-crypto--state-device-id neoment-crypto--state) "XYZ"))
      (should (equal (neoment-crypto-test-batches) '("s1")))
      (should-not (file-exists-p old))
      (should (file-exists-p (neoment-crypto-store-directory "@me:s" "XYZ")))
      (should-not neoment-test--messages))))

;; The key store says that the server has the keys: nothing is pending.

(defmacro neoment-crypto-test-shared-keys (whoami query outgoing &rest body)
  "Run BODY after a first round without device keys to upload.
WHOAMI and QUERY are the answers to its check, and OUTGOING is what the
helper answers to each `outgoing_requests'."
  (declare (indent 3))
  `(neoment-crypto-test-steps #'neoment-crypto-test-answer
       (neoment-crypto-test-check ,whoami ,query)
     (setf (neoment-crypto--state-checked neoment-crypto--state) nil)
     (setq neoment-crypto-test--outgoing ,outgoing)
     (neoment-crypto-test-flush)
     ,@body))

(ert-deftest neoment-crypto-check-without-upload ()
  ;; Any keys of the device will do.  It is made once per helper.
  (neoment-crypto-test-shared-keys
      '(:ok nil) (neoment-crypto-test-known-keys '(ed25519:D . "A")) nil
    (should (equal (neoment-crypto-test-paths) '("/account/whoami" "/keys/query")))
    (neoment-crypto-test-sync "s1")
    (neoment-crypto-test-flush)
    (should (= (length neoment-test--requests) 2))
    (should-not neoment-crypto-test--timers)
    (should-not neoment-test--messages)))

(ert-deftest neoment-crypto-check-keys-gone ()
  ;; With nothing to send, and with one-time keys only.
  (dolist (outgoing (list nil (list (list (neoment-crypto-test-request "keys_upload")))))
    (dolist (query '((:ok ((device_keys . nil))) (:ok ((device_keys . ((@me:s . nil)))))))
      (neoment-crypto-test-shared-keys '(:ok nil) query outgoing
        (should (equal (neoment-crypto-test-paths) '("/account/whoami" "/keys/query")))
        (should-not neoment-crypto--state)
        (should (equal neoment-test--messages
                       '("[Neoment] Encryption is off: the server has no encryption keys for this session, log out and log in again")))))))

(ert-deftest neoment-crypto-check-without-upload-fails ()
  ;; It is made again later, and holds back uploads only, not sync.
  (pcase-dolist (`(,query . ,delay) '(((:error (:status 502)) . 5) ((:ok nil) . 300)))
    (let ((answer query))
      (neoment-crypto-test-steps #'neoment-crypto-test-answer
          (lambda (args)
            (cond ((string-suffix-p "/sync" (plist-get args :url)) 'pending)
                  ((equal (plist-get args :as) 'string) '(:ok "{}"))
                  ((string-suffix-p "/whoami" (plist-get args :url)) '(:ok nil))
                  (t answer)))
        (setf (neoment-crypto--state-checked neoment-crypto--state) nil)
        (setq neoment-crypto-test--outgoing
              (list (list (neoment-crypto-test-request "keys_upload")
                          (neoment-crypto-test-request "keys_claim"))))
        (neoment-crypto-test-flush)
        (should (equal (neoment-crypto-test-paths)
                       '("/account/whoami" "/keys/query" "/keys/claim")))
        (neoment-sync-start t)
        (neoment-crypto-test-reply '(:ok ((next_batch . "s1"))))
        (neoment-crypto-test-advance 0)
        (should (equal (neoment-crypto-test-syncs) '(nil "s1")))
        (neoment-crypto-test-advance (- delay 1))
        (should (= (length neoment-test--requests) 5))
        (setq answer (neoment-crypto-test-known-keys '(ed25519:D . "A")))
        (neoment-crypto-test-advance 1)
        (should (equal (last (neoment-crypto-test-paths) 2) '("/account/whoami" "/keys/query")))
        (should (neoment-crypto--state-checked neoment-crypto--state))
        (neoment-crypto-test-advance 1000)
        (should (= (length neoment-test--requests) 7))))))

(ert-deftest neoment-crypto-check-other-device-with-shared-keys ()
  ;; Keys that were uploaded are not deleted.
  (let (deleted)
    (cl-letf (((symbol-function 'neoment-crypto-delete-store)
               (lambda (&rest _) (setq deleted t)))
              ((symbol-function 'neoment-crypto-start) #'ignore))
      (neoment-crypto-test-shared-keys '(:ok ((device_id . "XYZ"))) nil nil
        (should (equal (neoment-client-device-id neoment--client) "XYZ"))
        (should-not neoment-crypto--state)
        (should-not deleted)))))

;;;; Encryption

(defvar neoment-crypto-test--answers nil
  "What the helper answers to each `encrypt', oldest first.
Then it gives a content.")

(defvar neoment-crypto-test--results nil
  "Results of `neoment-crypto-test-encrypt' as (NAME . RESULT), oldest first.")

(defun neoment-crypto-test-encrypting (command args)
  "Answer COMMAND with ARGS as `neoment-crypto-test-answer', and `encrypt'."
  (if (equal command "encrypt")
      (or (pop neoment-crypto-test--answers) '(:ok ((content . "{}"))))
    (neoment-crypto-test-answer command args)))

(defmacro neoment-crypto-test-encrypts (http &rest body)
  "Run BODY as `neoment-crypto-test-steps' with HTTP, for events to encrypt."
  (declare (indent 1))
  `(let ((neoment-crypto-test--answers nil)
         (neoment-crypto-test--results nil))
     (neoment-crypto-test-steps #'neoment-crypto-test-encrypting ,http
       ,@body)))

(defun neoment-crypto-test-needs (&rest kinds)
  "Return the answer to `encrypt' that asks for requests of KINDS."
  `(:ok ((requests . ,(mapcar (lambda (kind)
                                `(,@(neoment-crypto-test-request kind)
                                  (event_type . "m.room.encrypted")))
                              kinds)))))

(defun neoment-crypto-test-encrypt (name &optional args)
  "Encrypt an event whose arguments are ((name . NAME)), or those of ARGS."
  (neoment-crypto-encrypt
   (or args (lambda () `((name . ,name))))
   (lambda (result)
     (setq neoment-crypto-test--results
           (append neoment-crypto-test--results (list (cons name result)))))))

(defun neoment-crypto-test-encrypted ()
  "Return the names of the events of each `encrypt', oldest first."
  (mapcar (lambda (args) (alist-get 'name args)) (neoment-crypto-test-sent "encrypt")))

(ert-deftest neoment-crypto-encrypt-order ()
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (setq neoment-crypto-test--answers
          (list (neoment-crypto-test-needs "keys_upload" "keys_query")
                (neoment-crypto-test-needs "keys_claim")
                (neoment-crypto-test-needs "to_device" "to_device")
                '(:ok ((content . "{\"ciphertext\":\"C\"}")))))
    (neoment-crypto-test-encrypt "a")
    (dotimes (i 5)
      (should (= (length neoment-test--requests) (1+ i)))
      (should-not neoment-crypto-test--results)
      ;; No round starts meanwhile.
      (neoment-crypto-test-flush)
      (should-not (neoment-crypto-test-sent "outgoing_requests"))
      (neoment-crypto-test-reply '(:ok "{}")))
    (should (equal (neoment-crypto-test-paths)
                   '("/keys/upload" "/keys/query" "/keys/claim"
                     "/sendToDevice/m.room.encrypted/1" "/sendToDevice/m.room.encrypted/1")))
    (should (equal (neoment-crypto-test-sent "encrypt")
                   '(((name . "a") (done . []))
                     ((name . "a") (done . ["keys_query" "keys_upload"]))
                     ((name . "a") (done . ["keys_claim" "keys_query" "keys_upload"]))
                     ((name . "a")
                      (done . ["to_device" "keys_claim" "keys_query" "keys_upload"])))))
    (should (equal neoment-crypto-test--results '(("a" :ok "{\"ciphertext\":\"C\"}"))))
    ;; The rounds go on.
    (should (= (length (neoment-crypto-test-sent "outgoing_requests")) 1))
    (should-not (neoment-crypto--state-round neoment-crypto--state))
    (should-not neoment-test--messages)))

(ert-deftest neoment-crypto-encrypt-one-at-a-time ()
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (setq neoment-crypto-test--answers (list (neoment-crypto-test-needs "keys_claim")))
    (neoment-crypto-test-encrypt "a")
    (neoment-crypto-test-encrypt "b")
    (neoment-crypto-test-encrypt "c")
    (should (equal (neoment-crypto-test-encrypted) '("a")))
    (neoment-crypto-test-reply '(:ok "{}"))
    (should (equal (neoment-crypto-test-encrypted) '("a" "a" "b" "c")))
    (should (equal (mapcar #'car neoment-crypto-test--results) '("a" "b" "c")))
    (should-not (neoment-crypto--state-encryptions neoment-crypto--state))))

(ert-deftest neoment-crypto-encrypt-after-a-round ()
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (setq neoment-crypto-test--outgoing
          (list (list (neoment-crypto-test-request "keys_query"))))
    (neoment-crypto-test-flush)
    (neoment-crypto-test-encrypt "a")
    (should-not (neoment-crypto-test-sent "encrypt"))
    (neoment-crypto-test-reply '(:error (:status 502)))
    ;; Before the next round, though the last one failed.
    (should (equal (mapcar #'car (reverse neoment-crypto-test--sent))
                   '("outgoing_requests" "encrypt" "outgoing_requests")))
    (should (equal (mapcar #'car neoment-crypto-test--results) '("a")))))

(ert-deftest neoment-crypto-encrypt-after-sync-responses ()
  (let ((neoment-crypto-test--answers (list (neoment-crypto-test-needs "keys_claim")))
        (neoment-crypto-test--results nil))
    (neoment-crypto-test-steps
        (lambda (command args)
          (if (equal command "receive_sync_changes") 'pending
            (neoment-crypto-test-encrypting command args)))
        (lambda (_) 'pending)
      (neoment-crypto-test-sync "s1")
      (neoment-crypto-test-encrypt "a")
      (should-not (neoment-crypto-test-sent "encrypt"))
      (funcall (pop neoment-crypto-test--open) '(:ok nil))
      (should (= (length (neoment-crypto-test-sent "encrypt")) 1))
      ;; One that arrives between the steps.
      (neoment-crypto-test-sync "s2")
      (neoment-crypto-test-reply '(:ok "{}"))
      (should (= (length (neoment-crypto-test-sent "encrypt")) 1))
      (funcall (pop neoment-crypto-test--open) '(:ok nil))
      (should (= (length (neoment-crypto-test-sent "encrypt")) 2))
      (should (equal (mapcar #'car neoment-crypto-test--results) '("a"))))))

(ert-deftest neoment-crypto-encrypt-after-device-check ()
  (neoment-crypto-test-encrypts (neoment-crypto-test-check 'pending '(:ok ((device_keys . nil))))
    (setf (neoment-crypto--state-checked neoment-crypto--state) nil)
    (setq neoment-crypto-test--outgoing
          (list (list (neoment-crypto-test-request "keys_upload" "1" neoment-crypto-test-upload))))
    (neoment-crypto-test-encrypt "a")
    (should (equal (neoment-crypto-test-paths) '("/account/whoami")))
    (should-not (neoment-crypto-test-sent "encrypt"))
    (neoment-crypto-test-reply '(:ok nil))
    (should (equal (neoment-crypto-test-paths) '("/account/whoami" "/keys/query" "/keys/upload")))
    (should (equal (mapcar #'car (reverse neoment-crypto-test--sent))
                   '("outgoing_requests" "mark_request_as_sent" "encrypt" "outgoing_requests")))
    (should (equal (mapcar #'car neoment-crypto-test--results) '("a")))))

(ert-deftest neoment-crypto-encrypt-device-check-fails ()
  (dolist (whoami '((:error (:status 502)) (:error (:status 403 :error "SECRET"))))
    (neoment-crypto-test-encrypts
        (lambda (args)
          (if (string-suffix-p "/whoami" (plist-get args :url)) whoami 'pending))
      (setf (neoment-crypto--state-checked neoment-crypto--state) nil)
      ;; A failure of the last minutes does not hold it back.
      (dotimes (i 3)
        (neoment-crypto-test-encrypt "a")
        (neoment-crypto-test-encrypt "b")
        (should (= (length neoment-crypto-test--results) (* 2 (1+ i)))))
      (should (seq-every-p
               (lambda (result)
                 (equal (cdr result) '(:error "checking the encryption keys failed")))
               neoment-crypto-test--results))
      (should-not (neoment-crypto-test-sent "encrypt"))
      (should-not (member "/keys/query" (neoment-crypto-test-paths)))
      (should-not (string-search "SECRET" (format "%S" neoment-test--messages))))))

(ert-deftest neoment-crypto-encrypt-during-first-round ()
  ;; The first round left out the check, since it had failed.
  (neoment-crypto-test-encrypts
      (lambda (args)
        (if (string-suffix-p "/whoami" (plist-get args :url)) '(:ok nil) 'pending))
    (setf (neoment-crypto--state-checked neoment-crypto--state) nil)
    (puthash "keys_upload" (cons 1 (+ (float-time) 100))
             (neoment-crypto--state-backoff neoment-crypto--state))
    (setq neoment-crypto-test--outgoing (list (list (neoment-crypto-test-request "keys_claim"))))
    (neoment-crypto-test-flush)
    (neoment-crypto-test-encrypt "a")
    (neoment-crypto-test-reply '(:error (:status 502)))
    (should-not neoment-crypto-test--results)
    (should (equal (neoment-crypto-test-paths) '("/keys/claim" "/account/whoami" "/keys/query")))
    (neoment-crypto-test-reply (neoment-crypto-test-known-keys '(ed25519:D . "A")))
    (should (equal (mapcar #'car neoment-crypto-test--results) '("a")))))

(ert-deftest neoment-crypto-encrypt-ignores-delays ()
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (setq neoment-crypto-test--outgoing
          (list (list (neoment-crypto-test-request "keys_query"))))
    (neoment-crypto-test-flush)
    (neoment-crypto-test-reply '(:error (:status 502)))
    (neoment-crypto-test-advance 1)
    (setq neoment-crypto-test--answers (list (neoment-crypto-test-needs "keys_query")))
    (neoment-crypto-test-encrypt "a")
    (should (= (length neoment-test--requests) 2))
    (neoment-crypto-test-reply '(:ok "{}"))
    (should neoment-crypto-test--results)
    (should-not (gethash "keys_query" (neoment-crypto--state-backoff neoment-crypto--state))))
  ;; Nor does the pause after a Lisp error.
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (neoment-crypto--schedule-flush neoment-crypto--state 60 t)
    (neoment-crypto-test-encrypt "a")
    (should neoment-crypto-test--results)
    (should-not (neoment-crypto-test-sent "outgoing_requests"))
    (neoment-crypto-test-advance 60)
    (should (neoment-crypto-test-sent "outgoing_requests"))))

(ert-deftest neoment-crypto-encrypt-failed-request ()
  (pcase-dolist (`(,kind . ,step) '(("keys_upload" . "uploading the encryption keys")
                                    ("keys_query" . "looking up the devices of users")
                                    ("keys_claim" . "claiming keys of other devices")
                                    ("to_device" . "sending keys to other devices")))
    (pcase-dolist (`(,answer . ,text)
                   '(((:error (:status 502 :errcode "M_UNKNOWN" :error "SECRET"))
                      . "HTTP 502 M_UNKNOWN")
                     ((:error (:status 400 :error "SECRET")) . "HTTP 400")
                     ((:error (:error "SECRET")) . "no usable answer")
                     ((:ok "junk") . "unusable answer")))
      (neoment-crypto-test-encrypts (lambda (_) 'pending)
        (setq neoment-crypto-test--answers (list (neoment-crypto-test-needs kind kind)))
        (neoment-crypto-test-encrypt "a")
        (neoment-crypto-test-encrypt "b")
        (neoment-crypto-test-reply answer)
        ;; The rest of its requests are not sent, and the next one goes on.
        (should (= (length neoment-test--requests) 1))
        (should (equal neoment-crypto-test--results
                       `(("a" :error ,(concat step " failed: " text)) ("b" :ok "{}"))))
        (should (equal (neoment-crypto-test-encrypted) '("a" "b")))
        (should (neoment-crypto-test-sent "outgoing_requests"))
        (should-not (string-search "SECRET" (format "%S" neoment-test--messages)))))))

(ert-deftest neoment-crypto-encrypt-answers-limit ()
  (dolist (count '(8 9))
    (neoment-crypto-test-encrypts (lambda (_) '(:ok "{}"))
      (setq neoment-crypto-test--answers
            (make-list count (neoment-crypto-test-needs "keys_claim")))
      (neoment-crypto-test-encrypt "a")
      (neoment-crypto-test-encrypt "b")
      (should (= (length neoment-test--requests) 8))
      (should (equal neoment-crypto-test--results
                     `(("a" . ,(if (= count 8) '(:ok "{}")
                                 '(:error "the encryption helper could not encrypt the message")))
                       ("b" :ok "{}")))))))

(ert-deftest neoment-crypto-encrypt-unusable-answers ()
  (pcase-dolist (`(,answer . ,text)
                 '(((:error (:error "SECRET" :code "unsupported_algorithm"))
                    . "the encryption algorithm of the room is not supported")
                   ((:error (:error "SECRET" :code "bad_request")))
                   ((:error (:error "SECRET")))
                   ((:ok nil))
                   ((:ok "SECRET"))
                   ((:ok ((requests . nil))))
                   ((:ok ((requests . "SECRET") (content . "{}"))))
                   ((:ok ((content . 3))))
                   ((:ok ((content . ((ciphertext . "C"))))))))
    (neoment-crypto-test-encrypts (lambda (_) 'pending)
      (setq neoment-crypto-test--answers (list answer))
      (neoment-crypto-test-encrypt "a")
      (neoment-crypto-test-encrypt "b")
      (should (equal neoment-crypto-test--results
                     `(("a" :error ,(or text
                                        "the encryption helper could not encrypt the message"))
                       ("b" :ok "{}"))))
      (should-not neoment-test--messages))))

(ert-deftest neoment-crypto-encrypt-unknown-request ()
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (setq neoment-crypto-test--answers (list (neoment-crypto-test-needs "x")))
    (neoment-crypto-test-encrypt "a")
    (should (equal neoment-crypto-test--results
                   '(("a" :error "the encryption helper asked for an unknown request"))))))

(ert-deftest neoment-crypto-encrypt-fatal-answers ()
  (dolist (code neoment-crypto-fatal-codes)
    (neoment-crypto-test-encrypts (lambda (_) 'pending)
      (setq neoment-crypto-test--answers (list `(:error (:error "x" :code ,code))))
      (let ((killed 0))
        (cl-letf (((symbol-function 'neoment-crypto--kill) (lambda (_) (cl-incf killed))))
          (neoment-crypto-test-encrypt "a")
          (neoment-crypto-test-encrypt "b"))
        (should (= killed 1))
        ;; The end of the process ends them.
        (should-not neoment-crypto-test--results)
        (should (equal (neoment-crypto-test-encrypted) '("a")))))))

(ert-deftest neoment-crypto-encrypt-not-sent-any-more ()
  ;; ARGS says so before the first step, a request or the next step.
  (dotimes (steps 4)
    (neoment-crypto-test-encrypts (lambda (_) '(:ok "{}"))
      (let ((left steps))
        (unless (zerop steps)
          (setq neoment-crypto-test--answers
                (list (neoment-crypto-test-needs "keys_claim" "to_device"))))
        (neoment-crypto-test-encrypt
         "a" (lambda () (if (< (cl-decf left) 0) "left" '((name . "a")))))
        (neoment-crypto-test-encrypt "b")
        (should (equal neoment-crypto-test--results '(("a" :error "left") ("b" :ok "{}"))))
        (should (= (length neoment-test--requests) (max 0 (1- steps))))
        (should (equal (neoment-crypto-test-encrypted) (if (zerop steps) '("b") '("a" "b"))))))))

(ert-deftest neoment-crypto-encrypt-lisp-errors ()
  ;; In the function for the arguments, and in the callback.
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (neoment-crypto-test-encrypt "a" (lambda () (error "SECRET")))
    (neoment-crypto-encrypt (lambda () '((name . "b"))) (lambda (_) (error "SECRET")))
    (neoment-crypto-test-encrypt "c")
    (should (equal neoment-crypto-test--results
                   '(("a" :error "the message could not be read") ("c" :ok "{}"))))
    (should (equal neoment-test--messages
                   (make-list 2 "[Neoment] Encryption: sending a message failed (error)"))))
  ;; In a step: only its event fails.
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (setq neoment-crypto-test--answers (list '(:ok ((requests . (("SECRET")))))))
    (cl-letf (((symbol-function 'neoment-crypto--send-request)
               (lambda (&rest _) (error "SECRET"))))
      (neoment-crypto-test-encrypt "a")
      (neoment-crypto-test-encrypt "b"))
    (should (equal neoment-crypto-test--results
                   '(("a" :error "encrypting a message failed") ("b" :ok "{}"))))
    (should-not (neoment-crypto--state-round neoment-crypto--state))
    (should-not (string-search "SECRET" (format "%S" neoment-test--messages))))
  ;; In the round with the check: every event fails, and nothing loops.
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (setf (neoment-crypto--state-checked neoment-crypto--state) nil)
    (cl-letf (((symbol-function 'neoment-crypto--check-device)
               (lambda (&rest _) (error "SECRET"))))
      (neoment-crypto-test-encrypt "a"))
    (should (equal neoment-crypto-test--results '(("a" :error "reading key requests failed"))))
    (should (= (length (neoment-crypto-test-sent "outgoing_requests")) 1))))

(ert-deftest neoment-crypto-encrypt-quit ()
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (neoment-crypto-test-encrypt "a" (lambda () (signal 'quit nil)))
    (should (equal neoment-crypto-test--results
                   '(("a" :error "the message could not be prepared (quit)"))))
    (should-not (neoment-crypto--state-round neoment-crypto--state))
    (should-not (neoment-crypto--state-encrypting neoment-crypto--state))
    (neoment-crypto-test-encrypt "b")
    (should (equal (neoment-crypto-test-encrypted) '("b")))
    (should (equal (cadr neoment-crypto-test--results) '("b" :ok "{}")))
    ;; The rounds of key requests go on too.
    (should (neoment-crypto-test-sent "outgoing_requests"))))

(ert-deftest neoment-crypto-encrypt-where-quit-is-possible ()
  ;; Only in the function for the arguments, and not in a timer or filter.
  (dolist (inhibit '(nil t))
    (neoment-crypto-test-encrypts (lambda (_) 'pending)
      (let ((inhibit-quit inhibit) (seen nil)
            (send (symbol-function 'neoment-crypto--send)))
        (cl-letf (((symbol-function 'neoment-crypto--send)
                   (lambda (&rest args)
                     (push (list 'send inhibit-quit) seen)
                     (apply send args))))
          (neoment-crypto-test-encrypt
           "a" (lambda () (push (list 'args inhibit-quit) seen) '((name . "a")))))
        (should (member (list 'args inhibit) seen))
        (should (member '(send t) seen))
        (should-not (member '(send nil) seen))
        (should-not (member (list 'args (not inhibit)) seen))
        (should (eq inhibit-quit inhibit))))))

(ert-deftest neoment-crypto-encrypt-wait ()
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (let ((ready nil))
      (neoment-crypto-test-encrypt "a" (lambda () (if ready '((name . "a")) 'wait)))
      (neoment-crypto-test-encrypt "b")
      (should-not neoment-crypto-test--results)
      ;; Sync responses are stored meanwhile.
      (should-not (neoment-crypto--state-round neoment-crypto--state))
      (setq ready t)
      (neoment-crypto-encrypt-continue)
      (should (equal neoment-crypto-test--results '(("a" :ok "{}") ("b" :ok "{}")))))))

(ert-deftest neoment-crypto-encrypt-without-helper ()
  (neoment-crypto-test-encrypts (lambda (_) 'pending)
    (dolist (state (list nil (neoment-crypto--state-create)))
      (setq neoment-crypto--state state
            neoment-crypto-test--results nil)
      (neoment-crypto-test-encrypt "a")
      (should (equal neoment-crypto-test--results
                     '(("a" :error "no encryption helper is ready")))))))

;; With a process.

(defmacro neoment-crypto-test-sending (text &rest body)
  "Run BODY after TEXT was sent to the encrypted room !r:s with a fake helper.
Its members and settings are known, and `echo' is its local echo."
  (declare (indent 1))
  `(neoment-crypto-test nil
     (neoment-test-with-http
         (neoment-crypto-test-check
          '(:ok nil) (neoment-crypto-test-known-keys '(ed25519:D . "A")))
       (neoment-crypto-test-start)
       (let ((room (neoment-crypto-test-room "!r:s" 'encrypted "@me:s"))
             (neoment-crypto-status-functions '(neoment-encrypt--status-changed)))
         (setf (neoment-room-members-complete room) t
               (neoment-room-encryption-settings room) '((algorithm . "m.megolm.v1.aes-sha2"))
               (neoment-room-history-visibility room) "shared")
         (neoment-compose-send "!r:s" ,text)
         (let ((echo (car (last neoment-echo--list))))
           (unwind-protect (progn ,@body)
             (neoment-encrypt--clear)
             (neoment-echo-drop-all)))))))

(ert-deftest neoment-crypto-encrypt-with-process ()
  (neoment-crypto-test-sending "héllo"
    (neoment-crypto-test-wait (neoment-test-requests-to "/send/"))
    (let ((args (car (neoment-crypto-test-requests "encrypt")))
          (request (car (neoment-test-requests-to "/send/"))))
      (should (equal (alist-get 'room_id args) "!r:s"))
      (should (equal (alist-get 'users args) '("@me:s")))
      (should (equal (alist-get 'settings args)
                     '((algorithm . "m.megolm.v1.aes-sha2") (history_visibility . "shared"))))
      (should (equal (alist-get 'event_type args) "m.room.message"))
      (should (equal (alist-get 'body (neoment-json-decode (alist-get 'content args))) "héllo"))
      (should (assq 'done args))
      (should (equal (plist-get request :body) "{\"ciphertext\":\"C\"}"))
      (should-not (plist-get request :json))
      (should (eq (neoment-echo-state echo) 'sending)))))

(ert-deftest neoment-crypto-encrypt-process-ends ()
  (pcase-dolist (`(,text . ,end)
                 (list (cons "die" #'ignore)
                       (cons "hang" #'neoment-crypto-stop)
                       (cons "hang" (lambda () (neoment-crypto-stop) (neoment-crypto-start)))
                       ;; As after a timeout.
                       (cons "hang" (lambda () (neoment-crypto--kill neoment-crypto--state)))
                       (cons "error:store_error" #'ignore)))
    (neoment-crypto-test-sending text
      (neoment-crypto-test-wait (neoment-crypto-test-requests "encrypt"))
      (funcall end)
      (neoment-crypto-test-wait (eq (neoment-echo-state echo) 'failed))
      (should (equal (neoment-echo-error echo) "the encryption helper stopped"))
      (should-not (neoment-test-requests-to "/send/"))
      (should-not neoment-encrypt--messages))))

;;;; Tracked users

(defun neoment-crypto-test-room (id encryption &rest members)
  "Make the joined room ID with ENCRYPTION and MEMBERS."
  (let ((room (neoment-get-room id)))
    (neoment-room-set-encryption room encryption)
    (dolist (user members) (puthash user t (neoment-room-members room)))
    room))

(defun neoment-crypto-test-tracked ()
  "Return the users of each command that named some, sorted."
  (mapcar (lambda (args) (sort (append (alist-get 'users args) nil) #'string<))
          (neoment-crypto-test-sent "update_tracked_users")))

(ert-deftest neoment-crypto-track-restored-rooms ()
  (neoment-crypto-test-steps #'neoment-crypto-test-hold (lambda (_) 'pending)
    (neoment-crypto-test-room "!a:s" 'encrypted "@bob:s" "@me:s")
    (neoment-crypto-test-room "!b:s" 'unencrypted "@eve:s")
    (neoment-crypto-test-room "!c:s" nil "@eve:s")
    (setf (neoment-crypto--state-caught-up neoment-crypto--state) nil)
    (neoment-crypto-test-sync "s1")
    ;; Only once the waiting batches are stored.
    (should-not (neoment-crypto-test-tracked))
    (funcall (pop neoment-crypto-test--open) '(:ok nil))
    (should (equal (neoment-crypto-test-tracked) '(("@bob:s" "@me:s"))))
    (should (member "outgoing_requests" (mapcar #'car neoment-crypto-test--sent)))
    (setq neoment-crypto-test--sent nil)
    (neoment-crypto-track-rooms '("!a:s" "!b:s" "!c:s" "!gone:s"))
    (should-not neoment-crypto-test--sent)))

(defun neoment-crypto-test-joined (room-id &rest events)
  "Return the `rooms' section with state EVENTS in the joined room ROOM-ID."
  `(rooms . ((join . ((,(intern room-id) . ((state . ((events . ,events))))))))))

(ert-deftest neoment-crypto-track-users-from-sync ()
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
    (neoment-crypto-test-room "!a:s" 'encrypted "@bob:s")
    (cl-flet ((member-event (user)
                (neoment-test-event "m.room.member" :state-key user :sender user
                                    :content '((membership . "join")))))
      (neoment-crypto-test-sync "s1" (neoment-crypto-test-joined "!a:s" (member-event "@carol:s")))
      (should (equal (neoment-crypto-test-tracked) '(("@bob:s" "@carol:s"))))
      (neoment-crypto-test-sync "s2" (neoment-crypto-test-joined "!a:s" (member-event "@carol:s")))
      (should (= (length (neoment-crypto-test-tracked)) 1))
      ;; Encryption is turned on.
      (neoment-crypto-test-room "!b:s" 'unencrypted "@dave:s")
      (neoment-crypto-test-sync "s3" (neoment-crypto-test-joined "!b:s" (member-event "@erin:s")))
      (should (= (length (neoment-crypto-test-tracked)) 1))
      (neoment-crypto-test-sync
       "s4" (neoment-crypto-test-joined
             "!b:s" (neoment-test-event "m.room.encryption" :state-key ""
                                        :content '((algorithm . "m.megolm.v1.aes-sha2")))))
      (should (equal (cadr (neoment-crypto-test-tracked)) '("@dave:s" "@erin:s"))))))

(ert-deftest neoment-crypto-track-opened-room ()
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
    (neoment-crypto-test-room "!a:s" 'encrypted "@bob:s")
    (neoment-crypto-track-rooms '("!a:s"))
    (neoment-room--fetch-members "!a:s")
    (neoment-crypto-test-reply '(:ok ((joined . ((@bob:s . nil) (@carol:s . nil))))))
    (should (equal (neoment-crypto-test-tracked) '(("@bob:s") ("@carol:s"))))))

(ert-deftest neoment-crypto-track-room-found-encrypted ()
  (neoment-crypto-test-steps #'neoment-crypto-test-answer (lambda (_) 'pending)
    (let ((room (neoment-crypto-test-room "!a:s" nil "@bob:s")))
      (neoment-api-with-room-encryption room #'ignore)
      (should-not (neoment-crypto-test-tracked))
      (neoment-crypto-test-reply '(:ok ((algorithm . "m.megolm.v1.aes-sha2"))))
      (should (equal (neoment-crypto-test-tracked) '(("@bob:s"))))
      (neoment-client-mark-room-changed nil))))

;;;; Device ids

(defun neoment-crypto-test-asked-id ()
  "Log in and return the device id the login asked for."
  (let (id)
    (neoment-client-reset "https://hs.example")
    (neoment-test-with-http
        (lambda (args)
          (setq id (or id (alist-get 'device_id (plist-get args :json))))
          '(:ok ((access_token . "T") (user_id . "@me:s"))))
      (neoment-auth-login-password "me" "pw" #'ignore (lambda () t)))
    id))

(ert-deftest neoment-crypto-device-ids ()
  (neoment-crypto-test nil
    (setq neoment--client nil)
    (let ((ids (list (neoment-crypto-test-asked-id))))
      (cl-flet ((new-id ()
                  (let ((id (neoment-crypto-test-asked-id)))
                    (should (string-match-p "\\`EMACS[A-Z0-9]\\{10\\}\\'" id))
                    (should-not (member id ids))
                    (push id ids)))
                (same-id ()
                  (should (equal (neoment-crypto-test-asked-id) (car ids)))))
        (should (string-match-p "\\`EMACS[A-Z0-9]\\{10\\}\\'" (car ids)))
        (neoment-crypto-test-logout '(:ok nil))
        (new-id)
        (cl-letf (((symbol-function 'neoment-uia-request)
                   (lambda (_method _path _body callback) (funcall callback '(:ok nil)))))
          (neoment-account--deactivate nil))
        (new-id)
        ;; The session was removed, with its keys free or used elsewhere.
        (neoment-auth-session-expired)
        (new-id)
        (setq neoment-crypto--locked-store
              (neoment-crypto-store-directory "@me:s" (car ids)))
        (neoment-auth-session-expired)
        (new-id)
        ;; It may still exist.
        (neoment-auth-session-expired t)
        (same-id)
        ;; A login without a logout.
        (same-id)))))

(ert-deftest neoment-crypto-restored-device-id ()
  (dolist (id (list neoment-default-device-id "XYZ" nil))
    (neoment-crypto-test nil
      (setf (neoment-client-device-id neoment--client) id)
      (neoment-storage-save-session)
      (neoment-crypto-stop)
      (should (neoment-storage-restore-session))
      (should (equal (neoment-client-device-id neoment--client)
                     (or id neoment-default-device-id))))))

;;;; The real helper

(defun neoment-crypto-test-file-modes (directory)
  "Return the names and modes of the files in DIRECTORY."
  (mapcar (lambda (file) (cons (file-name-nondirectory file) (file-modes file)))
          (directory-files directory t directory-files-no-dot-files-regexp)))

(defun neoment-crypto-test-real-program ()
  "Return the file name of the real helper, skipping the test without it."
  (let ((program (expand-file-name "../crypto/target/debug/neoment-crypto"
                                   neoment-crypto-test-directory)))
    (if (getenv "NEOMENT_TEST_CRYPTO_HELPER")
        (should (file-executable-p program))
      (unless (file-executable-p program) (ert-skip "The helper is not built")))
    program))

(ert-deftest neoment-crypto-real-helper ()
  (neoment-crypto-test nil
    (setq neoment-crypto-program (neoment-crypto-test-real-program))
    ;; Its key requests stay unanswered.
    (neoment-test-with-http (lambda (_) 'pending)
      ;; A new store.
      (with-file-modes #o755
        (neoment-crypto-test-start))
      (let ((modes (neoment-crypto-test-file-modes (neoment-crypto-test-store))))
        (dolist (name '("lock" "matrix-sdk-crypto.sqlite3" "matrix-sdk-crypto.sqlite3-wal"
                        "matrix-sdk-crypto.sqlite3-shm"))
          (should (assoc name modes)))
        (dolist (mode modes) (should (equal (cdr mode) #o600))))
      (let (result)
        (neoment-crypto-request "nope" nil (lambda (r) (setq result r)))
        (neoment-crypto-test-wait result)
        (should (equal (plist-get (plist-get result :error) :code) "unknown_command")))
      ;; A second one cannot use it, nor asks about it without an entry.
      (let ((first neoment-crypto--state))
        (setq neoment-crypto--state nil)
        (unwind-protect
            (let ((entry (neoment-crypto-test-netrc-text)))
              (neoment-crypto-test-start-fails "another Emacs is using the encryption keys")
              (neoment-crypto-test-add-entry nil)
              (neoment-crypto-test-start-fails "another Emacs is using the encryption keys")
              (write-region entry nil (neoment-crypto-test-netrc) nil 'silent))
          (setq neoment-crypto--state first))
        (should (neoment-crypto-test-ready-p)))
      ;; It opens again, but only with its passphrase.
      (let ((process (neoment-crypto-test-process)))
        (neoment-crypto-stop)
        (should (eq (process-status process) 'exit))
        (should (zerop (process-exit-status process))))
      (neoment-crypto-test-start)
      (neoment-crypto-stop)
      (neoment-crypto-test-add-entry "wrong")
      (cl-letf (((symbol-function 'yes-or-no-p) #'ignore))
        (neoment-crypto-test-start-fails neoment-crypto-test-kept))
      ;; The keys are replaced after a yes.
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t)))
        (neoment-crypto-test-start))
      (neoment-crypto-stop)
      (neoment-crypto-test-start))))

(ert-deftest neoment-crypto-real-helper-keys ()
  (neoment-crypto-test nil
    (setq neoment-crypto-program (neoment-crypto-test-real-program))
    (let ((device neoment-default-device-id)
          (known nil) (uploads nil) (queries 0))
      (cl-flet ((settled ()
                  (neoment-crypto-test-wait
                   (and neoment-crypto--state
                        (neoment-crypto--state-caught-up neoment-crypto--state)
                        (null (neoment-crypto--state-round neoment-crypto--state))
                        (null (neoment-client-crypto-batches neoment--client))))))
        (neoment-test-with-http
            (lambda (args)
              (pcase (car (last (split-string (plist-get args :url) "/")))
                ("whoami" `(:ok ((user_id . "@me:s") (device_id . ,device))))
                ("upload"
                 (let ((body (neoment-json-decode (plist-get args :body))))
                   (push body uploads)
                   (when-let* ((keys (alist-get 'device_keys body)))
                     (setq known keys))
                   '(:ok "{\"one_time_key_counts\":{\"signed_curve25519\":50}}")))
                ("query"
                 ;; An entry for each user, as a server answers.
                 (let* ((body (neoment-json-decode
                               (or (plist-get args :body)
                                   (neoment-json-encode (plist-get args :json)))))
                        (answer
                         `((device_keys
                            . ,(cl-loop for (user) in (alist-get 'device_keys body)
                                        collect (cons user
                                                      (and known (eq user '@me:s)
                                                           `((,(intern device) . ,known)))))))))
                   (if (eq (plist-get args :as) 'string)
                       (progn (cl-incf queries)
                              (list :ok (neoment-json-encode answer)))
                     (list :ok answer))))
                (_ '(:error (:status 404)))))
          (neoment-crypto-test-start)
          (settled)
          (should (= (length uploads) 1))
          (should (= queries 1))
          (should (equal (alist-get 'device_id known) device))
          (should (alist-get 'one_time_keys (car uploads)))
          ;; The server can store fallback keys, and an event is malformed.
          (neoment-crypto-test-sync
           "s1" '(to_device . ((events . (((type . "m.room.encrypted") (content . 1))))))
           '(device_lists . ((changed . ("@me:s"))))
           '(device_one_time_keys_count . ((signed_curve25519 . 50)))
           '(device_unused_fallback_key_types))
          (settled)
          (should (= (length uploads) 2))
          (should (= queries 2))
          (should (alist-get 'fallback_keys (car uploads)))
          (should-not (alist-get 'device_keys (car uploads)))
          ;; Members of an encrypted room are looked up.
          (neoment-crypto-test-room "!a:s" 'encrypted "@me:s" "@bob:s" "invalid")
          (neoment-crypto-track-rooms '("!a:s"))
          (neoment-crypto-test-wait (= queries 3))
          (settled)
          ;; The second start does not upload the device keys again.
          (neoment-crypto-stop)
          (neoment-crypto-test-start)
          (settled)
          (should (= (length uploads) 2))
          (should-not neoment-test--messages)
          ;; The session was removed and its id used again.
          (neoment-crypto-stop)
          (let ((uploaded known))
            (setq known nil)
            (neoment-crypto-start)
            (neoment-crypto-test-wait (null neoment-crypto--state))
            (should (string-search "no encryption keys" (car neoment-test--messages)))
            (setq known uploaded
                  neoment-test--messages nil))
          ;; The key store was lost.
          (neoment-crypto-delete-store "@me:s" device)
          (neoment-crypto-start)
          (neoment-crypto-test-wait (null neoment-crypto--state))
          (should (= (length uploads) 2))
          (should (= (length neoment-test--messages) 1))
          (should (string-search "other encryption keys" (car neoment-test--messages))))))))

;;;; Decryption

(defun neoment-crypto-test-event (id &optional ciphertext)
  "Return the encrypted event ID of session S with CIPHERTEXT.
The fake helper does what CIPHERTEXT says."
  (neoment-test-event "m.room.encrypted" :id id
                      :content `((algorithm . "m.megolm.v1.aes-sha2") (session_id . "S")
                                 (ciphertext . ,(or ciphertext "ok")))))

(defun neoment-crypto-test-given ()
  "Return the ids of the events the fake helper got."
  (mapcar (lambda (args) (alist-get 'event_id (alist-get 'event args)))
          (neoment-crypto-test-requests "decrypt")))

(defmacro neoment-crypto-test-decrypt-slowly (&rest body)
  "Run BODY with the open encrypted room `room' (!r:s).
\(text ID) is the text of a message.  The lists of `neoment-decrypt' are
its own."
  (declare (indent 0))
  `(neoment-crypto-test nil
     (let ((room (neoment-crypto-test-room "!r:s" 'encrypted))
           (neoment-decrypt--queue nil)
           (neoment-decrypt--sent nil)
           (neoment-decrypt--status 'off)
           (neoment-decrypt--crashes (make-hash-table :test 'equal))
           (neoment-decrypt--files nil)
           (neoment-decrypt--sent-file nil)
           (neoment-crypto--known-status 'off))
       (neoment-crypto-test-add-entry "hunter2")
       (neoment-room-set-tracked room t)
       (cl-flet ((text (id) (neoment-message-content (neoment-room-get-message room id))))
         ,@body))))

(defmacro neoment-crypto-test-decrypt (&rest body)
  "Run BODY as in `neoment-crypto-test-decrypt-slowly', with a fast helper."
  (declare (indent 0))
  `(neoment-crypto-test-decrypt-slowly
     (neoment-crypto-test-fast ,@body)))

(ert-deftest neoment-crypto-real-helper-encrypts ()
  ;; @me:s sends to @bob:s, whose session runs before and after.  The real
  ;; helper needs more than the time of `neoment-crypto-test-fast' to open
  ;; its store.
  (neoment-crypto-test-decrypt-slowly
    (setq neoment-crypto-program (neoment-crypto-test-real-program))
    (write-region "machine neoment-crypto login @bob:s password hunter3\n" nil
                  (neoment-crypto-test-netrc) t 'silent)
    (let* ((me neoment--client)
           (bob (neoment-client--create :homeserver "https://hs.example" :user-id "@bob:s"
                                        :device-id "BOBDEVICE" :access-token "TOKEN"
                                        :synced-at (float-time)))
           (device-keys nil)            ; (USER . KEYS)
           (one-time-keys nil)          ; (USER . KEYS)
           (neoment-crypto-status-functions '(neoment-encrypt--status-changed
                                              neoment-decrypt--status-changed))
           (poll (neoment-test-event
                  "m.poll.start" :id "$p" :sender "@me:s"
                  :content '((m.poll . ((question . ((m.text . (((body . "Lunch?"))))))
                                        (kind . "m.disclosed")
                                        (answers . (((m.id . "SECRET")
                                                     (m.text . (((body . "Pizza"))))))))))))
           (relations '(nil
                        ((m.in_reply_to . ((event_id . "$1"))))
                        ((rel_type . "m.annotation") (event_id . "$a") (key . "👍"))
                        ((rel_type . "m.replace") (event_id . "$b"))
                        nil
                        ((rel_type . "m.reference") (event_id . "$p"))
                        ((rel_type . "m.reference") (event_id . "$p")))))
      (cl-labels ((body (args)
                    (neoment-json-decode
                     (or (plist-get args :body)
                         (neoment-json-encode (plist-get args :json)))))
                  (switch (client)
                    (neoment-crypto-stop)
                    (setq neoment--client client)
                    (neoment-crypto-test-start)
                    (neoment-crypto-test-wait
                     (and (neoment-crypto--state-caught-up neoment-crypto--state)
                          (null (neoment-crypto--state-round neoment-crypto--state)))))
                  (answer (args json)
                    (list :ok (if (eq (plist-get args :as) 'string)
                                  (neoment-json-encode json)
                                (neoment-json-decode (neoment-json-encode json)))))
                  (serve (args)
                    (pcase (nth 6 (split-string (plist-get args :url) "/"))
                      ("account"
                       `(:ok ((user_id . ,(neoment-user-id))
                              (device_id . ,(neoment-client-device-id neoment--client)))))
                      ("sendToDevice" '(:ok "{}"))
                      ("rooms" 'pending)
                      ("keys"
                       (pcase (car (last (split-string (plist-get args :url) "/")))
                         ("upload"
                          (let ((keys (body args)))
                            (when (alist-get 'device_keys keys)
                              (push (cons (neoment-user-id) (alist-get 'device_keys keys))
                                    device-keys))
                            (when (alist-get 'one_time_keys keys)
                              (push (cons (neoment-user-id) (alist-get 'one_time_keys keys))
                                    one-time-keys))
                            (answer args
                                    '((one_time_key_counts . ((signed_curve25519 . 50)))))))
                         ("query"
                          (answer
                           args
                           `((device_keys
                              . ,(cl-loop
                                  for (user) in (alist-get 'device_keys (body args))
                                  for keys = (cdr (assoc (symbol-name user) device-keys))
                                  collect (cons user
                                                (and keys
                                                     `((,(intern (alist-get 'device_id keys))
                                                        . ,keys)))))))))
                         ("claim"
                          (answer
                           args
                           `((one_time_keys
                              . ,(cl-loop
                                  for (user . devices) in (alist-get 'one_time_keys (body args))
                                  for keys = (cdr (assoc (symbol-name user) one-time-keys))
                                  collect `(,user (,(caar devices) . (,(car keys)))))))))))
                      (_ '(:error (:status 404))))))
        (neoment-test-with-http #'serve
          (switch bob)
          (should (assoc "@bob:s" one-time-keys))
          (switch me)
          (neoment-crypto-test-room "!r:s" 'encrypted "@me:s" "@bob:s")
          (setf (neoment-room-members-complete room) t
                (neoment-room-encryption-settings room) '((algorithm . "m.megolm.v1.aes-sha2"))
                (neoment-room-history-visibility room) "shared")
          (neoment-compose-send "!r:s" "héllo SECRET")
          (neoment-compose-send "!r:s" "answer SECRET" :reply-to "$1" :reply-sender "@bob:s")
          (neoment-events-handle-multiple
           room (list (neoment-test-event "m.room.message" :id "$a" :sender "@me:s"
                                          :content '((msgtype . "m.text") (body . "x")))
                      poll))
          (with-temp-buffer
            (setq-local neoment--room-id "!r:s")
            (neoment-room-react (neoment-room-get-message room "$a") "👍")
            (neoment-compose-send "!r:s" "edited SECRET" :replace "$b")
            (neoment-compose-send-sticker "!r:s" '(:url "mxc://s/SECRET" :body "sticker SECRET"))
            (neoment-room--send-poll-response "!r:s" (neoment-room-get-message room "$p")
                                              '("SECRET"))
            (cl-letf (((symbol-function 'neoment-room--ensure-room-buffer) #'ignore)
                      ((symbol-function 'neoment-room-message-at-point)
                       (lambda (&rest _) (neoment-room-get-message room "$p")))
                      ((symbol-function 'y-or-n-p) (lambda (_) t)))
              (neoment-room-poll-end)))
          (neoment-crypto-test-wait (= (length (neoment-test-requests-to "/send/")) 7))
          (let ((keys (neoment-test-requests-to "/sendToDevice/"))
                (sent (mapcar #'body (neoment-test-requests-to "/send/"))))
            (should (= (length keys) 1))
            (dolist (request neoment-test--requests)
              (should-not (string-search "SECRET" (format "%s" (body request)))))
            ;; Nothing but the relation is in the clear.
            (should (= (length sent) (length relations)))
            (cl-loop for content in sent for relates in relations
                     do (should (seq-set-equal-p (alist-get 'm.relates_to content)
                                                 relates)))
            (dolist (content sent)
              (should-not (seq-difference (mapcar #'car content)
                                          '(algorithm ciphertext device_id m.relates_to
                                            sender_key session_id))))
            (neoment-echo-drop-all)
            (switch bob)
            (setq room (neoment-crypto-test-room "!r:s" 'encrypted "@me:s" "@bob:s"))
            (neoment-room-set-tracked room t)
            (neoment-crypto-test-sync
             "s1"
             `(to_device
               . ((events
                   . (((type . "m.room.encrypted") (sender . "@me:s")
                       (content . ,(neoment-json-get (body (car keys)) 'messages
                                                     '@bob:s 'BOBDEVICE)))))))
             `(rooms
               . ((join
                   . ((!r:s
                       . ((timeline
                           . ((events
                               . (,poll
                                  ,@(cl-loop
                                     for content in sent
                                     for id in '("$a" "$b" "$r" "$e" "$s" "$v" "$x")
                                     collect (neoment-test-event
                                              "m.room.encrypted" :id id :sender "@me:s"
                                              :content content)))))))))))))
            (neoment-crypto-test-wait (equal (text "$a") "héllo SECRET"))
            (neoment-crypto-test-wait (equal (text "$b") "edited SECRET"))
            (cl-flet ((get (id) (neoment-room-get-message room id)))
              (should (equal (plist-get (neoment-message-original (get "$b")) :content)
                             "answer SECRET"))
              (neoment-crypto-test-wait
               (equal (neoment-message-reactions (get "$a")) '(("👍" ("$r" . "@me:s")))))
              (neoment-crypto-test-wait (neoment-message-is-sticker (get "$s")))
              (should (equal (text "$s") "sticker SECRET"))
              (neoment-crypto-test-wait (plist-get (neoment-message-poll (get "$p")) :ends))
              (let ((tally (neoment-room--poll-tally room (get "$p"))))
                (should (plist-get tally :closed))
                (should (equal (plist-get tally :winners) '("SECRET")))))))))))

(ert-deftest neoment-crypto-status-changes ()
  (neoment-crypto-test nil
    (let* ((neoment-crypto--known-status 'off)
           (seen nil)
           (neoment-crypto-status-functions
            (list (lambda () (push (neoment-crypto-status) seen)))))
      (cl-flet ((seen () (prog1 (nreverse seen) (setq seen nil))))
        (let ((neoment-crypto-program "neoment-crypto-not-installed"))
          (neoment-crypto-start)
          (should (equal (seen) '(off))))
        ;; The question about the other keys is open, and answered with no.
        (make-directory (neoment-crypto-test-store) t)
        (write-region "hunter2" nil (expand-file-name "matrix-sdk-crypto.sqlite3"
                                                      (neoment-crypto-test-store))
                      nil 'silent)
        (neoment-crypto-test-add-entry "wrong")
        (let ((asked nil))
          (cl-letf (((symbol-function 'yes-or-no-p)
                     (lambda (_) (setq asked (list (neoment-crypto-status) (seen))) nil)))
            (neoment-crypto-start)
            (neoment-crypto-test-wait (null neoment-crypto--state)))
          (should (equal asked '(starting (starting))))
          (should (equal (seen) '(off))))
        ;; The second `ready' says that every sync response was stored.
        (neoment-crypto-test-add-entry "hunter2")
        (neoment-crypto-test-start)
        (should (member (seen) '((starting ready) (starting ready ready))))
        (neoment-crypto-test-fast
          (let ((first neoment-crypto--state))
            (neoment-crypto-request "die" nil #'ignore)
            (neoment-crypto-test-wait (and (not (eq first neoment-crypto--state))
                                           (neoment-crypto-test-ready-p)))
            (let ((all (seen)))
              (should (equal (seq-uniq all) '(starting ready)))
              (should (= (cl-count 'starting all) 1)))))
        (neoment-crypto-stop)
        (should (equal (seen) '(off)))
        ;; Given up.
        (let ((process-environment (cons "FAKE_MODE=crash" process-environment)))
          (neoment-crypto-test-fast
            (neoment-crypto-start)
            (neoment-crypto-test-wait (null neoment-crypto--state))))
        (should (equal (seen) '(starting off)))))))

(ert-deftest neoment-crypto-names-stored-keys ()
  (neoment-crypto-test nil
    (let* ((keys nil)
           (neoment-crypto-room-keys-functions (list (lambda (k) (push k keys)))))
      (neoment-crypto-test-add-entry "hunter2")
      (neoment-crypto-test-start)
      (neoment-crypto-test-sync "s1")
      (neoment-crypto-test-sync "keys")
      (neoment-crypto-test-wait (null (neoment-crypto-test-waiting)))
      (should (equal keys '((("!r:s" . "S"))))))))

(ert-deftest neoment-crypto-decrypts-many-events ()
  (neoment-crypto-test-decrypt
    (neoment-crypto-test-start)
    (let ((ids (mapcar (lambda (i) (format "$%d" i)) (number-sequence 1 50))))
      (dolist (id ids)
        (neoment-events-handle room (neoment-crypto-test-event id (make-string 4096 ?x))))
      (neoment-crypto-test-wait (equal (text "$50") "hi"))
      (should (seq-every-p (lambda (id) (equal (text id) "hi")) ids))
      (should (equal (neoment-crypto-test-given) ids))
      (should-not neoment-test--messages))))

(ert-deftest neoment-crypto-decrypt-errors ()
  (neoment-crypto-test-decrypt
    (neoment-events-handle room (neoment-crypto-test-event "$key" "error:missing_key"))
    (neoment-events-handle room (neoment-crypto-test-event "$junk" "garbage"))
    (should (equal (text "$key") "Unable to decrypt: encryption is off"))
    (neoment-crypto-start)
    (should (equal (text "$key") "Unable to decrypt yet: encryption is starting"))
    (neoment-crypto-test-wait (equal (text "$junk") "Unable to decrypt message"))
    (should (equal (text "$key") "Unable to decrypt message (waiting for keys)"))
    ;; Its key comes.
    (neoment-crypto-test-sync "keys")
    (neoment-crypto-test-wait (equal (neoment-crypto-test-given) '("$key" "$junk" "$key")))
    (should-not neoment-test--messages)))

(ert-deftest neoment-crypto-decrypts-after-sync-data ()
  (neoment-crypto-test-decrypt
    (neoment-crypto-test-start)
    (neoment-crypto-test-wait (neoment-crypto--state-caught-up neoment-crypto--state))
    (neoment-crypto-test-sync
     "keys" `(rooms . ((join . ((!r:s . ((timeline
                                          . ((events . (,(neoment-crypto-test-event "$e"))))))))))))
    (should (equal (text "$e") "Decrypting…"))
    (neoment-crypto-test-wait (equal (text "$e") "hi"))
    (should (equal (seq-filter (lambda (c) (member c '("receive_sync_changes" "decrypt")))
                               (neoment-crypto-test-commands))
                   '("receive_sync_changes" "decrypt")))))

(ert-deftest neoment-crypto-event-that-crashes-the-helper ()
  (dolist (how '("die" "hang" "error:store_error"))
    (neoment-crypto-test-decrypt
      (neoment-crypto-test-start)
      (neoment-events-handle room (neoment-crypto-test-event "$bad" how))
      (dotimes (i 10)
        (neoment-events-handle room (neoment-crypto-test-event (format "$%d" i))))
      (neoment-crypto-test-wait (equal (text "$bad") "Unable to decrypt message"))
      (neoment-crypto-test-wait (equal (text "$9") "hi"))
      (should (equal (text "$0") "hi"))
      (should (= (cl-count "$bad" (neoment-crypto-test-given) :test #'equal) 2))
      (should (neoment-crypto-test-ready-p)))))

(ert-deftest neoment-crypto-crash-of-another-command ()
  ;; It ends each helper, while events wait for their answer.
  (dolist (mode '("outgoing-error" "outgoing-die"))
    (neoment-crypto-test-decrypt
      (push (concat "FAKE_MODE=" mode) process-environment)
      (dotimes (i 25)
        (neoment-events-handle room (neoment-crypto-test-event (format "$%d" i)
                                                               "error:missing_key")))
      (neoment-crypto-start)
      (neoment-crypto-test-wait (null neoment-crypto--state))
      (should (> (length (neoment-crypto-test-given)) 25))
      (should (zerop (hash-table-count neoment-decrypt--crashes))))))

(ert-deftest neoment-crypto-prompt-outside-the-filter ()
  (dolist (quit '(nil t))
    (neoment-crypto-test-decrypt
      (neoment-crypto-test-start)
      (neoment-crypto-test-wait (neoment-crypto--state-caught-up neoment-crypto--state))
      (let ((first neoment-crypto--state)
            (calls 0)
            (in-filter nil))
        (neoment-decrypt-events
         "!r:s" (list (neoment-crypto-test-event "$root"))
         (lambda (_)
           (cl-incf calls)
           (setq in-filter (seq-some (lambda (frame) (eq (cadr frame) 'neoment-crypto--filter))
                                     (backtrace-frames)))
           (if quit
               (signal 'quit nil)
             ;; The question stays open for longer than the timeout.
             (let ((end (+ (float-time) 0.6)))
               (while (< (float-time) end) (accept-process-output nil 0.01))))))
        (dotimes (i 8)
          (neoment-events-handle room (neoment-crypto-test-event (format "$%d" i))))
        (neoment-crypto-test-wait (and (= calls 1) (equal (text "$7") "hi")))
        (should-not in-filter)
        (should (eq neoment-crypto--state first))
        (should (zerop (hash-table-count neoment-decrypt--crashes)))
        (should-not neoment-test--messages)))))

(ert-deftest neoment-crypto-decrypts-after-quit ()
  (neoment-crypto-test-decrypt
    (neoment-crypto-test-start)
    (neoment-events-handle room (neoment-crypto-test-event "$e"))
    (neoment-crypto-stop)
    (should (equal (text "$e") "Unable to decrypt: encryption is off"))
    (neoment-crypto-start)
    (neoment-crypto-test-wait (equal (text "$e") "hi"))))

(ert-deftest neoment-crypto-real-helper-decrypt ()
  (neoment-crypto-test nil
    (setq neoment-crypto-program (neoment-crypto-test-real-program))
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-crypto-test-start)
      (let ((results nil)
            ;; A message with the valid length and version, of an unknown session.
            (event (neoment-crypto-test-event
                    "$e" (string-trim-right
                          (base64-encode-string
                           (concat "\3\10\0\22\20" (make-string 16 1) (make-string 72 1)) t)
                          "=+"))))
        (setf (alist-get 'session_id (alist-get 'content event))
              (string-trim-right (base64-encode-string (make-string 32 1) t) "=+"))
        (dolist (event (list event '((type . "m.room.encrypted"))))
          (neoment-crypto-decrypt "!r:s" event (lambda (r) (push r results))))
        (neoment-crypto-test-wait (= (length results) 2))
        (should (equal (mapcar (lambda (r) (plist-get (plist-get r :error) :code)) results)
                       '("undecryptable" "missing_key")))))))

;;;; Files

(defmacro neoment-crypto-test-files (&rest body)
  "Run BODY as in `neoment-crypto-test-decrypt', with downloads.
\(file TEXT) decrypts a file whose ciphertext is TEXT, and adds (TEXT .
ERR) to `ended'.  \(download ID TEXT) downloads mxc://s/ID, the encrypted
file TEXT, and adds (ID . RESULT) to `ended'."
  (declare (indent 0))
  `(neoment-crypto-test-decrypt
     (let ((ended nil)
           (texts nil)
           (neoment-media--downloads (make-hash-table :test 'equal))
           (neoment-media--undecryptable (make-hash-table :test 'equal))
           (neoment-media--waiting-rooms nil))
       (neoment-test-with-http
           (lambda (args)
             (if (not (eq (plist-get args :as) 'file))
                 'pending
               (write-region (cdr (assoc (file-name-nondirectory (plist-get args :url)) texts))
                             nil (plist-get args :output-file) nil 'silent)
               '(:ok t)))
         (cl-flet ((file (text)
                     (let ((name (make-temp-file (expand-file-name "f" user-emacs-directory)
                                                 nil nil text)))
                       (neoment-decrypt-file
                        neoment-test-encryption name (concat name ".plain")
                        (lambda (err) (setq ended (append ended (list (cons text err))))))))
                   (download (id text)
                     (push (cons id text) texts)
                     (neoment-media-download
                      (concat "mxc://s/" id) "a.txt"
                      (lambda (result) (setq ended (append ended (list (cons id result)))))
                      neoment-test-encryption)))
           (ignore #'file #'download)
           ,@body)))))

(defun neoment-crypto-test-codes (ended)
  "Return ENDED with the codes of its errors."
  (mapcar (lambda (pair) (cons (car pair) (plist-get (cdr pair) :code))) ended))

(defun neoment-crypto-test-media (&optional regexp)
  "Return the names of the media files that match REGEXP."
  (directory-files (neoment-storage-media-dir) nil
                   (or regexp directory-files-no-dot-files-regexp)))

(ert-deftest neoment-crypto-files-one-at-a-time ()
  (neoment-crypto-test-files
    (neoment-crypto-test-start)
    (file "one")
    (file "two")
    (neoment-events-handle room (neoment-crypto-test-event "$e"))
    (neoment-crypto-test-wait (= (length ended) 2))
    (should (equal ended '(("one") ("two"))))
    (should (equal (text "$e") "hi"))
    (should (equal (seq-filter (lambda (c) (string-prefix-p "decrypt" c))
                               (neoment-crypto-test-commands))
                   '("decrypt_attachment" "decrypt" "decrypt_attachment")))
    (let ((args (car (neoment-crypto-test-requests "decrypt_attachment"))))
      (should (equal (assq-delete-all 'url (neoment-test-file "mxc://s/x"))
                     (neoment-json-decode (neoment-json-encode (alist-get 'file args)))))
      (should (equal (with-temp-buffer
                       (insert-file-contents (alist-get 'target args))
                       (buffer-string))
                     "ONE")))))

(ert-deftest neoment-crypto-file-errors ()
  (neoment-crypto-test-files
    (neoment-crypto-test-start)
    (let ((state neoment-crypto--state)
          (codes '("wrong_hash" "file_error" "bad_request")))
      (dolist (code codes) (file (concat "error:" code)))
      (file "fine")
      (neoment-crypto-test-wait (= (length ended) 4))
      (should (equal (mapcar #'cdr (neoment-crypto-test-codes ended)) `(,@codes nil)))
      (should (eq state neoment-crypto--state))
      (should-not neoment-test--messages))))

(ert-deftest neoment-crypto-file-that-ends-the-helper ()
  (pcase-dolist (`(,how . ,text) '(("die" . "The encryption helper crashed")
                                   ("hang" . "The encryption helper did not answer")))
    (neoment-crypto-test-files
      (neoment-crypto-test-start)
      (file how)
      (file "two")
      (file "three")
      (neoment-events-handle room (neoment-crypto-test-event "$e"))
      (neoment-crypto-test-wait (= (length ended) 3))
      (should (equal (neoment-crypto-test-codes ended)
                     `((,how . "crashed") ("two" . "lost") ("three" . "lost"))))
      (should (equal (plist-get (cdr (car ended)) :error) text))
      (should (equal (plist-get (cdr (nth 1 ended)) :error)
                     "Unable to decrypt yet: encryption is starting"))
      ;; Not the fault of the event.
      (should (zerop (hash-table-count neoment-decrypt--crashes)))
      (neoment-crypto-test-wait (equal (text "$e") "hi"))
      (neoment-crypto-test-wait (neoment-crypto-test-ready-p))
      (file "again")
      (neoment-crypto-test-wait (= (length ended) 4))
      (should (equal (nth 3 ended) '("again"))))))

(ert-deftest neoment-crypto-files-without-helper ()
  (neoment-crypto-test-files
    (neoment-crypto-test-start)
    (file "hang")
    (file "two")
    (neoment-crypto-stop)
    (file "three")
    (should-not ended)
    (neoment-crypto-test-wait (= (length ended) 3))
    (should (equal (neoment-crypto-test-codes ended)
                   '(("hang" . "lost") ("two" . "lost") ("three" . "lost"))))
    (dolist (pair ended)
      (should (equal (plist-get (cdr pair) :error) "Unable to decrypt: encryption is off")))
    ;; Given up.
    (setq ended nil)
    (neoment-crypto-test-start)
    (push "FAKE_MODE=crash" process-environment)
    (file "die")
    (file "two")
    (neoment-crypto-test-wait (null neoment-crypto--state))
    (neoment-crypto-test-wait (= (length ended) 2))
    (accept-process-output nil 0.05)
    (should (equal (neoment-crypto-test-codes ended) '(("die" . "crashed") ("two" . "lost"))))))

(defmacro neoment-crypto-test-both-files (&rest body)
  "Run BODY as in `neoment-crypto-test-files'.
\(encrypt TEXT) encrypts a file that holds TEXT, and adds (TEXT . RESULT)
to `ended'."
  (declare (indent 0))
  `(neoment-crypto-test-files
     (cl-flet ((encrypt (text)
                 (let ((name (make-temp-file (expand-file-name "f" user-emacs-directory)
                                             nil nil text)))
                   (neoment-encrypt-file
                    name (concat name ".enc")
                    (lambda (result) (setq ended (append ended (list (cons text result)))))))))
       ,@body)))

(ert-deftest neoment-crypto-encrypts-files-in-turn ()
  (neoment-crypto-test-both-files
    (neoment-crypto-test-start)
    (file "one")
    (encrypt "two")
    (file "error:wrong_hash")
    (encrypt "error:file_error")
    (encrypt "five")
    (should (= (length neoment-decrypt--files) 5))
    (neoment-events-handle room (neoment-crypto-test-event "$e"))
    (neoment-crypto-test-wait (= (length ended) 5))
    (should (equal (mapcar #'car ended)
                   '("one" "two" "error:wrong_hash" "error:file_error" "five")))
    (should (equal (cdr (nth 1 ended))
                   `(:ok ((file . ,(assq-delete-all 'url (neoment-test-file "mxc://s/x")))))))
    (should (equal (cdr (nth 3 ended)) '(:error (:error "no" :code "file_error"))))
    ;; The message goes between them.
    (should (equal (seq-filter (lambda (c) (string-match-p "crypt" c))
                               (neoment-crypto-test-commands))
                   '("decrypt_attachment" "decrypt" "encrypt_attachment" "decrypt_attachment"
                     "encrypt_attachment" "encrypt_attachment")))
    (let ((args (car (neoment-crypto-test-requests "encrypt_attachment"))))
      (should (equal (mapcar #'car args) '(source target)))
      (should (equal (with-temp-buffer
                       (insert-file-contents (alist-get 'target args))
                       (buffer-string))
                     "gjb")))))

(ert-deftest neoment-crypto-encryption-that-ends-the-helper ()
  (pcase-dolist (`(,how . ,text) '(("die" . "The encryption helper crashed")
                                   ("hang" . "The encryption helper did not answer")))
    (neoment-crypto-test-both-files
      (neoment-crypto-test-start)
      (encrypt how)
      (encrypt "two")
      (file "three")
      (neoment-crypto-test-wait (= (length ended) 3))
      (should (equal (cdr (car ended)) `(:error (:error ,text :code "crashed"))))
      (should (equal (cdr (nth 1 ended))
                     '(:error (:error "the encryption helper stopped" :code "lost"))))
      (should (equal (plist-get (cdr (nth 2 ended)) :error)
                     "Unable to decrypt yet: encryption is starting"))
      (neoment-crypto-test-wait (neoment-crypto-test-ready-p))
      (encrypt "again")
      (neoment-crypto-test-wait (= (length ended) 4))
      (should (plist-get (cdr (nth 3 ended)) :ok)))))

(ert-deftest neoment-crypto-encryption-without-helper ()
  (dolist (again '(nil t))
    (neoment-crypto-test-both-files
      (neoment-crypto-test-start)
      (encrypt "hang")
      (encrypt "two")
      (neoment-crypto-stop)
      (encrypt "three")
      ;; As `neoment-crypto-install' does.
      (when again (neoment-crypto-test-start))
      (neoment-crypto-test-wait (= (length ended) 3))
      (accept-process-output nil 0.05)
      (should (equal ended
                     (mapcar (lambda (text)
                               (cons text '(:error (:error "the encryption helper stopped"
                                                           :code "lost"))))
                             '("hang" "two" "three")))))))

(ert-deftest neoment-crypto-session-ends-during-encryption ()
  (dolist (end (list #'neoment-http-shutdown
                     (lambda () (neoment-client-reset "https://hs.example"))))
    (neoment-crypto-test-both-files
      (neoment-crypto-test-start)
      (encrypt "one")
      (encrypt "two")
      ;; It answered the first, whose callback is left for the command loop.
      (while (= (length neoment-decrypt--files) 2)
        (accept-process-output (neoment-crypto-test-process) 0.01 nil 0))
      (funcall end)
      (accept-process-output nil 0.05)
      (should-not ended)
      (should-not neoment-decrypt--files))))

(ert-deftest neoment-crypto-downloads-decrypted ()
  (neoment-crypto-test-files
    (neoment-crypto-test-start)
    ;; The mode of the file does not depend on the umask.
    (with-file-modes #o755
      (download "a" "hello")
      (neoment-crypto-test-wait ended)
      (let ((file (plist-get (cdr (car ended)) :ok)))
        (should (= (file-modes file) #o600))
        (should (equal (with-temp-buffer (insert-file-contents file) (buffer-string)) "HELLO"))
        (should (equal (neoment-crypto-test-media) (list (file-name-nondirectory file))))))
    (setq ended nil)
    (dolist (text '("error:wrong_hash" "die" "hang"))
      (neoment-crypto-test-wait (neoment-crypto-test-ready-p))
      (download "b" text)
      (neoment-crypto-test-wait ended)
      (should (plist-get (cdr (car ended)) :error))
      (should (= (length (neoment-crypto-test-media)) 1))
      (setq ended nil))
    (neoment-crypto-test-wait (neoment-crypto-test-ready-p))
    (download "b" "hello")
    (neoment-crypto-test-wait ended)
    (should (plist-get (cdr (car ended)) :ok))))

(ert-deftest neoment-crypto-image-that-crashes-the-helper ()
  (neoment-crypto-test-files
    (setq texts '(("a" . "one") ("b" . "die") ("c" . "three")))
    (dolist (id '("a" "b" "c"))
      (neoment-events-handle
       room (neoment-test-event "m.room.message" :id (concat "$" id)
                                :content `((msgtype . "m.image") (body . ,id)
                                           (file . ,(neoment-test-file (concat "mxc://s/" id)))))))
    (neoment-crypto-test-start)
    (let ((buffer (generate-new-buffer "neoment-crypto-test"))
          (neoment-client-room-changed-functions nil))
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                ((symbol-function 'display-images-p) (lambda (&rest _) t))
                ((symbol-function 'window-default-font-height) (lambda (&rest _) 16))
                ((symbol-function 'window-font-width) (lambda (&rest _) 8))
                ((symbol-function 'image-size) (lambda (&rest _) '(16 . 16)))
                ((symbol-function 'create-image) (lambda (file &rest _) (list 'image :file file)))
                ((symbol-function 'neoment-room-mark-read) #'ignore))
        (save-window-excursion
          (unwind-protect
              (progn
                (neoment-room--setup-buffer buffer "!r:s")
                (switch-to-buffer buffer)
                (add-hook 'neoment-client-room-changed-functions
                          (lambda (_) (with-current-buffer buffer (neoment-room-render-buffer))))
                (neoment-room-render-buffer)
                (neoment-crypto-test-wait (and (neoment-room--image-position "$a")
                                               (neoment-room--image-position "$c")))
                (dotimes (_ 5) (neoment-room-render-buffer))
                (neoment-crypto-test-wait (neoment-crypto-test-ready-p))
                (should-not (neoment-room--image-position "$b"))
                ;; Given to it once, so it caused one restart.
                (should (= (seq-count
                            (lambda (args)
                              (equal
                               (alist-get 'source args)
                               (neoment-media--partial-file
                                (neoment-media--path "mxc://s/b" "image"
                                                     neoment-test-encryption)
                                ".part")))
                            (neoment-crypto-test-requests "decrypt_attachment"))
                           1)))
            (kill-buffer buffer)))))))

(ert-deftest neoment-crypto-session-ends-during-decryption ()
  (dolist (end (list #'neoment-http-shutdown
                     (lambda () (neoment-client-reset "https://hs.example"))))
    (neoment-crypto-test-files
      (neoment-crypto-test-start)
      (download "a" "hang")
      (download "b" "hello")
      (neoment-crypto-test-wait (neoment-crypto-test-media "\\.plain\\.part\\'"))
      (funcall end)
      (should-not (neoment-crypto-test-media))
      (accept-process-output nil 0.05)
      (should-not ended)
      (should-not neoment-test--messages)
      ;; Another session.
      (neoment-test-new-client)
      (neoment-crypto-test-start)
      (download "a" "hello")
      (neoment-crypto-test-wait ended)
      (should (plist-get (cdr (car ended)) :ok))
      (should (= (length ended) 1)))))

(ert-deftest neoment-crypto-real-helper-file ()
  (neoment-crypto-test nil
    (setq neoment-crypto-program (neoment-crypto-test-real-program))
    (neoment-crypto-test-start)
    (let ((source (expand-file-name "source" user-emacs-directory))
          (target (expand-file-name "target" user-emacs-directory))
          (ended nil)
          (coding-system-for-write 'binary))
      ;; The example of matrix-sdk-crypto.
      (write-region (unibyte-string 179 154 118 127 186 127 110 33 203 33 33 134 67 100 173 46
                                    235 27 215 172 36 26 75 47 33 160)
                    nil source nil 'silent)
      (cl-flet ((decrypt ()
                  (setq ended nil)
                  (neoment-decrypt-file neoment-test-encryption source target
                                        (lambda (err) (push err ended)))
                  (neoment-crypto-test-wait ended)
                  (car ended)))
        (should-not (decrypt))
        (should (= (file-modes target) #o600))
        (should (equal (with-temp-buffer (insert-file-contents target) (buffer-string))
                       "It's a secret to everybody"))
        (should (equal (plist-get (decrypt) :code) "file_error"))
        (delete-file target)
        (write-region "x" nil source t 'silent)
        (should (equal (decrypt) '(:error "The file is damaged or was changed on the server"
                                          :code "wrong_hash")))
        (should-not (file-exists-p target)))
      ;; Encrypted by the helper.
      (let ((plain (expand-file-name "plain" user-emacs-directory))
            (text (apply #'unibyte-string (cl-loop repeat 100000 collect (random 256))))
            (result nil))
        (cl-flet ((bytes (file)
                    (with-temp-buffer
                      (set-buffer-multibyte nil)
                      (insert-file-contents-literally file)
                      (buffer-string)))
                  (encrypt ()
                    (setq result nil)
                    (neoment-encrypt-file plain source (lambda (r) (setq result r)))
                    (neoment-crypto-test-wait result)))
          (write-region text nil plain nil 'silent)
          (encrypt)
          (should (equal (plist-get (plist-get result :error) :code) "file_error"))
          (delete-file source)
          (encrypt)
          (should (= (file-modes source) #o600))
          (should (= (length (bytes source)) (length text)))
          (should-not (equal (bytes source) text))
          (should (equal (bytes plain) text))
          (pcase-let ((`(,url . ,encryption)
                       (neoment-events--media-source
                        `((file . ((url . "mxc://s/a") ,@(neoment-json-get (plist-get result :ok) 'file))))
                        'url 'file)))
            (should (equal url "mxc://s/a"))
            (setq ended nil)
            (neoment-decrypt-file encryption source target (lambda (err) (push err ended)))
            (neoment-crypto-test-wait ended)
            (should (equal ended '(nil)))
            (should (equal (bytes target) text))))))))

(provide 'neoment-crypto-test)
;;; neoment-crypto-test.el ends here

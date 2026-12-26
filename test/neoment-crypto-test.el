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
           (unwind-protect (progn ,@body)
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
  "Return the names of the commands the fake helper got."
  (mapcar (lambda (request) (alist-get 'command request)) (neoment-crypto-test-log)))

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
                   '("[Neoment] The encryption helper speaks protocol 2, but Neoment needs 1")))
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
    (should (equal (neoment-json-get (car (last (neoment-crypto-test-log))) 'args 'device_id)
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

;;;; The real helper

(defun neoment-crypto-test-file-modes (directory)
  "Return the names and modes of the files in DIRECTORY."
  (mapcar (lambda (file) (cons (file-name-nondirectory file) (file-modes file)))
          (directory-files directory t directory-files-no-dot-files-regexp)))

(ert-deftest neoment-crypto-real-helper ()
  (let ((program (expand-file-name "../crypto/target/debug/neoment-crypto"
                                   neoment-crypto-test-directory)))
    (if (getenv "NEOMENT_TEST_CRYPTO_HELPER")
        (should (file-executable-p program))
      (skip-unless (file-executable-p program)))
    (neoment-crypto-test nil
      (setq neoment-crypto-program program)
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

(provide 'neoment-crypto-test)
;;; neoment-crypto-test.el ends here

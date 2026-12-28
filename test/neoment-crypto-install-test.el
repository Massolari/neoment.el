;;; neoment-crypto-install-test.el --- Tests for installing the helper  -*- lexical-binding: t; -*-

;;; Commentary:

;; Issue #361: `neoment-crypto-install' with stubbed requests.  The
;; program it "downloads" is fake-crypto-helper.sh, so an installed one can
;; also be started.

;;; Code:

(require 'test-helper)
(require 'neoment)

(defconst neoment-crypto-install-test-directory
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory of the tests.")

(defconst neoment-crypto-install-test-program "neoment-crypto-x86_64-unknown-linux-musl"
  "Name of the program for the platform of the tests.")

(defconst neoment-crypto-install-test-url
  (concat "https://github.com/Massolari/neoment.el/releases/download/crypto-v0.6.0/"
          neoment-crypto-install-test-program)
  "URL of the program.")

(defvar neoment-crypto-install-test--answers nil
  "Results of the requests that differ, an alist of `list', `sums' or `program'.")

(defvar neoment-crypto-install-test--answer nil
  "Function called for the question; it returns the answer.")

(defvar neoment-crypto-install-test--asked nil
  "The questions, newest first.")

(defun neoment-crypto-install-test-helper-bytes ()
  "Return the bytes of the fake helper."
  (neoment-http--file-bytes
   (expand-file-name "fake-crypto-helper.sh" neoment-crypto-install-test-directory)))

(defun neoment-crypto-install-test-releases (&rest tags)
  "Return the answer of GitHub with a release for each of TAGS."
  (list :ok (mapcar (lambda (tag) `((tag_name . ,tag) (prerelease . :false))) tags)))

(defun neoment-crypto-install-test-step (request)
  "Return which of the three requests REQUEST is."
  (let ((url (plist-get request :url)))
    (cond ((string-prefix-p "https://api.github.com/" url) 'list)
          ((string-suffix-p "/SHA256SUMS" url) 'sums)
          (t 'program))))

(defun neoment-crypto-install-test-http (request)
  "Answer REQUEST like GitHub, or as `neoment-crypto-install-test--answers' says."
  (let* ((step (neoment-crypto-install-test-step request))
         (answer (assq step neoment-crypto-install-test--answers))
         (bytes (neoment-crypto-install-test-helper-bytes)))
    ;; The files are there even when the request then fails or hangs.
    (when (eq step 'program)
      (let ((coding-system-for-write 'binary))
        (write-region bytes nil (plist-get request :output-file) nil 'silent nil 'excl)))
    (if answer
        (cdr answer)
      (pcase step
        ('list (neoment-crypto-install-test-releases "crypto-v0.6.0"))
        ('sums (list :ok (format "%s  neoment-crypto-aarch64-apple-darwin\n%s  %s\n"
                                 (make-string 64 ?0) (secure-hash 'sha256 bytes)
                                 neoment-crypto-install-test-program)))
        ('program (list :ok (plist-get request :output-file)))))))

(defmacro neoment-crypto-install-test (&rest body)
  "Run BODY logged in as @me:s on x86_64 Linux, without a helper.
Sync does not run, and the question is answered with yes."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let* ((neoment--client nil)
              (neoment-crypto--state nil)
              (neoment-crypto--idle-delay 0)
              (neoment-crypto--locked-store nil)
              (neoment-crypto-install--current nil)
              (neoment-crypto-install-test--answers nil)
              (neoment-crypto-install-test--answer (lambda () t))
              (neoment-crypto-install-test--asked nil)
              (neoment-sync--running nil)
              (neoment-crypto-program "neoment-crypto")
              (exec-path (list user-emacs-directory))
              (system-type 'gnu/linux)
              (system-configuration "x86_64-pc-linux-gnu")
              (netrc (expand-file-name "netrc" user-emacs-directory))
              (auth-sources (list netrc))
              (process-environment
               (append (list "FAKE_MODE"
                             (concat "FAKE_LOG=" (expand-file-name "log" user-emacs-directory)))
                       process-environment)))
         (write-region "machine neoment-crypto login @me:s password hunter2\n"
                       nil netrc nil 'silent)
         (auth-source-forget-all-cached)
         (neoment-test-new-client)
         (cl-letf (((symbol-function 'current-idle-time) (lambda () (seconds-to-time 1)))
                   ((symbol-function 'yes-or-no-p)
                    (lambda (prompt)
                      (push prompt neoment-crypto-install-test--asked)
                      (funcall neoment-crypto-install-test--answer)))
                   ((symbol-function 'neoment-sync--run) #'ignore))
           (unwind-protect
               (neoment-test-with-http
                   (lambda (request)
                     (if (string-search "github.com" (plist-get request :url))
                         (neoment-crypto-install-test-http request)
                       'pending))
                 ,@body)
             (neoment-crypto-stop)
             (auth-source-forget-all-cached)))))))

(defmacro neoment-crypto-install-test-wait (condition)
  "Wait until CONDITION is non-nil, and fail after 20 seconds."
  `(let ((deadline (+ (float-time) 20)))
     (while (not (or ,condition (> (float-time) deadline)))
       (accept-process-output nil 0.01))
     (should ,condition)))

(defun neoment-crypto-install-test-run ()
  "Run the command and wait until it ended."
  (neoment-crypto-install)
  (neoment-crypto-install-test-wait (null neoment-crypto-install--current)))

(defun neoment-crypto-install-test-steps ()
  "Return which requests were sent to GitHub, in their order."
  (mapcar #'neoment-crypto-install-test-step (neoment-test-requests-to "github.com")))

(defun neoment-crypto-install-test-files ()
  "Return the files and directories in neoment/bin/."
  (let ((bin (expand-file-name "neoment/bin" user-emacs-directory)))
    (and (file-exists-p bin)
         (directory-files bin nil directory-files-no-dot-files-regexp))))

(defun neoment-crypto-install-test-write (file &optional content)
  "Write an executable FILE with CONTENT, creating its directory."
  (make-directory (file-name-directory file) t)
  (write-region (or content "#!/bin/sh\n") nil file nil 'silent)
  (set-file-modes file #o700)
  file)

(defun neoment-crypto-install-test-installed-content ()
  "Return the bytes of the installed helper."
  (neoment-http--file-bytes (neoment-crypto-installed-file)))

(defun neoment-crypto-install-test-failed-p (reason)
  "Return non-nil when the last message is the failure for REASON."
  (equal (car (last neoment-test--messages))
         (concat "[Neoment] Could not install the encryption helper: " reason)))

;;;; Lookup

(ert-deftest neoment-crypto-install-lookup ()
  (neoment-crypto-install-test
    (should-not (neoment-crypto-program-file))
    (should-not (neoment-encryption-installed-p))
    (let ((path (neoment-crypto-install-test-write
                 (expand-file-name "neoment-crypto" user-emacs-directory)))
          (own (neoment-crypto-install-test-write
                (expand-file-name "own/helper" user-emacs-directory)))
          (installed (expand-file-name "neoment/bin/neoment-crypto" user-emacs-directory)))
      (should (equal (neoment-crypto-program-file) path))
      ;; Also when the user set the default value.
      (neoment-crypto-install-test-write installed)
      (let ((neoment-crypto-program (copy-sequence "neoment-crypto")))
        (should (equal (neoment-crypto-program-file) installed)))
      (should (neoment-encryption-installed-p))
      (let ((neoment-crypto-program own))
        (should (equal (neoment-crypto-program-file) own)))
      (let ((neoment-crypto-program nil))
        (should-not (neoment-crypto-program-file))
        (should-not (neoment-encryption-installed-p)))
      ;; Not executable, a directory, and deleted.
      (set-file-modes installed #o600)
      (should (equal (neoment-crypto-program-file) path))
      (delete-file installed)
      (make-directory installed)
      (should (equal (neoment-crypto-program-file) path))
      (delete-directory installed)
      (should (equal (neoment-crypto-program-file) path)))))

(ert-deftest neoment-crypto-install-lookup-windows ()
  (neoment-crypto-install-test
    ;; `locate-user-emacs-file' calls it.
    (cl-letf (((symbol-function 'w32-convert-standard-filename) #'identity)
              (system-type 'windows-nt))
      (should (equal (neoment-crypto-installed-file)
                     (expand-file-name "neoment/bin/neoment-crypto.exe" user-emacs-directory)))
      (neoment-crypto-install-test-write (neoment-crypto-installed-file))
      (should (equal (neoment-crypto-program-file) (neoment-crypto-installed-file))))))

(ert-deftest neoment-crypto-install-lookup-start ()
  ;; What runs, with an older one in `exec-path'.
  (neoment-crypto-install-test
    (let ((helper (neoment-crypto-install-test-helper-bytes))
          (path (expand-file-name "neoment-crypto" user-emacs-directory)))
      (neoment-crypto-install-test-write path helper)
      (neoment-crypto-install-test-write (neoment-crypto-installed-file) helper)
      (dolist (file (list (neoment-crypto-installed-file) path))
        (neoment-crypto-start)
        (should (equal (process-command (neoment-crypto--state-process neoment-crypto--state))
                       (list file)))
        (neoment-crypto-stop)
        ;; Next time, the installed one is gone.
        (neoment-storage-delete (neoment-crypto-installed-file)))
      (let ((neoment-crypto-program nil))
        (neoment-crypto-start)
        (should-not neoment-crypto--state)
        (should-not neoment-test--messages)))))

;;;; Hints

(ert-deftest neoment-crypto-install-hint-not-installed ()
  (neoment-crypto-install-test
    (should (equal (neoment-undecryptable-text)
                   (concat "Unable to decrypt: encryption support is not installed "
                           "(M-x neoment-crypto-install)")))
    (dolist (program '("another-helper" nil))
      (let ((neoment-crypto-program program))
        (should (equal (neoment-undecryptable-text)
                       "Unable to decrypt: encryption support is not installed"))))))

(ert-deftest neoment-crypto-install-hint-version ()
  (pcase-dolist (`(,version ,own ,hint)
                 '((5 nil ": run M-x neoment-crypto-install")
                   (5 t "")
                   (7 nil ": update Neoment")
                   (7 t ": update Neoment")
                   ("x" nil "") (nil nil "")))
    (neoment-crypto-install-test
      (let ((neoment-crypto-program (if own "/own/helper" "neoment-crypto")))
        (setq neoment-crypto--state (neoment-crypto--state-create))
        (neoment-crypto--check-version neoment-crypto--state `((protocol . ,version)))
        (should-not neoment-crypto--state)
        (should (equal neoment-test--messages
                       (list (format "[Neoment] The encryption helper speaks protocol %s, but Neoment needs 6%s"
                                     version hint))))))))

;;;; What to install

(ert-deftest neoment-crypto-install-platforms ()
  (pcase-dolist (`(,system-type ,system-configuration ,target)
                 '((gnu/linux "x86_64-pc-linux-gnu" "x86_64-unknown-linux-musl")
                   (gnu/linux "aarch64-unknown-linux-gnu" "aarch64-unknown-linux-musl")
                   (darwin "x86_64-apple-darwin25.6.0" "x86_64-apple-darwin")
                   (darwin "aarch64-apple-darwin25.6.0" "aarch64-apple-darwin")
                   (darwin "arm64-apple-darwin25.6.0" "aarch64-apple-darwin")
                   (windows-nt "x86_64-w64-mingw32" "x86_64-pc-windows-msvc.exe")))
    (should (equal (neoment-crypto-install--program) (concat "neoment-crypto-" target)))))

(ert-deftest neoment-crypto-install-unsupported-platforms ()
  (neoment-crypto-install-test
    (pcase-dolist (`(,type . ,configuration)
                   '((berkeley-unix . "x86_64-unknown-freebsd15.0")
                     (gnu/linux . "i686-pc-linux-gnu")
                     (windows-nt . "i686-w64-mingw32")
                     (windows-nt . "aarch64-w64-mingw32")
                     (android . "aarch64-unknown-linux-android30")))
      (let* ((system-type type)
             (system-configuration configuration)
             (text (error-message-string
                    (should-error (neoment-crypto-install) :type 'user-error))))
        (should (string-search configuration text))
        (should (string-search "README" text))))
    (should-not neoment-test--requests)
    (should-not neoment-crypto-install--current)))

(ert-deftest neoment-crypto-install-targets-of-the-workflow ()
  (let ((built nil))
    (with-temp-buffer
      (insert-file-contents
       (expand-file-name "../.github/workflows/crypto-release.yml"
                         neoment-crypto-install-test-directory))
      (while (re-search-forward "^ *- target: \\(.+\\)$" nil t)
        (push (match-string 1) built)))
    (should (= (length built) 5))
    (should (equal (sort built #'string<)
                   (sort (seq-uniq (mapcar (lambda (target) (nth 2 target))
                                           neoment-crypto-install--targets))
                         #'string<)))))

(ert-deftest neoment-crypto-install-version ()
  (cl-flet ((version (&rest tags)
              (neoment-crypto-install--version
               (plist-get (apply #'neoment-crypto-install-test-releases tags) :ok))))
    (should (equal (version "crypto-v0.7.0" "crypto-v0.6.9" "crypto-v0.6.10" "crypto-v0.6.2" "v2.0.0")
                   "0.6.10"))
    (should-not (version))
    (should-not (version "crypto-v0.7.0" "crypto-v0.60.0" "v0.6.0" "0.6.0" "crypto-v0.6"
                         "crypto-v0.6.0-rc1" "xcrypto-v0.6.0" "crypto-v0.6.0/../x"
                         "crypto-v0.6.0\n" "crypto-v0x6.0")))
  (should (equal (neoment-crypto-install--version
                  '(((tag_name . "crypto-v0.6.1") (prerelease . t))
                    ((tag_name . "crypto-v0.6.0") (prerelease . :false))))
                 "0.6.0"))
  ;; Without the expected fields.
  (dolist (releases '(nil 3 "x" (1 "x" nil) (((name . "x"))) (((tag_name . 4)))
                          ((message . "Not Found") (status . "404"))))
    (should-not (neoment-crypto-install--version releases))))

(ert-deftest neoment-crypto-install-checksum ()
  (let ((sum (make-string 64 ?a)))
    (cl-flet ((checksum (text) (neoment-crypto-install--checksum text "helper")))
      (should (equal (checksum (concat "1  x\n" sum "  helper\n")) sum))
      (should (equal (checksum (concat sum " *helper\r\n")) sum))
      (should (equal (checksum (concat (upcase sum) "  helper")) sum))
      (dolist (text (list "" (concat sum "  helper.exe\n") (concat sum "  my-helper\n")
                          (concat sum "  HELPER\n") (concat sum "a  helper\n")
                          (concat (substring sum 1) "  helper\n")
                          (concat "g" (substring sum 1) "  helper\n")
                          "<html>helper</html>"))
        (should-not (checksum text))))))

;;;; The command

(ert-deftest neoment-crypto-install-installs ()
  (neoment-crypto-install-test
    (with-file-modes #o755
      (neoment-crypto-install-test-run))
    (should (equal (neoment-crypto-install-test-steps) '(list sums program)))
    (should (equal neoment-crypto-install-test--asked
                   (list (format "Download the encryption helper 0.6.0 from %s? "
                                 neoment-crypto-install-test-url))))
    (should (equal (plist-get (nth 2 neoment-test--requests) :url)
                   neoment-crypto-install-test-url))
    (should (equal (mapcar (lambda (request) (plist-get request :timeout))
                           neoment-test--requests)
                   '(30 30 600)))
    (dolist (request neoment-test--requests)
      (should-not (plist-get request :headers))
      (should-not (string-search "TOKEN" (format "%S" request))))
    (should (equal neoment-test--messages
                   '("[Neoment] Looking for the encryption helper on GitHub…"
                     "[Neoment] Encryption helper 0.6.0 installed")))
    (should (equal (neoment-crypto-install-test-files) '("neoment-crypto")))
    (should (equal (neoment-crypto-install-test-installed-content)
                   (neoment-crypto-install-test-helper-bytes)))
    (dolist (file (list (neoment-crypto-installed-file)
                        (file-name-directory (neoment-crypto-installed-file))))
      (should (= (file-modes file) #o700)))
    ;; Sync does not run.
    (should-not neoment-crypto--state)
    (should (neoment-encryption-installed-p))
    (should (equal neoment-crypto-program "neoment-crypto"))
    ;; It starts with sync.
    (neoment-sync-start)
    (neoment-crypto-install-test-wait (eq (neoment-crypto-status) 'ready))))

(ert-deftest neoment-crypto-install-highest-version ()
  (neoment-crypto-install-test
    (setq neoment-crypto-install-test--answers
          `((list . ,(neoment-crypto-install-test-releases
                      "crypto-v0.7.0" "crypto-v0.6.10" "crypto-v0.6.9" "v2.0.0"))))
    (neoment-crypto-install-test-run)
    (should (string-search "/crypto-v0.6.10/" (car neoment-crypto-install-test--asked)))
    (should (neoment-test-requests-to "/crypto-v0.6.10/SHA256SUMS"))))

(ert-deftest neoment-crypto-install-no-release ()
  (neoment-crypto-install-test
    (setq neoment-crypto-install-test--answers
          `((list . ,(neoment-crypto-install-test-releases "crypto-v0.7.0"))))
    (neoment-crypto-install-test-run)
    (should (neoment-crypto-install-test-failed-p
             "there is no release for protocol 6, see \"Encryption helper\" in the README"))
    (should (equal (neoment-crypto-install-test-steps) '(list)))
    (should-not neoment-crypto-install-test--asked)
    (should-not (file-exists-p (neoment-storage-dir)))))

(ert-deftest neoment-crypto-install-declined ()
  (dolist (answer (list #'ignore (lambda () (signal 'quit nil))))
    (neoment-crypto-install-test
      (setq neoment-crypto-install-test--answer answer)
      (neoment-crypto-install-test-run)
      (should (= (length neoment-crypto-install-test--asked) 1))
      (should (equal (neoment-crypto-install-test-steps) '(list)))
      (should (= (length neoment-test--messages) 1))
      (should-not (file-exists-p (neoment-storage-dir))))))

(ert-deftest neoment-crypto-install-question-can-be-quit ()
  ;; It is asked outside the callback, where C-g works.
  (neoment-crypto-install-test
    (let ((inhibited 'unset))
      (setq neoment-crypto-install-test--answer
            (lambda () (setq inhibited inhibit-quit) nil))
      (neoment-crypto-install)
      (should-not neoment-crypto-install-test--asked)
      (neoment-crypto-install-test-wait (null neoment-crypto-install--current))
      (should-not inhibited))))

(ert-deftest neoment-crypto-install-minibuffer-busy ()
  (neoment-crypto-install-test
    (cl-letf (((symbol-function 'active-minibuffer-window) #'selected-window))
      (neoment-crypto-install-test-run))
    (should-not neoment-crypto-install-test--asked)
    (should (equal (neoment-crypto-install-test-steps) '(list)))
    (should (neoment-test-message-p
             "Installation of the encryption helper cancelled: minibuffer is busy"))
    (should-not (file-exists-p (neoment-storage-dir)))))

(ert-deftest neoment-crypto-install-never-by-itself ()
  (neoment-crypto-install-test
    (neoment-sync-start)
    (let ((room (neoment-get-room "!r:s")))
      (neoment-room-set-tracked room t)
      (neoment-events-handle
       room (neoment-test-event "m.room.encrypted" :id "$e"
                                :content '((algorithm . "m.megolm.v1.aes-sha2")
                                           (ciphertext . "x") (session_id . "S"))))
      (should (string-suffix-p "(M-x neoment-crypto-install)"
                               (neoment-message-content (neoment-room-get-message room "$e")))))
    (accept-process-output nil 0.05)
    (should-not (neoment-crypto-install-test-steps))))

(ert-deftest neoment-crypto-install-failures ()
  (let ((http '(:error (:status 403))))
    (pcase-dolist (`(,answer ,reason ,steps)
                   `(((list . ,http) "HTTP 403" (list))
                     ((list . (:error (:status nil :error "Could not resolve host")))
                      "Could not resolve host" (list))
                     ((sums . ,http) "HTTP 403" (list sums))
                     ((sums . (:ok "Not a list"))
                      ,(concat "the release has no checksum for "
                               neoment-crypto-install-test-program)
                      (list sums))
                     ((sums . (:ok ,(format "%s  %s\n" (make-string 64 ?0)
                                            neoment-crypto-install-test-program)))
                      "the checksum of the download is wrong" (list sums program))
                     ((program . ,http) "HTTP 403" (list sums program))))
      (dolist (installed '(nil "old"))
        (neoment-crypto-install-test
          (setq neoment-crypto-install-test--answers (list answer))
          (when installed
            (neoment-crypto-install-test-write (neoment-crypto-installed-file) installed))
          (neoment-crypto-install-test-run)
          (should (neoment-crypto-install-test-failed-p reason))
          (should (= (length neoment-test--messages) 2))
          (should (equal (neoment-crypto-install-test-steps) steps))
          (should (equal (neoment-crypto-install-test-files)
                         (and installed '("neoment-crypto"))))
          (when installed
            (should (equal (neoment-crypto-install-test-installed-content) installed)))
          ;; It can be tried again.
          (setq neoment-crypto-install-test--answers nil)
          (neoment-crypto-install-test-run)
          (should (neoment-test-message-p "Encryption helper 0.6.0 installed")))))))

(ert-deftest neoment-crypto-install-cannot-send ()
  ;; As `plz' without curl.
  (neoment-crypto-install-test
    (cl-letf (((symbol-function 'neoment-http-request) (lambda (&rest _) (error "No curl"))))
      (neoment-crypto-install))
    (should (neoment-crypto-install-test-failed-p "No curl"))
    (should-not neoment-crypto-install--current)))

;; The url.el backend can block in the name lookup.
(ert-deftest neoment-crypto-install-quit-while-sending ()
  (neoment-crypto-install-test
    (should (eq (cl-letf (((symbol-function 'neoment-http-request)
                           (lambda (&rest _) (signal 'quit nil))))
                  (condition-case nil
                      (neoment-crypto-install)
                    (quit 'quit)))
                'quit))
    (should-not neoment-crypto-install--current)
    ;; It can be tried again.
    (neoment-crypto-install-test-run)
    (should (neoment-test-message-p "Encryption helper 0.6.0 installed"))))

(ert-deftest neoment-crypto-install-cannot-write ()
  (neoment-crypto-install-test
    (write-region "" nil (expand-file-name "neoment" user-emacs-directory) nil 'silent)
    (neoment-crypto-install-test-run)
    (should (string-prefix-p "[Neoment] Could not install the encryption helper: "
                             (car (last neoment-test--messages))))
    (should (equal (neoment-crypto-install-test-steps) '(list sums)))))

(ert-deftest neoment-crypto-install-customized ()
  (neoment-crypto-install-test
    (dolist (program '("~/bin/my-helper" nil))
      (let* ((neoment-crypto-program program)
             (text (error-message-string
                    (should-error (neoment-crypto-install) :type 'user-error))))
        (should (string-search (format "neoment-crypto-program is %S" program) text))
        (should (equal neoment-crypto-program program))))
    (should-not neoment-test--requests)
    (should-not neoment-test--messages)))

(ert-deftest neoment-crypto-install-twice ()
  (neoment-crypto-install-test
    (setq neoment-crypto-install-test--answers '((program . pending)))
    (neoment-crypto-install)
    (neoment-crypto-install-test-wait (= (length neoment-test--requests) 3))
    (let ((text (error-message-string
                 (should-error (neoment-crypto-install) :type 'user-error))))
      (should (string-search "already being installed" text)))
    (should (= (length neoment-test--requests) 3))
    ;; The first one goes on.
    (let ((request (car (last neoment-test--requests))))
      (funcall (plist-get request :callback) (list :ok (plist-get request :output-file))))
    (should (neoment-test-message-p "Encryption helper 0.6.0 installed"))))

(ert-deftest neoment-crypto-install-quit-during-request ()
  (dolist (step '(list sums program))
    (neoment-crypto-install-test
      (setq neoment-crypto-install-test--answers (list (cons step 'pending)))
      (neoment-crypto-install)
      (neoment-crypto-install-test-wait (memq step (neoment-crypto-install-test-steps)))
      (let ((request (car (last neoment-test--requests))))
        (neoment-quit)
        (should-not neoment-crypto-install--current)
        (should-not (neoment-crypto-install-test-files))
        (setq neoment-crypto-install-test--answers nil)
        (neoment-crypto-install)
        ;; An answer for the first installation changes nothing.
        (let ((current neoment-crypto-install--current))
          (funcall (plist-get request :callback) '(:error (:status 500)))
          (should (eq current neoment-crypto-install--current)))
        (neoment-crypto-install-test-wait (null neoment-crypto-install--current))
        (should (equal (neoment-crypto-install-test-files) '("neoment-crypto")))
        (should (equal (seq-uniq neoment-test--messages)
                       '("[Neoment] Looking for the encryption helper on GitHub…"
                         "[Neoment] Encryption helper 0.6.0 installed")))))))

(ert-deftest neoment-crypto-install-quit-during-question ()
  (dolist (again '(nil t))
    (neoment-crypto-install-test
      (setq neoment-crypto-install-test--answer
            (lambda ()
              (neoment-quit)
              (when again
                (setq neoment-crypto-install-test--answers '((list . pending)))
                (neoment-crypto-install))
              t))
      (neoment-crypto-install)
      (neoment-crypto-install-test-wait neoment-crypto-install-test--asked)
      (accept-process-output nil 0.05)
      ;; The yes was for the first one.
      (should (equal (neoment-crypto-install-test-steps) (if again '(list list) '(list))))
      (should (eq (and neoment-crypto-install--current t) again))
      (should-not (neoment-crypto-install-test-files))
      (setq neoment-crypto-install--current nil
            neoment-crypto-install-test--answers nil
            neoment-crypto-install-test--answer (lambda () t))
      (neoment-crypto-install-test-run)
      (should (equal (neoment-crypto-install-test-files) '("neoment-crypto"))))))

;;;; The running helper

(defun neoment-crypto-install-test-log ()
  "Return the requests the fake helpers got."
  (mapcar #'neoment-json-decode
          (split-string (with-temp-buffer
                          (insert-file-contents (expand-file-name "log" user-emacs-directory))
                          (buffer-string))
                        "\n" t)))

(defun neoment-crypto-install-test-requests (command)
  "Return the arguments of each COMMAND the fake helpers got."
  (mapcar (lambda (request) (alist-get 'args request))
          (seq-filter (lambda (request) (equal (alist-get 'command request) command))
                      (neoment-crypto-install-test-log))))

(defun neoment-crypto-install-test-start-old ()
  "Start sync with an older installed helper and return its process."
  (neoment-crypto-install-test-write
   (neoment-crypto-installed-file)
   (concat (neoment-crypto-install-test-helper-bytes) "# old\n"))
  (neoment-sync-start)
  (neoment-crypto-install-test-wait (eq (neoment-crypto-status) 'ready))
  (neoment-crypto--state-process neoment-crypto--state))

(ert-deftest neoment-crypto-install-replaces-running ()
  (neoment-crypto-install-test
    (setenv "FAKE_MODE" "sync-hang")
    (let ((old (neoment-crypto-install-test-start-old)))
      ;; A response the old one never stores.
      (neoment-crypto-add-sync '((next_batch . "bad")))
      (neoment-crypto-install-test-wait
       (neoment-crypto-install-test-requests "receive_sync_changes"))
      (setenv "FAKE_MODE" nil)
      (neoment-crypto-install-test-run)
      (should-not (process-live-p old))
      (should (equal (neoment-crypto-install-test-installed-content)
                     (neoment-crypto-install-test-helper-bytes)))
      (neoment-crypto-install-test-wait
       (and (eq (neoment-crypto-status) 'ready)
            (null (neoment-client-crypto-batches neoment--client))))
      (should-not (eq old (neoment-crypto--state-process neoment-crypto--state)))
      (should (equal (mapcar (lambda (args) (alist-get 'next_batch args))
                             (neoment-crypto-install-test-requests "receive_sync_changes"))
                     '("bad" "bad")))
      ;; The same store and passphrase.
      (let ((inits (neoment-crypto-install-test-requests "init")))
        (should (= (length inits) 2))
        (should (equal (car inits) (cadr inits)))
        (should (equal (alist-get 'passphrase (car inits)) "hunter2")))
      (should (equal neoment-test--messages
                     '("[Neoment] Synchronization started"
                       "[Neoment] Looking for the encryption helper on GitHub…"
                       "[Neoment] Encryption helper 0.6.0 installed"))))))

(ert-deftest neoment-crypto-install-first-with-room-open ()
  (neoment-crypto-install-test
    (neoment-sync-start)
    (let ((room (neoment-get-room "!r:s"))
          (buffer (generate-new-buffer "neoment-crypto-install-test")))
      (unwind-protect
          (cl-letf (((symbol-function 'neoment-room-mark-read) #'ignore))
            (setf (neoment-room-encryption room) 'encrypted)
            (neoment-room-set-tracked room t)
            (neoment-room--setup-buffer buffer "!r:s")
            (neoment-events-handle
             room (neoment-test-event "m.room.encrypted" :id "$e"
                                      :content '((algorithm . "m.megolm.v1.aes-sha2")
                                                 (ciphertext . "x") (session_id . "S"))))
            (neoment-crypto-install-test-run)
            (neoment-crypto-install-test-wait
             (equal (neoment-message-content (neoment-room-get-message room "$e")) "hi")))
        (kill-buffer buffer)))))

(ert-deftest neoment-crypto-install-cannot-replace ()
  ;; As on Windows while another Emacs runs the installed helper.
  (dolist (running '(t nil))
    (neoment-crypto-install-test
      (let ((old (neoment-crypto-install-test-start-old))
            (content (neoment-crypto-install-test-installed-content))
            (rename (symbol-function 'rename-file)))
        (unless running
          (neoment-sync-stop)
          (neoment-crypto-stop))
        (cl-letf (((symbol-function 'rename-file)
                   (lambda (file newname &rest args)
                     (if (equal newname (neoment-crypto-installed-file))
                         (signal 'permission-denied (list "Renaming" "Permission denied" newname))
                       (apply rename file newname args)))))
          (neoment-crypto-install-test-run))
        (should (cl-some (lambda (text)
                           (and (string-prefix-p
                                 "[Neoment] Could not install the encryption helper: " text)
                                (string-search "Permission denied" text)))
                         neoment-test--messages))
        (should-not (neoment-test-message-p "Encryption helper 0.6.0 installed"))
        (should (equal (neoment-crypto-install-test-files) '("neoment-crypto")))
        (should (equal (neoment-crypto-install-test-installed-content) content))
        (should-not (process-live-p old))
        (if running
            (neoment-crypto-install-test-wait (eq (neoment-crypto-status) 'ready))
          (should-not neoment-crypto--state))))))

;;;; Ways to run it

(ert-deftest neoment-crypto-install-reachable ()
  (should (eq (cdr (assoc "install_encryption_helper" neoment-subcommands))
              'neoment-crypto-install))
  (let ((called nil))
    (cl-letf (((symbol-function 'neoment-crypto-install)
               (lambda () (interactive) (setq called t)))
              ((symbol-function 'neoment--init) #'ignore))
      (neoment-command "install_encryption_helper"))
    (should called))
  (let ((suffix (flatten-tree (transient-get-suffix 'neoment-menu "e"))))
    (should (member "Install the encryption helper" suffix))
    (should (eq (cadr (memq :command suffix)) 'neoment-crypto-install))))

(provide 'neoment-crypto-install-test)
;;; neoment-crypto-install-test.el ends here

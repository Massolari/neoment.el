;;; neoment-account-test.el --- Tests for account management  -*- lexical-binding: t; -*-

;;; Commentary:

;; The account endpoints, changing the password, deactivating the
;; account, the email addresses buffer, the account page and the
;; wiring of the commands.

;;; Code:

(require 'test-helper)
(require 'neoment)

(defmacro neoment-account-test (handler &rest body)
  "Run BODY with a client @me:s, captured messages and HTTP HANDLER.
Deferred functions run at once, SSH variables are unset, sync start is
recorded in `sync-started', and the emails buffer left by BODY is
killed."
  (declare (indent 1))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-sync--running nil)
             (sync-started 0)
             (process-environment (copy-sequence process-environment)))
         (ignore sync-started)
         (setenv "SSH_CONNECTION" nil)
         (setenv "SSH_TTY" nil)
         (neoment-test-new-client)
         (cl-letf (((symbol-function 'neoment--defer)
                    (lambda (f &rest args) (apply f args)))
                   ((symbol-function 'neoment-sync-start)
                    (lambda (&rest _)
                      (setq neoment-sync--running t)
                      (cl-incf sync-started))))
           (neoment-test-with-http ,handler
             (save-window-excursion
               (unwind-protect (progn ,@body)
                 (when (get-buffer neoment-account-emails-buffer-name)
                   (kill-buffer neoment-account-emails-buffer-name))))))))))

(defun neoment-account-test-handler (&rest routes)
  "Return an HTTP handler answering from ROUTES.
Each route is (SUFFIX . ANSWER); the first route whose SUFFIX ends the
URL is used.  ANSWER is a result, a function called with the request,
or a list (:seq RESULT...) whose results are used in turn.  Requests
that match no route stay pending."
  (lambda (args)
    (let ((route (seq-find (lambda (r) (string-suffix-p (car r) (plist-get args :url)))
                           routes)))
      (cond
       ((null route) 'pending)
       ((functionp (cdr route)) (funcall (cdr route) args))
       ((eq (car-safe (cdr route)) :seq)
        (let ((results (cddr route)))
          (if results
              (progn (setcdr (cdr route) (cdr results)) (car results))
            'pending)))
       (t (cdr route))))))

(defun neoment-account-test-caps (&rest caps)
  "Return a /capabilities result with CAPS, a plist of NAME ENABLED."
  (list :ok `((capabilities
               . ,(cl-loop for (name enabled) on caps by #'cddr
                           collect `(,name . ((enabled . ,enabled))))))))

(defun neoment-account-test-body (request)
  "Return the JSON body of REQUEST, encoded."
  (neoment-json-encode (plist-get request :json)))

(defun neoment-account-test-401 ()
  "Return a UIA 401 result asking for the password."
  (list :error (list :status 401
                     :data '((flows . (((stages . ("m.login.password")))))
                             (session . "UIA")))))

(defmacro neoment-account-test-answers (answers &rest body)
  "Run BODY with `read-passwd' giving ANSWERS in turn.
Each answer is copied, or nil to signal `quit'.  `passwd-given' holds
the strings returned, newest first, and `passwd-prompts' the prompts."
  (declare (indent 1))
  `(let ((answers ,answers)
         (passwd-given nil)
         (passwd-prompts nil))
     (ignore passwd-given passwd-prompts)
     (cl-letf (((symbol-function 'read-passwd)
                (lambda (prompt &rest _)
                  (push prompt passwd-prompts)
                  (let ((answer (pop answers)))
                    (unless answer (signal 'quit nil))
                    (let ((copy (copy-sequence answer)))
                      (push copy passwd-given)
                      copy)))))
       ,@body)))

(defun neoment-account-test-cleared-p (string)
  "Return non-nil when STRING was cleared by `clear-string'."
  (string-match-p "\\`\0*\\'" string))

;;;; Endpoints

(defun neoment-account-test-list-requests ()
  "Return the captured GET /account/3pid requests."
  (seq-filter (lambda (r) (string-suffix-p "/account/3pid" (plist-get r :url)))
              neoment-test--requests))

(ert-deftest neoment-account-api-3pids ()
  (neoment-account-test (lambda (_) '(:ok ((threepids))))
    (let (result)
      (neoment-api-account-3pids (lambda (r) (setq result r)))
      (should (equal result '(:ok ((threepids)))))
      (let ((request (car neoment-test--requests)))
        (should (eq (plist-get request :method) 'get))
        (should (equal (plist-get request :url)
                       "https://hs.example/_matrix/client/v3/account/3pid"))))))

(ert-deftest neoment-account-api-request-email-token ()
  (neoment-account-test (lambda (_) '(:ok ((sid . "S"))))
    (neoment-api-request-email-token "SECRET" "me@example.org" 1 #'ignore)
    (let ((request (car neoment-test--requests)))
      (should (eq (plist-get request :method) 'post))
      (should (equal (plist-get request :url)
                     "https://hs.example/_matrix/client/v3/account/3pid/email/requestToken"))
      (should (equal (neoment-account-test-body request)
                     (concat "{\"client_secret\":\"SECRET\",\"email\":\"me@example.org\","
                             "\"send_attempt\":1}"))))))

(ert-deftest neoment-account-api-delete-3pid ()
  (neoment-account-test (lambda (_) '(:ok nil))
    (neoment-api-delete-3pid "email" "old@example.org" #'ignore)
    (let ((request (car neoment-test--requests)))
      (should (eq (plist-get request :method) 'post))
      (should (equal (plist-get request :url)
                     "https://hs.example/_matrix/client/v3/account/3pid/delete"))
      (should (equal (neoment-account-test-body request)
                     "{\"medium\":\"email\",\"address\":\"old@example.org\"}")))))

;;;; Change password

(ert-deftest neoment-account-commands-not-logged-in ()
  (dolist (command '(neoment-account-change-password neoment-account-deactivate
                     neoment-account-emails neoment-account-open-page))
    (neoment-account-test (lambda (_) (error "No request expected"))
      (setq neoment--client nil)
      (funcall command)
      (should (neoment-test-message-p "Not logged in"))
      (should-not neoment-test--requests)
      (should-not (get-buffer neoment-account-emails-buffer-name)))))

(defun neoment-account-test-password-handler (result &optional caps)
  "Return a handler: CAPS for /capabilities, RESULT for the change."
  (neoment-account-test-handler
   (cons "/capabilities" (or caps (neoment-account-test-caps)))
   (cons "/account/password" result)))

(ert-deftest neoment-account-change-password-sent ()
  (neoment-account-test (neoment-account-test-password-handler '(:ok nil))
    (neoment-account-test-answers '("new-secret" "new-secret")
      (cl-letf (((symbol-function 'y-or-n-p)
                 (lambda (prompt)
                   (should (equal prompt "Log out your other sessions? "))
                   t)))
        (neoment-account-change-password))
      (should (equal (reverse passwd-prompts)
                     '("New password: " "Repeat the new password: ")))
      (let ((requests (neoment-test-requests-to "/account/password")))
        (should (= (length requests) 1))
        (should (eq (plist-get (car requests) :method) 'post))
        ;; The request carries the new password string itself, so
        ;; checking it shows the string was cleared after the reply.
        (let ((json (plist-get (car requests) :json)))
          (should (eq (alist-get 'logout_devices json) t))
          ;; Both entries are cleared: the repeat once compared, the
          ;; password once the reply arrived.
          (should (neoment-account-test-cleared-p (alist-get 'new_password json)))
          (should (cl-every #'neoment-account-test-cleared-p passwd-given))))
      (should (neoment-test-message-p "Password changed"))
      (should (neoment-logged-in-p)))))

(ert-deftest neoment-account-change-password-body ()
  (neoment-account-test
      (neoment-account-test-handler
       (cons "/capabilities" (neoment-account-test-caps))
       (cons "/account/password"
             (lambda (args)
               ;; Seen at send time, before the reply clears it.
               (should (equal (neoment-account-test-body (list :json (plist-get args :json)))
                              "{\"new_password\":\"new-secret\",\"logout_devices\":false}"))
               '(:ok nil))))
    (neoment-account-test-answers '("new-secret" "new-secret")
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) nil)))
        (neoment-account-change-password))
      (should (= (length (neoment-test-requests-to "/account/password")) 1))
      (should (neoment-test-message-p "Password changed")))))

(ert-deftest neoment-account-change-password-mismatch ()
  (neoment-account-test (neoment-account-test-password-handler '(:ok nil))
    (neoment-account-test-answers '("one" "two")
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Not asked"))))
        (neoment-account-change-password))
      (should (neoment-test-message-p "The passwords do not match"))
      (should-not (neoment-test-requests-to "/account/password"))
      (should (= (length passwd-given) 2))
      (should (cl-every #'neoment-account-test-cleared-p passwd-given)))))

(ert-deftest neoment-account-change-password-empty ()
  (neoment-account-test (neoment-account-test-password-handler '(:ok nil))
    (neoment-account-test-answers '("")
      (neoment-account-change-password)
      (should (neoment-test-message-p "Operation canceled"))
      (should (= (length passwd-prompts) 1))
      (should-not (neoment-test-requests-to "/account/password")))))

(ert-deftest neoment-account-change-password-quit ()
  (neoment-account-test (neoment-account-test-password-handler '(:ok nil))
    ;; C-g at the repeat prompt clears the first entry.
    (neoment-account-test-answers '("secret" nil)
      (neoment-account-change-password)
      (should (neoment-test-message-p "Operation canceled"))
      (should (neoment-account-test-cleared-p (car passwd-given)))
      (should-not (neoment-test-requests-to "/account/password"))))
  ;; C-g at the logout question cancels too.
  (neoment-account-test (neoment-account-test-password-handler '(:ok nil))
    (neoment-account-test-answers '("secret" "secret")
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (signal 'quit nil))))
        (neoment-account-change-password))
      (should (neoment-test-message-p "Operation canceled"))
      (should (cl-every #'neoment-account-test-cleared-p passwd-given))
      (should-not (neoment-test-requests-to "/account/password")))))

(ert-deftest neoment-account-change-password-disabled ()
  (neoment-account-test
      (neoment-account-test-password-handler
       '(:ok nil) (neoment-account-test-caps 'm.change_password :false))
    (neoment-account-test-answers nil
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Not asked"))))
        (neoment-account-change-password))
      (should-not passwd-prompts)
      (should (neoment-test-message-p
               "The server does not allow changing the password here"))
      (should-not (neoment-test-requests-to "/account/password")))))

(ert-deftest neoment-account-change-password-enabled-capability ()
  (neoment-account-test
      (neoment-account-test-password-handler
       '(:ok nil) (neoment-account-test-caps 'm.change_password t))
    (neoment-account-test-answers '("x" "x")
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
        (neoment-account-change-password))
      (should (= (length (neoment-test-requests-to "/account/password")) 1)))))

(ert-deftest neoment-account-change-password-capabilities-failed ()
  (neoment-account-test
      (neoment-account-test-password-handler '(:ok nil) '(:error (:status 500)))
    (neoment-account-test-answers '("x" "x")
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
        (neoment-account-change-password))
      (should (equal (car (last passwd-prompts)) "New password: "))
      (should (= (length (neoment-test-requests-to "/account/password")) 1)))))

(ert-deftest neoment-account-change-password-weak ()
  (neoment-account-test
      (neoment-account-test-password-handler
       '(:error (:status 400 :errcode "M_WEAK_PASSWORD" :error "Password too short")))
    (neoment-account-test-answers '("x" "x")
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
        (neoment-account-change-password))
      (should (neoment-test-message-p "Could not change the password: Password too short"))
      (should (cl-every #'neoment-account-test-cleared-p passwd-given)))))

(ert-deftest neoment-account-change-password-with-current-password ()
  (neoment-account-test
      (neoment-account-test-password-handler
       (list :seq (neoment-account-test-401) '(:ok nil)))
    (neoment-account-test-answers '("new" "new" "current")
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
        (neoment-account-change-password))
      (should (equal (car passwd-prompts) "Password for @me:s: "))
      (let ((requests (neoment-test-requests-to "/account/password")))
        (should (= (length requests) 2))
        (should (equal (alist-get 'type (alist-get 'auth (plist-get (cadr requests) :json)))
                       "m.login.password")))
      (should (neoment-test-message-p "Password changed")))))

(ert-deftest neoment-account-change-password-auth-canceled ()
  (neoment-account-test
      (neoment-account-test-password-handler (list :seq (neoment-account-test-401)))
    (neoment-account-test-answers '("new" "new" "")
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
        (neoment-account-change-password))
      (should (neoment-test-message-p "Operation canceled"))
      (should (= (length (neoment-test-requests-to "/account/password")) 1))
      (should (cl-every #'neoment-account-test-cleared-p passwd-given)))))

(ert-deftest neoment-account-change-password-reset-in-flight ()
  ;; The reply is dropped after a reset, so the reset clears the string.
  (neoment-account-test (neoment-account-test-password-handler 'pending)
    (neoment-account-test-answers '("new-secret" "new-secret")
      (let ((hook (copy-sequence neoment-client-reset-hook)))
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
          (neoment-account-change-password))
        (let* ((request (car (neoment-test-requests-to "/account/password")))
               (password (alist-get 'new_password (plist-get request :json))))
          (should (equal password "new-secret"))
          (should-not (equal neoment-client-reset-hook hook))
          (neoment-client-reset "https://hs.example")
          (should (neoment-account-test-cleared-p password))
          ;; The function clearing it removed itself from the hook.
          (should (equal neoment-client-reset-hook hook))
          (should-not (neoment-test-message-p "Password changed")))))))

(ert-deftest neoment-account-change-password-reset-at-password-stage ()
  ;; The server asks for the current password; the client is reset
  ;; before the deferred password stage runs, so no reply ever comes.
  (neoment-account-test
      (neoment-account-test-password-handler (list :seq (neoment-account-test-401)))
    (neoment-account-test-answers '("new-secret" "new-secret" "current")
      (let ((deferred nil))
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t))
                  ((symbol-function 'neoment--defer)
                   (lambda (f &rest args) (push (cons f args) deferred))))
          (neoment-account-change-password)
          ;; The capabilities reply deferred the password entry.
          (apply (pop deferred))
          (let* ((request (car (neoment-test-requests-to "/account/password")))
                 (password (alist-get 'new_password (plist-get request :json))))
            ;; The 401 deferred the password stage.
            (should deferred)
            (should (equal password "new-secret"))
            (neoment-client-reset "https://hs.example")
            (should (neoment-account-test-cleared-p password))
            (apply (pop deferred))
            (should-not (member "Password for @me:s: " passwd-prompts))
            (should (= (length (neoment-test-requests-to "/account/password")) 1))
            (should-not (neoment-test-message-p "Password changed"))))))))

(ert-deftest neoment-account-change-password-session-expired ()
  (neoment-account-test
      (neoment-account-test-password-handler
       '(:error (:status 401 :errcode "M_UNKNOWN_TOKEN" :error "Unknown token")))
    (let ((neoment-http-unknown-token-function
           (lambda (_client _err _token _retry give-up)
             (neoment-auth-session-expired)
             (funcall give-up))))
      (neoment-account-test-answers '("new-secret" "new-secret")
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
          (neoment-account-change-password))
        (should (cl-every #'neoment-account-test-cleared-p passwd-given))
        (should-not (neoment-logged-in-p))
        (should (equal (car (last neoment-test--messages))
                       "[Neoment] Session expired, please log in again"))))))

(ert-deftest neoment-account-change-password-client-reset ()
  ;; A reset before the capabilities reply asks nothing.
  (neoment-account-test (lambda (_) 'pending)
    (neoment-account-test-answers nil
      (neoment-account-change-password)
      (let ((callback (plist-get (car neoment-test--requests) :callback)))
        (neoment-client-reset "https://hs.example")
        (funcall callback (neoment-account-test-caps)))
      (should-not passwd-prompts))))

;;;; OAuth account page

(defmacro neoment-account-test-oauth (metadata &rest body)
  "Run BODY in an OAuth session whose auth metadata is METADATA.
`browsed' holds the URLs given to `browse-url'.  Every other request
fails the test."
  (declare (indent 1))
  `(neoment-account-test
       (neoment-account-test-handler
        (cons "/auth_metadata" ,metadata)
        (cons "" (lambda (args) (error "Unexpected request %s" (plist-get args :url)))))
     (setf (neoment-client-refresh neoment--client) '(:kind "oauth"))
     (let ((browsed nil))
       (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed)))
                 ((symbol-function 'read-passwd) (lambda (&rest _) (error "Not asked")))
                 ((symbol-function 'yes-or-no-p) (lambda (&rest _) (error "Not asked")))
                 ((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Not asked")))
                 ((symbol-function 'read-string) (lambda (&rest _) (error "Not asked"))))
         ,@body))))

(defconst neoment-account-test-metadata
  '(:ok ((account_management_uri . "https://auth.example/account")
         (account_management_actions_supported
          . ("org.matrix.profile" "org.matrix.account_deactivate"))))
  "Auth metadata listing the profile and deactivation actions.")

(ert-deftest neoment-account-oauth-change-password ()
  (neoment-account-test-oauth neoment-account-test-metadata
    (neoment-account-change-password)
    (should (equal browsed '("https://auth.example/account?action=org.matrix.profile")))
    (should (neoment-test-message-p "Change your password on the page that opened"))
    (should-not (neoment-test-requests-to "/capabilities"))))

(ert-deftest neoment-account-oauth-action-not-listed ()
  (neoment-account-test-oauth
      '(:ok ((account_management_uri . "https://auth.example/account")))
    (neoment-account-change-password)
    (should (equal browsed '("https://auth.example/account")))))

(ert-deftest neoment-account-oauth-deactivate ()
  (neoment-account-test-oauth neoment-account-test-metadata
    (neoment-account-deactivate)
    (should (equal browsed
                   '("https://auth.example/account?action=org.matrix.account_deactivate")))
    (should (neoment-test-message-p "Deactivate your account on the page that opened"))
    (should-not (neoment-test-requests-to "/account/deactivate"))))

(ert-deftest neoment-account-oauth-remote ()
  (neoment-account-test-oauth neoment-account-test-metadata
    (setenv "SSH_CONNECTION" "1.2.3.4 22 5.6.7.8 22")
    (neoment-account-deactivate)
    (should-not browsed)
    (should (seq-some (lambda (m)
                        (string-search
                         "https://auth.example/account?action=org.matrix.account_deactivate" m))
                      neoment-test--messages))))

(ert-deftest neoment-account-oauth-no-account-page ()
  (neoment-account-test-oauth '(:ok ((issuer . "https://auth.example/")))
    (neoment-account-change-password)
    (should-not browsed)
    (should (neoment-test-message-p
             "The server did not say where to manage your account"))))

(ert-deftest neoment-account-oauth-unreachable ()
  (neoment-account-test-oauth '(:error (:error "Could not connect" :network t))
    (neoment-account-change-password)
    (should-not browsed)
    (should (neoment-test-message-p "Could not reach the server: Could not connect"))))

(ert-deftest neoment-account-open-page-oauth ()
  (neoment-account-test-oauth neoment-account-test-metadata
    (neoment-account-open-page)
    (should (equal browsed '("https://auth.example/account")))
    (should (neoment-test-message-p "Manage your account on the page that opened"))))

(ert-deftest neoment-account-open-page-not-oauth ()
  (neoment-account-test (lambda (_) (error "No request expected"))
    (neoment-account-open-page)
    (should (neoment-test-message-p
             "The account page is only used by accounts that log in with OAuth"))
    (should-not neoment-test--requests)))

;;;; Deactivate

(defmacro neoment-account-test-deactivate (handler answers &rest body)
  "Run BODY with HTTP HANDLER and prompt ANSWERS.
ANSWERS is a plist with :sure (`yes-or-no-p'), :typed (`read-string')
and :erase (`y-or-n-p'); the symbol `quit' signals `quit'.  `asked'
holds the prompts, oldest first."
  (declare (indent 2))
  `(neoment-account-test ,handler
     (let* ((answers ,answers)
            (asked nil)
            (answer (lambda (key prompt)
                      (setq asked (append asked (list prompt)))
                      (let ((value (plist-get answers key)))
                        (if (eq value 'quit) (signal 'quit nil) value)))))
       (cl-letf (((symbol-function 'yes-or-no-p) (lambda (p) (funcall answer :sure p)))
                 ((symbol-function 'read-string) (lambda (p &rest _) (funcall answer :typed p)))
                 ((symbol-function 'y-or-n-p) (lambda (p) (funcall answer :erase p))))
         ,@body))))

(ert-deftest neoment-account-deactivate-declined ()
  (neoment-account-test-deactivate (lambda (_) (error "No request expected"))
      '(:sure nil)
    (neoment-account-deactivate)
    (should (= (length asked) 1))
    (should (string-search "@me:s" (car asked)))
    (should (string-search "cannot be reactivated" (car asked)))
    (should (string-search "cannot be registered again" (car asked)))
    (should (neoment-test-message-p "Operation canceled"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-account-deactivate-quit ()
  (neoment-account-test-deactivate (lambda (_) (error "No request expected"))
      '(:sure t :typed quit)
    (neoment-account-deactivate)
    (should (neoment-test-message-p "Operation canceled"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-account-deactivate-wrong-user-id ()
  (neoment-account-test-deactivate (lambda (_) (error "No request expected"))
      '(:sure t :typed "@other:s")
    (neoment-account-deactivate)
    (should (equal (cadr asked) "Type your user ID (@me:s) to confirm: "))
    (should (= (length asked) 2))
    (should (neoment-test-message-p "Operation canceled"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-account-deactivate-erase ()
  (neoment-account-test-deactivate (lambda (_) 'pending)
      '(:sure t :typed "  @me:s " :erase t)
    (neoment-account-deactivate)
    (should (equal (nth 2 asked) "Erase your messages for future users too? "))
    (let ((requests (neoment-test-requests-to "/account/deactivate")))
      (should (= (length requests) 1))
      (should (eq (plist-get (car requests) :method) 'post))
      (should (equal (neoment-account-test-body (car requests)) "{\"erase\":true}")))))

(ert-deftest neoment-account-deactivate-no-erase ()
  (neoment-account-test-deactivate (lambda (_) 'pending)
      '(:sure t :typed "@me:s" :erase nil)
    (neoment-account-deactivate)
    (should (equal (neoment-account-test-body
                    (car (neoment-test-requests-to "/account/deactivate")))
                   "{\"erase\":false}"))))

(ert-deftest neoment-account-deactivate-success ()
  (neoment-account-test-deactivate (lambda (_) '(:ok nil))
      '(:sure t :typed "@me:s" :erase nil)
    (neoment-storage-save-session)
    (should (file-exists-p (neoment-storage-session-file)))
    (setq neoment-sync--running t)
    (neoment-account-deactivate)
    (should (neoment-test-message-p "Account deactivated"))
    (should-not (neoment-logged-in-p))
    (should-not (file-exists-p (neoment-storage-session-file)))
    (should-not (neoment-test-requests-to "/logout"))
    (should-not neoment-sync--running)
    (should (= sync-started 0))))

(ert-deftest neoment-account-deactivate-pauses-sync ()
  (neoment-account-test-deactivate (lambda (_) 'pending)
      '(:sure t :typed "@me:s" :erase nil)
    (setq neoment-sync--running t)
    (neoment-account-deactivate)
    (should-not neoment-sync--running)))

(ert-deftest neoment-account-deactivate-failure ()
  (neoment-account-test-deactivate (lambda (_) '(:error (:status 500)))
      '(:sure t :typed "@me:s" :erase nil)
    (setq neoment-sync--running t)
    (neoment-account-deactivate)
    (should (neoment-test-message-p "Could not deactivate the account: HTTP 500"))
    (should (neoment-logged-in-p))
    (should neoment-sync--running)
    (should (= sync-started 1))
    ;; The error is the last message shown.
    (should (equal (car (last neoment-test--messages))
                   "[Neoment] Could not deactivate the account: HTTP 500"))))

(ert-deftest neoment-account-deactivate-session-expired ()
  (neoment-account-test-deactivate
      (lambda (_) '(:error (:status 401 :errcode "M_UNKNOWN_TOKEN" :error "Unknown token")))
      '(:sure t :typed "@me:s" :erase nil)
    (let ((neoment-http-unknown-token-function
           (lambda (_client _err _token _retry give-up)
             (neoment-auth-session-expired)
             (funcall give-up))))
      (setq neoment-sync--running t)
      (neoment-account-deactivate)
      (should-not (neoment-logged-in-p))
      (should (= sync-started 0))
      (should-not (seq-some (lambda (m) (string-search "Could not deactivate" m))
                            neoment-test--messages))
      (should (equal (car (last neoment-test--messages))
                     "[Neoment] Session expired, please log in again")))))

(ert-deftest neoment-account-deactivate-failure-sync-was-stopped ()
  (neoment-account-test-deactivate (lambda (_) '(:error (:status 500)))
      '(:sure t :typed "@me:s" :erase nil)
    (neoment-account-deactivate)
    (should-not neoment-sync--running)
    (should (= sync-started 0))))

(ert-deftest neoment-account-deactivate-auth-canceled ()
  (neoment-account-test-deactivate
      (neoment-account-test-handler
       (cons "/account/deactivate" (list :seq (neoment-account-test-401))))
      '(:sure t :typed "@me:s" :erase t)
    (setq neoment-sync--running t)
    (neoment-account-test-answers '("")
      (neoment-account-deactivate))
    (should (neoment-test-message-p "Operation canceled"))
    (should (neoment-logged-in-p))
    (should neoment-sync--running)))

;;;; Email addresses buffer

(defun neoment-account-test-threepids (&rest threepids)
  "Return a /account/3pid result listing THREEPIDS, (MEDIUM . ADDRESS) pairs."
  (list :ok `((threepids . ,(mapcar (lambda (tp) `((medium . ,(car tp))
                                                    (address . ,(cdr tp))
                                                    (validated_at . 1)
                                                    (added_at . 1)))
                                    threepids)))))

(defconst neoment-account-test-list
  (neoment-account-test-threepids '("email" . "me@example.org")
                                  '("msisdn" . "15551234567")
                                  '("email" . "old@example.org"))
  "The standard third-party ID list.")

(defun neoment-account-test-open ()
  "Open the emails buffer, make it current and return it."
  (let ((buffer (neoment-account-emails)))
    (set-buffer buffer)
    buffer))

(defun neoment-account-test-goto (address)
  "Move point to the line of ADDRESS."
  (goto-char (point-min))
  (while (and (not (equal (cdr (get-text-property (point) 'neoment-threepid)) address))
              (zerop (forward-line 1))))
  (should (equal (cdr (get-text-property (point) 'neoment-threepid)) address)))

(defun neoment-account-test-line (address)
  "Return the text of the line of ADDRESS."
  (neoment-account-test-goto address)
  (buffer-substring-no-properties (line-beginning-position) (line-end-position)))

(ert-deftest neoment-account-emails-open ()
  (neoment-account-test (neoment-account-test-handler
                         (cons "/account/3pid" neoment-account-test-list))
    (neoment-account-test-open)
    (should (equal (buffer-name) "*neoment: emails*"))
    (should (eq major-mode 'neoment-account-emails-mode))
    (should (equal (neoment-test-request-urls)
                   '("https://hs.example/_matrix/client/v3/account/3pid")))
    (should (equal (neoment-account-test-line "me@example.org") "Email  me@example.org"))
    (let ((phone (neoment-account-test-line "15551234567")))
      (should (string-prefix-p "Phone  15551234567" phone))
      (should (string-search "(cannot be changed here)" phone)))
    (should (equal (get-text-property (point) 'neoment-threepid)
                   '("msisdn" . "15551234567")))
    (should-not (string-search "cannot be changed"
                               (neoment-account-test-line "old@example.org")))
    (should (string-search "[a] add" (neoment-account--emails-header)))
    ;; Opening again reloads.
    (neoment-account-emails)
    (should (= (length neoment-test--requests) 2))))

(ert-deftest neoment-account-emails-control-characters ()
  (neoment-account-test (neoment-account-test-handler
                         (cons "/account/3pid"
                               (neoment-account-test-threepids
                                '("email" . "a\nb@example.org"))))
    (neoment-account-test-open)
    (should (equal (buffer-string) "Email  a b@example.org"))
    (should (= (count-lines (point-min) (point-max)) 1))))

(ert-deftest neoment-account-emails-empty ()
  (neoment-account-test (neoment-account-test-handler
                         (cons "/account/3pid" '(:ok ((threepids)))))
    (neoment-account-test-open)
    (should (equal (buffer-string) "No email addresses"))))

(ert-deftest neoment-account-emails-loading-and-failure ()
  (neoment-account-test (lambda (_) 'pending)
    (neoment-account-test-open)
    (should (equal (buffer-string) "Loading…"))
    (funcall (plist-get (car neoment-test--requests) :callback)
             '(:error (:status 500)))
    (should (equal (buffer-string)
                   "Could not load email addresses: HTTP 500; press g to try again"))))

(ert-deftest neoment-account-emails-stale-reply ()
  (neoment-account-test (lambda (_) 'pending)
    (neoment-account-test-open)
    (neoment-account-emails-refresh)
    (let ((first (plist-get (nth 0 neoment-test--requests) :callback))
          (second (plist-get (nth 1 neoment-test--requests) :callback)))
      (funcall second (neoment-account-test-threepids '("email" . "second@s")))
      (funcall first (neoment-account-test-threepids '("email" . "first@s")))
      (should (equal (buffer-string) "Email  second@s")))))

(ert-deftest neoment-account-emails-reply-after-kill ()
  (neoment-account-test (lambda (_) 'pending)
    (let ((buffer (neoment-account-emails)))
      (kill-buffer buffer)
      (funcall (plist-get (car neoment-test--requests) :callback)
               neoment-account-test-list)
      (should-not (get-buffer neoment-account-emails-buffer-name))
      (should-not neoment-test--messages))))

(ert-deftest neoment-account-emails-client-reset ()
  (neoment-account-test (lambda (_) 'pending)
    (neoment-account-test-open)
    (let ((pending (plist-get (car neoment-test--requests) :callback)))
      (neoment-client-reset "https://hs.example")
      (should (equal (buffer-string) "Not logged in"))
      (funcall pending neoment-account-test-list)
      (should (equal (buffer-string) "Not logged in"))
      ;; Nothing to act on.
      (neoment-account-emails-remove)
      (neoment-account-emails-add)
      (neoment-account-emails-refresh)
      (should (= (length neoment-test--requests) 1))
      (should (equal (buffer-string) "Not logged in")))))

(ert-deftest neoment-account-emails-refresh-keeps-point ()
  (neoment-account-test (neoment-account-test-handler
                         (cons "/account/3pid" neoment-account-test-list))
    (neoment-account-test-open)
    (neoment-account-test-goto "old@example.org")
    (execute-kbd-macro "g")
    (should (= (length neoment-test--requests) 2))
    (should (equal (cdr (get-text-property (point) 'neoment-threepid))
                   "old@example.org"))))

(ert-deftest neoment-account-emails-keymap ()
  (dolist (binding '(("a" . neoment-account-emails-add)
                     ("d" . neoment-account-emails-remove)
                     ("o" . neoment-account-emails-open-page)
                     ("g" . neoment-account-emails-refresh)
                     ("q" . quit-window)
                     ("n" . next-line)
                     ("p" . previous-line)
                     ("?" . describe-mode)))
    (should (eq (keymap-lookup neoment-account-emails-mode-map (car binding))
                (cdr binding))))
  (should (eq (keymap-parent neoment-account-emails-mode-map) special-mode-map)))

(ert-deftest neoment-account-emails-oauth ()
  (neoment-account-test-oauth neoment-account-test-metadata
    (neoment-account-test-open)
    (should (equal (buffer-string)
                   "Email addresses are managed on the account page; press o to open it"))
    (should-not (neoment-account-test-list-requests))
    (dolist (key '("a" "d" "o"))
      (setq browsed nil)
      (execute-kbd-macro key)
      (should (equal browsed '("https://auth.example/account?action=org.matrix.profile"))))
    (should (neoment-test-message-p
             "Manage your email addresses on the page that opened, then press g to refresh"))
    (should-not (neoment-test-requests-to "/capabilities"))))

(ert-deftest neoment-account-emails-open-page-not-oauth ()
  (neoment-account-test (neoment-account-test-handler
                         (cons "/account/3pid" neoment-account-test-list))
    (neoment-account-test-open)
    (neoment-account-emails-open-page)
    (should (neoment-test-message-p
             "The account page is only used by accounts that log in with OAuth"))
    (should (= (length neoment-test--requests) 1))))

;;;; Adding an email address

(defmacro neoment-account-test-add (routes answers &rest body)
  "Open the emails buffer with ROUTES and run BODY.
ANSWERS is a plist: :address for `read-string' and :yes, a list of
`y-or-n-p' answers given in turn (t when empty).  `asked' holds the
`y-or-n-p' prompts, oldest first, and `read' the `read-string'
prompts."
  (declare (indent 2))
  `(neoment-account-test
       (apply #'neoment-account-test-handler
              (append ,routes (list (cons "/account/3pid" neoment-account-test-list))))
     (let* ((answers ,answers)
            (yes (plist-get answers :yes))
            (asked nil)
            (read nil))
       (cl-letf (((symbol-function 'read-string)
                  (lambda (prompt &rest _)
                    (setq read (append read (list prompt)))
                    (plist-get answers :address)))
                 ((symbol-function 'y-or-n-p)
                  (lambda (prompt)
                    (setq asked (append asked (list prompt)))
                    (if yes (pop yes) t))))
         (neoment-account-test-open)
         ,@body))))

(defun neoment-account-test-add-routes (token add &optional caps)
  "Return the routes answering TOKEN, ADD and CAPS."
  (list (cons "/capabilities" (or caps (neoment-account-test-caps)))
        (cons "/requestToken" token)
        (cons "/3pid/add" add)))

(ert-deftest neoment-account-emails-add-success ()
  (neoment-account-test-add
      (neoment-account-test-add-routes '(:ok ((sid . "S1"))) '(:ok nil))
      '(:address "new@example.org")
    (execute-kbd-macro "a")
    (should (equal read '("Email address to add: ")))
    ;; The instruction is in the prompt, so it stays visible.
    (should (equal asked '("Click the link sent to new@example.org, then confirm here.  Finished validating the email? ")))
    (let* ((token (car (neoment-test-requests-to "/requestToken")))
           (add (car (neoment-test-requests-to "/3pid/add")))
           (secret (alist-get 'client_secret (plist-get token :json))))
      (should (stringp secret))
      (should (equal (alist-get 'email (plist-get token :json)) "new@example.org"))
      (should (eql (alist-get 'send_attempt (plist-get token :json)) 1))
      (should (equal (alist-get 'client_secret (plist-get add :json)) secret))
      (should (equal (alist-get 'sid (plist-get add :json)) "S1")))
    (should (neoment-test-message-p "Email new@example.org added"))
    (should (= (length (neoment-account-test-list-requests)) 2))))

(ert-deftest neoment-account-emails-add-new-secret-each-time ()
  (neoment-account-test-add
      (neoment-account-test-add-routes '(:ok ((sid . "S1"))) '(:ok nil))
      '(:address "new@example.org")
    (neoment-account-emails-add)
    (neoment-account-emails-add)
    (let ((secrets (mapcar (lambda (r) (alist-get 'client_secret (plist-get r :json)))
                           (neoment-test-requests-to "/requestToken"))))
      (should (= (length secrets) 2))
      (should-not (equal (car secrets) (cadr secrets))))))

(ert-deftest neoment-account-emails-add-token-refused ()
  (neoment-account-test-add
      (neoment-account-test-add-routes
       '(:error (:status 400 :errcode "M_THREEPID_IN_USE" :error "Email in use"))
       '(:ok nil))
      '(:address "new@example.org")
    (neoment-account-emails-add)
    (should (neoment-test-message-p "Could not send the validation email: Email in use"))
    (should-not asked)
    (should-not (neoment-test-requests-to "/3pid/add"))))

(ert-deftest neoment-account-emails-add-not-confirmed ()
  (neoment-account-test-add
      (neoment-account-test-add-routes '(:ok ((sid . "S1"))) '(:ok nil))
      '(:address "new@example.org" :yes (nil))
    (neoment-account-emails-add)
    (should (neoment-test-message-p "Operation canceled"))
    (should-not (neoment-test-requests-to "/3pid/add"))))

(ert-deftest neoment-account-emails-add-invalid ()
  (neoment-account-test-add
      (neoment-account-test-add-routes '(:ok ((sid . "S1"))) '(:ok nil))
      '(:address "nobody")
    (neoment-account-emails-add)
    (should (neoment-test-message-p "Not an email address: nobody"))
    (should-not (neoment-test-requests-to "/requestToken"))))

(ert-deftest neoment-account-emails-add-empty ()
  (neoment-account-test-add
      (neoment-account-test-add-routes '(:ok ((sid . "S1"))) '(:ok nil))
      '(:address "  ")
    (neoment-account-emails-add)
    (should (neoment-test-message-p "Operation canceled"))
    (should-not (neoment-test-requests-to "/requestToken"))))

(ert-deftest neoment-account-emails-add-retry ()
  (neoment-account-test-add
      (neoment-account-test-add-routes
       '(:ok ((sid . "S1")))
       (list :seq
             '(:error (:status 400 :errcode "M_THREEPID_AUTH_FAILED"
                               :error "Not validated"))
             '(:ok nil)))
      '(:address "new@example.org" :yes (t t))
    (neoment-account-emails-add)
    (should (neoment-test-message-p "Could not add new@example.org: Not validated"))
    ;; The failure is in the prompt, so it stays visible.
    (should (equal asked '("Click the link sent to new@example.org, then confirm here.  Finished validating the email? "
                           "Could not add new@example.org: Not validated.  Try again? ")))
    (let ((adds (neoment-test-requests-to "/3pid/add")))
      (should (= (length adds) 2))
      (should (equal (plist-get (car adds) :json) (plist-get (cadr adds) :json))))
    (should (= (length (neoment-test-requests-to "/requestToken")) 1))
    (should (neoment-test-message-p "Email new@example.org added"))))

(ert-deftest neoment-account-emails-add-retry-declined ()
  (neoment-account-test-add
      (neoment-account-test-add-routes
       '(:ok ((sid . "S1")))
       '(:error (:status 400 :errcode "M_THREEPID_AUTH_FAILED" :error "Not validated")))
      '(:address "new@example.org" :yes (t nil))
    (neoment-account-emails-add)
    (should (= (length (neoment-test-requests-to "/3pid/add")) 1))
    (should-not (neoment-test-message-p "Operation canceled"))))

(ert-deftest neoment-account-emails-add-auth-canceled ()
  (neoment-account-test-add
      (neoment-account-test-add-routes
       '(:ok ((sid . "S1"))) (list :seq (neoment-account-test-401)))
      '(:address "new@example.org")
    (neoment-account-test-answers '("")
      (neoment-account-emails-add))
    (should (neoment-test-message-p "Operation canceled"))
    (should (equal asked '("Click the link sent to new@example.org, then confirm here.  Finished validating the email? ")))))

(ert-deftest neoment-account-emails-add-disabled ()
  (neoment-account-test-add
      (neoment-account-test-add-routes
       '(:ok ((sid . "S1"))) '(:ok nil)
       (neoment-account-test-caps 'm.3pid_changes :false))
      '(:address "new@example.org")
    (neoment-account-emails-add)
    (should (neoment-test-message-p
             "The server does not allow changing email addresses here"))
    (should-not read)
    (should-not (neoment-test-requests-to "/requestToken"))))

(ert-deftest neoment-account-emails-add-client-reset-while-asking ()
  (neoment-account-test-add
      (neoment-account-test-add-routes '(:ok ((sid . "S1"))) '(:ok nil))
      '(:address "new@example.org")
    (let ((deferred nil))
      (cl-letf (((symbol-function 'neoment--defer)
                 (lambda (f &rest args) (push (cons f args) deferred))))
        (neoment-account-emails-add)
        ;; The capabilities reply deferred the address prompt.
        (apply (pop deferred))
        ;; The token reply deferred the confirmation; logout meanwhile.
        (should deferred)
        (neoment-client-reset "https://hs.example")
        (apply (pop deferred)))
      (should-not asked)
      (should-not (neoment-test-requests-to "/3pid/add")))))

;;;; Removing an email address

(defmacro neoment-account-test-remove (routes yes &rest body)
  "Open the emails buffer with ROUTES and run BODY.
`y-or-n-p' answers YES; `asked' holds its prompts."
  (declare (indent 2))
  `(neoment-account-test
       (apply #'neoment-account-test-handler
              (append ,routes (list (cons "/account/3pid" neoment-account-test-list))))
     (let ((asked nil))
       (cl-letf (((symbol-function 'y-or-n-p)
                  (lambda (prompt) (setq asked (append asked (list prompt))) ,yes)))
         (neoment-account-test-open)
         ,@body))))

(ert-deftest neoment-account-emails-remove ()
  (neoment-account-test-remove
      (list (cons "/capabilities" (neoment-account-test-caps))
            (cons "/3pid/delete" '(:ok nil)))
      t
    (neoment-account-test-goto "old@example.org")
    (execute-kbd-macro "d")
    (should (equal asked '("Remove the email old@example.org? ")))
    (let ((requests (neoment-test-requests-to "/3pid/delete")))
      (should (= (length requests) 1))
      (should (equal (neoment-account-test-body (car requests))
                     "{\"medium\":\"email\",\"address\":\"old@example.org\"}")))
    (should (neoment-test-message-p "Email old@example.org removed"))
    (should (= (length (neoment-account-test-list-requests)) 2))))

(ert-deftest neoment-account-emails-remove-declined ()
  (neoment-account-test-remove
      (list (cons "/capabilities" (neoment-account-test-caps)))
      nil
    (neoment-account-test-goto "old@example.org")
    (neoment-account-emails-remove)
    (should (neoment-test-message-p "Operation canceled"))
    (should-not (neoment-test-requests-to "/3pid/delete"))))

(ert-deftest neoment-account-emails-remove-failure ()
  (neoment-account-test-remove
      (list (cons "/capabilities" (neoment-account-test-caps))
            (cons "/3pid/delete" '(:error (:status 500))))
      t
    (neoment-account-test-goto "old@example.org")
    (neoment-account-emails-remove)
    (should (neoment-test-message-p "Could not remove old@example.org: HTTP 500"))
    (should (= (length (neoment-account-test-list-requests)) 1))))

(ert-deftest neoment-account-emails-remove-session-expired ()
  (neoment-account-test-remove
      (list (cons "/capabilities" (neoment-account-test-caps))
            (cons "/3pid/delete"
                  '(:error (:status 401 :errcode "M_UNKNOWN_TOKEN" :error "Unknown token"))))
      t
    (let ((neoment-http-unknown-token-function
           (lambda (_client _err _token _retry give-up)
             (neoment-auth-session-expired)
             (funcall give-up))))
      (neoment-account-test-goto "old@example.org")
      (neoment-account-emails-remove)
      (should-not (seq-some (lambda (m) (string-search "Could not remove" m))
                            neoment-test--messages))
      (should (equal (car (last neoment-test--messages))
                     "[Neoment] Session expired, please log in again")))))

(ert-deftest neoment-account-emails-remove-phone ()
  (neoment-account-test-remove nil t
    (neoment-account-test-goto "15551234567")
    (neoment-account-emails-remove)
    (should (neoment-test-message-p "Phone numbers cannot be changed here"))
    (should-not asked)
    (should (= (length neoment-test--requests) 1))))

(ert-deftest neoment-account-emails-remove-no-line ()
  (neoment-account-test
      (neoment-account-test-handler (cons "/account/3pid" '(:ok ((threepids)))))
    (neoment-account-test-open)
    (neoment-account-emails-remove)
    (should (neoment-test-message-p "No email address on this line"))
    (should (= (length neoment-test--requests) 1))))

(ert-deftest neoment-account-emails-remove-disabled ()
  (neoment-account-test-remove
      (list (cons "/capabilities" (neoment-account-test-caps 'm.3pid_changes :false)))
      t
    (neoment-account-test-goto "old@example.org")
    (neoment-account-emails-remove)
    (should (neoment-test-message-p
             "The server does not allow changing email addresses here"))
    (should-not asked)
    (should-not (neoment-test-requests-to "/3pid/delete"))))

(ert-deftest neoment-account-emails-commands-outside-buffer ()
  (with-temp-buffer
    (dolist (command '(neoment-account-emails-add neoment-account-emails-remove
                       neoment-account-emails-refresh))
      (should-error (funcall command) :type 'user-error))))

;;;; Wiring

(ert-deftest neoment-account-menu-and-subcommands ()
  (let ((suffix (transient-get-suffix 'neoment-menu "A")))
    (should suffix)
    (should (member "Account" (flatten-tree suffix)))
    (should (eq (cadr (memq :command (flatten-tree suffix))) 'neoment-account-menu)))
  (dolist (entry '(("p" . neoment-account-change-password)
                   ("e" . neoment-account-emails)
                   ("o" . neoment-account-open-page)
                   ("X" . neoment-account-deactivate)))
    (let ((suffix (transient-get-suffix 'neoment-account-menu (car entry))))
      (should (eq (cadr (memq :command (flatten-tree suffix))) (cdr entry)))))
  (should (eq (cadr (memq :if (flatten-tree
                                (transient-get-suffix 'neoment-account-menu "o"))))
              'neoment-auth-oauth-session-p))
  (dolist (entry '(("change_password" . neoment-account-change-password)
                   ("account_emails" . neoment-account-emails)
                   ("deactivate_account" . neoment-account-deactivate)
                   ("account_page" . neoment-account-open-page)))
    (should (eq (cdr (assoc (car entry) neoment-subcommands)) (cdr entry))))
  (let ((called nil))
    (cl-letf (((symbol-function 'neoment-account-emails)
               (lambda () (interactive) (setq called t)))
              ((symbol-function 'neoment--init) #'ignore))
      (neoment-command "account_emails"))
    (should called)))

(ert-deftest neoment-account-menu-page-hidden ()
  ;; The `o' suffix is only offered on an OAuth session.
  (let ((predicate (cadr (memq :if (flatten-tree
                                    (transient-get-suffix 'neoment-account-menu "o"))))))
    (neoment-account-test (lambda (_) (error "No request expected"))
      (should-not (funcall predicate))
      (setf (neoment-client-refresh neoment--client) '(:kind "password"))
      (should-not (funcall predicate))
      (setf (neoment-client-refresh neoment--client) '(:kind "oauth"))
      (should (funcall predicate)))))

(ert-deftest neoment-account-menu-runs-command ()
  (let ((called nil))
    (cl-letf (((symbol-function 'neoment-account-change-password)
               (lambda () (interactive) (setq called t))))
      (call-interactively
       (cadr (memq :command (flatten-tree
                             (transient-get-suffix 'neoment-account-menu "p"))))))
    (should called)))

(ert-deftest neoment-account-autoloaded ()
  (with-temp-buffer
    (insert-file-contents (locate-library "neoment-account.el"))
    (dolist (command '("neoment-account-change-password" "neoment-account-deactivate"
                       "neoment-account-emails" "neoment-account-open-page"))
      (goto-char (point-min))
      (should (search-forward (format ";;;###autoload\n(defun %s ()" command) nil t)))
    (goto-char (point-min))
    (should (search-forward
             ";;;###autoload (autoload 'neoment-account-menu \"neoment-account\" nil t)"
             nil t))))

(provide 'neoment-account-test)
;;; neoment-account-test.el ends here

;;; neoment-devices-test.el --- Tests for the sessions buffer  -*- lexical-binding: t; -*-

;;; Commentary:

;; The devices endpoints, the account management metadata, the
;; User-Interactive Auth helper and the sessions buffer.

;;; Code:

(require 'test-helper)
(require 'neoment)

(defconst neoment-devices-test-current "emacs-matrix-client"
  "Device id of the test client.")

(defmacro neoment-devices-test (handler &rest body)
  "Run BODY with a client @me:s, captured messages and HTTP HANDLER.
Deferred functions run at once, SSH variables are unset and the
sessions buffer left by BODY is killed."
  (declare (indent 1))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (process-environment (copy-sequence process-environment)))
         (setenv "SSH_CONNECTION" nil)
         (setenv "SSH_TTY" nil)
         (neoment-test-new-client)
         (cl-letf (((symbol-function 'neoment--defer)
                    (lambda (f &rest args) (apply f args))))
           (neoment-test-with-http ,handler
             (save-window-excursion
               (unwind-protect (progn ,@body)
                 (when (get-buffer neoment-devices-buffer-name)
                   (kill-buffer neoment-devices-buffer-name))))))))))

(defun neoment-devices-test-device (id &optional name ts ip)
  "Return a device alist for ID with NAME, last seen TS and IP."
  `((device_id . ,id)
    ,@(and name `((display_name . ,name)))
    ,@(and ts `((last_seen_ts . ,ts)))
    ,@(and ip `((last_seen_ip . ,ip)))))

(defun neoment-devices-test-ts (date)
  "Return the time DATE (\"YYYY-MM-DD\") at noon UTC in milliseconds."
  (* 1000 (truncate (float-time (date-to-time (concat date "T12:00:00Z"))))))

(defun neoment-devices-test-list ()
  "Return the standard device list: OLD, current, NEW and NONE."
  (list (neoment-devices-test-device "OLD" "Old" (neoment-devices-test-ts "2026-01-01")
                                     "10.0.0.2")
        (neoment-devices-test-device neoment-devices-test-current "Emacs"
                                     (neoment-devices-test-ts "2026-06-01"))
        (neoment-devices-test-device "NEW" "New" (neoment-devices-test-ts "2026-12-01")
                                     "10.0.0.3")
        (neoment-devices-test-device "NONE")))

(defun neoment-devices-test-list-ok (&optional devices)
  "Return a successful GET /devices result with DEVICES."
  (list :ok `((devices . ,(or devices (neoment-devices-test-list))))))

(defun neoment-devices-test-ids (text)
  "Return the device ids of the lines of TEXT, in order."
  (let ((ids nil) (pos 0))
    (dolist (line (split-string text "\n"))
      (push (get-text-property pos 'neoment-device text) ids)
      (setq pos (+ pos (length line) 1)))
    (delq nil (nreverse ids))))

(defun neoment-devices-test-line (text id)
  "Return the line of TEXT carrying the device ID, without properties."
  (let ((pos 0) found)
    (dolist (line (split-string text "\n"))
      (when (equal (get-text-property pos 'neoment-device text) id)
        (setq found (substring-no-properties line)))
      (setq pos (+ pos (length line) 1)))
    found))

(defun neoment-devices-test-handler (&rest results)
  "Return a handler: GET /devices gets a list, others pop RESULTS.
When RESULTS is empty other requests stay pending."
  (lambda (args)
    (if (and (eq (plist-get args :method) 'get)
             (string-suffix-p "/_matrix/client/v3/devices" (plist-get args :url)))
        (neoment-devices-test-list-ok)
      (if results (pop results) 'pending))))

(defun neoment-devices-test-open ()
  "Open the sessions buffer, make it current and return it."
  (let ((buffer (neoment-devices)))
    (set-buffer buffer)
    buffer))

(defun neoment-devices-test-goto (id)
  "Move point to the line of the device ID."
  (goto-char (point-min))
  (while (and (not (equal (get-text-property (point) 'neoment-device) id))
              (zerop (forward-line 1))))
  (should (equal (get-text-property (point) 'neoment-device) id)))

(defun neoment-devices-test-requests (fragment)
  "Return the captured requests whose URL contains FRAGMENT."
  (seq-filter (lambda (r) (string-search fragment (plist-get r :url)))
              neoment-test--requests))

(defun neoment-devices-test-body (request)
  "Return the JSON body of REQUEST, encoded."
  (neoment-json-encode (plist-get request :json)))

(defun neoment-devices-test-401 (&rest props)
  "Return a UIA 401 error result.
PROPS keys: :flows (list of stage lists), :completed, :session and
:errcode."
  (let ((data `((flows . ,(mapcar (lambda (stages) `((stages . ,stages)))
                                  (plist-get props :flows)))
                (completed . ,(plist-get props :completed))
                (session . ,(or (plist-get props :session) "S")))))
    (list :error (list :status 401 :errcode (plist-get props :errcode)
                       :error (and (plist-get props :errcode) "Invalid password")
                       :data data))))

;;;; Endpoints

(ert-deftest neoment-devices-api-devices ()
  (neoment-devices-test (lambda (_) '(:ok ((devices))))
    (let (result)
      (neoment-api-devices (lambda (r) (setq result r)))
      (should (equal result '(:ok ((devices)))))
      (let ((request (car neoment-test--requests)))
        (should (eq (plist-get request :method) 'get))
        (should (equal (plist-get request :url)
                       "https://hs.example/_matrix/client/v3/devices"))))))

(ert-deftest neoment-devices-api-rename ()
  (neoment-devices-test (lambda (_) '(:ok nil))
    (neoment-api-rename-device "A/B:c" "Work" #'ignore)
    (let ((request (car neoment-test--requests)))
      (should (eq (plist-get request :method) 'put))
      (should (equal (plist-get request :url)
                     "https://hs.example/_matrix/client/v3/devices/A%2FB%3Ac"))
      (should (equal (neoment-devices-test-body request)
                     "{\"display_name\":\"Work\"}")))))

;;;; Account management metadata

(defun neoment-devices-test-metadata (data)
  "Return what `neoment-auth-get-account-management' gives for DATA."
  (let ((got 'unset))
    (neoment-test-with-http (lambda (_) data)
      (neoment-auth-get-account-management "https://hs.example"
                                           (lambda (info) (setq got info)))
      (should (equal (neoment-test-request-urls)
                     '("https://hs.example/_matrix/client/v1/auth_metadata")))
      (should (eql (plist-get (car neoment-test--requests) :connect-timeout) 5))
      (should (eql (plist-get (car neoment-test--requests) :timeout) 10)))
    got))

(ert-deftest neoment-devices-account-management-metadata ()
  (should (equal (neoment-devices-test-metadata
                  '(:ok ((account_management_uri . "https://auth.example/account")
                         (account_management_actions_supported
                          . ("org.matrix.session_end" 3 "org.matrix.sessions_list")))))
                 '(:uri "https://auth.example/account"
                        :actions ("org.matrix.session_end" "org.matrix.sessions_list"))))
  (should (equal (neoment-devices-test-metadata
                  '(:ok ((account_management_uri . "https://auth.example/account"))))
                 '(:uri "https://auth.example/account" :actions nil)))
  (should-not (neoment-devices-test-metadata '(:ok ((issuer . "https://auth.example/")))))
  (should-not (neoment-devices-test-metadata
               '(:ok ((account_management_uri . "javascript:alert(1)")))))
  (should (equal (neoment-devices-test-metadata '(:error (:status 404)))
                 '(:error "HTTP 404")))
  (should (equal (neoment-devices-test-metadata
                  '(:error (:error "Could not connect" :network t)))
                 '(:error "Could not connect"))))

(ert-deftest neoment-devices-account-management-url ()
  (should (equal (neoment-auth-account-management-url
                  "https://a.example/account" "org.matrix.session_end" "A B")
                 "https://a.example/account?action=org.matrix.session_end&device_id=A%20B"))
  (should (equal (neoment-auth-account-management-url
                  "https://a.example/account?x=1" "org.matrix.sessions_list")
                 "https://a.example/account?x=1&action=org.matrix.sessions_list"))
  (should (equal (neoment-auth-account-management-url "https://a.example/" nil)
                 "https://a.example/"))
  ;; The query goes before the fragment.
  (should (equal (neoment-auth-account-management-url
                  "https://a.example/account#/sessions" "org.matrix.devices_list")
                 "https://a.example/account?action=org.matrix.devices_list#/sessions"))
  (should (equal (neoment-auth-account-management-url
                  "https://a.example/account?x=1#top" "org.matrix.device_view" "D")
                 "https://a.example/account?x=1&action=org.matrix.device_view&device_id=D#top")))

;;;; User-Interactive Auth

(defmacro neoment-devices-test-uia (results &rest body)
  "Run BODY with requests answered by RESULTS in order.
`stage-calls' holds the arguments of each stubbed stage call, and
`stage' is the function the stub runs (default: continue with
`((session . SESSION))').  `result' holds the final result."
  (declare (indent 1))
  `(let* ((results ,results)
          (stage-calls nil)
          (stage (lambda (session continue _cancel)
                   (funcall continue `((session . ,session)))))
          (result 'unset)
          (neoment-uia-stage-functions
           `(("m.login.password" . ,(lambda (&rest args)
                                      (push (cons "m.login.password" args) stage-calls)
                                      (apply stage args)))
             ("m.login.sso" . ,(lambda (&rest args)
                                 (push (cons "m.login.sso" args) stage-calls)
                                 (apply stage args))))))
     (ignore stage)
     (neoment-devices-test (lambda (_) (if results (pop results) 'pending))
       ,@body)))

(defun neoment-devices-test-run-uia (setter)
  "Send a delete_devices request through UIA; SETTER gets the result."
  (neoment-uia-request 'post "/_matrix/client/v3/delete_devices"
                       '((devices . ["A"])) setter))

(ert-deftest neoment-uia-success-without-prompt ()
  (neoment-devices-test-uia (list '(:ok nil))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal result '(:ok nil)))
    (should-not stage-calls)
    (should (= (length neoment-test--requests) 1))
    (should (equal (neoment-devices-test-body (car neoment-test--requests))
                   "{\"devices\":[\"A\"]}"))))

(ert-deftest neoment-uia-plain-error ()
  (neoment-devices-test-uia (list '(:error (:status 403 :errcode "M_FORBIDDEN"
                                                    :error "No" :data ((errcode . "M_FORBIDDEN")))))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal (plist-get (plist-get result :error) :status) 403))
    (should-not stage-calls)
    (should (= (length neoment-test--requests) 1))))

(ert-deftest neoment-uia-resends-with-session ()
  (neoment-devices-test-uia (list (neoment-devices-test-401 :flows '(("m.login.password")))
                                  '(:ok nil))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal result '(:ok nil)))
    (should (= (length stage-calls) 1))
    (should (= (length neoment-test--requests) 2))
    (should (equal (neoment-devices-test-body (cadr neoment-test--requests))
                   "{\"devices\":[\"A\"],\"auth\":{\"session\":\"S\"}}"))))

(ert-deftest neoment-uia-unsupported-stages ()
  (neoment-devices-test-uia (list (neoment-devices-test-401
                                   :flows '(("m.login.email.identity")
                                            ("m.login.recaptcha" "m.login.password"))))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal (plist-get (plist-get result :error) :error)
                   "The server asks for an authentication this client does not support: m.login.email.identity, m.login.recaptcha, m.login.password"))
    (should-not stage-calls)
    (should (= (length neoment-test--requests) 1))))

(defmacro neoment-devices-test-picking (answer &rest body)
  "Run BODY with `completing-read' evaluating ANSWER.
`picks' holds the (PROMPT COLLECTION REQUIRE-MATCH DEFAULT) of each
call; in ANSWER, `default' is the default offered."
  (declare (indent 1))
  `(let ((picks nil))
     (cl-letf (((symbol-function 'completing-read)
                (lambda (prompt collection &optional _pred require-match _initial _hist
                                default &rest _)
                  (push (list prompt (mapcar #'car collection) require-match default)
                        picks)
                  (ignore default)
                  ,answer)))
       ,@body)))

(ert-deftest neoment-uia-single-flow-no-choice ()
  (neoment-devices-test-uia (list (neoment-devices-test-401
                                   :flows '(("m.login.recaptcha") ("m.login.password")
                                            ("m.login.password" "m.login.sso")))
                                  '(:ok nil))
    (neoment-devices-test-picking (error "Should not ask")
      (neoment-devices-test-run-uia (lambda (r) (setq result r)))
      (should-not picks)
      (should (equal (mapcar #'car stage-calls) '("m.login.password")))
      (should (equal result '(:ok nil))))))

(ert-deftest neoment-uia-choose-between-flows ()
  (neoment-devices-test-uia (list (neoment-devices-test-401
                                   :flows '(("m.login.recaptcha") ("m.login.sso")
                                            ("m.login.password")))
                                  '(:ok nil))
    (neoment-devices-test-picking "Password"
      (neoment-devices-test-run-uia (lambda (r) (setq result r)))
      (should (equal picks '(("Authenticate with: " ("Single Sign-On" "Password")
                              t "Single Sign-On"))))
      (should (equal (mapcar #'car stage-calls) '("m.login.password")))
      (should (equal result '(:ok nil))))))

(ert-deftest neoment-uia-choose-default-first ()
  (neoment-devices-test-uia (list (neoment-devices-test-401
                                   :flows '(("m.login.sso") ("m.login.password")))
                                  '(:ok nil))
    (neoment-devices-test-picking default
      (neoment-devices-test-run-uia (lambda (r) (setq result r)))
      (should (equal (mapcar #'car stage-calls) '("m.login.sso"))))))

(ert-deftest neoment-uia-choose-quit-cancels ()
  (neoment-devices-test-uia (list (neoment-devices-test-401
                                   :flows '(("m.login.sso") ("m.login.password"))))
    (neoment-devices-test-picking (signal 'quit nil)
      (neoment-devices-test-run-uia (lambda (r) (setq result r)))
      (should (equal result neoment-uia-canceled))
      (should-not stage-calls)
      (should (= (length neoment-test--requests) 1)))))

(ert-deftest neoment-uia-wrong-password ()
  (neoment-devices-test-uia (list (neoment-devices-test-401 :flows '(("m.login.password")))
                                  (neoment-devices-test-401 :flows '(("m.login.password"))
                                                            :errcode "M_FORBIDDEN"))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal (plist-get (plist-get result :error) :errcode) "M_FORBIDDEN"))
    (should (= (length stage-calls) 1))
    (should (= (length neoment-test--requests) 2))))

(ert-deftest neoment-uia-no-progress ()
  (neoment-devices-test-uia (list (neoment-devices-test-401 :flows '(("m.login.sso")))
                                  (neoment-devices-test-401 :flows '(("m.login.sso"))))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal (plist-get (plist-get result :error) :error)
                   "Authentication was not completed"))
    (should (= (length stage-calls) 1))
    (should (= (length neoment-test--requests) 2))))

(ert-deftest neoment-uia-two-stages ()
  (neoment-devices-test-uia (list (neoment-devices-test-401
                                   :flows '(("m.login.password" "m.login.sso")))
                                  (neoment-devices-test-401
                                   :flows '(("m.login.password" "m.login.sso"))
                                   :completed '("m.login.password"))
                                  '(:ok nil))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal result '(:ok nil)))
    (should (equal (mapcar #'car (reverse stage-calls))
                   '("m.login.password" "m.login.sso")))))

(ert-deftest neoment-uia-client-reset-drops-round ()
  (neoment-devices-test-uia (list (neoment-devices-test-401 :flows '(("m.login.sso"))))
    (setq stage #'ignore)
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (= (length stage-calls) 1))
    (neoment-test-new-client)
    ;; The continuation the stage received resends nothing now.
    (funcall (nth 2 (car stage-calls)) '((session . "S")))
    (should (= (length neoment-test--requests) 1))
    (should (eq result 'unset))))

(ert-deftest neoment-uia-client-reset-before-stage ()
  (let ((deferred nil))
    (neoment-devices-test-uia (list (neoment-devices-test-401 :flows '(("m.login.sso"))))
      (cl-letf (((symbol-function 'neoment--defer)
                 (lambda (f &rest args) (push (cons f args) deferred))))
        (neoment-devices-test-run-uia (lambda (r) (setq result r)))
        (neoment-test-new-client)
        (dolist (d deferred) (apply (car d) (cdr d)))
        (should-not stage-calls)
        (should (= (length neoment-test--requests) 1))))))

;;;; Password stage

(defmacro neoment-devices-test-password (password results &rest body)
  "Run BODY with `read-passwd' answering PASSWORD and requests RESULTS.
`prompts' holds the prompts and `result' the final result."
  (declare (indent 2))
  `(let ((results ,results) (prompts nil) (result 'unset))
     (neoment-devices-test (lambda (_) (if results (pop results) 'pending))
       (cl-letf (((symbol-function 'read-passwd)
                  (lambda (prompt &rest _) (push prompt prompts) ,password)))
         ,@body))))

(ert-deftest neoment-uia-password-body-and-cleared ()
  (let ((typed (copy-sequence "secret")))
    (neoment-devices-test-password typed
        (list (neoment-devices-test-401 :flows '(("m.login.password"))) '(:ok nil))
      (neoment-devices-test-run-uia (lambda (r) (setq result r)))
      (should (equal prompts '("Password for @me:s: ")))
      (should (equal result '(:ok nil)))
      (should (= (length neoment-test--requests) 2))
      (should (equal (neoment-devices-test-body (cadr neoment-test--requests))
                     (concat "{\"devices\":[\"A\"],\"auth\":{\"type\":\"m.login.password\","
                             "\"identifier\":{\"type\":\"m.id.user\",\"user\":\"@me:s\"},"
                             "\"password\":\"\\u0000\\u0000\\u0000\\u0000\\u0000\\u0000\","
                             "\"session\":\"S\"}}")))
      (should (equal typed (make-string 6 0)))
      (should-not (seq-some (lambda (m) (string-search "secret" m))
                            neoment-test--messages)))))

(ert-deftest neoment-uia-password-sent-once ()
  ;; The body is captured when the request is sent, before clearing.
  (let ((bodies nil) (results (list (neoment-devices-test-401 :flows '(("m.login.password")))
                                    '(:ok nil))))
    (neoment-devices-test (lambda (args)
                            (push (neoment-devices-test-body args) bodies)
                            (pop results))
      (cl-letf (((symbol-function 'read-passwd) (lambda (&rest _) (copy-sequence "secret"))))
        (neoment-devices-test-run-uia #'ignore)
        (should (= (seq-count (lambda (b) (string-search "secret" b)) bodies) 1))))))

(ert-deftest neoment-uia-password-empty-cancels ()
  (neoment-devices-test-password ""
      (list (neoment-devices-test-401 :flows '(("m.login.password"))))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal result neoment-uia-canceled))
    (should (= (length neoment-test--requests) 1))))

(ert-deftest neoment-uia-password-quit-cancels ()
  (neoment-devices-test-password (signal 'quit nil)
      (list (neoment-devices-test-401 :flows '(("m.login.password"))))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal result neoment-uia-canceled))
    (should (= (length neoment-test--requests) 1))))

;;;; SSO stage

(defmacro neoment-devices-test-sso (answer results &rest body)
  "Run BODY with `y-or-n-p' answering ANSWER and requests RESULTS.
`browsed' holds the URLs given to `browse-url', `result' the result."
  (declare (indent 2))
  `(let ((results ,results) (browsed nil) (result 'unset))
     (neoment-devices-test (lambda (_) (if results (pop results) 'pending))
       (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) ,answer))
                 ((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed))))
         ,@body))))

(ert-deftest neoment-uia-sso-completed ()
  (neoment-devices-test-sso t
      (list (neoment-devices-test-401 :flows '(("m.login.sso")) :session "S 1") '(:ok nil))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal browsed
                   '("https://hs.example/_matrix/client/v3/auth/m.login.sso/fallback/web?session=S%201")))
    (should (equal result '(:ok nil)))
    (should (equal (neoment-devices-test-body (cadr neoment-test--requests))
                   "{\"devices\":[\"A\"],\"auth\":{\"session\":\"S 1\"}}"))))

(ert-deftest neoment-uia-sso-over-ssh ()
  (let ((kill-ring nil) (kill-ring-yank-pointer nil) (interprogram-cut-function nil))
    (neoment-devices-test-sso t
        (list (neoment-devices-test-401 :flows '(("m.login.sso"))) '(:ok nil))
      (setenv "SSH_CONNECTION" "1.2.3.4 22 5.6.7.8 22")
      (neoment-devices-test-run-uia (lambda (r) (setq result r)))
      (should-not browsed)
      (should (neoment-test-message-p
               (concat "Open this URL in your browser to authenticate (copied to the kill ring):\n"
                       "https://hs.example/_matrix/client/v3/auth/m.login.sso/fallback/web?session=S")))
      (should (equal (car kill-ring)
                     "https://hs.example/_matrix/client/v3/auth/m.login.sso/fallback/web?session=S")))))

(ert-deftest neoment-uia-sso-browser-error ()
  (let ((kill-ring nil) (kill-ring-yank-pointer nil) (interprogram-cut-function nil))
    (neoment-devices-test-sso t
        (list (neoment-devices-test-401 :flows '(("m.login.sso"))) '(:ok nil))
      (cl-letf (((symbol-function 'browse-url) (lambda (&rest _) (error "No browser"))))
        (neoment-devices-test-run-uia (lambda (r) (setq result r))))
      (should (seq-some (lambda (m) (and (string-search "fallback/web?session=S" m)
                                         (string-search "(copied to the kill ring)" m)))
                        neoment-test--messages))
      (should (string-suffix-p "fallback/web?session=S" (car kill-ring)))
      (should (equal result '(:ok nil))))))

(ert-deftest neoment-uia-sso-browser-opened-not-copied ()
  (let ((kill-ring nil) (kill-ring-yank-pointer nil) (interprogram-cut-function nil))
    (neoment-devices-test-sso t
        (list (neoment-devices-test-401 :flows '(("m.login.sso"))) '(:ok nil))
      (neoment-devices-test-run-uia (lambda (r) (setq result r)))
      (should browsed)
      (should-not kill-ring))))

(ert-deftest neoment-uia-sso-declined ()
  (neoment-devices-test-sso nil
      (list (neoment-devices-test-401 :flows '(("m.login.sso"))))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (equal result neoment-uia-canceled))
    (should (= (length neoment-test--requests) 1))))

(ert-deftest neoment-uia-sso-logout-meanwhile ()
  (neoment-devices-test-sso (progn (neoment-test-new-client) t)
      (list (neoment-devices-test-401 :flows '(("m.login.sso"))))
    (neoment-devices-test-run-uia (lambda (r) (setq result r)))
    (should (= (length neoment-test--requests) 1))
    (should (eq result 'unset))))

;;;; Rendering

(ert-deftest neoment-devices-render-order ()
  (let ((text (neoment-devices-render (neoment-devices-test-list)
                                      neoment-devices-test-current nil)))
    (should (equal (neoment-devices-test-ids text)
                   (list neoment-devices-test-current "NEW" "OLD" "NONE")))))

(ert-deftest neoment-devices-render-ties-by-id ()
  (let ((text (neoment-devices-render
               (list (neoment-devices-test-device "B" nil 5)
                     (neoment-devices-test-device "A" nil 5)
                     (neoment-devices-test-device "D")
                     (neoment-devices-test-device "C"))
               "X" nil)))
    (should (equal (neoment-devices-test-ids text) '("A" "B" "C" "D")))))

(ert-deftest neoment-devices-render-line-contents ()
  (let* ((ts (neoment-devices-test-ts "2026-03-04"))
         (text (neoment-devices-render
                (list (neoment-devices-test-device "ABC" "Laptop" ts "10.0.0.1"))
                "X" nil))
         (line (neoment-devices-test-line text "ABC")))
    (should (string-match-p "\\`  Laptop  ABC  " line))
    (should (string-search (format-time-string "%Y-%m-%d %H:%M"
                                               (seconds-to-time (/ ts 1000)))
                           line))
    (should (string-match-p "[0-9]\\{4\\}-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]" line))
    (should (string-suffix-p "10.0.0.1" line))
    (should-not (string-search "(this session)" line))))

(ert-deftest neoment-devices-render-missing-fields ()
  (let ((line (neoment-devices-test-line
               (neoment-devices-render (list (neoment-devices-test-device "ABC")) "X" nil)
               "ABC")))
    (should (string-search "Unnamed session" line))
    (should (string-search "never" line))
    (should (string-suffix-p "-" line))))

(ert-deftest neoment-devices-render-current-label ()
  (let ((text (neoment-devices-render (neoment-devices-test-list)
                                      neoment-devices-test-current nil)))
    (should (string-search "(this session)"
                           (neoment-devices-test-line text neoment-devices-test-current)))
    (should (= (with-temp-buffer
                 (insert text)
                 (how-many "(this session)" (point-min) (point-max)))
               1))))

(ert-deftest neoment-devices-render-mark-and-truncation ()
  (let* ((long (make-string 40 ?x))
         (text (neoment-devices-render
                (list (neoment-devices-test-device "A" long)
                      (neoment-devices-test-device "B" "b"))
                "X" '("B"))))
    (should (string-prefix-p "* " (neoment-devices-test-line text "B")))
    (should (string-prefix-p "  " (neoment-devices-test-line text "A")))
    (should (string-search (concat (make-string 29 ?x) "…")
                           (neoment-devices-test-line text "A")))
    (should-not (string-search (make-string 31 ?x) text))))

(ert-deftest neoment-devices-render-control-characters ()
  (let* ((text (neoment-devices-render
                (list (neoment-devices-test-device "A\nB" "Evil\nname\r\tx" 5 "1.2.3.4\n")
                      (neoment-devices-test-device "C" "\n\n"))
                "X" nil)))
    (should (= (length (split-string text "\n")) 2))
    (should (equal (neoment-devices-test-ids text) '("A\nB" "C")))
    (let ((line (neoment-devices-test-line text "A\nB")))
      (should (string-search "Evil name  x" line))
      (should (string-search "A B" line))
      (should (string-search "1.2.3.4 " line)))
    (should (string-search "Unnamed session" (neoment-devices-test-line text "C")))))

(ert-deftest neoment-devices-render-empty ()
  (should (equal (neoment-devices-render nil "X" nil) "No sessions")))

;;;; Buffer and loads

(ert-deftest neoment-devices-open-sends-request ()
  (neoment-devices-test (neoment-devices-test-handler)
    (neoment-devices-test-open)
    (should (equal (buffer-name) "*neoment: sessions*"))
    (should (eq major-mode 'neoment-devices-mode))
    (should (equal (neoment-test-request-urls)
                   '("https://hs.example/_matrix/client/v3/devices")))
    (should (equal (neoment-devices-test-ids (buffer-string))
                   (list neoment-devices-test-current "NEW" "OLD" "NONE")))
    (should (string-prefix-p "4 sessions — [r] rename" (neoment-devices--header)))
    ;; Opening again reloads.
    (neoment-devices)
    (should (= (length neoment-test--requests) 2))))

(ert-deftest neoment-devices-not-logged-in ()
  (neoment-devices-test (neoment-devices-test-handler)
    (setq neoment--client nil)
    (should-not (neoment-devices))
    (should (neoment-test-message-p "Not logged in"))
    (should-not (get-buffer neoment-devices-buffer-name))))

(ert-deftest neoment-devices-loading-and-failure ()
  (neoment-devices-test (lambda (_) 'pending)
    (neoment-devices-test-open)
    (should (equal (buffer-string) "Loading…"))
    (funcall (plist-get (car neoment-test--requests) :callback)
             '(:error (:status 500)))
    (should (equal (buffer-string)
                   "Could not load sessions: HTTP 500; press g to try again"))
    ;; No misleading count after a failed load.
    (should (string-prefix-p "[r] rename" (neoment-devices--header)))))

(ert-deftest neoment-devices-refresh-keeps-point ()
  (neoment-devices-test (neoment-devices-test-handler)
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NEW")
    (execute-kbd-macro "g")
    (should (= (length neoment-test--requests) 2))
    (should (equal (get-text-property (point) 'neoment-device) "NEW"))))

(ert-deftest neoment-devices-stale-reply ()
  (neoment-devices-test (lambda (_) 'pending)
    (neoment-devices-test-open)
    (neoment-devices-refresh)
    (let ((first (plist-get (nth 0 neoment-test--requests) :callback))
          (second (plist-get (nth 1 neoment-test--requests) :callback)))
      (funcall second (neoment-devices-test-list-ok
                       (list (neoment-devices-test-device "SECOND"))))
      (funcall first (neoment-devices-test-list-ok
                      (list (neoment-devices-test-device "FIRST"))))
      (should (equal (neoment-devices-test-ids (buffer-string)) '("SECOND"))))))

(ert-deftest neoment-devices-reply-after-kill ()
  (neoment-devices-test (lambda (_) 'pending)
    (let ((buffer (neoment-devices)))
      (kill-buffer buffer)
      (funcall (plist-get (car neoment-test--requests) :callback)
               (neoment-devices-test-list-ok))
      (should-not (get-buffer neoment-devices-buffer-name))
      (should-not neoment-test--messages))))

(ert-deftest neoment-devices-client-reset-clears-buffer ()
  (neoment-devices-test (lambda (_) 'pending)
    (neoment-devices-test-open)
    (let ((pending (plist-get (car neoment-test--requests) :callback)))
      (funcall pending (neoment-devices-test-list-ok))
      (neoment-devices-refresh)
      (setq pending (plist-get (cadr neoment-test--requests) :callback))
      (neoment-devices-test-goto "NEW")
      (neoment-devices-mark)
      (should neoment-devices--marked)
      ;; Logout or account switch.
      (neoment-client-reset "https://hs.example")
      (should-not neoment-devices--devices)
      (should-not neoment-devices--marked)
      (should (equal (buffer-string) "Not logged in"))
      (should (string-prefix-p "[r] rename" (neoment-devices--header)))
      ;; The reply of the previous account's load is dropped.
      (funcall pending (neoment-devices-test-list-ok))
      (should (equal (buffer-string) "Not logged in"))
      ;; Nothing to act on: d and x send nothing.
      (let ((asked nil))
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (setq asked t) t)))
          (neoment-devices-delete)
          (neoment-devices-delete-marked))
        (should-not asked))
      (should-not (neoment-devices-test-requests "/delete_devices"))
      ;; g sends nothing while logged out.
      (neoment-devices-refresh)
      (should (= (length neoment-test--requests) 2))
      (should (equal (buffer-string) "Not logged in")))))

(ert-deftest neoment-devices-client-reset-without-buffer ()
  (neoment-devices-test (lambda (_) 'pending)
    (neoment-client-reset "https://hs.example")
    (should-not (get-buffer neoment-devices-buffer-name))))

(ert-deftest neoment-devices-marks-pruned ()
  (let ((lists (list (neoment-devices-test-list)
                     (list (neoment-devices-test-device "NEW")))))
    (neoment-devices-test (lambda (_) (neoment-devices-test-list-ok (pop lists)))
      (neoment-devices-test-open)
      (setq neoment-devices--marked '("OLD" "NEW"))
      (neoment-devices-refresh)
      (should (equal neoment-devices--marked '("NEW"))))))

;;;; Marks

(ert-deftest neoment-devices-mark-and-move ()
  (neoment-devices-test (neoment-devices-test-handler)
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NEW")
    (execute-kbd-macro "m")
    (should (equal neoment-devices--marked '("NEW")))
    (should (equal (get-text-property (point) 'neoment-device) "OLD"))
    (neoment-devices-test-goto "NEW")
    (should (string-prefix-p "* " (neoment-test-display-current-line)))
    (execute-kbd-macro "u")
    (should-not neoment-devices--marked)
    (should (equal (get-text-property (point) 'neoment-device) "OLD"))
    (neoment-devices-test-goto "NEW")
    (should (string-prefix-p "  " (neoment-test-display-current-line)))))

(ert-deftest neoment-devices-unmark ()
  (neoment-devices-test (neoment-devices-test-handler)
    (neoment-devices-test-open)
    (setq neoment-devices--marked '("NEW" "OLD"))
    (neoment-devices--render-buffer)
    (neoment-devices-test-goto "NEW")
    (should (string-prefix-p "* " (neoment-test-display-current-line)))
    (execute-kbd-macro "u")
    (should (equal neoment-devices--marked '("OLD")))
    (should (equal (get-text-property (point) 'neoment-device) "OLD"))
    (neoment-devices-test-goto "NEW")
    (should (string-prefix-p "  " (neoment-test-display-current-line)))
    (neoment-devices-test-goto "OLD")
    (should (string-prefix-p "* " (neoment-test-display-current-line)))
    ;; Unmarking an unmarked line changes nothing and still moves.
    (neoment-devices-test-goto "NEW")
    (execute-kbd-macro "u")
    (should (equal neoment-devices--marked '("OLD")))
    (should (equal (get-text-property (point) 'neoment-device) "OLD"))))

(ert-deftest neoment-devices-mark-current ()
  (neoment-devices-test (neoment-devices-test-handler)
    (neoment-devices-test-open)
    (neoment-devices-test-goto neoment-devices-test-current)
    (neoment-devices-mark)
    (should-not neoment-devices--marked)
    (should (neoment-test-message-p "The current session cannot be marked"))))

(ert-deftest neoment-devices-off-session-line ()
  (neoment-devices-test (lambda (_) 'pending)
    (neoment-devices-test-open)
    (let ((asked nil))
      (cl-letf (((symbol-function 'read-string) (lambda (&rest _) (setq asked t) "x"))
                ((symbol-function 'y-or-n-p) (lambda (&rest _) (setq asked t) t)))
        (dolist (command '(neoment-devices-mark neoment-devices-unmark
                                                neoment-devices-rename neoment-devices-delete))
          (setq neoment-test--messages nil)
          (funcall command)
          (should (neoment-test-message-p "No session on this line"))))
      (should-not asked)
      (should (= (length neoment-test--requests) 1)))))

(ert-deftest neoment-devices-keymap ()
  (dolist (pair '(("r" . neoment-devices-rename) ("d" . neoment-devices-delete)
                  ("m" . neoment-devices-mark) ("u" . neoment-devices-unmark)
                  ("x" . neoment-devices-delete-marked) ("g" . neoment-devices-refresh)
                  ("q" . quit-window) ("n" . next-line) ("p" . previous-line)
                  ("?" . describe-mode)))
    (should (eq (keymap-lookup neoment-devices-mode-map (car pair)) (cdr pair)))))

;;;; Rename

(ert-deftest neoment-devices-rename ()
  (neoment-devices-test (neoment-devices-test-handler '(:ok nil))
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NEW")
    (let (prompt initial)
      (cl-letf (((symbol-function 'read-string)
                 (lambda (p &optional i &rest _) (setq prompt p initial i) "Work laptop")))
        (neoment-devices-rename))
      (should (equal prompt "New name for NEW: "))
      (should (equal initial "New")))
    (let ((put (car (neoment-devices-test-requests "/devices/NEW"))))
      (should (eq (plist-get put :method) 'put))
      (should (equal (neoment-devices-test-body put) "{\"display_name\":\"Work laptop\"}")))
    (should (neoment-test-message-p "Session renamed"))
    ;; Initial load, rename, reload.
    (should (= (length neoment-test--requests) 3))))

(ert-deftest neoment-devices-rename-empty ()
  (neoment-devices-test (neoment-devices-test-handler)
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NEW")
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "  ")))
      (neoment-devices-rename))
    (should (neoment-test-message-p "Operation canceled"))
    (should (= (length neoment-test--requests) 1))))

(ert-deftest neoment-devices-rename-failure ()
  (neoment-devices-test (neoment-devices-test-handler
                         '(:error (:status 400 :errcode "M_UNKNOWN" :error "Bad")))
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NEW")
    (let ((asked nil))
      (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "X"))
                ((symbol-function 'y-or-n-p) (lambda (&rest _) (setq asked t) nil)))
        (neoment-devices-rename))
      (should (neoment-test-message-p "Could not rename the session: Bad"))
      (should-not asked))))

(ert-deftest neoment-devices-rename-refused-on-oauth ()
  (neoment-devices-test
      (neoment-devices-test-handler
       '(:error (:status 400 :errcode "M_UNRECOGNIZED" :error "Unrecognized"))
       '(:ok ((account_management_uri . "https://auth.example/account")
              (account_management_actions_supported . ("org.matrix.sessions_list")))))
    (setf (neoment-client-refresh neoment--client) '(:kind "oauth"))
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NEW")
    (let ((asked nil) (browsed nil))
      (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "X"))
                ((symbol-function 'y-or-n-p) (lambda (p &rest _) (setq asked p) t))
                ((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed))))
        (neoment-devices-rename))
      (should (neoment-test-message-p "Could not rename the session: Unrecognized"))
      (should (equal asked "Open the account page? "))
      (should (equal browsed
                     '("https://auth.example/account?action=org.matrix.sessions_list"))))))

(defun neoment-devices-test-rename-oauth (actions)
  "Return the URL opened when renaming NEW fails on OAuth with ACTIONS."
  (let ((browsed nil))
    (neoment-devices-test
        (neoment-devices-test-handler
         '(:error (:status 400 :errcode "M_UNRECOGNIZED" :error "Unrecognized"))
         `(:ok ((account_management_uri . "https://auth.example/account")
                (account_management_actions_supported . ,actions))))
      (setf (neoment-client-refresh neoment--client) '(:kind "oauth"))
      (neoment-devices-test-open)
      (neoment-devices-test-goto "NEW")
      (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "X"))
                ((symbol-function 'y-or-n-p) (lambda (&rest _) t))
                ((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed))))
        (neoment-devices-rename))
      (should (neoment-test-message-p
               "Rename the session on the page that opened, then press g to refresh")))
    (car browsed)))

(ert-deftest neoment-devices-rename-oauth-actions ()
  (should (equal (neoment-devices-test-rename-oauth
                  '("org.matrix.session_view" "org.matrix.device_view"
                    "org.matrix.devices_list"))
                 "https://auth.example/account?action=org.matrix.device_view&device_id=NEW"))
  (should (equal (neoment-devices-test-rename-oauth
                  '("org.matrix.session_view" "org.matrix.sessions_list"))
                 "https://auth.example/account?action=org.matrix.session_view&device_id=NEW"))
  (should (equal (neoment-devices-test-rename-oauth
                  '("org.matrix.sessions_list" "org.matrix.devices_list"))
                 "https://auth.example/account?action=org.matrix.devices_list"))
  (should (equal (neoment-devices-test-rename-oauth nil)
                 "https://auth.example/account")))

;;;; Log out

(ert-deftest neoment-devices-delete-confirmed ()
  (neoment-devices-test (neoment-devices-test-handler '(:ok nil))
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NEW")
    (let (prompt)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (p &rest _) (setq prompt p) t)))
        (neoment-devices-delete))
      (should (equal prompt "Log out the session New (NEW)? ")))
    (let ((requests (neoment-devices-test-requests "/delete_devices")))
      (should (= (length requests) 1))
      (should (eq (plist-get (car requests) :method) 'post))
      (should (equal (neoment-devices-test-body (car requests)) "{\"devices\":[\"NEW\"]}")))
    (should (neoment-test-message-p "Session logged out"))
    (should (= (length (neoment-devices-test-requests "/v3/devices")) 2))))

(ert-deftest neoment-devices-delete-point-when-gone ()
  (let ((lists (list (neoment-devices-test-list)
                     (seq-remove (lambda (d) (equal (alist-get 'device_id d) "NEW"))
                                 (neoment-devices-test-list)))))
    (neoment-devices-test
        (lambda (args)
          (if (string-suffix-p "/v3/devices" (plist-get args :url))
              (neoment-devices-test-list-ok (pop lists))
            '(:ok nil)))
      (neoment-devices-test-open)
      (neoment-devices-test-goto "NEW")
      (should (= (line-number-at-pos) 2))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
        (execute-kbd-macro "d"))
      (should (neoment-test-message-p "Session logged out"))
      (should (equal (neoment-devices-test-ids (buffer-string))
                     (list neoment-devices-test-current "OLD" "NONE")))
      ;; NEW is gone: point stays on the same line number.
      (should (= (line-number-at-pos) 2))
      (should (equal (get-text-property (point) 'neoment-device) "OLD")))))

(ert-deftest neoment-devices-delete-declined ()
  (neoment-devices-test (neoment-devices-test-handler '(:ok nil))
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NEW")
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) nil)))
      (neoment-devices-delete))
    (should (neoment-test-message-p "Operation canceled"))
    (should-not (neoment-devices-test-requests "/delete_devices"))))

(ert-deftest neoment-devices-delete-current ()
  (neoment-devices-test (neoment-devices-test-handler '(:ok nil))
    (neoment-devices-test-open)
    (neoment-devices-test-goto neoment-devices-test-current)
    (let ((asked nil))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (setq asked t) t)))
        (neoment-devices-delete))
      (should-not asked))
    (should (neoment-test-message-p
             "This is the current session; use neoment-logout to log it out"))
    (should-not (neoment-devices-test-requests "/delete_devices"))))

(ert-deftest neoment-devices-delete-failure ()
  (neoment-devices-test (neoment-devices-test-handler
                         '(:error (:status 500)))
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NEW")
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
      (neoment-devices-delete))
    (should (neoment-test-message-p "Could not log out the session: HTTP 500"))))

(ert-deftest neoment-devices-delete-two-marked ()
  (neoment-devices-test (neoment-devices-test-handler '(:ok nil))
    (neoment-devices-test-open)
    (neoment-devices-test-goto "NONE")
    (neoment-devices-mark)
    (neoment-devices-test-goto "OLD")
    (neoment-devices-mark)
    (let (prompt)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (p &rest _) (setq prompt p) t)))
        (neoment-devices-delete-marked))
      (should (equal prompt "Log out 2 sessions? ")))
    (let ((requests (neoment-devices-test-requests "/delete_devices")))
      (should (= (length requests) 1))
      (should (equal (neoment-devices-test-body (car requests))
                     "{\"devices\":[\"OLD\",\"NONE\"]}")))
    (should (neoment-test-message-p "2 sessions logged out"))
    (should-not neoment-devices--marked)))

(ert-deftest neoment-devices-delete-nothing-marked ()
  (neoment-devices-test (neoment-devices-test-handler '(:ok nil))
    (neoment-devices-test-open)
    (neoment-devices-delete-marked)
    (should (neoment-test-message-p "No sessions marked"))
    (should (= (length neoment-test--requests) 1))))

(ert-deftest neoment-devices-delete-with-password ()
  (neoment-devices-test (neoment-devices-test-handler
                         (neoment-devices-test-401 :flows '(("m.login.password")))
                         '(:ok nil))
    (neoment-devices-test-open)
    (neoment-devices-test-goto "OLD")
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t))
              ((symbol-function 'read-passwd) (lambda (&rest _) (copy-sequence "pw"))))
      (execute-kbd-macro "d"))
    (let ((requests (neoment-devices-test-requests "/delete_devices")))
      (should (= (length requests) 2))
      (should (equal (alist-get 'type (alist-get 'auth (plist-get (cadr requests) :json)))
                     "m.login.password")))
    (should (neoment-test-message-p "Session logged out"))))

(ert-deftest neoment-devices-delete-canceled-auth ()
  (neoment-devices-test (neoment-devices-test-handler
                         (neoment-devices-test-401 :flows '(("m.login.password"))))
    (neoment-devices-test-open)
    (neoment-devices-test-goto "OLD")
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t))
              ((symbol-function 'read-passwd) (lambda (&rest _) "")))
      (neoment-devices-delete))
    (should (neoment-test-message-p "Operation canceled"))
    (should (= (length (neoment-devices-test-requests "/delete_devices")) 1))))

;;;; OAuth

(defmacro neoment-devices-test-oauth (metadata &rest body)
  "Run BODY in an OAuth session whose auth metadata is METADATA.
`browsed' holds the URLs given to `browse-url'; `y-or-n-p' says yes."
  (declare (indent 1))
  `(neoment-devices-test (neoment-devices-test-handler ,metadata)
     (setf (neoment-client-refresh neoment--client) '(:kind "oauth"))
     (let ((browsed nil))
       (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t))
                 ((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed))))
         (neoment-devices-test-open)
         ,@body
         (should-not (neoment-devices-test-requests "/delete_devices"))))))

(ert-deftest neoment-devices-oauth-delete-one ()
  (neoment-devices-test-oauth
      '(:ok ((account_management_uri . "https://auth.example/account")
             (account_management_actions_supported
              . ("org.matrix.session_end" "org.matrix.sessions_list"))))
    (neoment-devices-test-goto "NEW")
    (neoment-devices-delete)
    (should (equal browsed
                   '("https://auth.example/account?action=org.matrix.session_end&device_id=NEW")))
    (should (neoment-test-message-p
             "Log out the session on the page that opened, then press g to refresh"))))

(ert-deftest neoment-devices-oauth-delete-stable-action ()
  (neoment-devices-test-oauth
      '(:ok ((account_management_uri . "https://auth.example/account")
             (account_management_actions_supported
              . ("org.matrix.session_end" "org.matrix.device_delete"
                 "org.matrix.devices_list"))))
    (neoment-devices-test-goto "NEW")
    (neoment-devices-delete)
    (should (equal browsed
                   '("https://auth.example/account?action=org.matrix.device_delete&device_id=NEW")))))

(ert-deftest neoment-devices-oauth-delete-marked-stable-action ()
  (neoment-devices-test-oauth
      '(:ok ((account_management_uri . "https://auth.example/account")
             (account_management_actions_supported
              . ("org.matrix.sessions_list" "org.matrix.devices_list"))))
    (neoment-devices-test-goto "NEW")
    (neoment-devices-mark)
    (neoment-devices-delete-marked)
    (should (equal browsed
                   '("https://auth.example/account?action=org.matrix.devices_list")))
    (should (neoment-test-message-p
             "Log out the sessions on the page that opened, then press g to refresh"))))

(ert-deftest neoment-devices-oauth-metadata-unreachable ()
  (neoment-devices-test-oauth '(:error (:error "Could not connect" :network t))
    (neoment-devices-test-goto "NEW")
    (neoment-devices-delete)
    (should-not browsed)
    (should (neoment-test-message-p "Could not reach the server: Could not connect"))
    (should-not (neoment-test-message-p "The server did not say where to manage sessions"))))

(ert-deftest neoment-devices-oauth-delete-marked ()
  (neoment-devices-test-oauth
      '(:ok ((account_management_uri . "https://auth.example/account")
             (account_management_actions_supported . ("org.matrix.sessions_list"))))
    (neoment-devices-test-goto "NEW")
    (neoment-devices-mark)
    (neoment-devices-delete-marked)
    (should (equal browsed
                   '("https://auth.example/account?action=org.matrix.sessions_list")))))

(ert-deftest neoment-devices-oauth-action-not-supported ()
  (neoment-devices-test-oauth
      '(:ok ((account_management_uri . "https://auth.example/account")))
    (neoment-devices-test-goto "NEW")
    (neoment-devices-delete)
    (should (equal browsed '("https://auth.example/account")))))

(ert-deftest neoment-devices-oauth-no-account-page ()
  (neoment-devices-test-oauth '(:ok ((issuer . "https://auth.example/")))
    (neoment-devices-test-goto "NEW")
    (neoment-devices-delete)
    (should-not browsed)
    (should (neoment-test-message-p "The server did not say where to manage sessions"))))

(ert-deftest neoment-devices-oauth-remote ()
  (neoment-devices-test-oauth
      '(:ok ((account_management_uri . "https://auth.example/account")))
    (setenv "SSH_CONNECTION" "1.2.3.4 22 5.6.7.8 22")
    (neoment-devices-test-goto "NEW")
    (neoment-devices-delete)
    (should-not browsed)
    (should (seq-some (lambda (m) (string-search "https://auth.example/account" m))
                      neoment-test--messages))))

;;;; Wiring

(ert-deftest neoment-devices-menu-and-subcommand ()
  (let ((suffix (transient-get-suffix 'neoment-menu "D")))
    (should suffix)
    (should (member "Sessions" (flatten-tree suffix)))
    (should (eq (cadr (memq :command (flatten-tree suffix))) 'neoment-devices)))
  (should (eq (cdr (assoc "devices" neoment-subcommands)) 'neoment-devices))
  (let ((called nil))
    (cl-letf (((symbol-function 'neoment-devices) (lambda () (interactive) (setq called t)))
              ((symbol-function 'neoment--init) #'ignore))
      (neoment-command "devices"))
    (should called)))

(ert-deftest neoment-devices-autoloaded ()
  (with-temp-buffer
    (insert-file-contents (locate-library "neoment-devices.el"))
    (should (search-forward ";;;###autoload\n(defun neoment-devices ()" nil t))))

(provide 'neoment-devices-test)
;;; neoment-devices-test.el ends here

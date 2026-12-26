;;; neoment-http-url-test.el --- Tests for the url.el HTTP backend  -*- lexical-binding: t; -*-

;;; Commentary:

;; Task 12.6 of the port: `plz' is optional and requests fall back to
;; `url.el'.  These tests talk to a real HTTP server on the loopback
;; interface, so `url-retrieve' itself is exercised.

;;; Code:

(require 'test-helper)
(require 'neoment-http)

(defvar neoment-url-test--requests nil
  "Raw requests received by the test server, newest first.")

(defun neoment-url-test--complete-p (data)
  "Return non-nil when the raw request DATA is complete."
  (when (string-match "\r\n\r\n" data)
    (let ((header-end (match-end 0)))
      (if (string-match "^Content-Length: *\\([0-9]+\\)" data)
          (>= (- (length data) header-end) (string-to-number (match-string 1 data)))
        t))))

(defun neoment-url-test-server (handler &optional keep-alive)
  "Start an HTTP server answering with HANDLER.
HANDLER gets the raw request and returns (STATUS HEADERS BODY), or nil
to never answer.  With KEEP-ALIVE, the connection stays open after the
answer, which has no `Connection: close' header.  Return the server
process."
  (make-network-process
   :name "neoment-url-test" :server t :host "127.0.0.1" :service t :family 'ipv4
   :coding 'binary :noquery t
   :filter (lambda (proc chunk)
             (let ((data (concat (or (process-get proc 'data) "") chunk)))
               (process-put proc 'data data)
               (when (neoment-url-test--complete-p data)
                 (push data neoment-url-test--requests)
                 (pcase (funcall handler data)
                   (`(,status ,headers ,body)
                    (process-put proc 'data nil)
                    (process-send-string
                     proc
                     (concat (format "HTTP/1.1 %s\r\n" status)
                             (mapconcat (lambda (h) (concat h "\r\n")) headers "")
                             (format "Content-Length: %d\r\n" (length body))
                             (if keep-alive "" "Connection: close\r\n")
                             "\r\n"
                             body))
                    (unless keep-alive
                      (process-send-eof proc)))))))))

(defun neoment-url-test-answer (path body)
  "Answer the request for PATH the test server left unanswered with BODY."
  (dolist (proc (process-list))
    (when (string-match-p (concat "\\`[A-Z]+ " (regexp-quote path))
                          (or (process-get proc 'data) ""))
      (process-put proc 'data nil)
      (process-send-string proc (format "HTTP/1.1 200 OK\r\nContent-Length: %d\r\n\r\n%s"
                                        (length body) body)))))

(defun neoment-url-test-port (server)
  "Return the port of SERVER."
  (process-contact server :service))

(defun neoment-url-test-wait (predicate &optional seconds)
  "Process input until PREDICATE returns non-nil or SECONDS pass."
  (let ((deadline (+ (float-time) (or seconds 5))))
    (while (and (not (funcall predicate)) (< (float-time) deadline))
      (accept-process-output nil 0.05))))

(defmacro neoment-url-test (handler &rest body)
  "Run BODY with `port' bound to a test server answering with HANDLER."
  (declare (indent 1))
  `(let* ((neoment-url-test--requests nil)
          (neoment-http--processes (make-hash-table :test 'eq))
          (neoment-http--generation 0)
          (neoment-http-backend 'url)
          (url-show-status nil)
          (server (neoment-url-test-server ,handler))
          (port (neoment-url-test-port server)))
     (unwind-protect (progn ,@body)
       (delete-process server))))

(defun neoment-url-test-request (&rest args)
  "Send `neoment-http-request' with ARGS and wait for its result."
  (let* ((result nil)
         (done nil))
    (apply #'neoment-http-request
           :callback (lambda (r) (setq result r done t))
           args)
    (neoment-url-test-wait (lambda () done))
    result))

;;;; Backend selection

(ert-deftest neoment-http-backend-selection ()
  (let ((neoment-http-backend 'url))
    (should (eq (neoment-http-backend) 'url)))
  (let ((neoment-http-backend 'plz))
    (should (eq (neoment-http-backend) 'plz)))
  (let ((neoment-http-backend 'auto))
    (should (eq (neoment-http-backend) 'plz))
    (cl-letf (((symbol-function 'featurep) (lambda (&rest _) nil))
              ((symbol-function 'require) (lambda (&rest _) nil)))
      (should (eq (neoment-http-backend) 'url))))
  ;; Forcing plz when it is missing gives an error, not a crash.
  (let ((neoment-http-backend 'plz) result)
    (cl-letf (((symbol-function 'fboundp) (lambda (f) (not (eq f 'plz)))))
      (neoment-http-request :url "http://127.0.0.1:1/x" :callback (lambda (r) (setq result r))))
    (should (equal (plist-get (plist-get result :error) :error)
                   "The plz package is not installed")))
  (should (memq 'neoment-http-backend
                (mapcar #'car neoment-config--choices))))

;;;; Requests

(ert-deftest neoment-http-url-success-json ()
  (neoment-url-test (lambda (_) '("200 OK" ("Content-Type: application/json")
                                  "{\"name\":\"caf\303\251\",\"n\":[1,2]}"))
    (let ((result (neoment-url-test-request
                   :method 'post :url (format "http://127.0.0.1:%d/a" port)
                   :query '((x . "a b")) :json '((k . "v")) :headers '(("X-Test" . "1")))))
      (should (equal result '(:ok ((name . "café") (n 1 2)))))
      (let ((raw (car neoment-url-test--requests)))
        (should (string-prefix-p "POST /a?x=a%20b HTTP/1.1" raw))
        (should (string-search "X-Test: 1" raw))
        (should (string-search "Content-Type: application/json" raw))
        (should (string-suffix-p "{\"k\":\"v\"}" raw))))))

(ert-deftest neoment-http-body-string ()
  (dolist (backend '(url plz))
    (neoment-url-test (lambda (_) '("200 OK" ("Content-Type: application/json")
                                    "{\"list\":[], \"name\":\"caf\303\251\"}"))
      (setq neoment-http-backend backend)
      (let* ((body "{\"@bob:s\":[],\"text\":\"é漢\"}")
             (result (neoment-url-test-request
                      :method 'post :url (format "http://127.0.0.1:%d/a" port)
                      :body body :as 'string))
             (raw (car neoment-url-test--requests)))
        ;; The answer is not parsed either.
        (should (equal result '(:ok "{\"list\":[], \"name\":\"café\"}")))
        (should (string-search "content-type: application/json" (downcase raw)))
        (should (string-suffix-p (concat "\r\n\r\n" (encode-coding-string body 'utf-8)) raw))))))

(ert-deftest neoment-http-invalid-json-is-not-shown ()
  (dolist (backend '(url plz))
    (neoment-url-test (lambda (_) '("200 OK" () "{\"SECRET\": SECRET}"))
      (setq neoment-http-backend backend)
      (should (equal (neoment-url-test-request :url (format "http://127.0.0.1:%d/a" port))
                     '(:error (:status nil :error "Invalid JSON")))))))

(ert-deftest neoment-http-url-form-and-empty-post ()
  (neoment-url-test (lambda (_) '("200 OK" () "{}"))
    (neoment-url-test-request :method 'post :url (format "http://127.0.0.1:%d/t" port)
                              :form '((grant_type . "device_code") (scope . "a b")))
    (should (string-suffix-p "grant_type=device_code&scope=a%20b" (car neoment-url-test--requests)))
    (neoment-url-test-request :method 'put :url (format "http://127.0.0.1:%d/p" port))
    (should (string-prefix-p "PUT /p" (car neoment-url-test--requests)))
    (should (string-suffix-p "{}" (car neoment-url-test--requests)))))

(ert-deftest neoment-http-url-matrix-error ()
  (neoment-url-test (lambda (_) '("401 Unauthorized" ("Content-Type: application/json")
                                  "{\"errcode\":\"M_UNKNOWN_TOKEN\",\"error\":\"Bad\",\"soft_logout\":true}"))
    (let* ((result (neoment-url-test-request :url (format "http://127.0.0.1:%d/a" port)
                                             :headers '(("Authorization" . "Bearer T"))))
           (err (plist-get result :error)))
      (should (= (plist-get err :status) 401))
      (should (equal (plist-get err :errcode) "M_UNKNOWN_TOKEN"))
      (should (equal (plist-get err :error) "Bad"))
      (should (eq (plist-get err :soft-logout) t))
      (should-not (neoment-http-transient-p err))))
  (neoment-url-test (lambda (_) '("503 Service Unavailable" () "busy"))
    (let ((err (plist-get (neoment-url-test-request :url (format "http://127.0.0.1:%d/a" port))
                          :error)))
      (should (= (plist-get err :status) 503))
      (should (neoment-http-transient-p err)))))

(ert-deftest neoment-http-url-network-failure ()
  (let* ((neoment-http-backend 'url)
         (url-show-status nil)
         (server (neoment-url-test-server #'ignore))
         (port (neoment-url-test-port server)))
    (delete-process server)
    (let ((err (plist-get (neoment-url-test-request :url (format "http://127.0.0.1:%d/a" port))
                          :error)))
      (should err)
      (should-not (plist-get err :status))
      (should (stringp (plist-get err :error)))
      (should (neoment-http-transient-p err)))))

(ert-deftest neoment-http-url-timeout ()
  (neoment-url-test (lambda (_) nil)
    (let ((start (float-time))
          (result (neoment-url-test-request :url (format "http://127.0.0.1:%d/sync" port)
                                            :timeout 0.5)))
      (should (equal result '(:error (:status nil :error "Operation timed out"))))
      (should (neoment-http-transient-p (plist-get result :error)))
      (should (< (- (float-time) start) 4)))))

(ert-deftest neoment-http-url-no-exit-query ()
  (neoment-url-test (lambda (_) nil)
    (let ((process (neoment-http-request :url (format "http://127.0.0.1:%d/sync" port)
                                         :timeout 2 :callback #'ignore)))
      (should (processp process))
      (should-not (process-query-on-exit-flag process))
      (neoment-http-shutdown))))

(ert-deftest neoment-http-url-binary-download-and-upload ()
  (let ((bytes (apply #'unibyte-string (number-sequence 0 255)))
        (dir (make-temp-file "neoment-url" t)))
    (unwind-protect
        (progn
          (neoment-url-test (lambda (_) (list "200 OK" '("Content-Type: image/png") bytes))
            (let* ((file (expand-file-name "out.bin" dir))
                   (result (neoment-url-test-request
                            :url (format "http://127.0.0.1:%d/media" port)
                            :as 'file :output-file file)))
              (should (equal result (list :ok file)))
              (should (equal (neoment-http--file-bytes file) bytes))))
          (neoment-url-test (lambda (_) '("200 OK" () "{\"content_uri\":\"mxc://s/u\"}"))
            (let ((file (expand-file-name "in.bin" dir)))
              (let ((coding-system-for-write 'binary))
                (write-region bytes nil file nil 'silent))
              (should (equal (neoment-url-test-request
                              :method 'post :url (format "http://127.0.0.1:%d/upload" port)
                              :body-file file :content-type "image/png")
                             '(:ok ((content_uri . "mxc://s/u")))))
              (let ((raw (car neoment-url-test--requests)))
                (should (string-search "Content-Type: image/png" raw))
                (should (string-suffix-p bytes raw))))))
      (delete-directory dir t))))

;;;; Shutdown

(ert-deftest neoment-http-url-registers-process ()
  (neoment-url-test (lambda (_) nil)
    (let ((process (neoment-http-request :url (format "http://127.0.0.1:%d/sync" port)
                                         :callback #'ignore)))
      (unwind-protect
          (progn
            (should (process-live-p process))
            (should (gethash process neoment-http--processes)))
        (neoment-http-shutdown)))))

(ert-deftest neoment-http-register-prunes-dead ()
  (let ((neoment-http--processes (make-hash-table :test 'eq))
        (dead (make-process :name "neoment-test-dead" :command '("true") :noquery t))
        (live (make-process :name "neoment-test-live" :command '("sleep" "60")
                            :noquery t)))
    (unwind-protect
        (progn
          (neoment-url-test-wait (lambda () (not (process-live-p dead))))
          (puthash dead t neoment-http--processes)
          (should (eq (neoment-http--register live) live))
          (should-not (gethash dead neoment-http--processes))
          (should (gethash live neoment-http--processes))
          ;; Values that are not live processes are not registered.
          (should-not (neoment-http--register nil))
          (should (= (hash-table-count neoment-http--processes) 1)))
      (delete-process live))))

(ert-deftest neoment-http-url-shutdown-ends-request ()
  (neoment-url-test (lambda (_) nil)
    (let* ((process (neoment-http-request :url (format "http://127.0.0.1:%d/sync" port)
                                          :callback #'ignore))
           (buffer (process-buffer process)))
      (should (buffer-live-p buffer))
      (neoment-http-shutdown)
      (should-not (buffer-live-p buffer))
      ;; A connection whose name lookup is pending is closed later.
      (neoment-url-test-wait (lambda () (not (process-live-p process))))
      (should-not (process-live-p process))
      (should-not neoment-url-test--requests)
      (should (zerop (hash-table-count neoment-http--processes))))))

(ert-deftest neoment-http-url-delete-during-lookup ()
  (neoment-url-test (lambda (_) nil)
    (let* ((buffer (generate-new-buffer " *neoment-lookup*"))
           (process (make-network-process
                     :name "neoment-lookup" :buffer buffer
                     :host "127.0.0.1" :service port :family 'ipv4 :nowait t))
           (tls 'unset))
      ;; Only Linux has asynchronous lookups: act as if one were pending.
      (cl-letf (((symbol-function 'process-status) (lambda (_) 'connect))
                ((symbol-function 'process-contact) #'ignore)
                ((symbol-function 'gnutls-asynchronous-parameters)
                 (lambda (_ params) (setq tls params))))
        (neoment-http--delete-process process))
      (should-not tls)
      (should (process-live-p process))
      (should-not (process-buffer process))
      (should-not (process-query-on-exit-flag process))
      (kill-buffer buffer)
      (neoment-url-test-wait (lambda () (not (process-live-p process))))
      (should-not (process-live-p process))
      (should-not neoment-url-test--requests))))

;; This needs a real pending lookup, so it is skipped outside Linux.
(ert-deftest neoment-http-url-shutdown-skips-tls-handshake ()
  (skip-unless (gnutls-available-p))
  (neoment-url-test (lambda (_) nil)
    (let ((process (neoment-http-request :url (format "https://127.0.0.1:%d/sync" port)
                                         :callback #'ignore))
          (received nil))
      (set-process-filter server (lambda (_ data) (push data received)))
      (let ((pending (null (process-contact process t t))))
        (neoment-http-shutdown)
        (skip-unless pending))
      (neoment-url-test-wait (lambda () (not (process-live-p process))))
      (should-not (process-live-p process))
      (neoment-url-test-wait #'ignore 0.1)
      (should-not received))))

(defun neoment-url-test--check-redirect-ends (end)
  "Check that END ends a redirected request and its whole redirect chain.
END is called with the function its timeout runs and the one that
cancels it."
  ;; url.el kills the buffer of the first request when it wants.
  (dolist (first-killed '(nil t))
    (neoment-url-test (lambda (data)
                        (and (string-match-p "\\`GET /r " data)
                             '("302 Found" ("Location: /final") "")))
      (let* ((timeout nil)
             (result nil)
             (process (cl-letf (((symbol-function 'run-at-time)
                                 (lambda (_time _repeat &rest call)
                                   (setq timeout (lambda () (apply #'funcall call))))))
                        (neoment-http-request
                         :url (format "http://127.0.0.1:%d/r" port)
                         :timeout 60 :callback (lambda (r) (setq result r)))))
             (first (process-buffer process))
             (cancel (neoment-http-cancel-function process)))
        (neoment-url-test-wait (lambda () (= (length neoment-url-test--requests) 2)))
        (when first-killed (url-gc-dead-buffers))
        (should (eq (buffer-live-p first) (not first-killed)))
        (should (neoment-url-test--client-processes port))
        (funcall end timeout cancel)
        (should (plist-get result :error))
        (should-not (neoment-http--owned-buffers))
        (should-not (neoment-url-test--client-processes port))))))

(ert-deftest neoment-http-url-timeout-ends-redirect ()
  (neoment-url-test--check-redirect-ends (lambda (timeout _) (funcall timeout))))

(ert-deftest neoment-http-url-cancel-ends-redirect ()
  (neoment-url-test--check-redirect-ends (lambda (_ cancel) (funcall cancel))))

(ert-deftest neoment-http-url-no-file-after-timeout ()
  ;; The response arrives while the callback handles the timeout.
  (let ((dir (make-temp-file "neoment-url" t)))
    (unwind-protect
        (neoment-url-test (lambda (_) nil)
          (let ((file (expand-file-name "out.bin" dir))
                (results nil))
            (neoment-http-request
             :url (format "http://127.0.0.1:%d/media" port)
             :timeout 0.5 :as 'file :output-file file
             :callback (lambda (r)
                         (push r results)
                         (neoment-url-test-answer "/media" "bytes")
                         (neoment-url-test-wait (lambda () (file-exists-p file)) 0.5)))
            (neoment-url-test-wait (lambda () (and results (not (neoment-http--owned-buffers)))))
            (should (equal results
                           '((:error (:status nil :error "Operation timed out")))))
            (should-not (file-exists-p file))))
      (delete-directory dir t))))

;; url.el sends the request of a reused connection again on a new one
;; when the connection is deleted.
(defun neoment-url-test--check-not-resent (timeout end)
  "Check that a request with TIMEOUT on a reused connection ends for good.
END is called with a function returning the result of the request."
  (let* ((neoment-url-test--requests nil)
         (neoment-http--processes (make-hash-table :test 'eq))
         (neoment-http--generation 0)
         (neoment-http-backend 'url)
         (url-show-status nil)
         (server (neoment-url-test-server
                  (lambda (data)
                    (and (string-match-p "\\`GET /a " data) '("200 OK" () "{}")))
                  t))
         (port (neoment-url-test-port server))
         (result nil)
         (opened 0)
         (count (lambda (&rest _) (setq opened (1+ opened)))))
    (unwind-protect
        (progn
          (neoment-url-test-request :url (format "http://127.0.0.1:%d/a" port))
          (let ((idle (neoment-url-test--client-processes port)))
            (should (equal (list (neoment-http-request
                                  :url (format "http://127.0.0.1:%d/sync" port)
                                  :timeout timeout
                                  :callback (lambda (r) (setq result r))))
                           idle)))
          (neoment-url-test-wait (lambda () (= (length neoment-url-test--requests) 2)))
          (advice-add 'url-http :before count)
          (funcall end (lambda () result))
          (should (zerop opened))
          (should-not (neoment-http--owned-buffers))
          (should-not (neoment-url-test--client-processes port)))
      (advice-remove 'url-http count)
      (neoment-http-shutdown)
      (delete-process server))))

(ert-deftest neoment-http-url-shutdown-does-not-resend ()
  (neoment-url-test--check-not-resent nil (lambda (_) (neoment-http-shutdown))))

(ert-deftest neoment-http-url-timeout-does-not-resend ()
  (neoment-url-test--check-not-resent
   0.5 (lambda (result)
         (neoment-url-test-wait result)
         (should (equal (funcall result)
                        '(:error (:status nil :error "Operation timed out")))))))

(ert-deftest neoment-http-url-shutdown-closes-keep-alive ()
  (let* ((neoment-url-test--requests nil)
         (neoment-http--processes (make-hash-table :test 'eq))
         (neoment-http--generation 0)
         (neoment-http-backend 'url)
         (url-show-status nil)
         (server (neoment-url-test-server (lambda (_) '("200 OK" () "{}")) t))
         (port (neoment-url-test-port server))
         (result nil)
         process)
    (unwind-protect
        (progn
          (setq process (neoment-http-request
                         :url (format "http://127.0.0.1:%d/a" port)
                         :callback (lambda (r) (setq result r))))
          (neoment-url-test-wait (lambda () result))
          (should (equal result '(:ok nil)))
          ;; url.el kept the connection open for reuse, detached from
          ;; any buffer: killing the response buffer did not close it.
          (should (process-live-p process))
          (should-not (process-buffer process))
          (neoment-http-shutdown)
          (should-not (process-live-p process))
          ;; url.el forgot the connection, so a new request works.
          (should (equal (neoment-url-test-request
                          :url (format "http://127.0.0.1:%d/a" port))
                         '(:ok nil)))
          (neoment-http-shutdown))
      (when (process-live-p process) (delete-process process))
      (delete-process server))))

(ert-deftest neoment-http-plz-shutdown ()
  (skip-unless (and (require 'plz nil t) (executable-find "curl")))
  (neoment-url-test (lambda (_) nil)
    (let* ((neoment-http-backend 'plz)
           (called nil)
           (start (with-current-buffer (messages-buffer) (point-max)))
           (process (neoment-http-request :url (format "http://127.0.0.1:%d/sync" port)
                                          :callback (lambda (r) (push r called)))))
      (should (processp process))
      (should (gethash process neoment-http--processes))
      (should (buffer-local-value 'neoment-http--owned (process-buffer process)))
      (neoment-http-shutdown)
      (should-not (process-live-p process))
      ;; plz reports the end of the process from a timer: give it time.
      (let ((deadline (+ (float-time) 0.3)))
        (while (< (float-time) deadline)
          (accept-process-output nil 0.05)))
      (should-not called)
      (should (equal (with-current-buffer (messages-buffer)
                       (buffer-substring-no-properties start (point-max)))
                     "")))))

(ert-deftest neoment-http-url-shutdown-spares-foreign-request ()
  ;; Another package's `url-retrieve' reuses the pooled connection of a
  ;; finished Neoment request: shutdown must leave it alone.
  (let* ((neoment-url-test--requests nil)
         (neoment-http--processes (make-hash-table :test 'eq))
         (neoment-http--generation 0)
         (neoment-http-backend 'url)
         (url-show-status nil)
         (server (neoment-url-test-server
                  (lambda (data)
                    (if (string-match-p "\\`GET /a " data) '("200 OK" () "{}") nil))
                  t))
         (port (neoment-url-test-port server))
         (result nil)
         process foreign)
    (unwind-protect
        (progn
          (setq process (neoment-http-request :url (format "http://127.0.0.1:%d/a" port)
                                              :callback (lambda (r) (setq result r))))
          (neoment-url-test-wait (lambda () result))
          (should (process-live-p process))
          (setq foreign (url-retrieve (format "http://127.0.0.1:%d/other" port)
                                      #'ignore nil t))
          (neoment-url-test-wait (lambda () (= (length neoment-url-test--requests) 2)) 2)
          (should (eq (get-buffer-process foreign) process))
          (neoment-http-shutdown)
          (should (process-live-p process))
          (should (buffer-live-p foreign))
          (should (eq (process-buffer process) foreign)))
      (neoment-http--kill-buffer foreign)
      (when (process-live-p process) (delete-process process))
      (delete-process server))))

(defun neoment-url-test--client-processes (port)
  "Return the live client connections to the test server on PORT."
  (seq-filter (lambda (p)
                (and (process-live-p p) (eq (process-type p) 'network)
                     (not (process-contact p :server))
                     (equal (process-contact p :service) port)))
              (process-list)))

(ert-deftest neoment-http-url-shutdown-ends-redirect ()
  (let (target)
    (neoment-url-test (lambda (data)
                        (when (string-match-p "\\`GET /r " data)
                          (list "302 Found" (list (format "Location: %s" target)) "")))
      (setq target (format "http://localhost:%d/final" port))
      (let ((called nil))
        (neoment-http-request :url (format "http://127.0.0.1:%d/r" port)
                              :callback (lambda (r) (setq called r)))
        (neoment-url-test-wait
         (lambda () (seq-some (lambda (r) (string-match-p "\\`GET /final " r))
                              neoment-url-test--requests))
         2)
        ;; The redirected request is not registered: url.el opened its
        ;; connection and buffer.
        (should (neoment-url-test--client-processes port))
        (neoment-http-shutdown)
        (should-not (neoment-url-test--client-processes port))
        (should-not (seq-some (lambda (b) (buffer-local-value 'neoment-http--owned b))
                              (buffer-list)))
        (neoment-url-test-wait (lambda () called) 0.3)
        (should-not called)))))

(ert-deftest neoment-http-url-no-file-after-shutdown ()
  ;; A response read after a shutdown (for example on a connection the
  ;; shutdown missed) writes no file.
  (let ((dir (make-temp-file "neoment-url" t)))
    (unwind-protect
        (neoment-url-test (lambda (_) '("200 OK" () "bytes"))
          (let ((file (expand-file-name "out.bin" dir))
                (called nil))
            (neoment-http-request :url (format "http://127.0.0.1:%d/media" port)
                                  :as 'file :output-file file
                                  :callback (lambda (r) (setq called r)))
            (cl-incf neoment-http--generation)
            (neoment-url-test-wait (lambda () neoment-url-test--requests) 2)
            (neoment-url-test-wait (lambda () called) 0.5)
            (should neoment-url-test--requests)
            (should-not called)
            (should-not (file-exists-p file))))
      (delete-directory dir t))))

(ert-deftest neoment-http-shutdown-runs-hook ()
  (let* ((neoment-http--processes (make-hash-table :test 'eq))
         (ran nil)
         (neoment-http-shutdown-hook (list (lambda () (setq ran t)))))
    (neoment-http-shutdown)
    (should ran)))

(ert-deftest neoment-http-url-shutdown-drops-callback ()
  (neoment-url-test (lambda (_) nil)
    (let ((called nil)
          (timers nil)
          (run-at-time-orig (symbol-function 'run-at-time)))
      (cl-letf (((symbol-function 'run-at-time)
                 (lambda (&rest args)
                   (car (push (apply run-at-time-orig args) timers)))))
        (neoment-http-request :url (format "http://127.0.0.1:%d/sync" port)
                              :timeout 0.5
                              :callback (lambda (_) (setq called t))))
      (should (= (length timers) 1))
      (neoment-http-shutdown)
      (should-not (memq (car timers) timer-list))
      (neoment-url-test-wait (lambda () called) 1)
      (should-not called))))

(ert-deftest neoment-api-request-dropped-after-shutdown ()
  (let* ((neoment-http--generation 0)
         (neoment--client nil)
         (pending nil)
         (sent nil)
         (called nil)
         (neoment-http-ensure-token-function
          (lambda (_client send _fail) (setq pending send))))
    (neoment-test-new-client)
    (cl-letf (((symbol-function 'neoment-http-request)
               (lambda (&rest _) (setq sent t))))
      (neoment-api-request 'get "/_matrix/client/v3/sync"
                           :callback (lambda (_) (setq called t)))
      (should (functionp pending))
      (let ((neoment-http--processes (make-hash-table :test 'eq)))
        (neoment-http-shutdown))
      (funcall pending))
    (should-not sent)
    (should-not called)))

(ert-deftest neoment-http-url-request-after-shutdown ()
  (neoment-url-test (lambda (_) '("200 OK" () "{\"ok\":1}"))
    (neoment-http-shutdown)
    (should (equal (neoment-url-test-request :url (format "http://127.0.0.1:%d/a" port))
                   '(:ok ((ok . 1)))))))

(ert-deftest neoment-api-create-room-request ()
  (neoment-test-with-temp-dir
    (let ((neoment--client nil)
          (body '((name . "Emacs") (creation_content . ((type . "m.space")))))
          result)
      (neoment-test-new-client)
      (neoment-test-with-http (lambda (_) '(:ok ((room_id . "!new:s"))))
        (neoment-api-create-room body (lambda (r) (setq result r)))
        (let ((request (car neoment-test--requests)))
          (should (eq (plist-get request :method) 'post))
          (should (string-suffix-p "/_matrix/client/v3/createRoom" (plist-get request :url)))
          (should (eq (plist-get request :json) body))
          (should (equal (neoment-json-encode (plist-get request :json))
                         "{\"name\":\"Emacs\",\"creation_content\":{\"type\":\"m.space\"}}"))))
      (should (equal result '(:ok "!new:s")))
      (neoment-test-with-http (lambda (_) '(:error (:status 400 :error "Room alias already taken")))
        (neoment-api-create-room body (lambda (r) (setq result r))))
      (should (equal result '(:error (:status 400 :error "Room alias already taken")))))))

(provide 'neoment-http-url-test)
;;; neoment-http-url-test.el ends here

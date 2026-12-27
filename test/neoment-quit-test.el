;;; neoment-quit-test.el --- Tests for neoment-quit  -*- lexical-binding: t; -*-

;;; Commentary:

;; The teardown helpers, `neoment-quit' and the room list `Q' wrapper.

;;; Code:

(require 'test-helper)
(require 'neoment)
(require 'neoment-http-url-test)

(defmacro neoment-quit-test--capturing (&rest body)
  "Run BODY and return the messages it showed."
  `(let ((shown nil))
     (cl-letf (((symbol-function 'message)
                (lambda (format-string &rest args)
                  (push (apply #'format format-string args) shown))))
       ,@body)
     (nreverse shown)))

(defun neoment-quit-test--sleep-process (name)
  "Start a long running process called NAME."
  (make-process :name name :command (list "sleep" "60") :noquery t))

(ert-deftest neoment-ui-cancel-timer-stops-render ()
  (let ((neoment-ui--dirty (make-hash-table :test 'eq))
        (neoment-ui--timer nil)
        (ran nil))
    (with-temp-buffer
      (neoment-ui-schedule (current-buffer) (lambda () (setq ran t)))
      (should (timerp neoment-ui--timer))
      (neoment-ui-cancel-timer)
      (should-not neoment-ui--timer)
      (should (zerop (hash-table-count neoment-ui--dirty)))
      (sleep-for 0.3)
      (should-not ran))))

(ert-deftest neoment-media-shutdown-removes-mpv ()
  (let ((buffer (get-buffer-create "*neoment-mpv*"))
        (process (neoment-quit-test--sleep-process "neoment-mpv"))
        (neoment-media--last-echo "https://example.org")
        (neoment-media--popup (list (current-buffer) 1 "https://example.org")))
    (get-buffer-create neoment-media--posframe-buffer)
    (neoment-media-shutdown)
    (should-not neoment-media--last-echo)
    (should-not neoment-media--popup)
    (should-not (process-live-p process))
    (should-not (buffer-live-p buffer))
    (should-not (get-buffer neoment-media--posframe-buffer))))

(ert-deftest neoment-notify-shutdown-removes-process ()
  (let ((process (neoment-quit-test--sleep-process "neoment-notify")))
    (neoment-notify-shutdown)
    (should-not (process-live-p process))))

(ert-deftest neoment-event-buffer-is-marked ()
  (neoment-test-with-temp-dir
    (let ((neoment--client nil))
      (neoment-test-new-client)
      (let* ((room (neoment-get-room "!r:s"))
             (event (list (cons 'event_id "$e") (cons 'type "m.room.message")))
             (message 'fake))
        (puthash "$e" event (neoment-room-events room))
        (with-temp-buffer
          (setq neoment--room-id "!r:s")
          (cl-letf (((symbol-function 'neoment-room-message-at-point) (lambda (&rest _) message))
                    ((symbol-function 'neoment-message-effective-id) (lambda (_) "$e"))
                    ((symbol-function 'pop-to-buffer) #'ignore))
            (neoment-room-show-event))
          (let ((buffer (get-buffer "*Event: $e*")))
            (unwind-protect
                (progn (should buffer)
                       (should (buffer-local-value 'neoment-room--event-buffer-p buffer)))
              (when buffer (kill-buffer buffer)))))))))

(ert-deftest neoment-quit-kills-everything-and-keeps-session ()
  (neoment-test-with-temp-dir
    (neoment-test-with-messages
      (let ((neoment--client nil)
            (stopped nil) (buffers nil) (shown nil)
            (file (expand-file-name "data.json" user-emacs-directory)))
        (with-temp-file file (insert "{}"))
        (dolist (mode '(neoment-room-mode neoment-rooms-mode neoment-compose-mode
                        neoment-space-mode neoment-room-info-mode
                        neoment-notification-settings-mode
                        neoment-room-directory-mode
                        neoment-room-directory-details-mode))
          (with-current-buffer (generate-new-buffer " *neoment-quit-test*")
            (let ((neoment-room-mode-hook nil) (neoment-compose-mode-hook nil))
              (cl-letf (((symbol-function mode) (lambda () (setq major-mode mode))))
                (funcall mode)))
            (insert "unsent")
            (push (current-buffer) buffers)))
        (with-current-buffer (generate-new-buffer " *neoment-quit-event*")
          (setq neoment-room--event-buffer-p t)
          (push (current-buffer) buffers))
        (let ((other (generate-new-buffer " *neoment-other*")))
          (setq shown
                (neoment-quit-test--capturing
                 (cl-letf (((symbol-function 'neoment-sync-stop)
                            (lambda (&optional silent)
                              (push (list 'silent silent) stopped)))
                           ((symbol-function 'neoment-http-shutdown)
                            (lambda () (push 'http-shutdown stopped))))
                   (neoment-quit))))
          ;; The HTTP shutdown runs right after sync stops.
          (should (equal stopped '(http-shutdown (silent t))))
          (dolist (buffer buffers) (should-not (buffer-live-p buffer)))
          (should (buffer-live-p other))
          (kill-buffer other))
        (should (file-exists-p file))
        (should (equal shown '("Neoment closed")))
        (sleep-for 0.1)
        (should-not (get-buffer neoment-rooms-buffer-name))))))

(ert-deftest neoment-quit-kills-room-directory ()
  (neoment-test-with-temp-dir
    (neoment-test-with-messages
      (let ((neoment--client nil) (pending nil))
        (neoment-test-new-client)
        (neoment-test-with-http (lambda (args) (push args pending) 'pending)
          (save-window-excursion
            (let* ((directory (neoment-room-directory))
                   (details (with-current-buffer directory
                              (setq neoment-room-directory--rooms
                                    (list '((room_id . "!a:s") (name . "A"))))
                              (neoment-room-directory--render-buffer 1)
                              (neoment-room-directory-details)
                              (get-buffer neoment-room-directory-details-buffer-name))))
              (should (buffer-live-p details))
              (neoment-quit-test--capturing
               (cl-letf (((symbol-function 'neoment-sync-stop) #'ignore))
                 (neoment-quit)))
              (should-not (buffer-live-p directory))
              (should-not (buffer-live-p details))
              ;; The response of the request in flight changes nothing.
              (setq neoment-test--messages nil)
              (funcall (plist-get (car (last pending)) :callback)
                       '(:ok ((chunk . (((room_id . "!b:s")))))))
              (should-not neoment-test--messages)
              (should-not (seq-some (lambda (b)
                                      (eq (buffer-local-value 'major-mode b)
                                          'neoment-room-directory-mode))
                                    (buffer-list))))))))))

(ert-deftest neoment-quit-kills-search-results ()
  (neoment-test-with-temp-dir
    (neoment-test-with-messages
      (let ((neoment--client nil))
        (neoment-test-new-client)
        (neoment-test-with-http (lambda (_) 'pending)
          (save-window-excursion
            (let ((buffer (neoment-search "lunch")))
              (neoment-quit-test--capturing
               (cl-letf (((symbol-function 'neoment-sync-stop) #'ignore))
                 (neoment-quit)))
              (should-not (buffer-live-p buffer))
              ;; The response of the request in flight changes nothing.
              (setq neoment-test--messages nil)
              (funcall (plist-get (car neoment-test--requests) :callback) '(:ok nil))
              (should-not neoment-test--messages)
              (should-not (neoment-search--buffers)))))))))

(ert-deftest neoment-quit-drops-typing-notice ()
  (neoment-test-with-temp-dir
    (neoment-test-with-messages
      (let ((neoment--client nil)
            (neoment-send-typing-notifications t))
        (neoment-test-new-client)
        (neoment-get-room "!r:s")
        (neoment-test-with-http (lambda (_) 'pending)
          (save-window-excursion
            (let ((buffer (neoment-compose-open "!r:s")))
              (with-current-buffer buffer (insert "hi"))
              (should (= (length neoment-test--requests) 1))
              (should neoment-compose--typing-timer)
              (neoment-quit-test--capturing (neoment-quit))
              (should-not (buffer-live-p buffer))
              (should (= (length neoment-test--requests) 1))
              (should-not neoment-compose--typing)
              (should-not (seq-some (lambda (timer)
                                      (eq (timer--function timer)
                                          #'neoment-compose--typing-stop))
                                    timer-list)))))))))

(ert-deftest neoment-quit-kills-sessions-buffer ()
  (neoment-test-with-temp-dir
    (neoment-test-with-messages
      (let ((neoment--client nil))
        (neoment-test-new-client)
        (neoment-test-with-http (lambda (_) 'pending)
          (save-window-excursion
            (let ((sessions (neoment-devices)))
              (should (buffer-live-p sessions))
              (neoment-quit-test--capturing
               (cl-letf (((symbol-function 'neoment-sync-stop) #'ignore))
                 (neoment-quit)))
              (should-not (buffer-live-p sessions)))))))))

(ert-deftest neoment-quit-kills-emails-buffer ()
  (neoment-test-with-temp-dir
    (neoment-test-with-messages
      (let ((neoment--client nil))
        (neoment-test-new-client)
        (neoment-test-with-http (lambda (_) 'pending)
          (save-window-excursion
            (let ((emails (neoment-account-emails)))
              (should (buffer-live-p emails))
              (should (equal (buffer-name emails) "*neoment: emails*"))
              (neoment-quit-test--capturing
               (cl-letf (((symbol-function 'neoment-sync-stop) #'ignore))
                 (neoment-quit)))
              (should-not (buffer-live-p emails)))))))))

(ert-deftest neoment-quit-stops-player ()
  (let* ((process (neoment-quit-test--sleep-process "neoment-mpv"))
         (directory (make-temp-file "neoment-player-test" t))
         (buffer (get-buffer-create neoment-player--buffer-name))
         (neoment-player--state (neoment-player--state-create
                                 :process process :directory directory
                                 :socket (expand-file-name "socket" directory)))
         (neoment--client nil))
    (unwind-protect
        (progn
          (neoment-quit-test--capturing (neoment-quit))
          (should-not (process-live-p process))
          (should-not (file-exists-p directory))
          (should-not (buffer-live-p buffer))
          (should-not neoment-player--state))
      (when (process-live-p process) (delete-process process))
      (when (file-exists-p directory) (delete-directory directory t))
      (when (buffer-live-p buffer) (kill-buffer buffer)))))

(ert-deftest neoment-quit-ends-requests ()
  (neoment-url-test (lambda (_) nil)
    (neoment-test-with-messages
      (let* ((neoment--client nil)
             (neoment-http-ensure-token-function nil)
             (called nil)
             (shown nil)
             processes)
        (neoment-test-new-client)
        (setf (neoment-client-homeserver neoment--client)
              (format "http://127.0.0.1:%d" port))
        (neoment-api-request 'get "/_matrix/client/v3/sync"
                             :callback (lambda (_) (setq called t)))
        (maphash (lambda (p _) (push p processes)) neoment-http--processes)
        (should processes)
        (should (seq-every-p #'process-live-p processes))
        (setq shown (neoment-quit-test--capturing
                     (neoment-quit)
                     (neoment-url-test-wait (lambda () called) 0.5)))
        (should-not (seq-some #'process-live-p processes))
        (should (equal shown '("Neoment closed")))
        (should-not neoment-test--messages)
        (should-not called)))))

;;;; Ending the sync request

(defmacro neoment-quit-test--syncing (handler &rest body)
  "Run BODY logged in to a keep-alive server answering with HANDLER.
The sync loop is stopped and the real token functions are used."
  (declare (indent 1))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let* ((neoment-url-test--requests nil)
              (neoment-http--processes (make-hash-table :test 'eq))
              (neoment-http--generation 0)
              (neoment-http-backend 'url)
              (neoment-http-ensure-token-function #'neoment-token-ensure-fresh)
              (neoment-http-unknown-token-function #'neoment-token-handle-unknown-token)
              (neoment-token--waiters nil)
              (url-show-status nil)
              (neoment--client nil)
              (neoment-sync--running nil)
              (neoment-sync--in-flight nil)
              (neoment-sync--cancel #'ignore)
              (neoment-sync--timer nil)
              (neoment-sync--error-count 0)
              (neoment-sync-after-functions nil)
              (server (neoment-url-test-server ,handler t))
              (port (neoment-url-test-port server))
              (base (format "http://127.0.0.1:%d" port)))
         (neoment-test-new-client)
         (setf (neoment-client-homeserver neoment--client) base)
         (unwind-protect (progn ,@body)
           (neoment-http-shutdown)
           (neoment-sync-stop t)
           (delete-process server))))))

(defconst neoment-quit-test--new-token
  "{\"access_token\":\"AT2\",\"expires_in_ms\":3600000}"
  "Answer of the server to a token refresh.")

(defun neoment-quit-test--count (path)
  "Return how many requests whose target starts with PATH the server got."
  (seq-count (lambda (r) (string-match-p (concat "\\`[A-Z]+ " (regexp-quote path)) r))
             neoment-url-test--requests))

(defun neoment-quit-test--check-sync-ends (end)
  "Check that END ends a sync request on a reused connection for good."
  (neoment-quit-test--syncing
      (lambda (data) (and (string-match-p "\\`GET /a " data) '("200 OK" () "{}")))
    (neoment-url-test-request :url (concat base "/a"))
    (let ((idle (neoment-url-test--client-processes port))
          (opened 0))
      (neoment-sync-start)
      (neoment-url-test-wait
       (lambda () (= (neoment-quit-test--count "/_matrix/client/v3/sync") 1)))
      (let ((buffer (process-buffer (car idle)))
            (count (lambda (&rest _) (setq opened (1+ opened)))))
        (should (buffer-live-p buffer))
        (advice-add 'url-http :before count)
        (unwind-protect (funcall end)
          (advice-remove 'url-http count))
        (should (zerop opened))
        (should-not (buffer-live-p buffer))
        (should-not (neoment-http--owned-buffers))
        (should-not (neoment-url-test--client-processes port))))))

(ert-deftest neoment-sync-stop-does-not-resend ()
  (neoment-quit-test--check-sync-ends (lambda () (neoment-sync-stop t))))

(ert-deftest neoment-quit-does-not-resend-sync ()
  (neoment-quit-test--check-sync-ends
   (lambda () (neoment-quit-test--capturing (neoment-quit)))))

(ert-deftest neoment-sync-stop-then-start ()
  (let ((syncs 0))
    (neoment-quit-test--syncing
        (lambda (data)
          (when (string-match-p "\\`GET /_matrix/client/v3/sync" data)
            (setq syncs (1+ syncs))
            (and (= syncs 2) '("200 OK" () "{\"next_batch\":\"s1\"}"))))
      (neoment-sync-start)
      (neoment-url-test-wait (lambda () (= syncs 1)))
      (neoment-sync-stop t)
      (neoment-sync-start)
      (neoment-url-test-wait (lambda () (neoment-client-sync-token neoment--client)))
      (should (equal (neoment-client-sync-token neoment--client) "s1"))
      (should (zerop neoment-sync--error-count))
      (should-not (neoment-test-message-p "Error syncing")))))

(ert-deftest neoment-sync-stop-spares-reused-connection ()
  ;; The connection of a rejected sync goes back to the pool while the
  ;; token is refreshed, and another request reuses it.
  (neoment-quit-test--syncing
      (lambda (data)
        (and (string-match-p "\\`GET /_matrix/client/v3/sync" data)
             '("401 Unauthorized" () "{\"errcode\":\"M_UNKNOWN_TOKEN\"}")))
    (let ((rejected nil) (opened 0) (called nil))
      (let ((neoment-http-unknown-token-function
             (lambda (&rest _) (setq rejected t))))
        (neoment-sync-start)
        (neoment-url-test-wait (lambda () rejected)))
      (let ((process (car (neoment-url-test--client-processes port)))
            (other (neoment-http-request :url (concat base "/other")
                                         :callback (lambda (r) (setq called r))))
            (count (lambda (&rest _) (setq opened (1+ opened)))))
        (should (eq other process))
        (should neoment-sync--in-flight)
        (neoment-url-test-wait (lambda () (= (neoment-quit-test--count "/other") 1)))
        (advice-add 'url-http :before count)
        (unwind-protect (neoment-sync-stop t)
          (advice-remove 'url-http count))
        (should (process-live-p other))
        (should (buffer-live-p (process-buffer other)))
        (should (zerop opened))
        (should-not called)))))

(defun neoment-quit-test--start-refresh ()
  "Start a sync request that waits for a token refresh."
  (setf (neoment-client-refresh-token neoment--client) "RT"
        (neoment-client-expires-at neoment--client) (truncate (float-time)))
  (neoment-sync-start)
  (should neoment-token--waiters)
  (neoment-url-test-wait
   (lambda () (= (neoment-quit-test--count "/_matrix/client/v3/refresh") 1))))

(ert-deftest neoment-sync-stop-keeps-refresh ()
  ;; Another request waits for the refresh the sync request started.  The
  ;; stopped sync is not sent, and one started again joins the refresh.
  (dolist (restart '(nil t))
    (neoment-quit-test--syncing
        (lambda (data) (and (string-match-p "\\`GET /b " data) '("200 OK" () "{}")))
      (let ((result nil))
        (neoment-quit-test--start-refresh)
        (neoment-api-request 'get "/b" :callback (lambda (r) (setq result r)))
        (neoment-sync-stop t)
        (when restart (neoment-sync-start))
        (should-not result)
        (neoment-url-test-answer "/_matrix/client/v3/refresh"
                                 neoment-quit-test--new-token)
        (neoment-url-test-wait
         (lambda ()
           (and result
                (or (not restart)
                    (= (neoment-quit-test--count "/_matrix/client/v3/sync") 1)))))
        (neoment-url-test-wait #'ignore 0.1)
        (should (equal result '(:ok nil)))
        (should (= (neoment-quit-test--count "/_matrix/client/v3/refresh") 1))
        (should (= (neoment-quit-test--count "/_matrix/client/v3/sync")
                   (if restart 1 0)))))))

(ert-deftest neoment-sync-stop-ends-resent-sync ()
  ;; The sync request in flight was sent after a token refresh, or sent
  ;; again because the server rejected the token.
  (dolist (stale '(t nil))
    (neoment-quit-test--syncing
        (lambda (data)
          (cond ((string-match-p "\\`POST /_matrix/client/v3/refresh" data)
                 (list "200 OK" () neoment-quit-test--new-token))
                ((not (string-search "Bearer AT2" data))
                 '("401 Unauthorized" ()
                   "{\"errcode\":\"M_UNKNOWN_TOKEN\",\"soft_logout\":true}"))))
      (setf (neoment-client-refresh-token neoment--client) "RT"
            (neoment-client-expires-at neoment--client)
            (and stale (truncate (float-time))))
      (neoment-sync-start)
      (neoment-url-test-wait
       (lambda () (= (neoment-quit-test--count "/_matrix/client/v3/sync")
                     (if stale 1 2))))
      (should (neoment-http--owned-buffers))
      (neoment-sync-stop t)
      (should-not (neoment-http--owned-buffers))
      (should-not (seq-some #'process-buffer
                            (neoment-url-test--client-processes port))))))

(ert-deftest neoment-quit-during-sync-refresh-is-silent ()
  (neoment-quit-test--syncing #'ignore
    (let ((called nil))
      (neoment-quit-test--start-refresh)
      (neoment-api-request 'get "/b" :callback (lambda (r) (setq called r)))
      (neoment-quit-test--capturing (neoment-quit))
      (should-not called)
      (should-not neoment-token--waiters)
      (should (zerop (neoment-quit-test--count "/b"))))))

;;;; Restart after quit

(ert-deftest neoment-quit-forgets-token-refresh ()
  ;; Quitting while a token refresh is in flight must not leave later
  ;; requests waiting for it.
  (let ((refreshes 0))
    (neoment-url-test
        (lambda (data)
          (cond
           ((string-match-p "\\`POST /_matrix/client/v3/refresh " data)
            (setq refreshes (1+ refreshes))
            ;; The first refresh never answers: Neoment quits during it.
            (and (> refreshes 1)
                 '("200 OK" ()
                   "{\"access_token\":\"AT2\",\"refresh_token\":\"RT2\",\"expires_in_ms\":3600000}")))
           ((string-match-p "\\`GET /_matrix/client/v3/b " data)
            '("200 OK" () "{\"b\":1}"))))
      (neoment-test-with-temp-dir
        (neoment-test-with-messages
          (let ((neoment--client nil)
                (neoment-token--waiters nil)
                (neoment-http-ensure-token-function #'neoment-token-ensure-fresh)
                (neoment-http-unknown-token-function
                 #'neoment-token-handle-unknown-token)
                (first nil)
                (second nil))
            (neoment-test-new-client)
            (setf (neoment-client-homeserver neoment--client)
                  (format "http://127.0.0.1:%d" port)
                  (neoment-client-refresh-token neoment--client) "RT"
                  (neoment-client-expires-at neoment--client)
                  (+ (truncate (float-time)) 5))
            (neoment-api-request 'get "/_matrix/client/v3/a"
                                 :callback (lambda (r) (setq first r)))
            (should neoment-token--waiters)
            (neoment-url-test-wait (lambda () (= refreshes 1)) 2)
            (neoment-quit-test--capturing (neoment-quit))
            (should-not neoment-token--waiters)
            (neoment-api-request 'get "/_matrix/client/v3/b"
                                 :callback (lambda (r) (setq second r)))
            (neoment-url-test-wait (lambda () second) 3)
            (should (= refreshes 2))
            (should (equal second '(:ok ((b . 1)))))
            (should (equal (neoment-client-access-token neoment--client) "AT2"))
            (should-not first)
            (should-not neoment-token--waiters)))))))

(ert-deftest neoment-quit-forgets-media-downloads ()
  (let ((answer nil))
    (neoment-url-test (lambda (_) (and answer '("200 OK" () "image")))
      (neoment-test-with-temp-dir
        (neoment-test-with-messages
          (let ((neoment--client nil)
                (neoment-http-ensure-token-function nil)
                (neoment-media--downloads (make-hash-table :test 'equal))
                (first nil)
                (second nil))
            (neoment-test-new-client)
            (setf (neoment-client-homeserver neoment--client)
                  (format "http://127.0.0.1:%d" port))
            (neoment-media-download "mxc://s/abc" "abc.png" (lambda (r) (setq first r)))
            (neoment-url-test-wait (lambda () neoment-url-test--requests) 2)
            (should (= (hash-table-count neoment-media--downloads) 1))
            (neoment-quit-test--capturing (neoment-quit))
            (should (zerop (hash-table-count neoment-media--downloads)))
            (setq answer t)
            (neoment-media-download "mxc://s/abc" "abc.png" (lambda (r) (setq second r)))
            (neoment-url-test-wait (lambda () second) 3)
            (should (= (length neoment-url-test--requests) 2))
            (should (eq (car second) :ok))
            (should (file-exists-p (cadr second)))
            (should-not first)))))))

(ert-deftest neoment-logout-forgets-media-downloads ()
  (let ((answer nil))
    (neoment-url-test (lambda (_) (and answer '("200 OK" () "image")))
      (neoment-test-with-temp-dir
        (neoment-test-with-messages
          (let ((neoment--client nil)
                (neoment-http-ensure-token-function nil)
                (neoment-media--downloads (make-hash-table :test 'equal))
                (homeserver (format "http://127.0.0.1:%d" port))
                (results nil))
            (cl-flet ((download ()
                        (neoment-test-new-client)
                        (setf (neoment-client-homeserver neoment--client) homeserver)
                        (neoment-media-download "mxc://s/abc" "abc.png"
                                                (lambda (r) (push r results)))))
              (download)
              (neoment-url-test-wait (lambda () neoment-url-test--requests) 2)
              (neoment-client-reset homeserver)
              ;; The request itself ended too.
              (should-not (neoment-http--owned-buffers))
              (setq answer t)
              (download)
              (neoment-url-test-wait (lambda () results) 3)
              (should (= (length neoment-url-test--requests) 2))
              (should (= (length results) 1))
              (should (file-exists-p (plist-get (car results) :ok))))))))))

(ert-deftest neoment-quit-forgets-profile-and-reply-fetches ()
  (neoment-test-with-temp-dir
    (let ((neoment--client nil)
          (neoment-http-ensure-token-function nil)
          (neoment-http--processes (make-hash-table :test 'eq))
          (neoment-events--profile-requests (make-hash-table :test 'equal))
          (neoment-events--profile-retry-at (make-hash-table :test 'equal))
          (neoment-events--reply-cache (make-hash-table :test 'equal)))
      (neoment-test-new-client)
      (neoment-test-with-http (lambda (_) 'pending)
        (let* ((room (neoment-get-room "!r:s"))
               (message (neoment-message--create :id "$m"))
               (placeholder (neoment-events--reply-to room "$e" message)))
          (neoment-events-fetch-display-name "@u:s")
          (should (= (length neoment-test--requests) 2))
          (neoment-http-shutdown)
          (should (zerop (hash-table-count neoment-events--profile-requests)))
          (should (plist-get (gethash "!r:s $e" neoment-events--reply-cache) :failed))
          ;; Both are fetched again.
          (neoment-events-fetch-display-name "@u:s")
          (should (eq (neoment-events--reply-to room "$e" message) placeholder))
          (should (= (length neoment-test--requests) 4)))))))

(ert-deftest neoment-quit-cancels-pending-login ()
  (let ((neoment--client nil)
        (neoment-auth--cancel-functions nil)
        (cancelled nil))
    (neoment-auth-add-cancel-function (lambda () (setq cancelled t)))
    (should (equal (neoment-quit-test--capturing (neoment-quit))
                   '("Neoment closed")))
    (should cancelled)
    (should-not neoment-auth--cancel-functions)))

(ert-deftest neoment-quit-with-nothing-open ()
  (let ((neoment--client nil))
    (should (equal (neoment-quit-test--capturing (neoment-quit))
                   '("Neoment closed")))))

(ert-deftest neoment-rooms-quit-confirmed ()
  (let ((ran nil))
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t))
              ((symbol-function 'neoment-quit) (lambda () (setq ran t))))
      (neoment-rooms-quit))
    (should ran)))

(ert-deftest neoment-rooms-quit-declined ()
  (let ((ran nil))
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) nil))
              ((symbol-function 'neoment-quit) (lambda () (setq ran t))))
      (should (equal (neoment-quit-test--capturing (neoment-rooms-quit))
                     '("Operation canceled"))))
    (should-not ran)))

(ert-deftest neoment-rooms-quit-key ()
  (should (eq (keymap-lookup neoment-rooms-mode-map "Q") 'neoment-rooms-quit)))

(ert-deftest neoment-quit-drops-local-echoes ()
  (neoment-test-with-temp-dir
    (neoment-test-with-messages
      (let ((neoment--client nil))
        (when (get-buffer "*neoment-unsent*") (kill-buffer "*neoment-unsent*"))
        (neoment-test-new-client)
        (neoment-get-room "!r:s")
        (neoment-test-with-http (lambda (_) 'pending)
          (neoment-test-send "hello")
          (should neoment-echo--list)
          (neoment-quit-test--capturing (neoment-quit))
          (should-not neoment-echo--list)
          (should-not (get-buffer "*neoment-unsent*"))
          ;; The buffer of unsent texts is the user's: quitting keeps it.
          (with-current-buffer (get-buffer-create "*neoment-unsent*")
            (neoment-quit-test--capturing (neoment-quit))
            (should (get-buffer "*neoment-unsent*"))
            (kill-buffer)))))))

(provide 'neoment-quit-test)
;;; neoment-quit-test.el ends here

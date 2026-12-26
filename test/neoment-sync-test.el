;;; neoment-sync-test.el --- Tests for the sync loop  -*- lexical-binding: t; -*-

;;; Commentary:

;; Task 3.9 of the port: the sync request, the loop, retries, and the
;; processing of invited, joined and left rooms, account data and
;; presence.

;;; Code:

(require 'test-helper)
(require 'neoment-sync)
(require 'neoment-room)

(defvar neoment-sync-test--scheduled nil
  "Delays of the syncs scheduled during a test.")

(defmacro neoment-sync-test (handler &rest body)
  "Run BODY with a fresh client and HANDLER answering HTTP requests.
Scheduled syncs are recorded in `neoment-sync-test--scheduled'
instead of running."
  (declare (indent 1))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-sync--running nil)
             (neoment-sync--in-flight nil)
             (neoment-gap--in-flight nil)
             (neoment-sync--cancel #'ignore)
             (neoment-sync--error-count 0)
             (neoment-sync--status-client nil)
             (neoment-sync-after-functions nil)
             (neoment-sync-test--scheduled nil)
             (neoment-desktop-notifications-enabled nil))
         (neoment-test-new-client)
         (neoment-events-reset-caches)
         (cl-letf (((symbol-function 'neoment-sync--schedule)
                    (lambda (delay) (push delay neoment-sync-test--scheduled)))
                   ((symbol-function 'neoment--defer)
                    (lambda (fn &rest args) (apply fn args))))
           (neoment-test-with-http ,handler
             ,@body))))))

(defun neoment-sync-test-query (request)
  "Return the query alist of REQUEST."
  (plist-get request :query))

;;;; Request

(ert-deftest neoment-sync-first-request ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-start)
    (should (neoment-test-message-p "Synchronization started"))
    (let* ((req (car neoment-test--requests))
           (query (neoment-sync-test-query req)))
      (should (equal (plist-get req :url) "https://hs.example/_matrix/client/v3/sync"))
      (should (equal (alist-get 'filter query) neoment-sync-filter))
      (should (equal (alist-get 'full_state query) "true"))
      (should (null (alist-get 'since query)))
      (should (equal (alist-get 'set_presence query) "online"))
      (should (equal (alist-get 'timeout query) "30000"))
      (should (= (plist-get req :timeout) 45)))
    (should (equal (neoment-http-url "https://x/sync" '((filter . "{\"a\":1}")))
                   "https://x/sync?filter=%7B%22a%22%3A1%7D"))
    (should (eq (plist-get (neoment-sync-status) :kind) 'syncing))))

(ert-deftest neoment-sync-later-request-and-presence ()
  (neoment-sync-test (lambda (_) 'pending)
    (setf (neoment-client-sync-token neoment--client) "s1"
          (neoment-client-desired-presence neoment--client) "unavailable")
    (neoment-sync-start)
    (let ((query (neoment-sync-test-query (car neoment-test--requests))))
      (should (null (alist-get 'full_state query)))
      (should (equal (alist-get 'since query) "s1"))
      (should (equal (alist-get 'set_presence query) "unavailable")))))

(ert-deftest neoment-sync-single-request ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-start)
    (neoment-sync-start)
    (neoment-sync--run)
    (should (= (length neoment-test--requests) 1))))

(ert-deftest neoment-sync-success-updates-status ()
  (neoment-sync-test (lambda (_) '(:ok ((next_batch . "s2"))))
    (let ((after nil))
      (add-hook 'neoment-sync-after-functions (lambda (ids) (push ids after)))
      (neoment-sync-start)
      (should (equal (neoment-client-sync-token neoment--client) "s2"))
      (should (<= (abs (- (plist-get (neoment-sync-status) :last-sync) (float-time))) 2))
      (should (= (plist-get (neoment-sync-status) :current-count) 1))
      (should (eq (plist-get (neoment-sync-status) :kind) 'stopped))
      (should (equal after '(nil)))
      (should (equal neoment-sync-test--scheduled '(0))))))

(ert-deftest neoment-sync-retries ()
  (neoment-sync-test (lambda (_) '(:error (:status nil :error "Timeout")))
    (neoment-sync-start)
    (dotimes (_ 3) (neoment-sync--run))
    (should (= (length neoment-test--requests) 4))
    (should (equal (seq-filter (lambda (m) (string-prefix-p "[Neoment] Error" m))
                               neoment-test--messages)
                   '("[Neoment] Error syncing: Timeout\nRetrying..."
                     "[Neoment] Error syncing: Timeout\nRetrying..."
                     "[Neoment] Error syncing: Timeout\nRetrying..."
                     "[Neoment] Error syncing: Timeout")))
    (should (equal neoment-sync-test--scheduled '(8 4 2 1)))))

(defun neoment-sync-test-last-error ()
  "Return the last sync error message shown."
  (car (last (seq-filter (lambda (m) (string-prefix-p "[Neoment] Error" m))
                         neoment-test--messages))))

(ert-deftest neoment-sync-retry-delay-capped ()
  (neoment-sync-test (lambda (_) '(:error (:status nil :error "Timeout")))
    (neoment-sync-start)
    (dotimes (_ 8) (neoment-sync--run))
    (should (equal neoment-sync-test--scheduled
                   '(60 60 60 32 16 8 4 2 1)))))

(ert-deftest neoment-sync-success-resets-backoff ()
  (let ((fail t))
    (neoment-sync-test (lambda (_) (if fail
                                       '(:error (:status nil :error "Timeout"))
                                     '(:ok ((next_batch . "s2")))))
      (neoment-sync-start)
      (dotimes (_ 2) (neoment-sync--run))
      (setq fail nil)
      (neoment-sync--run)
      (setq fail t)
      (neoment-sync--run)
      (should (equal neoment-sync-test--scheduled '(1 0 4 2 1)))
      (should (string-suffix-p "Retrying..." (neoment-sync-test-last-error))))))

(ert-deftest neoment-sync-start-resets-backoff ()
  (neoment-sync-test (lambda (_) '(:error (:status nil :error "Timeout")))
    (neoment-sync-start)
    (dotimes (_ 4) (neoment-sync--run))
    (should (equal (car neoment-sync-test--scheduled) 16))
    (neoment-sync-start)
    (should (equal (car neoment-sync-test--scheduled) 1))
    (should (string-suffix-p "Retrying..." (neoment-sync-test-last-error)))))

(defun neoment-sync-test-msg (id ts)
  "Return the JSON text of a message event ID with timestamp TS."
  (format "{\"type\":\"m.room.message\",\"event_id\":\"%s\",\"sender\":\"@bob:s\",
            \"origin_server_ts\":%d,\"content\":{\"msgtype\":\"m.text\",\"body\":\"%s\"}}"
          id ts id))

(defun neoment-sync-test-timeline (room-id &rest events)
  "Return a sync response with EVENTS (JSON texts) in ROOM-ID's timeline."
  (neoment-json-decode
   (format "{\"next_batch\":\"s2\",\"rooms\":{\"join\":{\"%s\":{\"timeline\":{\"events\":[%s]}}}}}"
           room-id (string-join events ","))))

(defmacro neoment-sync-test-failing-events (ids &rest body)
  "Run BODY with `neoment-events-handle' signaling for the event IDS."
  (declare (indent 1))
  `(let ((handle (symbol-function 'neoment-events-handle)))
     (cl-letf (((symbol-function 'neoment-events-handle)
                (lambda (room event &optional is-history)
                  (if (member (alist-get 'event_id event) ,ids)
                      (error "Boom %s" (alist-get 'event_id event))
                    (funcall handle room event is-history)))))
       ,@body)))

(defun neoment-sync-test-skip-messages ()
  "Return the skip report messages shown so far."
  (seq-filter (lambda (m) (string-prefix-p "[Neoment] Skipped " m))
              neoment-test--messages))

(defun neoment-sync-test-error-p ()
  "Return non-nil when a sync error was shown."
  (seq-find (lambda (m) (string-prefix-p "[Neoment] Error syncing: " m))
            neoment-test--messages))

(defun neoment-sync-test-skip-warning-p (msg)
  "Return non-nil when MSG is the only skip report and was shown at `warn'."
  (and (equal (neoment-sync-test-skip-messages) (list msg))
       (eq (neoment-test-message-level msg) 'warn)))

(ert-deftest neoment-sync-non-object-timeline-entry-skipped ()
  (let ((debug-on-error nil))
    (neoment-sync-test
        (lambda (_) (list :ok (neoment-sync-test-timeline
                               "!r:s" "42" (neoment-sync-test-msg "$a" 10))))
      (neoment-room-set-tracked (neoment-get-room "!r:s") t)
      (neoment-sync-start)
      (should (neoment-room-get-message (neoment-has-room "!r:s") "$a"))
      (should-not (neoment-sync-test-error-p))
      (should (neoment-sync-test-skip-warning-p
               "[Neoment] Skipped 1 event(s) that failed to process: !r:s: Event is not a JSON object: 42"))
      (should (equal (neoment-client-sync-token neoment--client) "s2"))
      (should (equal neoment-sync-test--scheduled '(0)))
      (should-not neoment-sync--in-flight))))

(ert-deftest neoment-sync-bad-timeline-event-skipped ()
  (let ((debug-on-error nil))
    (neoment-sync-test
        (lambda (_) (list :ok (neoment-sync-test-timeline
                               "!r:s" (neoment-sync-test-msg "$a" 10)
                               (neoment-sync-test-msg "$bad" 20)
                               (neoment-sync-test-msg "$b" 30))))
      (let ((room (neoment-get-room "!r:s")))
        (neoment-room-set-tracked room t)
        (neoment-sync-test-failing-events '("$bad")
          (neoment-sync-start))
        (should (neoment-room-get-message room "$a"))
        (should (neoment-room-get-message room "$b"))
        (should-not (neoment-sync-test-error-p))
        (should (neoment-sync-test-skip-warning-p
                 "[Neoment] Skipped 1 event(s) that failed to process: !r:s $bad: Boom $bad"))
        (should (equal (neoment-client-sync-token neoment--client) "s2"))
        (should (equal neoment-sync-test--scheduled '(0)))))))

(ert-deftest neoment-sync-debug-on-error-not-skipped ()
  ;; `condition-case-unless-debug' enters the debugger before its
  ;; handler runs.  The stub debugger records the error and leaves
  ;; like quitting the real one, so the event is never skipped.
  (let* ((entered nil)
         (debug-on-error t)
         (debugger (lambda (&rest args)
                     (push args entered)
                     (throw 'neoment-sync-test-quit nil))))
    (neoment-sync-test
        (lambda (_) (list :ok (neoment-sync-test-timeline
                               "!r:s" (neoment-sync-test-msg "$bad" 20))))
      (neoment-sync-test-failing-events '("$bad")
        (catch 'neoment-sync-test-quit
          (neoment-sync-start)))
      (should (equal (cadr (car entered)) '(error "Boom $bad")))
      (should-not (neoment-sync-test-skip-messages))
      ;; Quitting the debugger leaves the token alone but still
      ;; schedules a retry, so the loop keeps running.
      (should (null (neoment-client-sync-token neoment--client)))
      (should (equal neoment-sync-test--scheduled
                     (list neoment-sync--retry-delay)))
      (should neoment-sync--running)
      (should-not neoment-sync--in-flight))))

;; The tests below leave processing with a `throw' instead of the
;; debugger: in batch Emacs enters the debugger once per input event,
;; so only one test per run can rely on it.

(defmacro neoment-sync-test-throwing-event (id before &rest body)
  "Run BODY with `neoment-events-handle' leaving non-locally on event ID.
BEFORE is evaluated just before the throw."
  (declare (indent 2))
  `(let ((handle (symbol-function 'neoment-events-handle)))
     (cl-letf (((symbol-function 'neoment-events-handle)
                (lambda (room event &optional is-history)
                  (if (equal (alist-get 'event_id event) ,id)
                      (progn ,before (throw 'neoment-sync-test-quit nil))
                    (funcall handle room event is-history)))))
       ,@body)))

(ert-deftest neoment-sync-non-local-exit-schedules-retry ()
  (neoment-sync-test
      (lambda (_) (list :ok (neoment-sync-test-timeline
                             "!r:s" (neoment-sync-test-msg "$quit" 20))))
    (neoment-sync-test-throwing-event "$quit" nil
      (catch 'neoment-sync-test-quit
        (neoment-sync-start)))
    (should (null (neoment-client-sync-token neoment--client)))
    (should (equal neoment-sync-test--scheduled
                   (list neoment-sync--retry-delay)))))

(ert-deftest neoment-sync-non-local-exit-keeps-error-count ()
  (let ((quit nil))
    (neoment-sync-test
        (lambda (_) (if quit
                        (list :ok (neoment-sync-test-timeline
                                   "!r:s" (neoment-sync-test-msg "$quit" 20)))
                      '(:error (:status nil :error "Timeout"))))
      (neoment-sync-start)
      (neoment-sync--run)
      (setq quit t)
      (neoment-sync-test-throwing-event "$quit" nil
        (catch 'neoment-sync-test-quit
          (neoment-sync--run)))
      (should (null (neoment-client-sync-token neoment--client)))
      (setq quit nil)
      (neoment-sync--run)
      (should (equal (neoment-sync-test-last-error)
                     "[Neoment] Error syncing: Timeout\nRetrying..."))
      (should (equal neoment-sync-test--scheduled '(4 1 2 1))))))

;; A start while a retry timer is pending cancels that timer, so it
;; cannot fire an extra sync later.
(ert-deftest neoment-sync-start-cancels-pending-timer ()
  (neoment-sync-test (lambda (_) 'pending)
    (let* ((timer (run-at-time 1000 nil #'ignore))
           (neoment-sync--timer timer))
      (unwind-protect
          (progn
            (neoment-sync-start)
            (should-not (memq timer timer-list))
            (should-not neoment-sync--timer)
            (should (= (length neoment-test--requests) 1)))
        (cancel-timer timer)))))

(ert-deftest neoment-sync-non-local-exit-after-stop-no-retry ()
  (neoment-sync-test
      (lambda (_) (list :ok (neoment-sync-test-timeline
                             "!r:s" (neoment-sync-test-msg "$quit" 20))))
    (neoment-sync-test-throwing-event "$quit" (neoment-sync-stop t)
      (catch 'neoment-sync-test-quit
        (neoment-sync-start)))
    (should-not neoment-sync-test--scheduled)))

(ert-deftest neoment-sync-skips-reported-on-top-level-error ()
  (let ((debug-on-error nil))
    (neoment-sync-test
        (lambda (_) (list :ok (neoment-sync-test-timeline
                               "!r:s" (neoment-sync-test-msg "$bad" 20))))
      (neoment-sync-test-failing-events '("$bad")
        (cl-letf (((symbol-function 'neoment-sync--process-presence)
                   (lambda (_) (error "Top"))))
          (neoment-sync-start)))
      (should (neoment-sync-test-skip-warning-p
               "[Neoment] Skipped 1 event(s) that failed to process: !r:s $bad: Boom $bad"))
      (should (neoment-test-message-p "Error syncing: Top\nRetrying..."))
      (should (equal (neoment-client-sync-token neoment--client) "s2")))))

(ert-deftest neoment-sync-processing-error-counts-toward-backoff ()
  (let ((debug-on-error nil)
        (fail t))
    (neoment-sync-test
        (lambda (_) (if fail
                        '(:error (:status nil :error "Timeout"))
                      '(:ok ((next_batch . "s2")))))
      (cl-letf (((symbol-function 'neoment-sync--process-presence)
                 (lambda (_) (error "Top"))))
        (neoment-sync-start)
        (setq fail nil)
        (neoment-sync--run))
      (should (equal (neoment-sync-test-last-error)
                     "[Neoment] Error syncing: Top\nRetrying..."))
      (should (equal neoment-sync-test--scheduled '(2 1))))))

(ert-deftest neoment-sync-non-string-next-batch-ignored ()
  (neoment-sync-test (lambda (_) 'pending)
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-sync-process '((next_batch . 42)))
    (should (equal (neoment-client-sync-token neoment--client) "s1"))
    (neoment-sync-process '((next_batch . "s2")))
    (should (equal (neoment-client-sync-token neoment--client) "s2"))))

(ert-deftest neoment-sync-bad-invite-state-event-skipped ()
  (let ((debug-on-error nil))
    (neoment-sync-test (lambda (_) 'pending)
      (let ((handle (symbol-function 'neoment-events-handle-invited)))
        (cl-letf (((symbol-function 'neoment-events-handle-invited)
                   (lambda (room event)
                     (if (equal (alist-get 'type event) "m.room.topic")
                         (error "Boom")
                       (funcall handle room event)))))
          (neoment-sync-process
           (neoment-json-decode
            "{\"rooms\":{\"invite\":{\"!i:s\":{\"invite_state\":{\"events\":[
               {\"type\":\"m.room.topic\",\"content\":{\"topic\":\"T\"}},
               {\"type\":\"m.room.name\",\"content\":{\"name\":\"Inv\"}}]}}}}}"))))
      (should (equal (neoment-room-display-name "!i:s") "Inv"))
      (should (neoment-sync-test-skip-warning-p
               "[Neoment] Skipped 1 event(s) that failed to process: !i:s: Boom")))))

(ert-deftest neoment-sync-failing-invited-room-isolated ()
  (let ((debug-on-error nil))
    (neoment-sync-test (lambda (_) 'pending)
      (let ((get (symbol-function 'neoment-get-invited-room)))
        (cl-letf (((symbol-function 'neoment-get-invited-room)
                   (lambda (room-id)
                     (if (equal room-id "!bad:s")
                         (error "Boom")
                       (funcall get room-id)))))
          (should (equal (neoment-sync-process
                          (neoment-json-decode
                           "{\"rooms\":{\"invite\":{
                              \"!bad:s\":{\"invite_state\":{\"events\":[
                                {\"type\":\"m.room.name\",\"content\":{\"name\":\"B\"}}]}},
                              \"!good:s\":{\"invite_state\":{\"events\":[
                                {\"type\":\"m.room.name\",\"content\":{\"name\":\"G\"}}]}}}}}"))
                         '("!good:s")))))
      (should (equal (neoment-room-display-name "!good:s") "G"))
      (should-not (neoment-sync-test-error-p))
      (should (neoment-sync-test-skip-warning-p
               "[Neoment] Skipped 1 event(s) that failed to process: !bad:s: Boom")))))

(ert-deftest neoment-sync-failing-left-room-isolated ()
  (let ((debug-on-error nil))
    (neoment-sync-test (lambda (_) 'pending)
      (neoment-get-room "!bad:s")
      (neoment-get-room "!good:s")
      (let ((remove (symbol-function 'neoment-remove-room)))
        (cl-letf (((symbol-function 'neoment-remove-room)
                   (lambda (room-id)
                     (if (equal room-id "!bad:s")
                         (error "Boom")
                       (funcall remove room-id)))))
          (neoment-sync-process
           (neoment-json-decode
            "{\"rooms\":{\"leave\":{\"!bad:s\":{},\"!good:s\":{}}}}"))))
      (should-not (neoment-has-room "!good:s"))
      (should (neoment-has-room "!bad:s"))
      (should-not (neoment-sync-test-error-p))
      (should (neoment-sync-test-skip-warning-p
               "[Neoment] Skipped 1 event(s) that failed to process: !bad:s: Boom")))))

(ert-deftest neoment-sync-bad-presence-event-skipped ()
  (let ((debug-on-error nil))
    (neoment-sync-test (lambda (_) 'pending)
      (let ((set (symbol-function 'neoment-set-presence)))
        (cl-letf (((symbol-function 'neoment-set-presence)
                   (lambda (user-id presence)
                     (if (equal user-id "@bad:s")
                         (error "Boom")
                       (funcall set user-id presence)))))
          (neoment-sync-process
           (neoment-json-decode
            "{\"presence\":{\"events\":[
               {\"type\":\"m.presence\",\"sender\":\"@bad:s\",\"content\":{\"presence\":\"online\"}},
               {\"type\":\"m.presence\",\"sender\":\"@good:s\",\"content\":{\"presence\":\"online\"}}]}}"))))
      (should (equal (plist-get (neoment-get-presence "@good:s") :presence) "online"))
      (should (neoment-sync-test-skip-warning-p
               "[Neoment] Skipped 1 event(s) that failed to process: presence: Boom")))))

(ert-deftest neoment-sync-two-bad-events-one-report ()
  (let ((debug-on-error nil))
    (neoment-sync-test (lambda (_) 'pending)
      (neoment-sync-test-failing-events '("$bad1" "$bad2")
        (neoment-sync-process
         (neoment-sync-test-timeline
          "!r:s" (neoment-sync-test-msg "$bad1" 10)
          (neoment-sync-test-msg "$bad2" 20))))
      (let ((skips (neoment-sync-test-skip-messages)))
        (should (= (length skips) 1))
        (should (string-prefix-p
                 "[Neoment] Skipped 2 event(s) that failed to process: "
                 (car skips))))
      (setq neoment-test--messages nil)
      (neoment-sync-process
       (neoment-sync-test-timeline "!r:s" (neoment-sync-test-msg "$ok" 30)))
      (should-not (neoment-sync-test-skip-messages)))))

(ert-deftest neoment-sync-failing-room-isolated ()
  (let ((debug-on-error nil))
    (neoment-sync-test (lambda (_) 'pending)
      (neoment-room-set-tracked (neoment-get-room "!good:s") t)
      (let ((updated
             (cl-letf (((symbol-function 'neoment-notify-room-counts-changed)
                        (lambda (room &rest _)
                          (when (equal (neoment-room-id room) "!bad:s")
                            (error "Boom")))))
               (neoment-sync-process
                (neoment-json-decode
                 (format "{\"rooms\":{\"join\":{
                     \"!bad:s\":{\"unread_notifications\":{\"notification_count\":1}},
                     \"!good:s\":{\"timeline\":{\"events\":[%s]}}}}}"
                         (neoment-sync-test-msg "$g" 10)))))))
        (should (neoment-room-get-message (neoment-has-room "!good:s") "$g"))
        (should (member "!bad:s" updated))
        (should (member "!good:s" updated))
        (should-not (neoment-sync-test-error-p))
        (should (equal (neoment-sync-test-skip-messages)
                       '("[Neoment] Skipped 1 event(s) that failed to process: !bad:s: Boom")))))))

(ert-deftest neoment-sync-top-level-error-advances-token ()
  (neoment-sync-test (lambda (_) '(:ok ((next_batch . "s2"))))
    (cl-letf (((symbol-function 'neoment-sync-process)
               (lambda (_) (error "Boom"))))
      (neoment-sync-start))
    (should (neoment-test-message-p "Error syncing: Boom\nRetrying..."))
    (should (equal (neoment-client-sync-token neoment--client) "s2"))
    (should (equal neoment-sync-test--scheduled '(1)))))

(ert-deftest neoment-sync-stop-drops-response ()
  (let (pending)
    (neoment-sync-test (lambda (args) (setq pending args) 'pending)
      (neoment-sync-start)
      (neoment-sync-stop)
      (should (neoment-test-message-p "Synchronization stopped"))
      (funcall (plist-get pending :callback) '(:ok ((next_batch . "late"))))
      (should (null (neoment-client-sync-token neoment--client)))
      (should (null neoment-sync-test--scheduled)))))

(ert-deftest neoment-sync-stale-client-dropped ()
  (let (pending)
    (neoment-sync-test (lambda (args) (setq pending args) 'pending)
      (neoment-sync-start)
      (neoment-test-new-client)
      (funcall (plist-get pending :callback) '(:ok ((next_batch . "late"))))
      (should (null (neoment-client-sync-token neoment--client))))))

(ert-deftest neoment-sync-saves-every-tenth ()
  (neoment-sync-test (lambda (_) '(:ok ((next_batch . "s"))))
    (let ((saves 0))
      (cl-letf (((symbol-function 'neoment-storage-save-session)
                 (lambda (&rest _) (cl-incf saves))))
        (neoment-sync-start)
        ;; The save comes right before the next request.
        (dotimes (_ 9) (neoment-sync--run))
        (should (= saves 0))
        (dotimes (_ 11) (neoment-sync--run))
        (should (= saves 2))))))

;;;; Processing

(ert-deftest neoment-sync-processing-order ()
  (neoment-sync-test (lambda (_) 'pending)
    (let ((calls nil))
      (cl-letf (((symbol-function 'neoment-notify-clear-candidates) (lambda () (push 'clear calls)))
                ((symbol-function 'neoment-sync--process-knocked) (lambda (_) (push 'knock calls) nil))
                ((symbol-function 'neoment-sync--process-invited) (lambda (_) (push 'invite calls) nil))
                ((symbol-function 'neoment-sync--process-joined) (lambda (_) (push 'join calls) nil))
                ((symbol-function 'neoment-sync--process-left) (lambda (&rest _) (push 'leave calls) nil))
                ((symbol-function 'neoment-sync--process-account-data) (lambda (_) (push 'account calls) nil))
                ((symbol-function 'neoment-sync--process-presence) (lambda (_) (push 'presence calls) nil)))
        (neoment-sync-process '((next_batch . "x"))))
      (should (equal (nreverse calls) '(clear knock invite join leave account presence clear))))))

(ert-deftest neoment-sync-invited-room-by-alias ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process
     (neoment-json-decode
      "{\"rooms\":{\"invite\":{\"!i:s\":{\"invite_state\":{\"events\":[
         {\"type\":\"m.room.canonical_alias\",\"content\":{\"alias\":\"#dev:example.org\"}},
         {\"type\":\"m.room.topic\",\"content\":{\"topic\":\"T\"}},
         {\"type\":\"m.room.member\",\"state_key\":\"@a:s\",
          \"content\":{\"membership\":\"join\",\"displayname\":\"A\"}}]}}}}}"))
    (let ((room (neoment-has-invited-room "!i:s")))
      (should (equal (neoment-room-display-name "!i:s") "#dev:example.org"))
      (should (equal (neoment-invited-room-topic room) "T"))
      (should (equal (neoment-invited-room-members room) '(("@a:s" . "A")))))))

(ert-deftest neoment-sync-joined-counts-trigger ()
  (neoment-sync-test (lambda (_) 'pending)
    (let ((calls nil))
      (cl-letf (((symbol-function 'neoment-notify-room-counts-changed)
                 (lambda (_room &rest counts) (push (take 4 counts) calls))))
        (neoment-sync-process
         (neoment-json-decode
          "{\"rooms\":{\"join\":{\"!r:s\":{
             \"unread_notifications\":{\"notification_count\":2,\"highlight_count\":0},
             \"summary\":{\"m.joined_member_count\":3}}}}}"))
        (let ((room (neoment-has-room "!r:s")))
          (should (= (neoment-room-unread-notifications room) 2))
          (should (= (neoment-room-joined-member-count room) 3)))
        (should (equal calls '((0 0 2 0))))))))

(defun neoment-sync-test-thread-reply-sync (limited)
  "Return a sync with one thread reply in !r:s, LIMITED or not."
  (neoment-json-decode
   (format "{\"rooms\":{\"join\":{\"!r:s\":{\"timeline\":{\"limited\":%s,
      \"events\":[{\"type\":\"m.room.message\",\"event_id\":\"$r\",
        \"sender\":\"@bob:s\",\"origin_server_ts\":20,
        \"content\":{\"msgtype\":\"m.text\",\"body\":\"reply\",
          \"m.relates_to\":{\"rel_type\":\"m.thread\",\"event_id\":\"$root\"}}}]}}}}}"
           (if limited "true" "false"))))

(ert-deftest neoment-sync-limited-thread-reply-marks-unread ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process (neoment-sync-test-thread-reply-sync t))
    (let ((room (neoment-has-room "!r:s")))
      (should (equal (plist-get (neoment-room-unread-activity room) :event-id) "$r"))
      (should (neoment-room-unread-p room)))))

(ert-deftest neoment-sync-thread-reply-without-gap-stays-read ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process (neoment-sync-test-thread-reply-sync nil))
    (let ((room (neoment-has-room "!r:s")))
      (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$r"))
      (should-not (neoment-room-unread-activity room))
      (should-not (neoment-room-unread-p room)))))

(defun neoment-sync-test-state-sync (state timeline)
  "Return a limited sync for !r:s with STATE and TIMELINE event JSON lists."
  (neoment-json-decode
   (format "{\"rooms\":{\"join\":{\"!r:s\":{
      \"state\":{\"events\":[%s]},
      \"timeline\":{\"limited\":true,\"events\":[%s]}}}}}"
           state timeline)))

(ert-deftest neoment-sync-timeline-state-overrides-state-block ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process
     (neoment-sync-test-state-sync
      "{\"type\":\"m.room.name\",\"event_id\":\"$n1\",\"sender\":\"@a:s\",
        \"state_key\":\"\",\"origin_server_ts\":100,\"content\":{\"name\":\"Old\"}}"
      "{\"type\":\"m.room.name\",\"event_id\":\"$n2\",\"sender\":\"@a:s\",
        \"state_key\":\"\",\"origin_server_ts\":2000,\"content\":{\"name\":\"New\"}}"))
    (should (equal (neoment-room-name (neoment-has-room "!r:s")) "New"))))

(ert-deftest neoment-sync-timeline-join-overrides-state-leave ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process
     (neoment-sync-test-state-sync
      "{\"type\":\"m.room.member\",\"event_id\":\"$m1\",\"sender\":\"@bob:s\",
        \"state_key\":\"@bob:s\",\"origin_server_ts\":100,
        \"content\":{\"membership\":\"leave\"}}"
      "{\"type\":\"m.room.member\",\"event_id\":\"$m2\",\"sender\":\"@bob:s\",
        \"state_key\":\"@bob:s\",\"origin_server_ts\":2000,
        \"content\":{\"membership\":\"join\"}}"))
    (should (gethash "@bob:s" (neoment-room-members (neoment-has-room "!r:s"))))))

(ert-deftest neoment-sync-state-block-alone-applies ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process
     (neoment-sync-test-state-sync
      "{\"type\":\"m.room.topic\",\"event_id\":\"$t1\",\"sender\":\"@a:s\",
        \"state_key\":\"\",\"origin_server_ts\":100,\"content\":{\"topic\":\"Hello\"}}"
      ""))
    (should (equal (neoment-room-topic (neoment-has-room "!r:s")) "Hello"))))

;; A power-levels change in the timeline counts as a room change, so
;; the room buffer re-renders its read-only notice.
(ert-deftest neoment-sync-timeline-power-levels-change-updates-room ()
  (neoment-sync-test (lambda (_) 'pending)
    (let* ((data (neoment-json-get
                  (neoment-sync-test-state-sync
                   ""
                   "{\"type\":\"m.room.power_levels\",\"event_id\":\"$p\",
                     \"sender\":\"@a:s\",\"state_key\":\"\",
                     \"origin_server_ts\":2000,
                     \"content\":{\"events_default\":50,\"users\":{\"@me:s\":0}}}")
                  'rooms 'join))
           (updated (neoment-sync--process-joined data))
           (room (neoment-has-room "!r:s")))
      (should (member "!r:s" updated))
      (should (equal (plist-get (neoment-room-power-levels room) :events-default) 50))
      (should-not (neoment-room-can-send-p room "m.room.message"))
      (should (zerop (hash-table-count (neoment-room-messages room))))
      ;; The same content again is no change.
      (should-not (neoment-sync--process-joined-room
                   "!r:s" (cdar data))))))

;; Issue #67: a malformed attachment info does not fail the batch.
(ert-deftest neoment-sync-malformed-attachment-info-continues ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-room-set-tracked (neoment-get-room "!r:s") t)
    (neoment-sync-process
     (neoment-sync-test-state-sync
      ""
      "{\"type\":\"m.room.message\",\"event_id\":\"$img\",\"sender\":\"@bob:s\",
        \"origin_server_ts\":1000,\"content\":{\"msgtype\":\"m.image\",
        \"body\":\"pic\",\"url\":\"mxc://s/i\",\"info\":\"x\"}},
       {\"type\":\"m.room.message\",\"event_id\":\"$t1\",\"sender\":\"@bob:s\",
        \"origin_server_ts\":2000,\"content\":{\"msgtype\":\"m.text\",\"body\":\"hi\"}}"))
    (let ((room (neoment-has-room "!r:s")))
      (should (neoment-room-get-message room "$img"))
      (should (neoment-room-get-message room "$t1")))))

(defun neoment-sync-test-state-texts (room)
  "Return the contents of the state messages of ROOM."
  (mapcar #'neoment-message-content
          (seq-filter #'neoment-message-is-state
                      (hash-table-values (neoment-room-messages room)))))

(ert-deftest neoment-sync-state-block-join-adds-no-message ()
  (neoment-sync-test (lambda (_) 'pending)
    (let ((room (neoment-get-room "!r:s")))
      (neoment-room-set-tracked room t)
      (neoment-sync-process
       (neoment-sync-test-state-sync
        "{\"type\":\"m.room.member\",\"event_id\":\"$m1\",\"sender\":\"@bob:s\",
          \"state_key\":\"@bob:s\",\"origin_server_ts\":100,
          \"content\":{\"membership\":\"join\"}}"
        "{\"type\":\"m.room.message\",\"event_id\":\"$t1\",\"sender\":\"@bob:s\",
          \"origin_server_ts\":2000,\"content\":{\"msgtype\":\"m.text\",\"body\":\"hi\"}}"))
      (should (gethash "@bob:s" (neoment-room-members room)))
      (should (neoment-room-get-message room "$t1"))
      (should-not (neoment-room-get-message room "$m1"))
      (should-not (seq-find (lambda (text) (string-prefix-p "Membership:" text))
                            (neoment-sync-test-state-texts room))))))

(ert-deftest neoment-sync-only-timeline-adds-state-messages ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-set-display-name "@a:s" "Alice" 1)
    (let ((room (neoment-get-room "!r:s")))
      (neoment-room-set-tracked room t)
      (neoment-sync-process
       (neoment-sync-test-state-sync
        "{\"type\":\"m.room.name\",\"event_id\":\"$n1\",\"sender\":\"@a:s\",
          \"state_key\":\"\",\"origin_server_ts\":100,\"content\":{\"name\":\"Old\"}}"
        "{\"type\":\"m.room.name\",\"event_id\":\"$n2\",\"sender\":\"@a:s\",
          \"state_key\":\"\",\"origin_server_ts\":2000,\"content\":{\"name\":\"New\"}}"))
      (should (equal (neoment-sync-test-state-texts room)
                     '("Alice set the room name to New"))))))

(ert-deftest neoment-sync-heroes-name ()
  (neoment-sync-test (lambda (_) 'pending)
    ;; Heroes of a room without member names use the global profile names.
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-set-display-name "@bob:s" "Bob" 1)
    (cl-flet ((name (summary)
                (neoment-sync-process
                 `((rooms (join (!h:s (summary . ,summary))))))
                (prog1 (neoment-room-display-name "!h:s")
                  (neoment-remove-room "!h:s"))))
      (should (equal (name '((m.heroes "@alice:s" "@bob:s") (m.joined_member_count . 5)
                             (m.invited_member_count . 0)))
                     "Alice, Bob and 3 others"))
      (should (equal (name '((m.heroes "@alice:s" "@bob:s") (m.joined_member_count . 3)))
                     "Alice, Bob"))
      (should (equal (name '((m.heroes) (m.joined_member_count . 1))) "Empty room"))
      (should (equal (name '((m.heroes "@alice:s") (m.joined_member_count . 1)))
                     "Empty room (was Alice)"))
      (should (equal (name '((m.heroes "@alice:s" "@bob:s" "@c:s") (m.joined_member_count . 1)))
                     "Empty room (was Alice and 2 others)")))))

(defun neoment-sync-test-leave (sender &optional membership)
  "Return a rooms.leave entry for !r:s where SENDER removed @me:s.
MEMBERSHIP is the new membership of @me:s, \"leave\" by default."
  (neoment-json-decode
   (format "{\"rooms\":{\"leave\":{\"!r:s\":{\"timeline\":{\"events\":[
      {\"type\":\"m.room.member\",\"event_id\":\"$l\",\"sender\":%S,
       \"state_key\":\"@me:s\",\"origin_server_ts\":5,
       \"content\":{\"membership\":%S},
       \"unsigned\":{\"prev_content\":{\"membership\":\"join\"}}}]}}}}}"
           sender (or membership "leave"))))

(ert-deftest neoment-sync-left-rooms ()
  ;; Kicked by another user, not initial.
  (neoment-sync-test (lambda (_) 'pending)
    (let ((dialogs nil))
      (setf (neoment-client-sync-token neoment--client) "s1")
      (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
      (neoment-test-set-member-name "!r:s" "@mod:s" "@mod:s")
      (let ((neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs))))
        (neoment-sync-process (neoment-sync-test-leave "@mod:s")))
      (should-not (neoment-has-room "!r:s"))
      (should (equal dialogs
                     '("Room: dev\n\nMembership: @me:s was removed from the room by @mod:s\n\nPress OK to acknowledge.")))))
  ;; Self-leave: no dialog.
  (neoment-sync-test (lambda (_) 'pending)
    (let ((dialogs nil))
      (setf (neoment-client-sync-token neoment--client) "s1")
      (neoment-get-room "!r:s")
      (let ((neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs))))
        (neoment-sync-process (neoment-sync-test-leave "@me:s")))
      (should-not (neoment-has-room "!r:s"))
      (should-not dialogs)))
  ;; Initial sync: no dialog.
  (neoment-sync-test (lambda (_) 'pending)
    (let ((dialogs nil))
      (neoment-get-room "!r:s")
      (let ((neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs))))
        (neoment-sync-process (neoment-sync-test-leave "@mod:s")))
      (should-not dialogs)))
  ;; Unknown room: not created.
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process (neoment-sync-test-leave "@mod:s"))
    (should-not (neoment-has-room "!r:s"))
    (should-not (neoment-has-invited-room "!r:s"))))

;; A room removed by sync closes its room and thread buffers (#195).
(defmacro neoment-sync-test-with-room-buffers (vars &rest body)
  "Run BODY with VARS bound to buffers showing rooms.
VARS is (ROOM THREAD OTHER): ROOM shows !r:s, THREAD shows thread
$root of !r:s and OTHER shows !other:s.  Buffers still live are
killed afterwards."
  (declare (indent 1))
  (let ((room (nth 0 vars)) (thread (nth 1 vars)) (other (nth 2 vars)))
    `(let ((,room (generate-new-buffer "neoment-sync-test-room"))
           (,thread (generate-new-buffer "neoment-sync-test-thread"))
           (,other (generate-new-buffer "neoment-sync-test-other")))
       (unwind-protect
           (progn
             (neoment-room--setup-buffer ,room "!r:s")
             (neoment-room--setup-buffer ,thread "!r:s" "$root")
             (neoment-room--setup-buffer ,other "!other:s")
             ,@body)
         (dolist (b (list ,room ,thread ,other))
           (when (buffer-live-p b) (kill-buffer b)))))))

(ert-deftest neoment-sync-left-room-kills-buffers ()
  ;; Kicked by another user: buffers closed, dialog still shown.
  (neoment-sync-test (lambda (_) 'pending)
    (let ((dialogs nil))
      (setf (neoment-client-sync-token neoment--client) "s1")
      (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
      (neoment-get-room "!other:s")
      (neoment-test-set-member-name "!r:s" "@mod:s" "@mod:s")
      (neoment-sync-test-with-room-buffers (room thread other)
        (let ((neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs))))
          (neoment-sync-process (neoment-sync-test-leave "@mod:s")))
        (should-not (neoment-has-room "!r:s"))
        (should-not (buffer-live-p room))
        (should-not (buffer-live-p thread))
        (should (buffer-live-p other))
        (should (equal dialogs
                       '("Room: dev\n\nMembership: @me:s was removed from the room by @mod:s\n\nPress OK to acknowledge."))))))
  ;; Banned by another user: buffers closed, dialog still shown.
  (neoment-sync-test (lambda (_) 'pending)
    (let ((dialogs nil))
      (setf (neoment-client-sync-token neoment--client) "s1")
      (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
      (neoment-get-room "!other:s")
      (neoment-test-set-member-name "!r:s" "@mod:s" "@mod:s")
      (neoment-sync-test-with-room-buffers (room thread other)
        (let ((neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs))))
          (neoment-sync-process (neoment-sync-test-leave "@mod:s" "ban")))
        (should-not (neoment-has-room "!r:s"))
        (should-not (buffer-live-p room))
        (should-not (buffer-live-p thread))
        (should (buffer-live-p other))
        (should (equal dialogs
                       '("Room: dev\n\nMembership: @me:s was kicked and banned from the room by @mod:s\n\nPress OK to acknowledge."))))))
  ;; Self-leave from another client: buffers closed, no dialog.
  (neoment-sync-test (lambda (_) 'pending)
    (let ((dialogs nil))
      (setf (neoment-client-sync-token neoment--client) "s1")
      (neoment-get-room "!r:s")
      (neoment-get-room "!other:s")
      (neoment-sync-test-with-room-buffers (room thread other)
        (let ((neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs))))
          (neoment-sync-process (neoment-sync-test-leave "@me:s")))
        (should-not (buffer-live-p room))
        (should-not (buffer-live-p thread))
        (should (buffer-live-p other))
        (should-not dialogs))))
  ;; Initial sync: buffers closed, no dialog.
  (neoment-sync-test (lambda (_) 'pending)
    (let ((dialogs nil))
      (neoment-get-room "!r:s")
      (neoment-get-room "!other:s")
      (neoment-sync-test-with-room-buffers (room thread other)
        (let ((neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs))))
          (neoment-sync-process (neoment-sync-test-leave "@mod:s")))
        (should-not (buffer-live-p room))
        (should-not (buffer-live-p thread))
        (should (buffer-live-p other))
        (should-not dialogs)))))

;; A failing room-removed function does not stop the removal: sync
;; still records the room, shows the dialog and runs the other
;; functions, and the error is reported with `message'.
(ert-deftest neoment-sync-left-room-hook-error ()
  (neoment-sync-test (lambda (_) 'pending)
    (let ((dialogs nil)
          (messages nil)
          (failing (lambda (_room-id) (error "Boom"))))
      (setf (neoment-client-sync-token neoment--client) "s1")
      (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
      (neoment-get-room "!other:s")
      (neoment-test-set-member-name "!r:s" "@mod:s" "@mod:s")
      (neoment-sync-test-with-room-buffers (room thread other)
        (let ((neoment-client-room-removed-functions
               (list failing #'neoment-room-kill-buffers))
              (neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs)))
              (updated nil))
          (cl-letf (((symbol-function 'message)
                     (lambda (fmt &rest args)
                       (push (apply #'format fmt args) messages))))
            (setq updated (neoment-sync-process (neoment-sync-test-leave "@mod:s"))))
          (should (member "!r:s" updated)))
        (should-not (neoment-has-room "!r:s"))
        (should-not (buffer-live-p room))
        (should-not (buffer-live-p thread))
        (should (buffer-live-p other))
        (should (equal dialogs
                       '("Room: dev\n\nMembership: @me:s was removed from the room by @mod:s\n\nPress OK to acknowledge.")))
        (should (seq-some (lambda (m) (and (string-search "!r:s" m)
                                           (string-search "Boom" m)))
                          messages))))))

;; The removal text uses the moderator's name in the left room (#35).
(ert-deftest neoment-sync-left-room-message-room-name ()
  (neoment-sync-test (lambda (_) 'pending)
    (let ((dialogs nil))
      (setf (neoment-client-sync-token neoment--client) "s1")
      (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
      (neoment-test-set-member-name "!r:s" "@mod:s" "Moderator")
      (let ((neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs))))
        (neoment-sync-process (neoment-sync-test-leave "@mod:s")))
      (should (string-search "was removed from the room by Moderator" (car dialogs))))))

(ert-deftest neoment-sync-account-data-and-presence ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-get-room "!a:s")
    (neoment-sync-process
     (neoment-json-decode
      "{\"account_data\":{\"events\":[
          {\"type\":\"m.direct\",\"content\":{\"@bob:s\":[\"!a:s\",\"!unknown:s\"]}},
          {\"type\":\"m.push_rules\",\"content\":{\"global\":{\"override\":[]}}}]},
        \"presence\":{\"events\":[
          {\"type\":\"m.presence\",\"sender\":\"@bob:s\",
           \"content\":{\"presence\":\"unavailable\",\"last_active_ago\":5}}]}}"))
    (should (neoment-room-is-direct (neoment-has-room "!a:s")))
    (should-not (neoment-has-room "!unknown:s"))
    (should (equal (neoment-client-push-rules neoment--client) '((global (override)))))
    (should (equal (plist-get (neoment-get-presence "@bob:s") :presence) "unavailable"))))

(defun neoment-sync-test-marked-unread (account-data &optional timeline)
  "Process a sync of !r:s with the ACCOUNT-DATA and TIMELINE event lists.
Each is a list of (TYPE . UNREAD) pairs.  Return whether !r:s is
marked unread."
  (let ((n 0))
    (cl-flet ((events (pairs)
                (mapcar (lambda (pair)
                          (setq n (1+ n))
                          `((type . ,(car pair))
                            (sender . "@other:s")
                            (origin_server_ts . ,(* 1000 n))
                            (content . ((unread . ,(cdr pair))))))
                        pairs)))
      (neoment-sync-process
       `((rooms . ((join . ((!r:s . ((account_data . ((events . ,(events account-data))))
                                     (timeline . ((events . ,(events timeline))))))))))))))
  (eq (neoment-room-unread (neoment-get-room "!r:s")) t))

(ert-deftest neoment-sync-marked-unread-stable ()
  (neoment-sync-test (lambda (_) 'pending)
    (should (neoment-sync-test-marked-unread '(("m.marked_unread" . t))))))

(ert-deftest neoment-sync-marked-unread-unstable ()
  (neoment-sync-test (lambda (_) 'pending)
    (should (neoment-sync-test-marked-unread '(("com.famedly.marked_unread" . t))))))

(ert-deftest neoment-sync-marked-unread-stable-wins ()
  (neoment-sync-test (lambda (_) 'pending)
    ;; Applying both events in order would leave the last value, so
    ;; each order checks that the stable one wins.
    (dolist (stable '(t :false))
      (let ((unstable (if (eq stable t) :false t)))
        (dolist (events (list `(("m.marked_unread" . ,stable)
                                ("com.famedly.marked_unread" . ,unstable))
                              `(("com.famedly.marked_unread" . ,unstable)
                                ("m.marked_unread" . ,stable))))
          ;; Start from the unstable value so ignoring it is visible.
          (setf (neoment-room-unread (neoment-get-room "!r:s"))
                (eq unstable t))
          (should (eq (neoment-sync-test-marked-unread events)
                      (eq stable t))))))))

(ert-deftest neoment-sync-marked-unread-timeline-ignored ()
  (neoment-sync-test (lambda (_) 'pending)
    (should-not (neoment-sync-test-marked-unread nil '(("m.marked_unread" . t))))))

(ert-deftest neoment-sync-bad-global-account-data-skipped ()
  (let ((debug-on-error nil))
    (neoment-sync-test (lambda (_) 'pending)
      (neoment-sync-process
       (neoment-json-decode
        "{\"account_data\":{\"events\":[
            {\"type\":\"m.direct\",\"content\":{\"@bob:s\":5}},
            {\"type\":\"m.push_rules\",\"content\":{\"global\":{\"override\":[]}}}]}}"))
      (should (equal (neoment-client-push-rules neoment--client) '((global (override)))))
      (should (= (length (neoment-sync-test-skip-messages)) 1)))))

;;;; Knocked rooms

(ert-deftest neoment-sync-knocked-client-helpers ()
  (let ((neoment--client nil))
    ;; Without a client every helper is nil-safe.
    (should-not (neoment-room-knocked-p "!club:s"))
    (should-not (neoment-knocked-room-ids))
    (should-not (neoment-knocked-room-name "!club:s"))
    (should-not (neoment-client-set-knocked "!club:s" "Club"))
    (should-not (neoment-client-clear-knocked "!club:s"))
    (neoment-test-new-client)
    (neoment-client-set-knocked "!club:s" "Club")
    (should (eq (neoment-room-knocked-p "!club:s") t))
    (should (equal (neoment-knocked-room-ids) '("!club:s")))
    (should (equal (neoment-knocked-room-name "!club:s") "Club"))
    (neoment-client-clear-knocked "!club:s")
    (should-not (neoment-room-knocked-p "!club:s"))
    (should-not (neoment-knocked-room-ids))
    ;; Removing a room also forgets its knock.
    (neoment-client-set-knocked "!club:s" "Club")
    (let ((neoment-client-room-removed-functions nil))
      (neoment-remove-room "!club:s"))
    (should-not (neoment-room-knocked-p "!club:s"))))

(defun neoment-sync-test-knock (&optional events)
  "Return a sync response with !club:s in rooms.knock.
EVENTS is the JSON text of its `knock_state' events."
  (neoment-json-decode
   (format "{\"rooms\":{\"knock\":{\"!club:s\":{\"knock_state\":{\"events\":[%s]}}}}}"
           (or events ""))))

(ert-deftest neoment-sync-knocked-room-recorded ()
  (neoment-sync-test (lambda (_) 'pending)
    (should (equal (neoment-sync-process
                    (neoment-sync-test-knock
                     "{\"type\":\"m.room.canonical_alias\",\"content\":{\"alias\":\"#club:s\"}},
                      {\"type\":\"m.room.name\",\"content\":{\"name\":\"Club\"}},
                      {\"type\":\"m.room.member\",\"state_key\":\"@me:s\",
                       \"content\":{\"membership\":\"knock\"}}"))
                   '("!club:s")))
    (should (neoment-room-knocked-p "!club:s"))
    (should (equal (neoment-knocked-room-name "!club:s") "Club"))
    (should-not (neoment-has-room "!club:s"))
    (should-not (neoment-has-invited-room "!club:s"))
    (should-not (neoment-rooms))
    (should-not (neoment-invited-rooms))))

(ert-deftest neoment-sync-knocked-room-names ()
  ;; No name or alias: the id.
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process (neoment-sync-test-knock))
    (should (equal (neoment-knocked-room-name "!club:s") "!club:s")))
  ;; Empty name: the canonical alias.
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process
     (neoment-sync-test-knock
      "{\"type\":\"m.room.name\",\"content\":{\"name\":\"\"}},
       {\"type\":\"m.room.canonical_alias\",\"content\":{\"alias\":\"#club:s\"}}"))
    (should (equal (neoment-knocked-room-name "!club:s") "#club:s")))
  ;; No canonical alias: the first alternative alias.
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-process
     (neoment-sync-test-knock
      "{\"type\":\"m.room.canonical_alias\",
        \"content\":{\"alt_aliases\":[\"#alt:s\",\"#other:s\"]}}"))
    (should (equal (neoment-knocked-room-name "!club:s") "#alt:s"))))

(ert-deftest neoment-sync-knock-accepted-becomes-invite ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-client-set-knocked "!club:s" "Club")
    (neoment-sync-process
     (neoment-json-decode
      "{\"rooms\":{\"invite\":{\"!club:s\":{\"invite_state\":{\"events\":[
         {\"type\":\"m.room.name\",\"content\":{\"name\":\"Club\"}}]}}}}}"))
    (should-not (neoment-room-knocked-p "!club:s"))
    (should (neoment-has-invited-room "!club:s"))))

(ert-deftest neoment-sync-knocked-room-joined ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-client-set-knocked "!club:s" "Club")
    (neoment-sync-process
     (neoment-json-decode "{\"rooms\":{\"join\":{\"!club:s\":{}}}}"))
    (should-not (neoment-room-knocked-p "!club:s"))
    (should (neoment-has-room "!club:s"))))

(defun neoment-sync-test-knock-leave (sender &optional membership)
  "Return a rooms.leave entry for !club:s where SENDER removed @me:s.
MEMBERSHIP is the new membership, \"leave\" by default."
  (neoment-json-decode
   (format "{\"rooms\":{\"leave\":{\"!club:s\":{\"timeline\":{\"events\":[
      {\"type\":\"m.room.member\",\"event_id\":\"$l\",\"sender\":%S,
       \"state_key\":\"@me:s\",\"origin_server_ts\":5,
       \"content\":{\"membership\":%S},
       \"unsigned\":{\"prev_content\":{\"membership\":\"knock\"}}}]}}}}}"
           sender (or membership "leave"))))

(defmacro neoment-sync-test-knock-left (sender initial &rest body)
  "Process a leave of knocked !club:s by SENDER, then run BODY.
INITIAL non-nil makes it the initial sync.  DIALOGS and REMOVED are
bound in BODY to the acknowledgement texts and removal hook calls,
and UPDATED to the ids `neoment-sync-process' returned."
  (declare (indent 2))
  `(neoment-sync-test (lambda (_) 'pending)
     (let ((dialogs nil) (removed nil) (updated nil))
       (unless ,initial
         (setf (neoment-client-sync-token neoment--client) "s1"))
       (neoment-client-set-knocked "!club:s" "Club")
       (let ((neoment-sync-acknowledge-function (lambda (text &rest _) (push text dialogs)))
             (neoment-client-room-removed-functions
              (list (lambda (id) (push id removed)))))
         (setq updated (neoment-sync-process (neoment-sync-test-knock-leave ,sender))))
       (should-not (neoment-room-knocked-p "!club:s"))
       (should-not (neoment-has-room "!club:s"))
       (should-not (neoment-has-invited-room "!club:s"))
       (should-not dialogs)
       (should-not removed)
       (should (member "!club:s" updated))
       ,@body)))

(ert-deftest neoment-sync-knock-declined ()
  (neoment-sync-test-knock-left "@mod:s" nil
    (should (neoment-test-message-p "Your knock on Club was declined"))))

(ert-deftest neoment-sync-knock-declined-with-ban ()
  (neoment-sync-test (lambda (_) 'pending)
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-client-set-knocked "!club:s" "Club")
    (let ((neoment-sync-acknowledge-function
           (lambda (&rest _) (error "No dialog expected"))))
      (neoment-sync-process (neoment-sync-test-knock-leave "@mod:s" "ban")))
    (should-not (neoment-room-knocked-p "!club:s"))
    (should-not (neoment-has-room "!club:s"))
    (should (neoment-test-message-p
             "Your knock on Club was declined and you were banned"))
    (should-not (neoment-test-message-p "Your knock on Club was declined"))))

(ert-deftest neoment-sync-knock-withdrawn ()
  (neoment-sync-test-knock-left "@me:s" nil
    (should-not (seq-some (lambda (m) (string-search "knock" m))
                          neoment-test--messages))))

(ert-deftest neoment-sync-knock-left-initial-sync ()
  (neoment-sync-test-knock-left "@mod:s" t
    (should-not (seq-some (lambda (m) (string-search "knock" m))
                          neoment-test--messages))))

;; Removal notice and forgetting (#309).

(defmacro neoment-sync-test-removal (option handler &rest body)
  "Run BODY after known room !r:s, named dev, got a non-initial sync.
`neoment-forget-on-leave' is OPTION and HANDLER answers the requests.
The arguments of each notice shown are collected in `notices'."
  (declare (indent 2))
  `(neoment-sync-test ,handler
     (let* ((neoment-forget-on-leave ,option)
            (notices nil)
            (neoment-sync-acknowledge-function
             (lambda (&rest args) (push args notices))))
       (setf (neoment-client-sync-token neoment--client) "s1")
       (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
       (dolist (user '("@me:s" "@mod:s"))
         (neoment-test-set-member-name "!r:s" user user))
       ,@body)))

(defconst neoment-sync-test-forget-url
  "https://hs.example/_matrix/client/v3/rooms/%21r%3As/forget"
  "URL that forgets the room !r:s.")

(ert-deftest neoment-sync-removal-notice-arguments ()
  (pcase-dolist (`(,option . ,room-id) '((ask . "!r:s") (nil . nil)))
    (neoment-sync-test-removal option (lambda (_) 'pending)
      (neoment-sync-process (neoment-sync-test-leave "@mod:s"))
      (should (equal notices
                     (list (list "Room: dev\n\nMembership: @me:s was removed from the room by @mod:s\n\nPress OK to acknowledge."
                                 room-id "dev"))))
      (should-not neoment-test--requests))))

(ert-deftest neoment-sync-automatic-forget ()
  ;; The notice waits for the answer.
  (neoment-sync-test-removal t (lambda (_) 'pending)
    (neoment-sync-process (neoment-sync-test-leave "@mod:s" "ban"))
    (should (equal (neoment-test-request-urls) (list neoment-sync-test-forget-url)))
    (should-not (neoment-has-room "!r:s"))
    (should-not notices)
    (funcall (plist-get (car neoment-test--requests) :callback) '(:ok nil))
    (should (equal notices
                   '(("Room: dev\n\nMembership: @me:s was kicked and banned from the room by @mod:s\n\nForgot room dev\n\nPress OK to acknowledge."
                      nil "dev")))))
  (neoment-sync-test-removal t
      (lambda (_) '(:error (:status 429 :error "Too Many Requests")))
    (neoment-sync-process (neoment-sync-test-leave "@mod:s"))
    (should (equal notices
                   '(("Room: dev\n\nMembership: @me:s was removed from the room by @mod:s\n\nCould not forget room dev: Too Many Requests\n\nPress OK to acknowledge."
                      nil "dev"))))))

(ert-deftest neoment-sync-automatic-forget-not-sent ()
  ;; The user's own leave from another client.
  (neoment-sync-test-removal t (lambda (_) 'pending)
    (neoment-sync-process (neoment-sync-test-leave "@me:s"))
    (should-not neoment-test--requests)
    (should-not notices))
  ;; The initial sync.
  (neoment-sync-test-removal t (lambda (_) 'pending)
    (setf (neoment-client-sync-token neoment--client) nil)
    (neoment-sync-process (neoment-sync-test-leave "@mod:s"))
    (should-not (neoment-has-room "!r:s"))
    (should-not neoment-test--requests)
    (should-not notices))
  ;; An unknown room.
  (neoment-sync-test-removal t (lambda (_) 'pending)
    (neoment-remove-room "!r:s")
    (neoment-sync-process (neoment-sync-test-leave "@mod:s"))
    (should-not neoment-test--requests)
    (should-not notices))
  ;; A declined knock.
  (neoment-sync-test-removal t (lambda (_) 'pending)
    (neoment-client-set-knocked "!club:s" "Club")
    (neoment-sync-process (neoment-sync-test-knock-leave "@mod:s"))
    (should (neoment-test-message-p "Your knock on Club was declined"))
    (should-not neoment-test--requests)
    (should-not notices)))

(defun neoment-sync-test-acknowledge (room-id key &optional confirm)
  "Show a notice for ROOM-ID, named dev, and answer it with KEY.
KEY is a key sequence, looked up as the minibuffer would, or `quit'.
CONFIRM is a function answering the question asked by `f'.  Return the
prompt of the notice."
  (let ((use-short-answers t)
        shown)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'message-box)
               (lambda (&rest _) (ert-fail "Unexpected message-box")))
              ;; On Emacs 29 it cannot be quit from a timer.
              ((symbol-function 'read-multiple-choice)
               (lambda (&rest _) (ert-fail "Unexpected read-multiple-choice")))
              ((symbol-function 'read-from-minibuffer)
               (lambda (prompt &optional _initial map &rest _)
                 (should enable-recursive-minibuffers)
                 (should-not use-dialog-box)
                 (setq shown prompt)
                 (when (eq key 'quit) (signal 'quit nil))
                 (should (eq (lookup-key map key)
                             'read-char-from-minibuffer-insert-char))
                 key))
              ((symbol-function 'y-or-n-p)
               (lambda (&rest _) (ert-fail "Typing could confirm y-or-n-p")))
              ((symbol-function 'yes-or-no-p)
               (lambda (q)
                 (should (equal q "Forget the room dev for good? "))
                 (should-not use-short-answers)
                 (should enable-recursive-minibuffers)
                 (should-not use-dialog-box)
                 (funcall (or confirm (lambda () (ert-fail "Unexpected question")))))))
      (condition-case nil
          (neoment-sync--acknowledge "Kicked" room-id "dev")
        (quit nil)))
    shown))

(ert-deftest neoment-sync-acknowledge-forget ()
  (neoment-sync-test (lambda (_) '(:ok nil))
    (should (equal (neoment-sync-test-acknowledge "!r:s" "f" (lambda () t))
                   "Kicked (o OK, f Forget room) "))
    (should (equal (neoment-test-request-urls) (list neoment-sync-test-forget-url)))
    (should (equal neoment-test--messages '("[Neoment] Forgot room dev"))))
  (neoment-sync-test (lambda (_) '(:error (:status 400 :error "User is in the room")))
    (neoment-sync-test-acknowledge "!r:s" "f" (lambda () t))
    (let ((message "[Neoment] Could not forget room dev: User is in the room"))
      (should (equal neoment-test--messages (list message)))
      (should (eq (neoment-test-message-level message) 'error)))))

(ert-deftest neoment-sync-acknowledge-without-forgetting ()
  (neoment-sync-test (lambda (_) 'pending)
    ;; Declined, quit at the question, and closed with every key.
    (neoment-sync-test-acknowledge "!r:s" "f" #'ignore)
    (neoment-sync-test-acknowledge "!r:s" "f" (lambda () (signal 'quit nil)))
    (dolist (key '("o" "\r" quit))
      (neoment-sync-test-acknowledge "!r:s" key)
      ;; Nothing to forget: OK only.
      (should (equal (neoment-sync-test-acknowledge nil key) "Kicked (o OK) ")))
    ;; The user logged out while the notice was open.
    (neoment-sync-test-acknowledge
     "!r:s" "f" (lambda () (neoment-test-new-client "@other:s") t))
    (should-not neoment-test--requests)
    (should-not neoment-test--messages)))

;;;; Cached power levels and state_default

(defun neoment-sync-test-cache-room (json)
  "Return the room loaded from the cached room JSON string."
  (neoment-storage--room-from-json (neoment-json-decode json)))

(ert-deftest neoment-sync-cache-keeps-state-default ()
  (neoment-sync-test (lambda (_) 'pending)
    (let ((room (neoment-get-room "!r:s")))
      (setf (neoment-room-power-levels room)
            (neoment-power-levels-from-content '((state_default . 25))))
      (let ((restored (neoment-storage--room-from-json
                       (neoment-json-decode
                        (neoment-json-encode (neoment-storage--room-to-json room))))))
        (should (equal (neoment-room-power-levels restored)
                       (neoment-room-power-levels room)))
        (should (equal (plist-get (neoment-room-power-levels restored) :state-default)
                       25))))))

(ert-deftest neoment-sync-cache-without-state-default-is-unknown ()
  (neoment-sync-test (lambda (_) 'pending)
    (should-not (neoment-room-power-levels
                 (neoment-sync-test-cache-room
                  "{\"id\": \"!r:s\", \"power_levels\":
                     {\"users\": {\"@me:s\": 100}, \"users_default\": 0,
                      \"events\": {}, \"events_default\": 0}}")))))

(ert-deftest neoment-sync-cache-state-default-zero-is-known ()
  (neoment-sync-test (lambda (_) 'pending)
    (let ((levels (neoment-room-power-levels
                   (neoment-sync-test-cache-room
                    "{\"id\": \"!r:s\", \"power_levels\":
                       {\"state_default\": 0, \"redact\": 50,
                        \"notifications\": {\"room\": 50}}}"))))
      (should levels)
      (should (equal (plist-get levels :state-default) 0)))))

;;;; Sent messages that a limited sync skips (issue #328)

(defun neoment-sync-test-limited (&rest events)
  "Process a sync with a limited timeline of !r:s holding EVENTS."
  (neoment-sync-process
   `((next_batch . "s2")
     (rooms . ((join . ((!r:s . ((timeline . ((limited . t) (events . ,events))))))))))))

(defmacro neoment-sync-echo-test (&rest body)
  "Run BODY with the tracked room `room' (!r:s) and requests unanswered."
  (declare (indent 0))
  `(neoment-sync-test (lambda (_) 'pending)
     (let ((neoment-client-room-changed-functions nil)
           (room (neoment-get-room "!r:s")))
       (neoment-room-set-tracked room t)
       ,@body)))

(defun neoment-sync-test-fetches ()
  "Return the requests for single events."
  (neoment-test-requests-to "/event/"))

(ert-deftest neoment-sync-limited-fetches-sent-message ()
  (neoment-sync-echo-test
    (let ((one (neoment-test-send "one"))
          (two (neoment-test-send "two"))
          (changed nil))
      (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
      (neoment-test-answer-send 1 '(:ok ((event_id . "$2"))))
      (neoment-sync-test-limited (neoment-test-echo-event two "$2" :ts 2000))
      (should (equal neoment-echo--list (list one)))
      (pcase-let ((`(,fetch . ,others) (neoment-sync-test-fetches)))
        (should-not others)
        (should (string-suffix-p "/rooms/%21r%3As/event/%241" (plist-get fetch :url)))
        (add-hook 'neoment-client-room-changed-functions (lambda (id) (push id changed)))
        (funcall (plist-get fetch :callback)
                 (list :ok (neoment-test-echo-event one "$1" :ts 1000))))
      (should (equal changed '("!r:s")))
      (should-not neoment-echo--list)
      (should (equal (mapcar #'neoment-message-content (neoment-room-sorted-messages room))
                     '("one" "two"))))))

(ert-deftest neoment-sync-limited-before-the-answer ()
  ;; Also when the send failed meanwhile, but had reached the server.
  (dolist (failed '(nil before after))
    (neoment-sync-echo-test
      (let ((one (neoment-test-send "one"))
            (fail (lambda () (neoment-test-answer-send
                              0 '(:error (:status nil :error "Timeout"))))))
        (when (eq failed 'before) (funcall fail))
        (neoment-sync-test-limited)
        (when (eq failed 'after) (funcall fail))
        (when failed (neoment-compose-send-echo one))
        (should-not (neoment-sync-test-fetches))
        (neoment-test-answer-send (if failed 1 0) '(:ok ((event_id . "$1"))))
        (should (= (length (neoment-sync-test-fetches)) 1))
        (should (eq (neoment-echo-state one) 'sent))))))

(ert-deftest neoment-sync-limited-with-the-event ()
  (neoment-sync-echo-test
    (let ((one (neoment-test-send "one")))
      (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
      (neoment-sync-test-limited (neoment-test-echo-event one "$1"))
      (should-not neoment-echo--list)
      (should-not (neoment-sync-test-fetches)))))

(ert-deftest neoment-sync-not-limited-fetches-nothing ()
  (neoment-sync-echo-test
    (neoment-test-send "one")
    (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
    (neoment-sync-process '((next_batch . "s2")
                            (rooms . ((join . ((!r:s . ((timeline . ((events . nil)))))))))))
    (should-not (neoment-sync-test-fetches))))

(ert-deftest neoment-sync-limited-fetch-without-event ()
  (dolist (replace-client '(nil t))
    (neoment-sync-echo-test
      (let ((one (neoment-test-send "one")))
        (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
        (neoment-sync-test-limited)
        (let ((callback (plist-get (car (neoment-sync-test-fetches)) :callback)))
          (if (not replace-client)
              (progn (funcall callback '(:error (:status 404 :errcode "M_NOT_FOUND")))
                     (should (equal neoment-echo--list (list one))))
            (neoment-client-reset "https://hs.example")
            (let ((other (neoment-get-room "!r:s")))
              (funcall callback (list :ok (neoment-test-echo-event one "$1")))
              (should-not (neoment-room-last-message other)))))))))

;;;; Ignored users

(defun neoment-sync-test-ignored-sync (content &optional since)
  "Process a sync whose account data has `m.ignored_user_list' CONTENT.
CONTENT is a JSON string, or nil for no such event.  SINCE, when
non-nil, is set as the sync token first so the sync is incremental."
  (when since
    (setf (neoment-client-sync-token neoment--client) since))
  (neoment-sync-process
   (neoment-json-decode
    (if content
        (format "{\"account_data\":{\"events\":[{\"type\":\"m.ignored_user_list\",\"content\":%s}]}}"
                content)
      "{\"account_data\":{\"events\":[]}}"))))

(ert-deftest neoment-sync-ignored-api-account-data ()
  (neoment-sync-test (lambda (request)
                       (if (eq (plist-get request :method) 'get)
                           '(:error (:status 404 :errcode "M_NOT_FOUND" :error "no"))
                         '(:ok nil)))
    (let (results)
      (neoment-api-set-account-data "m.ignored_user_list" '((ignored_users))
                                    (lambda (r) (push r results)))
      (neoment-api-get-account-data "m.ignored_user_list"
                                    (lambda (r) (push r results)))
      (should (equal results '((:ok nil) (:ok nil))))
      (should (equal (mapcar (lambda (r) (plist-get r :method)) neoment-test--requests)
                     '(put get)))
      (should (equal (neoment-test-request-urls)
                     (make-list 2 "https://hs.example/_matrix/client/v3/user/%40me%3As/account_data/m.ignored_user_list")))))
  ;; Other errors are passed on.
  (neoment-sync-test (lambda (_) '(:error (:status 500 :error "Boom")))
    (let (result)
      (neoment-api-get-account-data "m.ignored_user_list" (lambda (r) (setq result r)))
      (should (equal result '(:error (:status 500 :error "Boom")))))))

(ert-deftest neoment-sync-ignored-setter ()
  (let ((neoment--client nil)
        (neoment-client-ignored-users-changed-functions nil)
        calls)
    (neoment-test-new-client)
    (should-not (neoment-ignored-users-known-p))
    (should-not (neoment-ignored-users))
    (add-hook 'neoment-client-ignored-users-changed-functions
              (lambda (old new) (push (list old new) calls)))
    ;; Unknown to empty is no visible change.
    (neoment-client-set-ignored-users nil)
    (should (neoment-ignored-users-known-p))
    (should-not calls)
    (neoment-client-set-ignored-users '("@c:s" "bob" 5 "@b:s" "@c:s"))
    (should (equal (neoment-ignored-users) '("@b:s" "@c:s")))
    (should (neoment-user-ignored-p "@b:s"))
    (should-not (neoment-user-ignored-p "@a:s"))
    (should (equal calls '((nil ("@b:s" "@c:s")))))
    ;; The same set in another order changes nothing.
    (neoment-client-set-ignored-users '("@c:s" "@b:s"))
    (should (= (length calls) 1))
    ;; A reset client has the list unknown.
    (neoment-client-reset "https://hs.example")
    (should-not (neoment-ignored-users-known-p))
    (should-not (neoment-user-ignored-p "@b:s"))))

(ert-deftest neoment-sync-ignored-setter-drops-invites ()
  (let ((neoment--client nil)
        (neoment-client-ignored-users-changed-functions nil))
    (neoment-test-new-client)
    (setf (neoment-invited-room-inviter (neoment-get-invited-room "!r:s")) "@b:s")
    (neoment-get-invited-room "!old:s")
    (neoment-client-set-ignored-users '("@b:s"))
    (should-not (neoment-has-invited-room "!r:s"))
    ;; An invite with no known inviter is kept.
    (should (neoment-has-invited-room "!old:s"))))

(ert-deftest neoment-sync-ignored-list-from-account-data ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-test-ignored-sync "{\"ignored_users\":{\"@b:s\":{},\"@c:s\":{}}}")
    (should (equal (neoment-ignored-users) '("@b:s" "@c:s")))
    ;; A later event replaces the list.
    (neoment-sync-test-ignored-sync "{\"ignored_users\":{\"@c:s\":{}}}" "s1")
    (should (equal (neoment-ignored-users) '("@c:s")))
    ;; A key that is not a user id is skipped.
    (neoment-sync-test-ignored-sync "{\"ignored_users\":{\"@b:s\":{},\"bob\":{}}}" "s2")
    (should (equal (neoment-ignored-users) '("@b:s")))
    ;; Malformed content counts as empty.
    (dolist (content '("{\"ignored_users\":[]}" "{}" "{\"ignored_users\":[\"@b:s\"]}"
                       "{\"ignored_users\":\"@b:s\"}"))
      (neoment-client-set-ignored-users '("@b:s"))
      (neoment-sync-test-ignored-sync content "s3")
      (should (neoment-ignored-users-known-p))
      (should-not (neoment-ignored-users)))))

(ert-deftest neoment-sync-ignored-initial-sync-without-list ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-test-ignored-sync nil)
    (should (neoment-ignored-users-known-p))
    (should-not (neoment-ignored-users)))
  ;; A known list from before is cleared by an initial sync without it.
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-client-set-ignored-users '("@b:s"))
    (neoment-sync-test-ignored-sync nil)
    (should-not (neoment-ignored-users))))

(ert-deftest neoment-sync-ignored-incremental-sync-without-list ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-test-ignored-sync nil "s1")
    (should-not (neoment-ignored-users-known-p)))
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-client-set-ignored-users '("@b:s"))
    (neoment-sync-test-ignored-sync nil "s1")
    (should (equal (neoment-ignored-users) '("@b:s")))))

(defun neoment-sync-test-invite (sender)
  "Process a sync inviting @me:s to !i:s, the invite sent by SENDER."
  (neoment-sync-process
   (neoment-json-decode
    (format "{\"rooms\":{\"invite\":{\"!i:s\":{\"invite_state\":{\"events\":[
               {\"type\":\"m.room.name\",\"sender\":\"%s\",\"content\":{\"name\":\"Inv\"}},
               {\"type\":\"m.room.member\",\"sender\":\"%s\",\"state_key\":\"%s\",
                \"content\":{\"membership\":\"join\"}},
               {\"type\":\"m.room.member\",\"sender\":\"%s\",\"state_key\":\"@me:s\",
                \"content\":{\"membership\":\"invite\"}}]}}}}}"
            sender sender sender sender))))

(ert-deftest neoment-sync-ignored-invite-records-inviter ()
  (neoment-sync-test (lambda (_) 'pending)
    (should (equal (neoment-sync-test-invite "@a:s") '("!i:s")))
    (should (equal (neoment-invited-room-inviter (neoment-has-invited-room "!i:s"))
                   "@a:s"))))

(ert-deftest neoment-sync-ignored-invite-dropped ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-client-set-ignored-users '("@b:s"))
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-sync-test-invite "@b:s")
    (should-not (neoment-has-invited-room "!i:s"))))

;;;; Image packs

(defun neoment-sync-test-account-data (events &optional since)
  "Process a sync whose account data has EVENTS, a JSON array string.
SINCE, when non-nil, is set as the sync token first."
  (when since
    (setf (neoment-client-sync-token neoment--client) since))
  (neoment-sync-process
   (neoment-json-decode (format "{\"account_data\":{\"events\":%s}}" events))))

(ert-deftest neoment-sync-image-pack-account-data ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-test-account-data
     "[{\"type\":\"im.ponies.user_emotes\",\"content\":{\"images\":{\"wave\":{\"url\":\"mxc://s/w\"}}}},
       {\"type\":\"im.ponies.emote_rooms\",\"content\":{\"rooms\":{\"!a:s\":{\"cats\":{}}}}}]")
    (should (neoment-client-image-pack-data-known-p))
    (should (assq 'wave (alist-get 'images (neoment-client-image-pack-data
                                            "im.ponies.user_emotes"))))
    (should (equal (alist-get 'rooms (neoment-client-image-pack-data
                                      "im.ponies.emote_rooms"))
                   '((!a:s . ((cats))))))
    ;; A newer event replaces that type only.
    (neoment-sync-test-account-data
     "[{\"type\":\"im.ponies.user_emotes\",\"content\":{\"images\":{\"hi\":{\"url\":\"mxc://s/h\"}}}}]"
     "s1")
    (let ((images (alist-get 'images (neoment-client-image-pack-data
                                      "im.ponies.user_emotes"))))
      (should (assq 'hi images))
      (should-not (assq 'wave images)))
    (should (neoment-client-image-pack-data "im.ponies.emote_rooms"))
    ;; An incremental sync without them leaves them unchanged.
    (neoment-sync-test-account-data "[]" "s2")
    (should (neoment-client-image-pack-data "im.ponies.user_emotes"))
    (should (neoment-client-image-pack-data "im.ponies.emote_rooms"))))

(ert-deftest neoment-sync-image-pack-initial-sync-without-data ()
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-test-account-data "[]")
    (should (neoment-client-image-pack-data-known-p))
    (should-not (neoment-client-image-pack-data "im.ponies.user_emotes"))
    (should-not (neoment-client-image-pack-data "im.ponies.emote_rooms")))
  ;; Data known from before is cleared by an initial sync without it.
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-client-set-image-pack-data "im.ponies.user_emotes" '((images)))
    (neoment-sync-test-account-data
     "[{\"type\":\"im.ponies.emote_rooms\",\"content\":{\"rooms\":{}}}]")
    (should-not (neoment-client-image-pack-data "im.ponies.user_emotes"))
    (should (neoment-client-image-pack-data-known-p)))
  ;; An incremental sync without them leaves them unknown.
  (neoment-sync-test (lambda (_) 'pending)
    (neoment-sync-test-account-data "[]" "s1")
    (should-not (neoment-client-image-pack-data-known-p "im.ponies.user_emotes"))))

(ert-deftest neoment-sync-room-packs-initial-sync-known ()
  ;; A room loaded with unknown packs becomes known by an initial sync.
  (neoment-sync-test (lambda (_) 'pending)
    (setf (neoment-room-image-packs (neoment-get-room "!a:s")) 'unknown)
    (neoment-sync-process
     (neoment-json-decode "{\"rooms\":{\"join\":{\"!a:s\":{\"state\":{\"events\":[]}}}}}"))
    (should (neoment-room-image-packs-known-p (neoment-has-room "!a:s")))
    (should-not (neoment-room-image-packs (neoment-has-room "!a:s"))))
  ;; An incremental sync keeps them unknown, even with a pack event.
  (neoment-sync-test (lambda (_) 'pending)
    (setf (neoment-room-image-packs (neoment-get-room "!a:s")) 'unknown)
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-sync-process
     (neoment-json-decode
      "{\"rooms\":{\"join\":{\"!a:s\":{\"timeline\":{\"events\":[
         {\"type\":\"im.ponies.room_emotes\",\"state_key\":\"cats\",\"event_id\":\"$p\",
          \"sender\":\"@a:s\",\"origin_server_ts\":1,
          \"content\":{\"images\":{\"c\":{\"url\":\"mxc://s/c\"}}}}]}}}}}"))
    (should-not (neoment-room-image-packs-known-p (neoment-has-room "!a:s")))))

(provide 'neoment-sync-test)
;;; neoment-sync-test.el ends here

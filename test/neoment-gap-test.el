;;; neoment-gap-test.el --- Tests for the gaps of limited syncs  -*- lexical-binding: t; -*-

;;; Commentary:

;; Issue #332: events skipped by a limited sync are loaded into the open
;; rooms.  The tests run syncs through `neoment-sync-process' and answer
;; the /messages requests by hand.

;;; Code:

(require 'test-helper)
(require 'neoment-gap)
(require 'neoment-sync)
(require 'neoment-room)
(require 'neoment-storage)

(defmacro neoment-gap-test (&rest body)
  "Run BODY with a client at sync token s1 and the open room `room' (!r:s).
The room shows $1 at 100 and its history goes on from h1.  Every
request stays unanswered, see `neoment-gap-test-answer'."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-gap--in-flight nil)
             (neoment-sync-after-functions nil)
             (neoment-client-room-changed-functions nil)
             (neoment-desktop-notifications-enabled nil)
             (neoment-room-time-zone "UTC0"))
         (neoment-test-new-client)
         (neoment-events-reset-caches)
         (setf (neoment-client-sync-token neoment--client) "s1")
         (neoment-test-with-http (lambda (_) 'pending)
           (let ((room (neoment-gap-test-open-room "!r:s")))
             (neoment-gap-test-sync-events "!r:s" (neoment-gap-test-text "$1" 100))
             ,@body))))))

(defun neoment-gap-test-open-room (id)
  "Return the room ID, tracked and with its first history page loaded."
  (let ((room (neoment-get-room id)))
    (neoment-room-set-tracked room t)
    (setf (neoment-room-prev-batch room) "h1")
    room))

(defun neoment-gap-test-text (id ts &rest props)
  "Return a message event ID at TS with the text ID, and PROPS.
PROPS are as in `neoment-test-event', and :relates for `m.relates_to'."
  (apply #'neoment-test-event "m.room.message" :id id :ts ts
         :content `((msgtype . "m.text") (body . ,id)
                    ,@(and (plist-get props :relates)
                           `((m.relates_to . ,(plist-get props :relates)))))
         props))

(defun neoment-gap-test-edit (id target ts)
  "Return an edit ID of TARGET at TS, with the text edited-TARGET."
  (neoment-test-event
   "m.room.message" :id id :ts ts
   :content `((msgtype . "m.text") (body . "x")
              (m.new_content . ((msgtype . "m.text")
                                (body . ,(concat "edited-" target))))
              (m.relates_to . ((rel_type . "m.replace") (event_id . ,target))))))

(defun neoment-gap-test-reaction (id target ts)
  "Return a reaction ID to TARGET at TS."
  (neoment-test-event
   "m.reaction" :id id :ts ts
   :content `((m.relates_to . ((rel_type . "m.annotation") (event_id . ,target)
                               (key . "+"))))))

(defun neoment-gap-test-redaction (id target ts)
  "Return a redaction ID of TARGET at TS."
  (neoment-test-event "m.room.redaction" :id id :ts ts
                      :content `((redacts . ,target))))

(defun neoment-gap-test-limited (prev-batch &rest events)
  "Return the data of a joined room with a limited timeline of EVENTS.
PREV-BATCH, if non-nil, is its token."
  `((timeline . ((limited . t)
                 ,@(and prev-batch `((prev_batch . ,prev-batch)))
                 (events . ,events)))))

(defun neoment-gap-test-sync (next &rest rooms)
  "Process a sync ending at the token NEXT with ROOMS, a list of (ID . DATA)."
  (neoment-sync-process `((next_batch . ,next) (rooms . ((join . ,rooms))))))

(defun neoment-gap-test-sync-events (room-id &rest events)
  "Process a sync that is not limited with EVENTS of ROOM-ID.
The sync token stays the same."
  (neoment-gap-test-sync (neoment-client-sync-token neoment--client)
                         `(,room-id . ((timeline . ((events . ,events)))))))

(defun neoment-gap-test-requests ()
  "Return the gap requests sent so far, oldest first."
  (seq-filter (lambda (request) (alist-get 'to (plist-get request :query)))
              neoment-test--requests))

(defun neoment-gap-test-ranges ()
  "Return the (FROM . TO) of the gap requests sent so far."
  (mapcar (lambda (request)
            (let ((query (plist-get request :query)))
              (cons (alist-get 'from query) (alist-get 'to query))))
          (neoment-gap-test-requests)))

(defun neoment-gap-test-page (end &rest events)
  "Return the result of a /messages request with EVENTS, oldest first, and END."
  `(:ok ((chunk . ,(reverse events)) ,@(and end `((end . ,end))))))

(defun neoment-gap-test-answer (result &optional request)
  "Answer REQUEST, by default the last gap request, with RESULT."
  (funcall (plist-get (or request (car (last (neoment-gap-test-requests)))) :callback)
           result))

(defun neoment-gap-test-ids (room)
  "Return the ids of the messages of ROOM in timeline order."
  (mapcar #'neoment-message-effective-id (neoment-room-sorted-messages room)))

(defun neoment-gap-test-content (room id)
  "Return the text of the message ID of ROOM."
  (neoment-message-content (neoment-room-get-message room id)))

;;;; Recording

(ert-deftest neoment-gap-three-messages-between-two-syncs ()
  (neoment-gap-test
    (should (member "!r:s" (neoment-gap-test-sync
                            "s2" `("!r:s" . ,(neoment-gap-test-limited
                                              "p2" (neoment-gap-test-text "$4" 400))))))
    (let ((request (car (neoment-gap-test-requests))))
      (should (string-suffix-p "/rooms/%21r%3As/messages" (plist-get request :url)))
      (should (equal (plist-get request :query)
                     '((limit . "50") (dir . "b") (from . "p2") (to . "s1"))))
      (should (equal (plist-get request :timeout) 60)))
    (neoment-gap-test-answer (neoment-gap-test-page
                              nil (neoment-gap-test-text "$2" 200)
                              (neoment-gap-test-text "$3" 300)))
    (should (equal (neoment-gap-test-ids room) '("$1" "$2" "$3" "$4")))
    (should-not (neoment-room-gaps room))
    (should (equal (neoment-room-prev-batch room) "h1"))
    (should (= 1 (length (neoment-gap-test-requests))))))

(ert-deftest neoment-gap-not-recorded ()
  (neoment-gap-test
    ;; Nothing before the timeline.
    (neoment-gap-test-sync "s2" `("!r:s" . ,(neoment-gap-test-limited
                                             nil (neoment-gap-test-text "$2" 200))))
    ;; Not limited.
    (neoment-gap-test-sync
     "s3" `("!r:s" . ((timeline . ((limited . :false) (prev_batch . "p3")
                                   (events . (,(neoment-gap-test-text "$3" 300))))))))
    ;; No timeline.
    (neoment-gap-test-sync "s4" '("!r:s" . ((summary . ((m.joined_member_count . 2))))))
    (should (equal (neoment-room-timeline-end room) "$3"))
    ;; A closed room keeps its last message only.
    (let ((closed (neoment-get-room "!closed:s")))
      (neoment-gap-test-sync "s5" `("!closed:s" . ,(neoment-gap-test-limited
                                                    "p5" (neoment-gap-test-text "$c" 200))))
      (should (equal (neoment-gap-test-ids closed) '("$c")))
      (should-not (neoment-room-gaps closed))
      (should-not (neoment-room-timeline-end closed)))
    ;; The first sync.
    (setf (neoment-client-sync-token neoment--client) nil)
    (neoment-gap-test-sync "s6" `("!r:s" . ,(neoment-gap-test-limited
                                             "p6" (neoment-gap-test-text "$6" 600))))
    (should-not (neoment-room-gaps room))
    (should-not (neoment-gap-test-requests))))

(ert-deftest neoment-gap-empty-timeline ()
  (neoment-gap-test
    (let ((before (neoment--now-ms)))
      (should (equal (neoment-gap-test-sync
                      "s2" `("!r:s" . ,(neoment-gap-test-limited "p2")))
                     '("!r:s")))
      (let ((gap (car (neoment-room-gaps room))))
        (should (<= before (neoment-gap-ts gap) (neoment--now-ms)))
        (should (equal (neoment-gap-stop-id gap) "$1")))
      (should (equal (neoment-room-timeline-end room) "$1")))))

(ert-deftest neoment-gap-room-slots-lifetime ()
  (neoment-gap-test
    (neoment-gap-test-sync "s2" `("!r:s" . ,(neoment-gap-test-limited
                                             "p2" (neoment-gap-test-text "$4" 400))))
    (should (neoment-room-gaps room))
    (should (equal (neoment-room-timeline-end room) "$4"))
    ;; Not in the cache.
    (let ((json (neoment-json-encode (neoment-storage--room-to-json room))))
      (should-not (string-match-p "gaps\\|timeline[-_]end" json)))
    ;; Opening a second buffer keeps them.
    (neoment-room-set-tracked room t)
    (should (neoment-room-gaps room))
    (should (equal (neoment-room-timeline-end room) "$4"))
    ;; Closing one of two buffers too; closing the last does not.
    (let ((main (generate-new-buffer "main"))
          (thread (generate-new-buffer "thread")))
      (neoment-room--setup-buffer main "!r:s")
      (neoment-room--setup-buffer thread "!r:s" "$1")
      (kill-buffer main)
      (should (neoment-room-gaps room))
      (should (neoment-room-timeline-end room))
      (kill-buffer thread)
      (should-not (neoment-room-gaps room))
      (should-not (neoment-room-timeline-end room)))))

;;;; End of a gap

(defun neoment-gap-test-start (&rest timeline)
  "Process a limited sync of !r:s from p2, with TIMELINE or $9 at 900."
  (neoment-gap-test-sync
   "s2" `("!r:s" . ,(apply #'neoment-gap-test-limited "p2"
                           (or timeline (list (neoment-gap-test-text "$9" 900)))))))

(ert-deftest neoment-gap-ends-at-known-timeline-end ()
  (neoment-gap-test
    (neoment-gap-test-start)
    ;; A server that ignores `to': the page holds $1 and goes on.  It is
    ;; applied whole.
    (neoment-gap-test-answer (neoment-gap-test-page
                              "g1" (neoment-gap-test-text "$0" 50)
                              (neoment-gap-test-text "$1" 100)
                              (neoment-gap-test-text "$2" 200)))
    (should (equal (neoment-gap-test-ids room) '("$0" "$1" "$2" "$9")))
    (should-not (neoment-room-gaps room))
    (should (= 1 (length (neoment-gap-test-requests))))))

(ert-deftest neoment-gap-known-event-does-not-end-it ()
  (neoment-gap-test
    ;; `P' loaded $0, bundled with an edit sent within the gap.
    (neoment-events-handle-multiple
     room (list (neoment-gap-test-text
                 "$0" 50 :unsigned
                 `((m.relations . ((m.replace . ,(neoment-gap-test-edit "$e" "$0" 300)))))))
     t)
    (should (gethash "$e" (neoment-room-events room)))
    (neoment-gap-test-start)
    (neoment-gap-test-answer (neoment-gap-test-page "g1" (neoment-gap-test-edit "$e" "$0" 300)))
    (should (equal (neoment-gap-test-ranges) '(("p2" . "s1") ("g1" . "s1"))))))

(ert-deftest neoment-gap-ends-at-repeated-end-not-at-empty-page ()
  (neoment-gap-test
    (neoment-gap-test-start)
    (neoment-gap-test-answer (neoment-gap-test-page "g1"))
    (should (equal (neoment-gap-test-ranges) '(("p2" . "s1") ("g1" . "s1"))))
    (should (= 900 (neoment-gap-ts (car (neoment-room-gaps room)))))
    (neoment-gap-test-answer (neoment-gap-test-page "g1"))
    (should-not (neoment-room-gaps room))
    (should (= 2 (length (neoment-gap-test-requests))))))

;;;; Limits

(ert-deftest neoment-gap-stops-after-five-pages ()
  (neoment-gap-test
    (neoment-gap-test-start)
    (dotimes (i 5)
      (neoment-gap-test-answer (neoment-gap-test-page
                                (format "g%d" i)
                                (neoment-gap-test-text (format "$m%d" i) (- 800 (* i 10))))))
    (should (= 5 (length (neoment-gap-test-requests))))
    (let ((gap (car (neoment-room-gaps room))))
      (should (eq (neoment-gap-state gap) 'stopped))
      (should (= 760 (neoment-gap-ts gap)))
      (should (equal (neoment-gap-from gap) "g4"))
      ;; Neither later syncs nor other gaps load it further.
      (neoment-gap-test-sync-events "!r:s" (neoment-gap-test-text "$10" 1000))
      (should (= 5 (length (neoment-gap-test-requests))))
      ;; The user can go on, with 5 more pages.
      (neoment-gap-load-more room gap)
      (neoment-gap-load-more room gap)
      (should (neoment-test-message-p "Already loading"))
      (should (equal (car (last (neoment-gap-test-ranges))) '("g4" . "s1")))
      (dotimes (i 5)
        (neoment-gap-test-answer (neoment-gap-test-page (format "k%d" i))))
      (should (= 10 (length (neoment-gap-test-requests))))
      (should (eq (neoment-gap-state gap) 'stopped)))))

(ert-deftest neoment-gap-request-fails ()
  (neoment-gap-test
    (neoment-gap-test-start)
    (neoment-gap-test-answer (neoment-gap-test-page "g1" (neoment-gap-test-text "$8" 800)))
    (setq neoment-test--messages nil)
    (neoment-gap-test-answer '(:error (:status 500 :error "boom")))
    (should-not neoment-test--messages)
    (should (equal (neoment-gap-test-ids room) '("$1" "$8" "$9")))
    (should (= 2 (length (neoment-gap-test-requests))))
    (let ((gap (car (neoment-room-gaps room))))
      (should (eq (neoment-gap-state gap) 'stopped))
      (should (= 800 (neoment-gap-ts gap)))
      ;; A load the user asked for shows its error.
      (neoment-gap-load-more room gap)
      (should (equal (car (last (neoment-gap-test-ranges))) '("g1" . "s1")))
      (neoment-gap-test-answer '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED"
                                                 :error "Too fast")))
      (should (seq-some (lambda (m) (string-search "Error loading missing messages: " m))
                        neoment-test--messages))
      (should (eq (neoment-gap-state gap) 'stopped)))))

;;;; Several gaps

(defun neoment-gap-test-room-of (request)
  "Return the room id in the URL of REQUEST."
  (let ((url (url-unhex-string (plist-get request :url))))
    (string-match "/rooms/\\([^/]+\\)/" url)
    (match-string 1 url)))

(ert-deftest neoment-gap-one-request-for-many-rooms ()
  (neoment-gap-test
    (let ((ids (mapcar (lambda (i) (format "!%d:s" i)) (number-sequence 1 30))))
      (mapc #'neoment-gap-test-open-room ids)
      (apply #'neoment-gap-test-sync "s2"
             (mapcar (lambda (id)
                       (cons id (neoment-gap-test-limited
                                 "p2" (neoment-gap-test-text (concat "$" id) 200))))
                     ids))
      (should (seq-every-p (lambda (id) (= 1 (length (neoment-room-gaps (neoment-has-room id)))))
                           ids))
      (should (= 1 (length (neoment-gap-test-requests))))
      ;; Every room gets its first page before any gets its second, also
      ;; when one fails.
      (neoment-gap-test-answer '(:error (:status 500 :error "boom")))
      (dotimes (_ 29)
        (neoment-gap-test-answer (neoment-gap-test-page "g1")))
      (should (= 31 (length (neoment-gap-test-requests))))
      (should (seq-set-equal-p ids (mapcar #'neoment-gap-test-room-of
                                           (seq-take (neoment-gap-test-requests) 30)))))))

(ert-deftest neoment-gap-second-limited-sync ()
  (neoment-gap-test
    (neoment-gap-test-start (neoment-gap-test-text "$4" 400))
    (neoment-gap-test-sync "s3" `("!r:s" . ,(neoment-gap-test-limited
                                             "p3" (neoment-gap-test-text "$7" 700))))
    (should (equal (mapcar #'neoment-gap-stop-id (neoment-room-gaps room)) '("$1" "$4")))
    (should (= 1 (length (neoment-gap-test-requests))))
    (neoment-gap-test-answer (neoment-gap-test-page
                              nil (neoment-gap-test-text "$2" 200)
                              (neoment-gap-test-text "$3" 300)))
    (should (equal (neoment-gap-test-ranges) '(("p2" . "s1") ("p3" . "s2"))))
    (neoment-gap-test-answer (neoment-gap-test-page
                              nil (neoment-gap-test-text "$5" 500)
                              (neoment-gap-test-text "$6" 600)))
    (should (equal (neoment-gap-test-ids room) '("$1" "$2" "$3" "$4" "$5" "$6" "$7")))
    (should-not (neoment-room-gaps room))))

;;;; Order and failures

(ert-deftest neoment-gap-busy-room-does-not-starve-another ()
  (neoment-gap-test
    (neoment-gap-test-open-room "!busy:s")
    (cl-flet ((busy (n)
                (neoment-gap-test-sync
                 (format "b%d" n)
                 `("!busy:s" . ,(neoment-gap-test-limited
                                 (format "q%d" n)
                                 (neoment-gap-test-text (format "$b%d" n) (* n 1000)))))))
      (neoment-gap-test-start)
      (busy 1)
      (neoment-gap-test-answer (neoment-gap-test-page "g1"))
      ;; Every sync adds a gap with no page yet.
      (busy 2)
      (neoment-gap-test-answer (neoment-gap-test-page nil))
      (should (equal (mapcar #'car (neoment-gap-test-ranges)) '("p2" "q1" "g1")))
      ;; RET waits behind the gaps that already wait.
      (neoment-gap-test-answer '(:error (:status 500 :error "boom")))
      (busy 3)
      (neoment-gap-load-more room (car (neoment-room-gaps room)))
      (dotimes (_ 2)
        (neoment-gap-test-answer (neoment-gap-test-page nil)))
      (should (equal (mapcar #'car (neoment-gap-test-ranges))
                     '("p2" "q1" "g1" "q2" "q3" "g1"))))))

(defmacro neoment-gap-test-changed (&rest body)
  "Run BODY collecting the ids of changed rooms in `changed'."
  (declare (indent 0))
  `(let* ((changed nil)
          (neoment-client-room-changed-functions
           (list (lambda (id) (push id changed)))))
     ,@body))

(ert-deftest neoment-gap-send-quit ()
  (neoment-gap-test
    (neoment-gap-test-start)
    (neoment-gap-test-answer '(:error (:status 500 :error "boom")))
    (let ((gap (car (neoment-room-gaps room)))
          (late nil))
      (neoment-gap-test-changed
        (cl-letf (((symbol-function 'neoment-http-request)
                   (lambda (&rest args)
                     (setq late (plist-get args :callback))
                     (signal 'quit nil))))
          (should (eq 'quit (condition-case nil (neoment-gap-load-more room gap)
                              (quit 'quit)))))
        (should-not neoment-gap--in-flight)
        (should (eq (neoment-gap-state gap) 'stopped))
        (should (equal changed '("!r:s"))))
      ;; It can be loaded again, and the late answer is ignored.
      (neoment-gap-load-more room gap)
      (should (= 2 (length (neoment-gap-test-requests))))
      (funcall late (neoment-gap-test-page nil (neoment-gap-test-text "$2" 200)))
      (should neoment-gap--in-flight)
      (should (equal (neoment-gap-test-ids room) '("$1" "$9"))))))

(ert-deftest neoment-gap-send-error-during-sync ()
  (neoment-gap-test
    (neoment-gap-test-changed
      (let ((other (neoment-gap-test-open-room "!other:s"))
            (sends 0))
        (cl-letf (((symbol-function 'neoment-http-request)
                   (lambda (&rest _)
                     (cl-incf sends)
                     (signal 'file-error '("Doing vfork" "Too many open files")))))
          (should (seq-set-equal-p
                   (neoment-gap-test-sync
                    "s2"
                    `("!r:s" . ,(neoment-gap-test-limited
                                 "p2" (neoment-gap-test-text "$9" 900)))
                    `("!other:s" . ,(neoment-gap-test-limited
                                     "p3" (neoment-gap-test-text "$o" 900))))
                   '("!r:s" "!other:s"))))
        (should (equal (neoment-client-sync-token neoment--client) "s2"))
        (should (= sends 2))
        (should (seq-set-equal-p changed '("!r:s" "!other:s")))
        (should-not neoment-gap--in-flight)
        (dolist (r (list room other))
          (should (eq (neoment-gap-state (car (neoment-room-gaps r))) 'stopped)))
        ;; A load the user asked for shows the error.
        (cl-letf (((symbol-function 'neoment-http-request)
                   (lambda (&rest _) (error "No curl"))))
          (neoment-gap-load-more room (car (neoment-room-gaps room))))
        (should (neoment-test-message-p "Error loading missing messages: No curl"))))))

(ert-deftest neoment-gap-page-error-goes-on ()
  (neoment-gap-test
    (neoment-gap-test-start)
    (neoment-gap-test-open-room "!other:s")
    (neoment-gap-test-sync "s3" `("!other:s" . ,(neoment-gap-test-limited
                                                 "p3" (neoment-gap-test-text "$o" 200))))
    (neoment-gap-test-changed
      (cl-letf (((symbol-function 'neoment-events-handle-history-page)
                 (lambda (&rest _) (error "Boom"))))
        (neoment-gap-test-answer (neoment-gap-test-page "g1")))
      (should (equal changed '("!r:s"))))
    (should (eq (neoment-gap-state (car (neoment-room-gaps room))) 'stopped))
    (should (equal (neoment-gap-test-ranges) '(("p2" . "s1") ("p3" . "s2"))))))

(ert-deftest neoment-gap-recorded-when-echo-recovery-fails ()
  (neoment-gap-test
    (let ((debug-on-error nil))
      (cl-letf (((symbol-function 'neoment-events-recover-echoes)
                 (lambda (_) (error "Boom"))))
        (neoment-gap-test-start)))
    (should (= 1 (length (neoment-room-gaps room))))
    (should (equal (neoment-room-timeline-end room) "$9"))
    (should (= 1 (length (neoment-gap-test-requests))))))

;;;; Late answers

(defmacro neoment-gap-test-late (&rest body)
  "Run BODY between a gap request of `room' and its answer.
The answer must be ignored and the gap of another room loaded next."
  (declare (indent 0))
  `(neoment-gap-test
     (neoment-gap-test-start)
     (let ((other (neoment-gap-test-open-room "!other:s")))
       (neoment-gap-test-sync "s3" `("!other:s" . ,(neoment-gap-test-limited
                                                    "p3" (neoment-gap-test-text "$o" 200))))
       (should (= 1 (length (neoment-gap-test-requests))))
       ,@body
       (neoment-gap-test-answer
        (neoment-gap-test-page "g1" (neoment-gap-test-text "$8" 800))
        (car (neoment-gap-test-requests)))
       (should-not (member "$8" (neoment-gap-test-ids room)))
       (should (= 2 (length (neoment-gap-test-requests))))
       (should (equal (neoment-gap-test-room-of (cadr (neoment-gap-test-requests)))
                      "!other:s"))
       (should (neoment-room-gaps other)))))

(ert-deftest neoment-gap-late-answer-closed-room ()
  (neoment-gap-test-late
    (neoment-room-set-tracked room nil))
  ;; Opened again before the answer.
  (neoment-gap-test-late
    (neoment-room-set-tracked room nil)
    (neoment-room-set-tracked room t)
    (setf (neoment-room-prev-batch room) "h2")))

(ert-deftest neoment-gap-late-answer-left-room ()
  (neoment-gap-test-late
    (neoment-sync-process '((next_batch . "s4") (rooms . ((leave . (("!r:s" . nil)))))))
    (should-not (neoment-has-room "!r:s")))
  ;; Joined again before the answer.
  (neoment-gap-test-late
    (neoment-remove-room "!r:s")
    (neoment-gap-test-open-room "!r:s")))

(ert-deftest neoment-gap-new-session ()
  (neoment-gap-test
    (neoment-gap-test-start)
    (let ((old (car (neoment-gap-test-requests))))
      (neoment-client-reset "https://hs.example")
      (setf (neoment-client-user-id neoment--client) "@me:s"
            (neoment-client-access-token neoment--client) "NEW"
            (neoment-client-sync-token neoment--client) "n1")
      (let ((room (neoment-gap-test-open-room "!r:s")))
        (neoment-gap-test-start)
        (should (equal (neoment-gap-test-ranges) '(("p2" . "s1") ("p2" . "n1"))))
        ;; The old answer does not end the new request.
        (neoment-gap-test-answer (neoment-gap-test-page nil) old)
        (should neoment-gap--in-flight)
        (should (neoment-room-gaps room))
        (neoment-gap-test-answer (neoment-gap-test-page nil))
        (should-not (neoment-room-gaps room))))))

(ert-deftest neoment-gap-http-shutdown-clears-request ()
  (neoment-gap-test
    (neoment-gap-test-start)
    (should neoment-gap--in-flight)
    (run-hooks 'neoment-http-shutdown-hook)
    (should-not neoment-gap--in-flight)))

;;;; The first history page

(defun neoment-gap-test-history-request ()
  "Return the last history request that is not for a gap."
  (car (last (seq-remove (lambda (request) (alist-get 'to (plist-get request :query)))
                         neoment-test--requests))))

(ert-deftest neoment-gap-limited-sync-during-first-load ()
  (neoment-gap-test
    (neoment-room-set-tracked room nil)
    (neoment-room-set-tracked room t)
    (neoment-room-load-history "!r:s")
    (neoment-gap-test-start (neoment-gap-test-text "$4" 400))
    (neoment-gap-test-sync "s3" `("!r:s" . ,(neoment-gap-test-limited
                                             "p3" (neoment-gap-test-text "$7" 700))))
    (should-not (neoment-gap-test-requests))
    (should (equal (mapcar #'neoment-gap-stop-id (neoment-room-gaps room)) '(nil "$4")))
    (neoment-gap-test-answer (neoment-gap-test-page
                              "h1" (neoment-gap-test-text "$0" 50)
                              (neoment-gap-test-text "$1" 100))
                             (neoment-gap-test-history-request))
    (should (equal (mapcar #'neoment-gap-stop-id (neoment-room-gaps room)) '("$1" "$4")))
    (should (equal (neoment-room-timeline-end room) "$7"))
    (should (equal (neoment-gap-test-ranges) '(("p2" . "s1"))))
    (neoment-gap-test-answer (neoment-gap-test-page nil (neoment-gap-test-text "$2" 200)))
    (neoment-gap-test-answer (neoment-gap-test-page nil (neoment-gap-test-text "$5" 500)))
    (should (equal (neoment-gap-test-ids room) '("$0" "$1" "$2" "$4" "$5" "$7")))))

(ert-deftest neoment-gap-first-page-sets-timeline-end ()
  (neoment-gap-test
    (neoment-room-set-tracked room nil)
    (neoment-room-set-tracked room t)
    (neoment-room-load-history "!r:s")
    (neoment-gap-test-answer (neoment-gap-test-page
                              "h1" (neoment-gap-test-text "$0" 50)
                              (neoment-gap-test-text "$1" 100))
                             (neoment-gap-test-history-request))
    (should (equal (neoment-room-timeline-end room) "$1"))
    ;; An older page does not change it, nor does a previewed room.
    (neoment-room-load-history "!r:s")
    (neoment-gap-test-answer (neoment-gap-test-page "h2" (neoment-gap-test-text "$old" 5))
                             (neoment-gap-test-history-request))
    (should (equal (neoment-room-timeline-end room) "$1"))
    (let ((preview (neoment-room--create :id "!p:s" :is-tracked t)))
      (neoment-room--fetch-history preview #'ignore '((from . "x")))
      (neoment-gap-test-answer (neoment-gap-test-page "h1" (neoment-gap-test-text "$p" 5))
                               (neoment-gap-test-history-request))
      (should (equal (neoment-gap-test-ids preview) '("$p")))
      (should-not (neoment-room-timeline-end preview)))))

(ert-deftest neoment-gap-first-load-fails-then-load-more ()
  (neoment-gap-test
    (neoment-room-set-tracked room nil)
    (neoment-room-set-tracked room t)
    (neoment-room-load-history "!r:s")
    (neoment-gap-test-start)
    (neoment-gap-test-answer '(:error (:status 500 :error "boom"))
                             (neoment-gap-test-history-request))
    (should (= 1 (length (neoment-room-gaps room))))
    (neoment-room-load-more "!r:s")
    (should (equal (alist-get 'from (plist-get (neoment-gap-test-history-request) :query))
                   "s2"))
    ;; A gap recorded after the request is not covered by its page.
    (neoment-gap-test-sync "s3" `("!r:s" . ,(neoment-gap-test-limited
                                             "p3" (neoment-gap-test-text "$12" 1200))))
    (neoment-gap-test-answer (neoment-gap-test-page
                              "h1" (neoment-gap-test-text "$8" 800)
                              (neoment-gap-test-text "$9" 900))
                             (neoment-gap-test-history-request))
    (should (equal (neoment-gap-test-ranges) '(("p3" . "s2"))))
    (should (= 1 (length (neoment-room-gaps room))))))

(ert-deftest neoment-gap-load-more-during-request ()
  (neoment-gap-test
    (neoment-gap-test-start)
    (neoment-room-load-more "!r:s")
    (should (equal (alist-get 'from (plist-get (neoment-gap-test-history-request) :query))
                   "h1"))
    (neoment-gap-test-answer (neoment-gap-test-page "g1" (neoment-gap-test-text "$8" 800)))
    (should (equal (neoment-room-prev-batch room) "h1"))
    (neoment-gap-test-answer (neoment-gap-test-page "h2" (neoment-gap-test-text "$0" 50))
                             (neoment-gap-test-history-request))
    ;; Events that both load are shown once.
    (neoment-gap-test-answer (neoment-gap-test-page
                              nil (neoment-gap-test-text "$0" 50)
                              (neoment-gap-test-text "$2" 200)))
    (should (equal (neoment-gap-test-ids room) '("$0" "$1" "$2" "$8" "$9")))
    (should (equal (neoment-room-prev-batch room) "h2"))))

;;;; Skipped events apply as history

(ert-deftest neoment-gap-keeps-newer-state ()
  (neoment-gap-test
    (cl-flet ((state (type id ts content &optional key)
                (neoment-test-event type :id id :ts ts :state-key (or key "")
                                    :content content)))
      (neoment-gap-test-sync
       "s2"
       `("!r:s"
         . ((state . ((events . (,(state "m.room.name" "$n2" 300 '((name . "New")))
                                 ,(state "m.room.topic" "$t2" 300 '((topic . "New topic")))
                                 ,(state "m.room.member" "$m2" 300
                                         '((membership . "leave")) "@bob:s")
                                 ,(state "m.room.power_levels" "$p2" 300
                                         '((users . ((@me:s . 50)))))
                                 ,(state "m.room.pinned_events" "$i2" 300
                                         '((pinned . ("$9"))))))))
            ,@(neoment-gap-test-limited "p2" (neoment-gap-test-text "$9" 900)))))
      (neoment-gap-test-answer
       (neoment-gap-test-page
        nil
        (state "m.room.name" "$n1" 200 '((name . "Old")))
        (state "m.room.topic" "$t1" 200 '((topic . "Old topic")))
        (state "m.room.member" "$m1" 200 '((membership . "join") (displayname . "Bob"))
               "@bob:s")
        (state "m.room.power_levels" "$p1" 200 '((users . ((@me:s . 100)))))
        (state "m.room.pinned_events" "$i1" 200 '((pinned . ("$1"))))))
      (should (equal (neoment-room-name room) "New"))
      (should (equal (neoment-room-topic room) "New topic"))
      (should-not (gethash "@bob:s" (neoment-room-members room)))
      (should (= 50 (neoment-room-user-level room)))
      (should (equal (neoment-room-pinned-events room) '("$9")))
      ;; The timeline shows the older changes.
      (should (string-suffix-p "set the room name to Old"
                               (neoment-gap-test-content room "$n1")))
      (should (neoment-room-get-message room "$m1")))))

(ert-deftest neoment-gap-counts-and-notifications ()
  (neoment-gap-test
    (let* ((sent nil)
           (neoment-desktop-notifications-enabled t)
           (neoment-notify--focused nil)
           (neoment-notify--candidates (make-hash-table :test 'equal))
           (neoment-notify--last-notified (make-hash-table :test 'equal))
           (neoment-notify--client neoment--client))
      (cl-letf (((symbol-function 'neoment-notify--send)
                 (lambda (_title content) (push content sent))))
        (neoment-gap-test-sync
         "s2" `("!r:s" . (,@(neoment-gap-test-limited "p2" (neoment-gap-test-text "$4" 400))
                          (unread_notifications . ((notification_count . 3)
                                                   (highlight_count . 0))))))
        (neoment-gap-test-answer (neoment-gap-test-page
                                  nil (neoment-gap-test-text "$2" 200)
                                  (neoment-gap-test-text "$3" 300)))
        (neoment-gap-test-sync-events "!r:s")
        (should (= 1 (length sent)))
        (should (= 3 (neoment-room-unread-notifications room)))
        (should (equal (neoment-message-id (neoment-room-last-message room)) "$4"))
        (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$4"))
        (should (equal (plist-get (neoment-room-unread-activity room) :event-id) "$4"))))))

(ert-deftest neoment-gap-own-message-after-unread-one ()
  (neoment-gap-test
    (neoment-room-set-fully-read room "$1")
    (should-not (neoment-room-unread-p room))
    (neoment-gap-test-start (neoment-gap-test-text "$3" 300 :sender "@me:s"))
    (should-not (neoment-room-unread-p room))
    (neoment-gap-test-answer (neoment-gap-test-page
                              nil (neoment-gap-test-text "$2" 200 :sender "@bob:s")))
    (should (neoment-room-unread-p room))))

(ert-deftest neoment-gap-relations ()
  (neoment-gap-test
    (neoment-gap-test-sync-events "!r:s" (neoment-gap-test-text "$gone" 110))
    ;; The sync brings an edit and a reaction before their target.
    (neoment-gap-test-start (neoment-gap-test-edit "$e2" "$2" 800)
                            (neoment-gap-test-reaction "$r2" "$2" 850))
    (neoment-gap-test-answer
     (neoment-gap-test-page
      "g1"
      (neoment-gap-test-text "$5" 500)
      ;; To messages before the gap, in the same page and in a later one.
      (neoment-gap-test-edit "$e1" "$1" 510)
      (neoment-gap-test-reaction "$r1" "$1" 520)
      (neoment-gap-test-redaction "$xg" "$gone" 530)
      (neoment-gap-test-edit "$e5" "$5" 540)
      (neoment-gap-test-redaction "$x3" "$3" 550)))
    (neoment-gap-test-answer (neoment-gap-test-page
                              nil (neoment-gap-test-text "$2" 200)
                              (neoment-gap-test-text "$3" 300)))
    (should (equal (neoment-gap-test-ids room) '("$1" "$gone" "$2" "$3" "$5")))
    (dolist (id '("$1" "$2" "$5"))
      (should (equal (neoment-gap-test-content room id) (concat "edited-" id))))
    (dolist (id '("$1" "$2"))
      (should (neoment-message-reactions (neoment-room-get-message room id))))
    (dolist (id '("$gone" "$3"))
      (should (neoment-message-was-redacted (neoment-room-get-message room id))))))

;;;; Local echoes

(defun neoment-gap-test-echo-in-gap ()
  "Send a message, confirmed as $3, and skip its event in a limited sync.
Return its echo."
  (let ((echo (neoment-test-send "one")))
    (neoment-test-answer-send 0 '(:ok ((event_id . "$3"))))
    (neoment-gap-test-start)
    (should (= 1 (length (neoment-test-requests-to "/event/"))))
    (should (= 1 (length (neoment-gap-test-requests))))
    echo))

(ert-deftest neoment-gap-own-event-fetched-inside-it ()
  (neoment-gap-test
    (let ((event (neoment-test-echo-event (neoment-gap-test-echo-in-gap) "$3" :ts 300)))
      (neoment-gap-test-answer `(:ok ,event) (car (neoment-test-requests-to "/event/")))
      (should-not neoment-echo--list)
      (should (equal (neoment-gap-test-ids room) '("$1" "$3" "$9")))
      (should (equal (neoment-room-timeline-end room) "$9"))
      ;; It neither ends the gap nor is added twice.
      (neoment-gap-test-answer (neoment-gap-test-page
                                "g1" event (neoment-gap-test-text "$4" 400)))
      (should (= 2 (length (neoment-gap-test-requests))))
      (neoment-gap-test-answer (neoment-gap-test-page nil (neoment-gap-test-text "$2" 200)))
      (should (equal (neoment-gap-test-ids room) '("$1" "$2" "$3" "$4" "$9"))))))

(ert-deftest neoment-gap-page-holds-echo-event ()
  (neoment-gap-test
    (let ((event (neoment-test-echo-event (neoment-gap-test-echo-in-gap) "$3" :ts 300))
          (other (neoment-test-send "two")))
      (neoment-gap-test-answer (neoment-gap-test-page
                                nil (neoment-gap-test-text "$2" 200) event))
      (should (equal neoment-echo--list (list other)))
      (should (equal (neoment-gap-test-ids room) '("$1" "$2" "$3" "$9")))
      (neoment-gap-test-answer `(:ok ,event) (car (neoment-test-requests-to "/event/")))
      (should (equal (neoment-gap-test-ids room) '("$1" "$2" "$3" "$9"))))))

;;;; Integration

(ert-deftest neoment-gap-open-room-and-thread ()
  (neoment-gap-test
    (let ((neoment-client-room-changed-functions
           (list (lambda (id)
                   (dolist (buffer (neoment-room-buffers id))
                     (with-current-buffer buffer (neoment-room-render-buffer))))))
          (neoment-room--skip-mark-read t)
          (main (generate-new-buffer "main"))
          (thread (generate-new-buffer "thread")))
      (cl-flet* ((reply (id ts)
                   (neoment-gap-test-text id ts :relates '((rel_type . "m.thread")
                                                           (event_id . "$1"))))
                 (sync (next count data)
                   (dolist (id (neoment-gap-test-sync
                                next `("!r:s" . (,@data (unread_notifications
                                                         . ((notification_count . ,count)
                                                            (highlight_count . 0)))))))
                     (neoment-client-mark-room-changed id)))
                 (shown (buffer)
                   ;; The ids and gap lines shown, in order.
                   (with-current-buffer buffer
                     (let ((text (buffer-substring-no-properties (point-min) (point-max)))
                           (pos 0) (found nil))
                       (while (string-match "\\$[0-9]+\\|Loading missing\\|missing here" text pos)
                         (push (match-string 0 text) found)
                         (setq pos (match-end 0)))
                       (nreverse found)))))
        (unwind-protect
            (progn
              (neoment-room--setup-buffer main "!r:s")
              (neoment-room--setup-buffer thread "!r:s" "$1")
              (sync "s2" 1 `((timeline . ((events . (,(neoment-gap-test-text "$2" 200)))))))
              (should (equal (shown main) '("$1" "$2")))
              (should (equal (shown thread) '("$1")))
              (sync "s3" 4 (neoment-gap-test-limited "p3" (neoment-gap-test-text "$6" 600)))
              (should (equal (shown main) '("$1" "$2" "Loading missing" "$6")))
              (should (equal (shown thread) '("$1" "Loading missing")))
              (sync "s4" 6 (neoment-gap-test-limited "p4" (reply "$8" 800)))
              (should (equal (shown main) '("$1" "$2" "Loading missing" "$6"
                                            "Loading missing")))
              (neoment-gap-test-answer (neoment-gap-test-page
                                        "g3" (reply "$5" 500)
                                        (neoment-gap-test-text "$50" 510)))
              (should (equal (shown main) '("$1" "$2" "Loading missing" "$50" "$6"
                                            "Loading missing")))
              ;; The other gap waits for longer, so it goes first.
              (neoment-gap-test-answer (neoment-gap-test-page
                                        nil (neoment-gap-test-text "$7" 700)))
              (neoment-gap-test-answer (neoment-gap-test-page
                                        nil (neoment-gap-test-text "$3" 300) (reply "$4" 400)))
              (should (equal (shown main) '("$1" "$2" "$3" "$50" "$6" "$7")))
              (should (equal (shown thread) '("$1" "$4" "$5" "$8")))
              (should (= 6 (neoment-room-unread-notifications room)))
              (should (= 3 (neoment-message-thread-replies-count
                            (neoment-room-get-message room "$1"))))
              (should (equal (neoment-gap-test-ranges)
                             '(("p3" . "s2") ("p4" . "s3") ("g3" . "s2")))))
          (kill-buffer main)
          (kill-buffer thread))))))

;;;; Detached windows (issue #321)

(defmacro neoment-gap-test-window (&rest body)
  "Run BODY in `neoment-gap-test' with the selected room buffer `main'.
Room changes render it.  `shown' returns the ids and gap lines it
shows, in order."
  (declare (indent 0))
  `(neoment-gap-test
     (let ((neoment-client-room-changed-functions
            (list (lambda (id)
                    (dolist (buffer (neoment-room-buffers id))
                      (with-current-buffer buffer (neoment-room-render-buffer))))))
           (neoment-room--skip-mark-read t)
           (main (generate-new-buffer "main")))
       (cl-flet ((shown ()
                   (with-current-buffer main
                     (let ((text (buffer-substring-no-properties (point-min) (point-max)))
                           (pos 0) (found nil))
                       (while (string-match "\\$[a-z0-9]+\\|Loading missing\\|missing here"
                                            text pos)
                         (push (match-string 0 text) found)
                         (setq pos (match-end 0)))
                       (nreverse found)))))
         (save-window-excursion
           (unwind-protect
               (progn
                 (neoment-room--setup-buffer main "!r:s")
                 (switch-to-buffer main)
                 (neoment-room-render-buffer)
                 ,@body)
             (kill-buffer main)))))))

(defun neoment-gap-test-open-window (id ts before after)
  "Go to ID at TS of !r:s and answer its window with BEFORE and AFTER."
  (neoment-room-goto-event "!r:s" id)
  (funcall (plist-get (car (last (neoment-test-requests-to "/context/"))) :callback)
           `(:ok ((event . ,(neoment-gap-test-text id ts))
                  (events_before . ,before) (events_after . ,after)
                  (start . "b1") (end . "f1")))))

(ert-deftest neoment-gap-sync-joins-window ()
  ;; A sync event that is in the window joins it to the live timeline,
  ;; point staying on the same message.
  (neoment-gap-test-window
    (neoment-gap-test-open-window "$w" 50 nil (list (neoment-gap-test-text "$x" 60)))
    (should (neoment-room-detached room))
    (should (equal (shown) '("$w" "$x")))
    (should (equal (get-text-property (point) 'neoment-message) "$w"))
    (neoment-client-mark-room-changed "!r:s")
    (dolist (id (neoment-gap-test-sync "s2" `("!r:s" . ((timeline . ((events . (,(neoment-gap-test-text "$x" 60)))))))))
      (neoment-client-mark-room-changed id))
    (should-not (neoment-room-detached room))
    (should (equal (shown) '("$w" "$x" "$1")))
    (should (equal (get-text-property (point) 'neoment-message) "$w"))))

(ert-deftest neoment-gap-page-joins-window ()
  ;; A missing messages page that reaches a window inside the gap joins
  ;; it; the gap line stays above the oldest message after the gap.
  (neoment-gap-test-window
    (neoment-gap-test-sync "s2" `("!r:s" . ,(neoment-gap-test-limited
                                             "p2" (neoment-gap-test-text "$6" 600))))
    (should (= 1 (length (neoment-gap-test-requests))))
    (neoment-gap-test-open-window "$w" 300 (list (neoment-gap-test-text "$v" 250))
                                  (list (neoment-gap-test-text "$y" 350)))
    (should (equal (shown) '("$v" "$w" "$y")))
    (neoment-gap-test-answer (neoment-gap-test-page
                              "g2" (neoment-gap-test-text "$y" 350)
                              (neoment-gap-test-text "$z" 500)))
    (should-not (neoment-room-detached room))
    (should (= (neoment-gap-ts (car (neoment-room-gaps room))) 250))
    (should (equal (shown) '("$1" "Loading missing" "$v" "$w" "$y" "$z" "$6")))
    (should (equal (get-text-property (point) 'neoment-message) "$w"))))

(provide 'neoment-gap-test)
;;; neoment-gap-test.el ends here

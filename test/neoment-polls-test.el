;;; neoment-polls-test.el --- Tests for polls  -*- lexical-binding: t; -*-

;;; Commentary:

;; Poll starts, responses and ends, the tally, redactions, the
;; relations load, rendering, voting, ending and the cache.

;;; Code:

(require 'test-helper)
(require 'neoment-events)
(require 'neoment-room)
(require 'neoment-storage)
(require 'neoment-compose)
(require 'neoment-media)

;;;; Fixtures

(defmacro neoment-polls-test (&rest body)
  "Run BODY with a fresh client, a tracked room `room' and no network."
  (declare (indent 0))
  `(neoment-test-with-messages
     (let ((neoment--client nil)
           (neoment-client-room-changed-functions nil)
           (neoment-notify--candidates (make-hash-table :test 'equal)))
       (neoment-test-new-client)
       (neoment-events-reset-caches)
       (let ((room (neoment-get-room "!r:s")))
         (setf (neoment-room-encryption room) 'unencrypted)
         (neoment-room-set-tracked room t)
         (neoment-test-with-http (lambda (_) 'pending)
           ,@body)))))

(defun neoment-polls-test-answers (&rest pairs)
  "Return stable answers from PAIRS of id and text."
  (let (answers)
    (while pairs
      (push `((m.id . ,(pop pairs)) (m.text . (((body . ,(pop pairs))))))
            answers))
    (nreverse answers)))

(defun neoment-polls-test-content (&rest props)
  "Return the content of a stable poll start.
PROPS: :question (default \"Lunch?\"), :answers (default a Pizza, b
Sushi), :kind (default disclosed), :max, :extra."
  `((m.poll . ((question . ((m.text . (((body . ,(or (plist-get props :question)
                                                     "Lunch?")))))))
               ,@(unless (eq (plist-get props :kind) 'none)
                   `((kind . ,(or (plist-get props :kind) "m.disclosed"))))
               ,@(and (plist-get props :max)
                      `((max_selections . ,(plist-get props :max))))
               (answers . ,(or (plist-get props :answers)
                               (neoment-polls-test-answers "a" "Pizza" "b" "Sushi")))))
    (m.text . (((body . "Lunch? 1. Pizza 2. Sushi"))))
    ,@(plist-get props :extra)))

(defun neoment-polls-test-start (&rest props)
  "Return an `m.poll.start' event; PROPS as for the poll content and :id, :sender, :ts."
  (neoment-test-event "m.poll.start"
                      :id (or (plist-get props :id) "$p")
                      :sender (or (plist-get props :sender) "@bob:s")
                      :ts (or (plist-get props :ts) 1000)
                      :content (apply #'neoment-polls-test-content props)
                      :unsigned (plist-get props :unsigned)))

(defun neoment-polls-test-response (id sender ts selections &optional poll-id)
  "Return a stable response ID of SENDER at TS with SELECTIONS to POLL-ID."
  (neoment-test-event "m.poll.response" :id id :sender sender :ts ts
                      :content `((m.relates_to . ((rel_type . "m.reference")
                                                  (event_id . ,(or poll-id "$p"))))
                                 (m.selections . ,selections))))

(defun neoment-polls-test-end (id sender ts &optional poll-id)
  "Return a stable end ID of SENDER at TS of POLL-ID."
  (neoment-test-event "m.poll.end" :id id :sender sender :ts ts
                      :content `((m.relates_to . ((rel_type . "m.reference")
                                                  (event_id . ,(or poll-id "$p"))))
                                 (m.text . (((body . "Ended")))))))

(defun neoment-polls-test-poll (&optional id)
  "Return the poll data of message ID (default $p) of !r:s."
  (neoment-message-poll (neoment-room-get-message (neoment-get-room "!r:s")
                                                  (or id "$p"))))

(defun neoment-polls-test-tally (&optional id)
  "Return the room tally of the poll ID (default $p) of !r:s."
  (let ((room (neoment-get-room "!r:s")))
    (neoment-room--poll-tally room (neoment-room-get-message room (or id "$p")))))

(defun neoment-polls-test-count (tally id)
  "Return the count of answer ID in TALLY."
  (cdr (assoc id (plist-get tally :counts))))

(defun neoment-polls-test-levels (users &optional redact)
  "Return parsed power levels with USERS levels and REDACT (default 50)."
  (neoment-power-levels-from-content
   `((users . ,users) (redact . ,(or redact 50)) (users_default . 0)
     (events_default . 0))))

;;;; 1.1 Model

(ert-deftest neoment-polls-message-slot ()
  (should-not (neoment-message-poll (neoment-message--create))))

;;;; 1.2 Parsing

(ert-deftest neoment-polls-parse-stable ()
  (let ((poll (neoment-events--poll-from-content (neoment-polls-test-content))))
    (should (equal (plist-get poll :question) "Lunch?"))
    (should (eq (plist-get poll :kind) 'disclosed))
    (should (= (plist-get poll :max-selections) 1))
    (should (equal (plist-get poll :answers) '(("a" . "Pizza") ("b" . "Sushi"))))))

(ert-deftest neoment-polls-parse-unstable ()
  (let ((poll (neoment-events--poll-from-content
               '((org.matrix.msc3381.poll.start
                  . ((question . ((org.matrix.msc1767.text . "Lunch?")))
                     (kind . "org.matrix.msc3381.poll.undisclosed")
                     (max_selections . 2)
                     (answers . (((id . "a") (org.matrix.msc1767.text . "Pizza"))
                                 ((id . "b") (org.matrix.msc1767.text . "Sushi"))))))))))
    (should (equal (plist-get poll :question) "Lunch?"))
    (should (eq (plist-get poll :kind) 'undisclosed))
    (should (= (plist-get poll :max-selections) 2))
    (should (equal (plist-get poll :answers) '(("a" . "Pizza") ("b" . "Sushi"))))))

(ert-deftest neoment-polls-parse-html-entry-skipped ()
  (should (equal (neoment-events--poll-text
                  '(((mimetype . "text/html") (body . "<b>Q</b>")) ((body . "Q"))))
                 "Q"))
  (should (equal (neoment-events--poll-text
                  '(((mimetype . "text/plain") (body . "P"))))
                 "P")))

(ert-deftest neoment-polls-parse-defaults-and-kind ()
  (let ((poll (neoment-events--poll-from-content
               (neoment-polls-test-content :kind 'none))))
    (should (eq (plist-get poll :kind) 'undisclosed))
    (should (= (plist-get poll :max-selections) 1)))
  ;; An unknown kind is undisclosed, as MSC3381 asks.
  (should (eq (plist-get (neoment-events--poll-from-content
                          (neoment-polls-test-content :kind "org.example.weird"))
                         :kind)
              'undisclosed))
  (should (eq (plist-get (neoment-events--poll-from-content
                          (neoment-polls-test-content
                           :kind "org.matrix.msc3381.poll.disclosed"))
                         :kind)
              'disclosed))
  ;; A max_selections that is not an integer is 1, and below 1 too.
  (should (= (plist-get (neoment-events--poll-from-content
                         (neoment-polls-test-content :max "3"))
                        :max-selections)
             1))
  (should (= (plist-get (neoment-events--poll-from-content
                         (neoment-polls-test-content :max 0))
                        :max-selections)
             1)))

(ert-deftest neoment-polls-parse-selections-limited ()
  (should (= (plist-get (neoment-events--poll-from-content
                         (neoment-polls-test-content
                          :max 10
                          :answers (neoment-polls-test-answers "a" "A" "b" "B" "c" "C")))
                        :max-selections)
             3)))

(ert-deftest neoment-polls-parse-invalid-answers ()
  (let ((poll (neoment-events--poll-from-content
               (neoment-polls-test-content
                :answers '(((m.id . "a") (m.text . (((body . "A")))))
                           ((m.text . (((body . "No id")))))
                           ((m.id . "a") (m.text . (((body . "Again")))))
                           ((m.id . "c") (m.text . (((body . " "))))))))))
    (should (equal (plist-get poll :answers) '(("a" . "A"))))))

(ert-deftest neoment-polls-parse-twenty-answers ()
  (let* ((pairs (apply #'append (mapcar (lambda (i) (list (format "a%d" i) (format "A%d" i)))
                                        (number-sequence 1 25))))
         (poll (neoment-events--poll-from-content
                (neoment-polls-test-content
                 :answers (apply #'neoment-polls-test-answers pairs)))))
    (should (= (length (plist-get poll :answers)) 20))
    (should (equal (car (last (plist-get poll :answers))) '("a20" . "A20")))))

(ert-deftest neoment-polls-parse-needs-question-and-answers ()
  (should-not (neoment-events--poll-from-content
               (neoment-polls-test-content :question "  ")))
  (should-not (neoment-events--poll-from-content
               (neoment-polls-test-content
                :answers '(((m.text . (((body . "No id")))))))))
  (should-not (neoment-events--poll-from-content '((body . "hi")))))

;;;; 1.3 Poll start messages

(ert-deftest neoment-polls-start-message ()
  (neoment-polls-test
    (should (neoment-events-handle room (neoment-polls-test-start)))
    (let ((message (neoment-room-get-message room "$p")))
      (should (equal (neoment-message-content message) "Lunch?"))
      (should-not (neoment-message-formatted-content message))
      (should (equal (plist-get (neoment-message-poll message) :answers)
                     '(("a" . "Pizza") ("b" . "Sushi"))))
      (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$p"))
      ;; Notification candidate: its body is the question.
      (should (memq message (gethash "!r:s" neoment-notify--candidates)))
      (should (equal (neoment-message-content (neoment-room-last-message room))
                     "Lunch?")))))

(ert-deftest neoment-polls-start-unstable-type ()
  (neoment-polls-test
    (should (neoment-events-handle
             room (neoment-test-event
                   "org.matrix.msc3381.poll.start" :id "$u"
                   :content '((org.matrix.msc3381.poll.start
                               . ((question . ((org.matrix.msc1767.text . "Q?")))
                                  (answers . (((id . "x") (org.matrix.msc1767.text . "X"))))))))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$u")) "Q?"))
    (should (neoment-polls-test-poll "$u"))))

(ert-deftest neoment-polls-start-in-thread ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-test-event
                                 "m.room.message" :id "$root" :ts 500
                                 :content '((msgtype . "m.text") (body . "root"))))
    (neoment-events-handle
     room (neoment-polls-test-start
           :extra '((m.relates_to . ((rel_type . "m.thread") (event_id . "$root"))))))
    (should (equal (neoment-message-thread-root-id (neoment-room-get-message room "$p"))
                   "$root"))
    (should (= (neoment-message-thread-replies-count
                (neoment-room-get-message room "$root"))
               1))))

(ert-deftest neoment-polls-start-fallback ()
  (neoment-polls-test
    ;; No valid answers: the text fallback, without poll data.
    (neoment-events-handle
     room (neoment-test-event "m.poll.start" :id "$f"
                              :content '((m.poll . ((question . ((m.text . (((body . "Lunch?"))))))
                                                    (answers . nil)))
                                         (m.text . (((body . "Lunch? 1. Pizza")))))))
    (let ((message (neoment-room-get-message room "$f")))
      (should (equal (neoment-message-content message) "Lunch? 1. Pizza"))
      (should-not (neoment-message-poll message)))
    ;; Unstable fallback key, then body.
    (neoment-events-handle
     room (neoment-test-event "m.poll.start" :id "$g" :ts 1001
                              :content '((org.matrix.msc1767.text . "Old"))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$g")) "Old"))
    (neoment-events-handle
     room (neoment-test-event "m.poll.start" :id "$h" :ts 1002
                              :content '((body . "Body"))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$h")) "Body"))
    ;; Nothing usable: no message, no change.
    (should-not (neoment-events-handle
                 room (neoment-test-event "m.poll.start" :id "$n" :ts 1003
                                          :content '((foo . 1)))))
    (should-not (neoment-room-get-message room "$n"))))

(ert-deftest neoment-polls-start-arrived-redacted ()
  (neoment-polls-test
    (neoment-events-handle
     room (neoment-test-event "m.poll.start" :id "$p" :sender "@bob:s" :content nil
                              :unsigned '((redacted_because . ((sender . "@bob:s"))))))
    (let ((message (neoment-room-get-message room "$p")))
      (should (equal (neoment-message-content message) "[Redacted]"))
      (should-not (neoment-message-poll message)))))

;;;; 1.4 Poll edits

(ert-deftest neoment-polls-edits-ignored ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-start))
    (should-not
     (neoment-events-handle
      room (neoment-test-event
            "m.room.message" :id "$e" :sender "@bob:s" :ts 2000
            :content '((msgtype . "m.text") (body . "* Dinner?")
                       (m.new_content . ((msgtype . "m.text") (body . "Dinner?")))
                       (m.relates_to . ((rel_type . "m.replace") (event_id . "$p")))))))
    (let ((message (neoment-room-get-message room "$p")))
      (should (equal (neoment-message-content message) "Lunch?"))
      (should (neoment-message-poll message))
      (should-not (neoment-message-edit-data message)))
    ;; A poll start replacing the poll adds nothing.
    (should-not
     (neoment-events-handle
      room (neoment-polls-test-start
            :id "$p2" :ts 3000 :question "Dinner?"
            :extra '((m.relates_to . ((rel_type . "m.replace") (event_id . "$p")))))))
    (should-not (neoment-room-get-message room "$p2"))
    (should (equal (neoment-message-content (neoment-room-get-message room "$p"))
                   "Lunch?"))))

(ert-deftest neoment-polls-bundled-edit-ignored ()
  (let* ((replacement (neoment-test-event
                       "m.poll.start" :id "$e" :sender "@bob:s"
                       :content `((m.new_content . ,(neoment-polls-test-content
                                                     :question "Dinner?"))
                                  (body . "* Dinner?")
                                  (m.relates_to . ((rel_type . "m.replace")
                                                   (event_id . "$p"))))))
         (event (neoment-polls-test-start
                 :unsigned `((m.relations . ((m.replace . ,replacement))))))
         (message (neoment-events--event-message-fields "!r:s" event)))
    (should (equal (neoment-message-content message) "Lunch?"))
    (should (equal (neoment-message-id message) "$p"))
    (should-not (neoment-message-edit-data message))))

;;;; 2.1 Redaction permission of any member

(ert-deftest neoment-polls-member-may-redact ()
  (neoment-polls-test
    ;; Unknown levels allow it.
    (should (eq (neoment-room-member-may-redact-p room "@eve:s" "@bob:s") t))
    (setf (neoment-room-power-levels room)
          (neoment-polls-test-levels '((@mod:s . 50))))
    (should-not (neoment-room-member-may-redact-p room "@eve:s" "@bob:s"))
    (should (eq (neoment-room-member-may-redact-p room "@mod:s" "@bob:s") t))
    ;; Own event: the redaction event level is enough.
    (should (eq (neoment-room-member-may-redact-p room "@eve:s" "@eve:s") t))
    ;; A creator always may.
    (setf (neoment-room-creators room) '("@eve:s"))
    (should (eq (neoment-room-member-may-redact-p room "@eve:s" "@bob:s") t))))

;;;; 2.2 Responses and ends

(ert-deftest neoment-polls-response-recorded ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-start))
    (let ((activity (neoment-room-last-activity room))
          (count (hash-table-count (neoment-room-messages room))))
      (should (neoment-events-handle
               room (neoment-polls-test-response "$r" "@bob:s" 2000 '("a"))))
      (should (equal (plist-get (car (plist-get (neoment-polls-test-poll) :responses))
                                :event-id)
                     "$r"))
      (should (= count (hash-table-count (neoment-room-messages room))))
      (should (equal activity (neoment-room-last-activity room))))
    ;; Unstable response.
    (should (neoment-events-handle
             room (neoment-test-event
                   "org.matrix.msc3381.poll.response" :id "$u" :sender "@al:s" :ts 2100
                   :content '((m.relates_to . ((rel_type . "m.reference") (event_id . "$p")))
                              (org.matrix.msc3381.poll.response . ((answers . ("b"))))))))
    (should (equal (plist-get (cadr (plist-get (neoment-polls-test-poll) :responses))
                              :selections)
                   '("b")))
    ;; Not a list: invalid.
    (neoment-events-handle
     room (neoment-polls-test-response "$i" "@cy:s" 2200 "a"))
    (should (eq (plist-get (nth 2 (plist-get (neoment-polls-test-poll) :responses))
                           :selections)
                'invalid))
    ;; Re-delivered through the poll record (an untracked-like path).
    (should-not (neoment-events--handle-poll-relation
                 room (neoment-polls-test-response "$r" "@bob:s" 2000 '("a"))))
    (should (= 3 (length (plist-get (neoment-polls-test-poll) :responses))))
    ;; Re-delivered by sync: known, not recorded again.
    (should-not (neoment-events-handle
                 room (neoment-polls-test-response "$r" "@bob:s" 2000 '("a"))))
    (should (= 3 (length (plist-get (neoment-polls-test-poll) :responses))))))

(ert-deftest neoment-polls-response-needs-poll-and-reference ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-test-event
                                 "m.room.message" :id "$m"
                                 :content '((msgtype . "m.text") (body . "hi"))))
    (should-not (neoment-events-handle
                 room (neoment-polls-test-response "$r" "@bob:s" 2000 '("a") "$m")))
    (should-not (neoment-message-poll (neoment-room-get-message room "$m")))
    (neoment-events-handle room (neoment-polls-test-start))
    (should-not (neoment-events-handle
                 room (neoment-test-event
                       "m.poll.response" :id "$x" :ts 2000
                       :content '((m.relates_to . ((rel_type . "m.annotation")
                                                   (event_id . "$p")))
                                  (m.selections . ("a"))))))
    (should-not (plist-get (neoment-polls-test-poll) :responses))))

(ert-deftest neoment-polls-end-recorded ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-start))
    (should (neoment-events-handle room (neoment-polls-test-end "$e" "@bob:s" 3000)))
    (should (equal (plist-get (car (plist-get (neoment-polls-test-poll) :ends)) :event-id)
                   "$e"))
    (should (plist-get (neoment-polls-test-tally) :closed))))

(ert-deftest neoment-polls-response-before-poll ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-response "$r" "@bob:s" 2000 '("a")))
    (should (gethash "$p" (neoment-room-pending-events room)))
    (neoment-events-handle-history-page
     room `((chunk . (,(neoment-polls-test-start)))))
    (should (= 1 (length (plist-get (neoment-polls-test-poll) :responses))))))

(ert-deftest neoment-polls-untracked-room ()
  (neoment-polls-test
    (let ((other (neoment-get-room "!u:s")))
      (neoment-events-handle other (neoment-test-event
                                    "m.room.message" :id "$m" :ts 500
                                    :content '((msgtype . "m.text") (body . "hi"))))
      (neoment-events-handle other (neoment-polls-test-response "$r" "@bob:s" 2000 '("a")))
      (should (zerop (hash-table-count (neoment-room-pending-events other))))
      ;; The kept message is the poll.
      (neoment-events-handle other (neoment-polls-test-start :ts 3000))
      (should (neoment-events-handle
               other (neoment-polls-test-response "$r2" "@bob:s" 4000 '("b"))))
      (should (= 1 (length (plist-get (neoment-message-poll
                                       (neoment-room-get-message other "$p"))
                                      :responses))))
      ;; Redacting it in the untracked room removes it.
      (should (neoment-events-handle
               other (neoment-test-event "m.room.redaction" :id "$x" :ts 5000
                                         :sender "@bob:s"
                                         :content '((redacts . "$r2")))))
      (should-not (plist-get (neoment-message-poll (neoment-room-get-message other "$p"))
                             :responses)))))

;;;; 2.3 Tally

(defun neoment-polls-test-data (&rest props)
  "Return poll data: PROPS :kind, :max, :responses, :ends."
  (list :kind (or (plist-get props :kind) 'disclosed)
        :max-selections (or (plist-get props :max) 1)
        :answers '(("a" . "A") ("b" . "B") ("c" . "C"))
        :responses (mapcar (pcase-lambda (`(,id ,sender ,ts ,sel))
                             (list :event-id id :sender sender :ts ts :selections sel))
                           (plist-get props :responses))
        :ends (mapcar (pcase-lambda (`(,id ,sender ,ts))
                        (list :event-id id :sender sender :ts ts))
                      (plist-get props :ends))))

(ert-deftest neoment-polls-tally-latest-wins ()
  (let ((tally (neoment-events-poll-tally
                (neoment-polls-test-data
                 :responses '(("$1" "@bob:s" 10 ("a")) ("$2" "@bob:s" 20 ("b"))))
                nil "@me:s")))
    (should (= (neoment-polls-test-count tally "b") 1))
    (should (= (neoment-polls-test-count tally "a") 0))
    (should (= (plist-get tally :voters) 1)))
  ;; Out of order.
  (let ((tally (neoment-events-poll-tally
                (neoment-polls-test-data
                 :responses '(("$2" "@bob:s" 20 ("b")) ("$1" "@bob:s" 10 ("a"))))
                nil "@me:s")))
    (should (= (neoment-polls-test-count tally "b") 1))
    (should (= (neoment-polls-test-count tally "a") 0)))
  ;; Same ts: the greater event id wins.
  (let ((tally (neoment-events-poll-tally
                (neoment-polls-test-data
                 :responses '(("$b" "@bob:s" 10 ("b")) ("$a" "@bob:s" 10 ("a"))))
                nil "@me:s")))
    (should (= (neoment-polls-test-count tally "b") 1))))

(ert-deftest neoment-polls-tally-selections ()
  ;; Cut to max_selections.
  (let ((tally (neoment-events-poll-tally
                (neoment-polls-test-data :responses '(("$1" "@bob:s" 10 ("b" "a"))))
                nil "@me:s")))
    (should (= (neoment-polls-test-count tally "b") 1))
    (should (= (neoment-polls-test-count tally "a") 0)))
  ;; Unknown ids ignored.
  (let ((tally (neoment-events-poll-tally
                (neoment-polls-test-data :max 2 :responses '(("$1" "@bob:s" 10 ("zzz" "a"))))
                nil "@me:s")))
    (should (= (neoment-polls-test-count tally "a") 1))
    (should (= (neoment-polls-test-count tally "b") 0))
    (should (= (neoment-polls-test-count tally "c") 0)))
  ;; Spoiled vote removes the earlier choice; invalid too.
  (dolist (spoiled '(nil invalid ("zzz")))
    (let ((tally (neoment-events-poll-tally
                  (neoment-polls-test-data
                   :responses `(("$1" "@bob:s" 10 ("a")) ("$2" "@bob:s" 20 ,spoiled)))
                  nil "@me:s")))
      (should (= (neoment-polls-test-count tally "a") 0))
      (should (= (plist-get tally :voters) 0)))))

(ert-deftest neoment-polls-end-validity ()
  (neoment-polls-test
    (setf (neoment-room-power-levels room)
          (neoment-polls-test-levels '((@mod:s . 50))))
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-events-handle room (neoment-polls-test-end "$e1" "@eve:s" 3000))
    (should-not (plist-get (neoment-polls-test-tally) :closed))
    (neoment-events-handle room (neoment-polls-test-end "$e2" "@mod:s" 4000))
    (should (plist-get (neoment-polls-test-tally) :closed))
    (should (= (plist-get (neoment-polls-test-tally) :end-ts) 4000))))

(ert-deftest neoment-polls-tally-second-end-and-equal-ts ()
  (let ((tally (neoment-events-poll-tally
                (neoment-polls-test-data
                 :responses '(("$r" "@bob:s" 40 ("a")) ("$s" "@al:s" 30 ("b")))
                 :ends '(("$e2" "@p:s" 50) ("$e1" "@p:s" 30)))
                nil "@me:s")))
    (should (plist-get tally :closed))
    (should (= (plist-get tally :end-ts) 30))
    (should (= (neoment-polls-test-count tally "a") 0))
    ;; A response at the end's timestamp counts.
    (should (= (neoment-polls-test-count tally "b") 1))))

(ert-deftest neoment-polls-tally-visibility ()
  (let ((tally (neoment-events-poll-tally
                (neoment-polls-test-data
                 :kind 'undisclosed
                 :responses '(("$1" "@bob:s" 10 ("a")) ("$2" "@me:s" 10 ("b"))
                              ("$3" "@al:s" 10 ("a"))))
                nil "@me:s")))
    (should (= (plist-get tally :voters) 3))
    (should (equal (plist-get tally :own) '("b")))
    (should-not (plist-get tally :counts))
    (should-not (plist-get tally :visible)))
  (let ((tally (neoment-events-poll-tally
                (neoment-polls-test-data
                 :kind 'undisclosed
                 :responses '(("$1" "@bob:s" 10 ("a")) ("$2" "@me:s" 10 ("b"))
                              ("$3" "@al:s" 10 ("a")) ("$4" "@cy:s" 10 ("b"))
                              ("$5" "@dd:s" 10 ("c")))
                 :ends '(("$e" "@p:s" 100)))
                nil "@me:s")))
    (should (plist-get tally :visible))
    (should (equal (plist-get tally :winners) '("a" "b")))))

;;;; 2.4 Redactions

(defun neoment-polls-test-redact (room id redacts ts)
  "Redact REDACTS in ROOM with the redaction ID at TS."
  (neoment-events-handle room (neoment-test-event "m.room.redaction" :id id :ts ts
                                                  :sender "@bob:s"
                                                  :content `((redacts . ,redacts)))))

(ert-deftest neoment-polls-redactions ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-events-handle room (neoment-polls-test-response "$r1" "@bob:s" 10 '("a")))
    (neoment-events-handle room (neoment-polls-test-response "$r2" "@bob:s" 20 '("b")))
    (should (= (neoment-polls-test-count (neoment-polls-test-tally) "b") 1))
    (should (neoment-polls-test-redact room "$x1" "$r2" 30))
    (let ((tally (neoment-polls-test-tally)))
      (should (= (neoment-polls-test-count tally "a") 1))
      (should (= (neoment-polls-test-count tally "b") 0)))
    (neoment-events-handle room (neoment-polls-test-end "$e" "@bob:s" 40))
    (should (plist-get (neoment-polls-test-tally) :closed))
    (should (neoment-polls-test-redact room "$x2" "$e" 50))
    (should-not (plist-get (neoment-polls-test-tally) :closed))
    ;; Redacting the poll.
    (should (neoment-polls-test-redact room "$x3" "$p" 60))
    (let ((message (neoment-room-get-message room "$p")))
      (should (equal (neoment-message-content message) "[Redacted]"))
      (should-not (neoment-message-poll message)))))

;;;; 3.1 Relations endpoint

(ert-deftest neoment-polls-api-relations ()
  (let (seen)
    (cl-letf (((symbol-function 'neoment-api-request)
               (lambda (method path &rest args) (setq seen (list method path args)))))
      (neoment-api-relations "!r:s" "$p" "m.reference" "tok" #'ignore))
    (should (eq (nth 0 seen) 'get))
    (should (equal (nth 1 seen)
                   "/_matrix/client/v1/rooms/%21r%3As/relations/%24p/m.reference"))
    (should (equal (plist-get (nth 2 seen) :query) '((limit . "50") (from . "tok"))))))

;;;; 3.2 Relations loading

(defmacro neoment-polls-test-relations (&rest body)
  "Run BODY with the relations requests captured in `calls', newest first.
Each call is (FROM . CALLBACK).  `neoment--defer' runs at once."
  (declare (indent 0))
  `(let ((calls nil))
     (cl-letf (((symbol-function 'neoment-api-relations)
                (lambda (_room-id _event-id _rel from callback)
                  (push (cons from callback) calls)))
               ((symbol-function 'neoment--defer)
                (lambda (function &rest args) (apply function args))))
       ,@body)))

(ert-deftest neoment-polls-relations-paginated ()
  (neoment-polls-test
    (neoment-polls-test-relations
      (neoment-events-handle room (neoment-polls-test-start))
      (let ((message (neoment-room-get-message room "$p")))
        (neoment-room--ensure-poll-relations room message)
        (should (eq (plist-get (neoment-message-poll message) :relations) 'loading))
        ;; A second render starts nothing.
        (neoment-room--ensure-poll-relations room message)
        (should (= (length calls) 1))
        (funcall (cdar calls)
                 `(:ok ((chunk . (,(neoment-polls-test-response "$r1" "@a:s" 10 '("a"))
                                  ,(neoment-test-event
                                    "m.room.message" :id "$m" :ts 11
                                    :content '((msgtype . "m.text") (body . "ref")
                                               (m.relates_to
                                                . ((rel_type . "m.reference")
                                                   (event_id . "$p")))))))
                        (next_batch . "t2"))))
        (should (= (length calls) 2))
        (should (equal (caar calls) "t2"))
        (funcall (cdar calls)
                 `(:ok ((chunk . (,(neoment-polls-test-response "$r2" "@b:s" 12 '("b"))
                                  ,(neoment-polls-test-response "$r1" "@a:s" 10 '("a")))))))
        (should (= (length calls) 2))
        (should-not (neoment-room-get-message room "$m"))
        (should (= 2 (length (plist-get (neoment-message-poll message) :responses))))
        (should (eq (plist-get (neoment-message-poll message) :relations) 'loaded))))))

(ert-deftest neoment-polls-relations-cap-and-failure ()
  (neoment-polls-test
    (neoment-polls-test-relations
      (neoment-events-handle room (neoment-polls-test-start))
      (let ((message (neoment-room-get-message room "$p")))
        (neoment-room--ensure-poll-relations room message)
        (dotimes (i 20)
          (funcall (cdar calls)
                   `(:ok ((chunk . (,(neoment-polls-test-response
                                      (format "$r%d" i) (format "@u%d:s" i) 10 '("a"))))
                          (next_batch . "more")))))
        (should (= (length calls) 20))
        (should (eq (plist-get (neoment-message-poll message) :relations) 'partial))
        ;; Failure keeps the records.
        (neoment-room--set-poll-relations message nil)
        (neoment-room--ensure-poll-relations room message)
        (funcall (cdar calls) '(:error (:status 500)))
        (should (eq (plist-get (neoment-message-poll message) :relations) 'failed))
        (should (= 20 (length (plist-get (neoment-message-poll message) :responses))))))))

(ert-deftest neoment-polls-relations-untracked-meanwhile ()
  (neoment-polls-test
    (neoment-polls-test-relations
      (neoment-events-handle room (neoment-polls-test-start))
      (let ((message (neoment-room-get-message room "$p")))
        (neoment-room--ensure-poll-relations room message)
        (neoment-room-set-tracked room nil)
        (funcall (cdar calls)
                 `(:ok ((chunk . (,(neoment-polls-test-response "$r1" "@a:s" 10 '("a"))))
                        (next_batch . "t2"))))
        (should (= (length calls) 1))
        (should-not (plist-get (neoment-message-poll message) :responses))))))

;;;; 4. Rendering

(defmacro neoment-polls-test-buffer (&rest body)
  "Run BODY in a rendered room buffer of `room' (!r:s).
Relations loads are not started; sends are captured in `sent' as
\(TYPE CONTENT CALLBACK), newest first."
  (declare (indent 0))
  `(neoment-polls-test
     (let ((neoment-room-time-zone "UTC0")
           (neoment-icons neoment-plain-icons)
           (neoment--bubble-edges neoment-faces-bubble-edges-nerd)
           (sent nil))
       (puthash "@me:s" t (neoment-room-members room))
       (dolist (u '(("@bob:s" . "Bob") ("@me:s" . "Me")))
         (neoment-test-set-member-name "!r:s" (car u) (cdr u)))
       (cl-letf (((symbol-function 'neoment--defer) #'ignore)
                 ((symbol-function 'neoment-room-mark-read) #'ignore)
                 ((symbol-function 'neoment-api-send-event)
                  (lambda (_room-id type content callback &optional txn-id)
                    (push (list type content callback txn-id) sent))))
         (save-window-excursion
           (let ((buffer (generate-new-buffer "neoment-polls-test")))
             (unwind-protect
                 (progn
                   (neoment-room--setup-buffer buffer "!r:s")
                   (switch-to-buffer buffer)
                   ,@body)
               (when (buffer-live-p buffer) (kill-buffer buffer)))))))))

(defun neoment-polls-test-render (&optional relations)
  "Set the poll $p's relations state to RELATIONS (default loaded) and render."
  (let ((message (neoment-room-get-message (neoment-get-room "!r:s") "$p")))
    (when message
      (neoment-room--set-poll-relations message (or relations 'loaded))))
  (neoment-room-render-buffer))

(defun neoment-polls-test-line (text)
  "Move to the line containing TEXT and return it as shown."
  (goto-char (point-min))
  (search-forward text)
  (forward-line 0)
  (neoment-test-display-current-line))

(defun neoment-polls-test-votes (&rest votes)
  "Handle VOTES, each (ID SENDER SELECTIONS), on $p of !r:s."
  (let ((ts 2000))
    (pcase-dolist (`(,id ,sender ,selections) votes)
      (neoment-events-handle (neoment-get-room "!r:s")
                             (neoment-polls-test-response id sender (cl-incf ts)
                                                          selections)))))

(ert-deftest neoment-polls-render-question-and-answers ()
  (neoment-polls-test-buffer
    (should (equal (neoment-icon 'poll) "▥"))
    (neoment-events-handle room (neoment-polls-test-start :kind "m.undisclosed"))
    (neoment-polls-test-votes '("$v" "@me:s" ("b")))
    (neoment-polls-test-render)
    (should (string-match-p "Bob ▥ Lunch\\?\\'" (neoment-polls-test-line "Lunch?")))
    (should (equal (neoment-polls-test-line "Pizza") "  ( ) Pizza"))
    (should (equal (neoment-polls-test-line "Sushi") "  (•) Sushi"))
    (search-forward "Sushi")
    (should (memq 'neoment-poll-selected
                  (ensure-list (get-text-property (1- (point)) 'face))))
    (should (equal (neoment-polls-test-line "vote") "1 vote · Results when the poll ends"))
    (should (eq (get-text-property (line-beginning-position) 'face) 'neoment-poll-status))))

(ert-deftest neoment-polls-render-multiple-choice ()
  (neoment-polls-test-buffer
    (neoment-events-handle
     room (neoment-polls-test-start
           :kind "m.undisclosed" :max 2
           :answers (neoment-polls-test-answers "a" "Pizza" "b" "Sushi" "c" "Tacos")))
    (neoment-polls-test-votes '("$v" "@me:s" ("a")))
    (neoment-polls-test-render)
    (should (string-prefix-p "  [x] " (neoment-polls-test-line "Pizza")))
    (should (string-prefix-p "  [ ] " (neoment-polls-test-line "Sushi")))
    (should (string-prefix-p "  [ ] " (neoment-polls-test-line "Tacos")))))

(ert-deftest neoment-polls-render-results ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-polls-test-votes '("$1" "@a:s" ("a")) '("$2" "@b:s" ("a"))
                              '("$3" "@c:s" ("a")) '("$4" "@d:s" ("b")))
    (neoment-polls-test-render)
    (should (equal (neoment-polls-test-line "Pizza") "  ( ) Pizza  ████████░░ 3 (75%)"))
    (should (equal (neoment-polls-test-line "Sushi") "  ( ) Sushi  ███░░░░░░░ 1 (25%)"))
    (should (equal (neoment-polls-test-line "votes") "4 votes"))
    ;; No winner face while open.
    (goto-char (point-min))
    (search-forward "Pizza")
    (should-not (memq 'neoment-poll-winner
                      (ensure-list (get-text-property (1- (point)) 'face))))
    ;; Bar and count are decorations.
    (search-forward "█")
    (should (get-text-property (1- (point)) 'neoment-decoration))))

(ert-deftest neoment-polls-render-closed ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start :kind "m.undisclosed"))
    (neoment-polls-test-votes '("$1" "@a:s" ("a")) '("$2" "@b:s" ("a"))
                              '("$3" "@c:s" ("a")) '("$4" "@d:s" ("b"))
                              '("$5" "@e:s" ("b")))
    (neoment-events-handle room (neoment-polls-test-end "$e" "@bob:s" 9000))
    (neoment-polls-test-render)
    (should (equal (neoment-polls-test-line "votes") "Ended · 5 votes · Final results"))
    (should (string-match-p "3 (60%)\\'" (neoment-polls-test-line "Pizza")))
    (search-forward "Pizza")
    (should (memq 'neoment-poll-winner
                  (ensure-list (get-text-property (1- (point)) 'face))))
    (neoment-polls-test-line "Sushi")
    (search-forward "Sushi")
    (should-not (memq 'neoment-poll-winner
                      (ensure-list (get-text-property (1- (point)) 'face))))))

(ert-deftest neoment-polls-render-incomplete-notices ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-polls-test-votes '("$1" "@a:s" ("a")) '("$2" "@b:s" ("b")))
    (neoment-polls-test-render 'loading)
    (should (equal (neoment-polls-test-line "votes") "2 votes · Results may be incomplete"))
    (neoment-polls-test-render 'partial)
    (should (equal (neoment-polls-test-line "votes") "2 votes · Results may be incomplete"))
    (neoment-polls-test-render 'failed)
    (should (equal (neoment-polls-test-line "votes") "2 votes · Could not load all votes"))
    ;; A read-only render shows neither notice and has no keymap.
    (let* ((neoment-room--read-only-render t)
           (lines (neoment-room--message-lines
                   room (neoment-room-get-message room "$p") nil)))
      (should (member "2 votes" (mapcar (lambda (l) (substring-no-properties (car l)))
                                        lines)))
      (should-not (seq-some (lambda (l) (text-property-any 0 (length (car l))
                                                           'keymap neoment-room-poll-answer-map
                                                           (car l)))
                            lines)))))

(ert-deftest neoment-polls-render-starts-relations ()
  (neoment-polls-test-buffer
    (let (deferred)
      (cl-letf (((symbol-function 'neoment--defer)
                 (lambda (function &rest _) (push function deferred))))
        (neoment-events-handle room (neoment-polls-test-start))
        (neoment-room-render-buffer)
        (should (equal deferred '(neoment-room--poll-relations-page)))
        (should (eq (plist-get (neoment-polls-test-poll) :relations) 'loading))
        (should (string-suffix-p " · Results may be incomplete"
                                 (neoment-polls-test-line "vote")))))))

(ert-deftest neoment-polls-render-lines-belong-to-poll ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Sushi")
    (should (equal (get-text-property (point) 'neoment-message) "$p"))
    (should (equal (get-text-property (point) 'neoment-poll-answer) "b"))
    (should (eq (get-text-property (point) 'keymap) neoment-room-poll-answer-map))
    ;; The keymap covers the line's text, not its newline.
    (should-not (get-text-property (line-end-position) 'keymap))
    (should (eq (key-binding (kbd "RET")) 'neoment-room-poll-vote))
    (neoment-polls-test-line "Lunch?")
    (should (eq (key-binding (kbd "RET")) 'neoment-room-compose))
    ;; React from an answer line acts on the poll.
    (neoment-polls-test-line "Pizza")
    (should (equal (neoment-message-id (neoment-room-message-at-point)) "$p"))))

(ert-deftest neoment-polls-render-previews-from-question-only ()
  (neoment-polls-test-buffer
    (let* ((looked nil)
           (neoment-url-previews t)
           (neoment-url-previews-in-encrypted-rooms t)
           (neoment-room-url-preview-lookup-function
            (lambda (url) (push url looked) nil)))
      (neoment-events-handle
       room (neoment-polls-test-start
             :question "See https://q.example/"
             :answers (neoment-polls-test-answers "a" "https://a.example/")))
      (neoment-polls-test-render)
      (should (equal looked '("https://q.example/"))))))

;;;; 5.1 Voting

(ert-deftest neoment-polls-vote-key-and-not-poll ()
  (should (eq (lookup-key neoment-room-mode-map "Q") 'neoment-room-poll-vote))
  (should (eq (cadr (memq :command (flatten-tree
                                    (transient-get-suffix 'neoment-room-menu "Q"))))
              'neoment-room-poll-vote))
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-test-event
                                 "m.room.message" :id "$m" :sender "@bob:s"
                                 :content '((msgtype . "m.text") (body . "plain"))))
    (neoment-room-render-buffer)
    (neoment-polls-test-line "plain")
    (neoment-room-poll-vote)
    (should (neoment-test-message-p "No poll under the cursor"))
    (should-not sent)))

(defmacro neoment-polls-test-selections ()
  "Return the selections of the newest send captured in `sent'."
  '(append (alist-get 'm.selections (nth 1 (car sent))) nil))

(ert-deftest neoment-polls-vote-from-point ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Sushi")
    (execute-kbd-macro (kbd "RET"))
    (should (equal (car (car sent)) "m.poll.response"))
    (should (equal (alist-get 'm.relates_to (nth 1 (car sent)))
                   '((rel_type . "m.reference") (event_id . "$p"))))
    (should (equal (neoment-polls-test-selections) '("b")))
    ;; Recorded at once.
    (funcall (nth 2 (car sent)) '(:ok "$v"))
    (should (equal (plist-get (neoment-polls-test-tally) :own) '("b")))
    (neoment-polls-test-render)
    (should (string-prefix-p "  (•) Sushi" (neoment-polls-test-line "Sushi")))
    ;; The synced copy counts once.
    (neoment-events-handle room (neoment-polls-test-response "$v" "@me:s" 99999 '("b")))
    (should (= (plist-get (neoment-polls-test-tally) :voters) 1))
    ;; Change, then remove: each vote is recorded at once, so the next
    ;; one builds on it.
    (neoment-polls-test-line "Pizza")
    (neoment-room-poll-vote)
    (should (equal (neoment-polls-test-selections) '("a")))
    (neoment-polls-test-line "Pizza")
    (neoment-room-poll-vote)
    (should (equal (neoment-polls-test-selections) '()))
    (should (equal (neoment-json-encode (nth 1 (car sent)))
                   "{\"m.relates_to\":{\"rel_type\":\"m.reference\",\"event_id\":\"$p\"},\"m.selections\":[]}"))))

(ert-deftest neoment-polls-vote-multiple-from-point ()
  (neoment-polls-test-buffer
    (neoment-events-handle
     room (neoment-polls-test-start
           :max 2 :answers (neoment-polls-test-answers "a" "Pizza" "b" "Sushi" "c" "Tacos")))
    (neoment-polls-test-votes '("$v" "@me:s" ("a")))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Sushi")
    (neoment-room-poll-vote)
    (should (equal (neoment-polls-test-selections) '("a" "b")))
    (neoment-events-handle room (neoment-polls-test-response "$v2" "@me:s" 5000 '("a" "b")))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Pizza")
    (neoment-room-poll-vote)
    (should (equal (neoment-polls-test-selections) '("b")))
    (neoment-polls-test-line "Tacos")
    (neoment-room-poll-vote)
    (should (equal (neoment-polls-test-selections) '("b" "c")))
    ;; Too many.
    (setq sent nil)
    (neoment-polls-test-line "Pizza")
    (neoment-room-poll-vote)
    (should (neoment-test-message-p "You can choose at most 2 answers"))
    (should-not sent)))

(ert-deftest neoment-polls-vote-with-completion ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Lunch?")
    (let (offered)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (_prompt collection &rest _)
                   (setq offered (mapcar #'car collection))
                   "2. Sushi")))
        (neoment-room-poll-vote))
      (should (equal offered '("1. Pizza" "2. Sushi"))))
    (should (equal (neoment-polls-test-selections) '("b")))
    ;; Empty input with a vote asks to remove it.
    (funcall (nth 2 (car sent)) '(:ok "$v"))
    (setq sent nil)
    (let (asked)
      (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) ""))
                ((symbol-function 'y-or-n-p) (lambda (q) (setq asked q) t)))
        (neoment-room-poll-vote))
      (should (equal asked "Remove your vote? ")))
    (should (equal (neoment-polls-test-selections) '()))))

(ert-deftest neoment-polls-vote-with-completion-multiple ()
  (neoment-polls-test-buffer
    (neoment-events-handle
     room (neoment-polls-test-start
           :max 2 :answers (neoment-polls-test-answers "a" "Pizza" "b" "Sushi" "c" "Tacos")))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Lunch?")
    (cl-letf (((symbol-function 'completing-read-multiple)
               (lambda (&rest _) '("1. Pizza" "3. Tacos"))))
      (neoment-room-poll-vote))
    (should (equal (neoment-polls-test-selections) '("a" "c")))
    (setq sent nil)
    (cl-letf (((symbol-function 'completing-read-multiple)
               (lambda (&rest _) '("1. Pizza" "2. Sushi" "3. Tacos"))))
      (neoment-room-poll-vote))
    (should (neoment-test-message-p "You can choose at most 2 answers"))
    (should-not sent)))

(ert-deftest neoment-polls-vote-errors-and-refusals ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Sushi")
    (neoment-room-poll-vote)
    (funcall (nth 2 (car sent)) '(:error (:status 403 :errcode "M_FORBIDDEN"
                                          :error "Forbidden")))
    (should (seq-some (lambda (m) (string-prefix-p "[Neoment] Error sending vote: " m))
                      neoment-test--messages))
    (should-not (plist-get (neoment-polls-test-poll) :responses))
    ;; Not allowed.
    (setq sent nil)
    (setf (neoment-room-power-levels room)
          (neoment-power-levels-from-content
           '((events . ((m.poll.response . 50))) (users_default . 0))))
    (neoment-room-poll-vote)
    (should (neoment-test-message-p "You do not have permission to vote in this room"))
    (should-not sent)
    ;; Ended.
    (setf (neoment-room-power-levels room) nil)
    (neoment-events-handle room (neoment-polls-test-end "$e" "@bob:s" 9000))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Sushi")
    (neoment-room-poll-vote)
    (should (neoment-test-message-p "This poll has ended"))
    (should-not sent)))

;;;; 5.2 Ending

(ert-deftest neoment-polls-end-command ()
  (should (eq (cadr (memq :command (flatten-tree
                                    (transient-get-suffix 'neoment-room-menu "M-q"))))
              'neoment-room-poll-end))
  (should (memq 'neoment-room--may-end-poll-p
                (flatten-tree (transient-get-suffix 'neoment-room-menu "M-q"))))
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start :sender "@me:s"))
    (neoment-polls-test-votes '("$1" "@a:s" ("a")))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Lunch?")
    (let ((transient--original-buffer (current-buffer)))
      (should (neoment-room--may-end-poll-p)))
    ;; Declined.
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) nil)))
      (neoment-room-poll-end))
    (should-not sent)
    (let (asked)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (q) (setq asked q) t)))
        (neoment-room-poll-end))
      (should (equal asked "End this poll? ")))
    (should (equal (car (car sent)) "m.poll.end"))
    (should (equal (nth 1 (car sent))
                   '((m.relates_to . ((rel_type . "m.reference") (event_id . "$p")))
                     (m.text . [((body . "The poll has ended. Top answer: Pizza"))]))))
    (funcall (nth 2 (car sent)) '(:ok "$end"))
    (neoment-polls-test-render)
    (should (string-prefix-p "Ended · " (neoment-polls-test-line "vote")))
    (let ((transient--original-buffer (current-buffer)))
      (neoment-polls-test-line "Lunch?")
      (should-not (neoment-room--may-end-poll-p)))
    (neoment-room-poll-end)
    (should (neoment-test-message-p "This poll has already ended"))))

(ert-deftest neoment-polls-end-text-variants ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-start))
    (let ((message (neoment-room-get-message room "$p")))
      (should (equal (neoment-room--poll-end-text room message)
                     "The poll has ended. No votes were cast."))
      (neoment-polls-test-votes '("$1" "@a:s" ("a")) '("$2" "@b:s" ("b")))
      (should (equal (neoment-room--poll-end-text room message)
                     "The poll has ended. Top answers: Pizza, Sushi"))
      ;; Computing the text does not end the poll.
      (should-not (plist-get (neoment-message-poll message) :ends)))))

(ert-deftest neoment-polls-end-refusals ()
  (neoment-polls-test-buffer
    (setf (neoment-room-power-levels room) (neoment-polls-test-levels nil))
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-events-handle room (neoment-test-event
                                 "m.room.message" :id "$m" :sender "@bob:s" :ts 5000
                                 :content '((msgtype . "m.text") (body . "plain"))))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Lunch?")
    (let ((transient--original-buffer (current-buffer)))
      (should-not (neoment-room--may-end-poll-p))
      (neoment-room-poll-end)
      (should (neoment-test-message-p
               "Only the poll's creator or a moderator can end this poll"))
      (neoment-polls-test-line "plain")
      (should-not (neoment-room--may-end-poll-p))
      (neoment-room-poll-end)
      (should (neoment-test-message-p "No poll under the cursor")))
    ;; A moderator who may not send m.poll.end.
    (setf (neoment-room-power-levels room)
          (neoment-power-levels-from-content
           '((users . ((@me:s . 50))) (redact . 50) (users_default . 0)
             (events . ((m.poll.end . 100))))))
    (neoment-polls-test-line "Lunch?")
    (neoment-room-poll-end)
    (should (neoment-test-message-p "You do not have permission to end polls in this room"))
    (should-not sent)))

;;;; 5.3 Edit and forward

(ert-deftest neoment-polls-no-edit-or-forward ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start :sender "@me:s"))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Lunch?")
    (let (opened picked)
      (cl-letf (((symbol-function 'neoment-compose-open)
                 (lambda (&rest args) (setq opened args)))
                ((symbol-function 'neoment-rooms-pick)
                 (lambda (&rest args) (setq picked args))))
        (neoment-room-edit)
        (should (neoment-test-message-p "Polls cannot be edited"))
        (neoment-room-forward)
        (should (neoment-test-message-p "Polls cannot be forwarded"))
        (should-not opened)
        (should-not picked)))))

;;;; 6.1 Cache

(ert-deftest neoment-polls-cache ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-events-handle room (neoment-polls-test-response "$r" "@a:s" 2000 '("b")))
    (neoment-events-handle room (neoment-polls-test-response "$i" "@c:s" 2001 "x"))
    (let ((message (neoment-room-get-message room "$p")))
      (neoment-room--set-poll-relations message 'loaded)
      (let* ((json (neoment-storage--message-to-json message))
             (loaded (neoment-storage--message-from-json
                      (neoment-json-decode (neoment-json-encode json))))
             (poll (neoment-message-poll loaded)))
        (should (equal (neoment-message-content loaded) "Lunch?"))
        (should (equal (plist-get poll :answers) '(("a" . "Pizza") ("b" . "Sushi"))))
        (should (eq (plist-get poll :kind) 'disclosed))
        (should-not (plist-get poll :relations))
        (should-not (assq 'relations (alist-get 'poll json)))
        (should (equal (neoment-events-poll-tally poll nil "@me:s")
                       (neoment-events-poll-tally (neoment-message-poll message)
                                                  nil "@me:s")))
        (should (= (cdr (assoc "b" (plist-get (neoment-events-poll-tally poll)
                                              :counts)))
                   1)))))
  ;; No poll, older cache, malformed poll.
  (should (eq (alist-get 'poll (neoment-storage--message-to-json
                                (neoment-message--create :id "$m")))
              :null))
  (should-not (neoment-message-poll (neoment-storage--message-from-json
                                     '((id . "$m") (content . "x")))))
  (should-not (neoment-message-poll (neoment-storage--message-from-json
                                     '((id . "$m") (content . "x") (poll . "bad")))))
  (should-not (neoment-message-poll (neoment-storage--message-from-json
                                     '((id . "$m") (content . "x")
                                       (poll . ((kind . "disclosed")
                                                (max_selections . 1)
                                                (answers . "no"))))))))

;;;; 7. Review fixes

(ert-deftest neoment-polls-answer-text-on-one-line ()
  (let ((poll (neoment-events--poll-from-content
               (neoment-polls-test-content
                :answers (neoment-polls-test-answers
                          "a" "Pizza\n\nwith   cheese" "b" "  Sushi\t\n")))))
    (should (equal (plist-get poll :answers)
                   '(("a" . "Pizza with cheese") ("b" . "Sushi"))))))

(ert-deftest neoment-polls-local-record-keeps-server-ts ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-start))
    (let ((message (neoment-room-get-message room "$p")))
      ;; The server copy first: a local record of it changes nothing.
      (neoment-events-handle room (neoment-polls-test-response "$v" "@me:s" 5000 '("a")))
      (should-not (neoment-events-record-poll-response message "$v" "@me:s" 99999
                                                       '("a") t))
      (should (equal (plist-get (car (plist-get (neoment-message-poll message) :responses))
                                :ts)
                     5000))
      (neoment-events-handle room (neoment-polls-test-end "$e" "@bob:s" 9000))
      (should-not (neoment-events-record-poll-end message "$e" "@bob:s" 99999 t))
      (should (equal (plist-get (car (plist-get (neoment-message-poll message) :ends)) :ts)
                     9000))
      ;; The local record first: the server copy replaces its time and
      ;; clears its flag.
      (should (neoment-events-record-poll-response message "$w" "@me:s" 99999 '("b") t))
      (should (neoment-events-handle room (neoment-polls-test-response "$w" "@me:s" 6000
                                                                       '("b"))))
      (let ((record (seq-find (lambda (r) (equal (plist-get r :event-id) "$w"))
                              (plist-get (neoment-message-poll message) :responses))))
        (should (equal (plist-get record :ts) 6000))
        (should-not (plist-get record :local)))
      (should (= 2 (length (plist-get (neoment-message-poll message) :responses))))
      ;; A server record listed already is kept.
      (should-not (neoment-events-handle-multiple
                   room (list (neoment-polls-test-response "$w" "@me:s" 6000 '("b"))))))))

(ert-deftest neoment-polls-end-callback-after-sync ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start :sender "@me:s"))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Lunch?")
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
      (neoment-room-poll-end))
    ;; The synced copy arrives before the send's answer.
    (neoment-events-handle room (neoment-polls-test-end "$end" "@me:s" 9000))
    (funcall (nth 2 (car sent)) '(:ok "$end"))
    (let ((ends (plist-get (neoment-polls-test-poll) :ends)))
      (should (= (length ends) 1))
      (should (equal (plist-get (car ends) :ts) 9000))
      (should-not (plist-get (car ends) :local)))))

(defun neoment-polls-test-own-records ()
  "Return the responses of @me:s recorded on $p of !r:s."
  (seq-filter (lambda (r) (equal (plist-get r :sender) "@me:s"))
              (plist-get (neoment-polls-test-poll) :responses)))

(ert-deftest neoment-polls-vote-quick-toggles ()
  ;; Two quick toggles before any answer: the second builds on the first.
  (neoment-polls-test-buffer
    (neoment-events-handle
     room (neoment-polls-test-start
           :max 3 :answers (neoment-polls-test-answers "a" "Pizza" "b" "Sushi" "c" "Tacos")))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Sushi")
    (execute-kbd-macro (kbd "RET"))
    (should (equal (neoment-polls-test-selections) '("b")))
    ;; Shown at once.
    (neoment-polls-test-render)
    (should (string-prefix-p "  [x] Sushi" (neoment-polls-test-line "Sushi")))
    (neoment-polls-test-line "Tacos")
    (execute-kbd-macro (kbd "RET"))
    (should (equal (neoment-polls-test-selections) '("b" "c")))
    (let ((first (nth 1 sent))
          (second (nth 0 sent)))
      (should (nth 3 first))
      (should-not (equal (nth 3 first) (nth 3 second)))
      ;; Success: the records take their event ids, still local.
      (funcall (nth 2 first) '(:ok "$v1"))
      (funcall (nth 2 second) '(:ok "$v2"))
      (should (equal (sort (mapcar (lambda (r) (plist-get r :event-id))
                                   (neoment-polls-test-own-records))
                           #'string<)
                     '("$v1" "$v2")))
      (should (seq-every-p (lambda (r) (plist-get r :local))
                           (neoment-polls-test-own-records)))
      (should (equal (plist-get (neoment-polls-test-tally) :own) '("b" "c")))
      ;; The synced copies give the server times.
      (neoment-events-handle room (neoment-polls-test-response "$v1" "@me:s" 5000 '("b")))
      (neoment-events-handle room (neoment-polls-test-response "$v2" "@me:s" 5001
                                                               '("b" "c")))
      (should (equal (mapcar (lambda (r) (plist-get r :ts)) (neoment-polls-test-own-records))
                     '(5000 5001)))
      (should-not (seq-some (lambda (r) (plist-get r :local))
                            (neoment-polls-test-own-records)))
      (should (equal (plist-get (neoment-polls-test-tally) :own) '("b" "c")))
      (should (= (plist-get (neoment-polls-test-tally) :voters) 1)))))

(ert-deftest neoment-polls-vote-local-record-failure ()
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-polls-test-votes '("$old" "@me:s" ("a")))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Sushi")
    (neoment-room-poll-vote)
    (neoment-polls-test-render)
    (should (string-prefix-p "  (•) Sushi" (neoment-polls-test-line "Sushi")))
    (funcall (nth 2 (car sent)) '(:error (:status 500 :error "Boom")))
    (neoment-polls-test-render)
    (should (seq-some (lambda (m) (string-prefix-p "[Neoment] Error sending vote: " m))
                      neoment-test--messages))
    ;; The local record is gone and the buffer shows the earlier vote.
    (should (equal (mapcar (lambda (r) (plist-get r :event-id))
                           (neoment-polls-test-own-records))
                   '("$old")))
    (should (string-prefix-p "  (•) Pizza" (neoment-polls-test-line "Pizza")))
    (should (string-prefix-p "  ( ) Sushi" (neoment-polls-test-line "Sushi")))))

(ert-deftest neoment-polls-vote-sync-first ()
  ;; The synced copy names the transaction: it replaces the local record.
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Sushi")
    (neoment-room-poll-vote)
    (let ((txn-id (nth 3 (car sent))))
      (neoment-events-handle
       room (neoment-test-event "m.poll.response" :id "$v" :sender "@me:s" :ts 5000
                                :unsigned `((transaction_id . ,txn-id))
                                :content '((m.relates_to . ((rel_type . "m.reference")
                                                            (event_id . "$p")))
                                           (m.selections . ("b")))))
      (should (equal (neoment-polls-test-own-records)
                     '((:event-id "$v" :sender "@me:s" :ts 5000 :selections ("b")))))
      (funcall (nth 2 (car sent)) '(:ok "$v"))
      (should (equal (neoment-polls-test-own-records)
                     '((:event-id "$v" :sender "@me:s" :ts 5000 :selections ("b")))))))
  ;; Without the transaction id: the answer drops the local record.
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Sushi")
    (neoment-room-poll-vote)
    (neoment-events-handle room (neoment-polls-test-response "$v" "@me:s" 5000 '("b")))
    (should (= (length (neoment-polls-test-own-records)) 2))
    (should (= (plist-get (neoment-polls-test-tally) :voters) 1))
    (funcall (nth 2 (car sent)) '(:ok "$v"))
    (should (equal (neoment-polls-test-own-records)
                   '((:event-id "$v" :sender "@me:s" :ts 5000 :selections ("b")))))))

(ert-deftest neoment-polls-vote-local-later-than-server-votes ()
  ;; A server clock ahead of the local one does not hide a new vote.
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (let ((future (+ (neoment--now-ms) 3600000)))
      (neoment-events-handle room (neoment-polls-test-response "$v" "@me:s" future '("a")))
      (neoment-polls-test-render)
      (neoment-polls-test-line "Sushi")
      (neoment-room-poll-vote)
      (should (equal (plist-get (neoment-polls-test-tally) :own) '("b"))))))

(ert-deftest neoment-polls-cache-skips-local-records ()
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-start))
    (neoment-events-handle room (neoment-polls-test-response "$r" "@a:s" 2000 '("b")))
    (let ((message (neoment-room-get-message room "$p")))
      (neoment-events-record-poll-response message "txn1" "@me:s" 3000 '("a") t)
      (neoment-events-record-poll-end message "$e" "@me:s" 3001 t)
      (let ((json (alist-get 'poll (neoment-storage--message-to-json message))))
        (should (equal (mapcar (lambda (r) (alist-get 'event_id r))
                               (alist-get 'responses json))
                       '("$r")))
        (should (equal (alist-get 'ends json) []))))))

(ert-deftest neoment-polls-completion-unmatched-entry ()
  (let* ((answers '(("a" . "Pizza, with cheese") ("b" . "Sushi")))
         (labels '(("1. Pizza, with cheese" . "a") ("2. Sushi" . "b"))))
    ;; A label split at its separator is still one answer.
    (should (equal (neoment-room--poll-chosen-ids '("1. Pizza" "with cheese" "2. Sushi")
                                                  labels answers)
                   '("a" "b")))
    (should (equal (neoment-room--poll-chosen-ids '("2." "2. Sushi") labels answers)
                   '("b")))
    (should (equal (should-error (neoment-room--poll-chosen-ids '("2. Sushi" "Burger")
                                                                labels answers)
                                 :type 'user-error)
                   '(user-error "No answer matches \"Burger\"")))
    (should-error (neoment-room--poll-chosen-ids '("7. Nothing") labels answers)
                  :type 'user-error))
  (neoment-polls-test-buffer
    (neoment-events-handle
     room (neoment-polls-test-start
           :max 2 :answers (neoment-polls-test-answers "a" "Pizza" "b" "Sushi")))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Lunch?")
    (cl-letf (((symbol-function 'completing-read-multiple)
               (lambda (&rest _) '("1. Pizza" "Burger"))))
      (should-error (neoment-room-poll-vote) :type 'user-error))
    (should-not sent)))

(defun neoment-polls-test-point-answer ()
  "Return the poll answer of point's line and point's column."
  (list (neoment-room--poll-answer-on-line (point)) (current-column)))

(ert-deftest neoment-polls-point-stays-on-answer-line ()
  ;; A count going from 9 to 10 lengthens the lines above point.
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start))
    (dotimes (i 9)
      (neoment-events-handle room (neoment-polls-test-response
                                   (format "$a%d" i) (format "@a%d:s" i) (+ 2000 i) '("a"))))
    (neoment-events-handle room (neoment-polls-test-response "$b" "@b:s" 2100 '("b")))
    (neoment-polls-test-render)
    (should (string-suffix-p " 9 (90%)" (neoment-polls-test-line "Pizza")))
    (neoment-polls-test-line "Sushi")
    (search-forward "Sus")
    (let ((before (neoment-polls-test-point-answer)))
      (should (equal (car before) "b"))
      (neoment-events-handle room (neoment-polls-test-response "$a9" "@a9:s" 2200 '("a")))
      (neoment-polls-test-render)
      (should (equal (neoment-polls-test-point-answer) before))
      (should (looking-at-p "hi")))
    ;; Point on the line whose count changed stays there too.
    (neoment-polls-test-line "Pizza")
    (end-of-line)
    (let ((answer (car (neoment-polls-test-point-answer))))
      (neoment-events-handle room (neoment-polls-test-response "$b2" "@b2:s" 2300 '("b")))
      (neoment-polls-test-render)
      (should (equal (car (neoment-polls-test-point-answer)) answer))
      (should (eolp))))
  ;; An undisclosed poll that ends gains padding and bars.
  (neoment-polls-test-buffer
    (neoment-events-handle room (neoment-polls-test-start
                                 :kind "m.undisclosed"
                                 :answers (neoment-polls-test-answers
                                           "a" "A" "b" "Sushi" "c" "Tacos")))
    (neoment-polls-test-votes '("$1" "@a:s" ("a")) '("$2" "@b:s" ("c")))
    (neoment-polls-test-render)
    (neoment-polls-test-line "Tacos")
    (search-forward "Ta")
    (let ((before (neoment-polls-test-point-answer)))
      (should (equal (car before) "c"))
      (neoment-events-handle room (neoment-polls-test-end "$e" "@bob:s" 9000))
      (neoment-polls-test-render)
      (should (string-suffix-p "1 (50%)" (neoment-test-display-current-line)))
      (should (equal (neoment-polls-test-point-answer) before))
      (should (looking-at-p "cos")))))

(ert-deftest neoment-polls-drop-window-keeps-votes ()
  ;; A vote from outside the window on a poll of the window comes back
  ;; with the poll when the window is shown again.
  (neoment-polls-test
    (let ((segment (neoment-segment--create)))
      (setf (neoment-room-detached room) segment)
      (dolist (id '("$p" "$wr"))
        (puthash id t (neoment-segment-ids segment)))
      (neoment-events-handle-multiple
       room (list (neoment-polls-test-start)
                  (neoment-polls-test-response "$wr" "@a:s" 2000 '("a"))))
      ;; A live vote on the window's poll.
      (neoment-events-handle room (neoment-polls-test-response "$r" "@b:s" 3000 '("b")))
      (should (equal (neoment-room--relation-target
                      (gethash "$r" (neoment-room-events room)))
                     "$p"))
      (neoment-room--drop-window room)
      (should-not (neoment-room-get-message room "$p"))
      (should-not (gethash "$wr" (neoment-room-events room)))
      (should-not (gethash "$r" (neoment-room-events room)))
      (should (gethash "$p" (neoment-room-pending-events room)))
      ;; Shown again: the window's events and the poll's relations.
      (setf (neoment-room-detached room) (neoment-segment--create))
      (neoment-events-handle-multiple
       room (list (neoment-polls-test-start)
                  (neoment-polls-test-response "$wr" "@a:s" 2000 '("a"))))
      (neoment-polls-test-relations
        (let ((message (neoment-room-get-message room "$p")))
          (neoment-room--ensure-poll-relations room message)
          (funcall (cdar calls)
                   `(:ok ((chunk . (,(neoment-polls-test-response "$r" "@b:s" 3000 '("b"))
                                    ,(neoment-polls-test-response "$wr" "@a:s" 2000
                                                                  '("a")))))))
          (should (eq (plist-get (neoment-message-poll message) :relations) 'loaded))
          (should (= (plist-get (neoment-polls-test-tally) :voters) 2))))))
  (should (equal (neoment-room--relation-target
                  (neoment-test-event "org.matrix.msc3381.poll.end"
                                      :content '((m.relates_to . ((rel_type . "m.reference")
                                                                  (event_id . "$p"))))))
                 "$p"))
  ;; Another reference is not a relation the window keeps.
  (should-not (neoment-room--relation-target
               (neoment-test-event "m.room.message"
                                   :content '((m.relates_to . ((rel_type . "m.reference")
                                                               (event_id . "$p"))))))))

(ert-deftest neoment-polls-relations-of-window-poll-not-live ()
  ;; The relations of a poll of the window are held for the window.
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-response "$live" "@c:s" 1500 '("a")
                                                             "$other"))
    (let ((segment (neoment-segment--create)))
      (setf (neoment-room-detached room) segment)
      (puthash "$p" t (neoment-segment-ids segment))
      (neoment-events-handle room (neoment-polls-test-start))
      ;; Already known from sync: stays live.
      (neoment-events-handle room (neoment-polls-test-response "$synced" "@d:s" 1600 '("b")))
      (neoment-polls-test-relations
        (let ((message (neoment-room-get-message room "$p")))
          (neoment-room--ensure-poll-relations room message)
          (funcall (cdar calls)
                   `(:ok ((chunk . (,(neoment-polls-test-response "$r1" "@a:s" 2000 '("a"))
                                    ,(neoment-polls-test-response "$synced" "@d:s" 1600
                                                                  '("b")))))))))
      (should (gethash "$r1" (neoment-segment-ids segment)))
      (should-not (gethash "$synced" (neoment-segment-ids segment)))
      (should-not (neoment-room--live-ids room segment '("$r1")))
      (should-not (neoment-room--note-page room '("$r1") segment
                                           (neoment-room--live-ids room segment '("$r1"))))
      (should (eq (neoment-room-detached room) segment))))
  ;; A live poll's relations do not join a window.
  (neoment-polls-test
    (neoment-events-handle room (neoment-polls-test-start))
    (let ((segment (neoment-segment--create)))
      (setf (neoment-room-detached room) segment)
      (neoment-polls-test-relations
        (neoment-room--ensure-poll-relations room (neoment-room-get-message room "$p"))
        (funcall (cdar calls)
                 `(:ok ((chunk . (,(neoment-polls-test-response "$r1" "@a:s" 2000
                                                                '("a"))))))))
      (should-not (gethash "$r1" (neoment-segment-ids segment))))))

(provide 'neoment-polls-test)
;;; neoment-polls-test.el ends here

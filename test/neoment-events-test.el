;;; neoment-events-test.el --- Tests for the model and events  -*- lexical-binding: t; -*-

;;; Commentary:

;; Group 3 of the port: derived rules, event dispatch, messages, edits,
;; redactions, reactions, membership text, receipts, async replies,
;; room tracking and the compact cache.

;;; Code:

(require 'test-helper)
(require 'neoment-events)
(require 'neoment-compose)
(require 'neoment-storage)
(require 'neoment-sync)
(require 'neoment-room)
(require 'neoment-rooms)
(require 'neoment-room-info)

(defmacro neoment-events-test (&rest body)
  "Run BODY with a fresh client, a tracked room `room' and no network."
  (declare (indent 0))
  `(let ((neoment--client nil)
         (neoment-client-room-changed-functions nil))
     (neoment-test-new-client)
     (neoment-events-reset-caches)
     (let ((room (neoment-get-room "!r:s")))
       (neoment-room-set-tracked room t)
       (neoment-test-with-http (lambda (_) 'pending)
         ,@body))))

(defun neoment-events-test-text (body &rest props)
  "Return an m.room.message event with BODY and PROPS (see `neoment-test-event')."
  (apply #'neoment-test-event "m.room.message"
         :content (append `((msgtype . "m.text") (body . ,body))
                          (plist-get props :extra))
         props))

(defun neoment-events-test-member (membership target sender &optional prev content)
  "Return a member event for TARGET by SENDER with MEMBERSHIP and PREV content."
  (neoment-test-event "m.room.member" :sender sender :state-key target
                      :content (append `((membership . ,membership)) content)
                      :unsigned (and prev `((prev_content . ,prev)))))

;;;; 3.1 Derived rules

(ert-deftest neoment-client-display-name-rules ()
  (neoment-events-test
    (should (equal (neoment-room-display-name "!r:s") "Empty room"))
    (dolist (m '("@me:s" "@alice:s" "@bob:s" "@carol:s"))
      (puthash m t (neoment-room-members room)))
    (neoment-test-set-member-name "!r:s" "@alice:s" "Alice")
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob")
    (neoment-test-set-member-name "!r:s" "@carol:s" "Carol")
    (should (equal (neoment-room-display-name "!r:s") "Alice, Bob and 1 others"))
    (remhash "@carol:s" (neoment-room-members room))
    (should (equal (neoment-room-display-name "!r:s") "Alice, Bob"))
    (setf (neoment-room-summary room)
          '(:heroes ("@alice:s" "@bob:s") :joined 3 :invited 0))
    (should (equal (neoment-room-display-name "!r:s") "Alice, Bob"))
    (setf (neoment-room-aliases room) '("#dev:s" "#alt:s"))
    (should (equal (neoment-room-display-name "!r:s") "#dev:s"))
    (setf (neoment-room-name room) "dev")
    (should (equal (neoment-room-display-name "!r:s") "dev"))))

(ert-deftest neoment-client-space-rules ()
  (neoment-events-test
    (let ((space (neoment-get-room "!space:s")))
      (setf (neoment-room-name space) "Neovim")
      (setf (neoment-room-name room) "geral")
      (should-not (neoment-room-is-space "!space:s"))
      (neoment-room-add-space-child space "!r:s")
      (should (neoment-room-is-space "!space:s"))
      (should (eq (neoment-room-space "!r:s") space))
      (should (equal (neoment-room-space-name "!r:s") "Neovim"))
      (should (equal (neoment-room-display-name-with-space "!r:s") "Neovim/geral"))
      (should (equal (neoment-room-display-name-with-space "!space:s") "Neovim")))))

(ert-deftest neoment-client-membership ()
  (neoment-events-test
    (should-not (neoment-room-is-member-p "!r:s"))
    (puthash "@me:s" t (neoment-room-members room))
    (should (neoment-room-is-member-p "!r:s"))
    (should (member "!r:s" (neoment-user-rooms)))))

(ert-deftest neoment-client-unread-rule ()
  (neoment-events-test
    (should-not (neoment-room-unread-p room))
    (setf (neoment-room-unread-activity room) '(:timestamp 1 :event-id "$a" :age 0))
    (should (neoment-room-unread-p room))
    (setf (neoment-room-read-receipt room) '(:event-id "$a" :ts 1))
    (should-not (neoment-room-unread-p room))
    (setf (neoment-room-read-receipt room) nil
          (neoment-room-fully-read room) "$a")
    (should-not (neoment-room-unread-p room))
    (setf (neoment-room-unread room) t)
    (should (neoment-room-unread-p room))))

(defmacro neoment-events-test-unread (&rest body)
  "Run BODY in `neoment-events-test' with unread activity $act at 100."
  (declare (indent 0))
  `(neoment-events-test
     (setf (neoment-room-unread-activity room)
           '(:timestamp 100 :event-id "$act" :age 0))
     ,@body))

(ert-deftest neoment-events-ignored-message-not-unread ()
  (neoment-events-test
    (neoment-client-set-ignored-users '("@bob:s"))
    (neoment-events-handle room (neoment-events-test-text "spam" :id "$b" :sender "@bob:s"
                                                          :ts 100))
    (should-not (neoment-room-unread-activity room))
    (should-not (neoment-room-unread-p room))
    (neoment-events-handle room (neoment-events-test-text "hi" :id "$a" :sender "@alice:s"
                                                          :ts 200))
    (should (equal (plist-get (neoment-room-unread-activity room) :event-id) "$a"))))

(ert-deftest neoment-client-unread-zero-counts ()
  (neoment-events-test-unread
    (setf (neoment-room-unread-notifications room) 0
          (neoment-room-unread-highlights room) 0)
    (should (neoment-room-unread-p room))))

(ert-deftest neoment-client-unread-marker-same-event ()
  (neoment-events-test-unread
    (setf (neoment-room-read-receipt room) '(:event-id "$act" :ts 1))
    (should-not (neoment-room-unread-p room)))
  (neoment-events-test-unread
    (setf (neoment-room-fully-read room) "$act")
    (should-not (neoment-room-unread-p room))))

(ert-deftest neoment-client-unread-receipt-on-later-state-event ()
  (neoment-events-test-unread
    (neoment-events-handle
     room (neoment-events-test-member "join" "@bob:s" "@bob:s" nil nil))
    (let ((state (neoment-test-event "m.room.topic" :id "$state" :ts 200
                                     :state-key "" :content '((topic . "x")))))
      (puthash "$state" state (neoment-room-events room)))
    (setf (neoment-room-read-receipt room) '(:event-id "$state" :ts 50))
    (should-not (neoment-room-unread-p room))))

(ert-deftest neoment-client-unread-receipt-not-loaded ()
  (neoment-events-test-unread
    (setf (neoment-room-read-receipt room) '(:event-id "$unknown" :ts 150))
    (should-not (neoment-room-unread-p room))
    (setf (neoment-room-read-receipt room) '(:event-id "$unknown" :ts 50))
    (should (neoment-room-unread-p room))))

(ert-deftest neoment-client-unread-older-receipt ()
  (neoment-events-test-unread
    (neoment-room-add-message room (neoment-message--create :id "$old" :timestamp 40))
    ;; The receipt ts is ignored when its event is loaded.
    (setf (neoment-room-read-receipt room) '(:event-id "$old" :ts 500))
    (should (neoment-room-unread-p room))))

(ert-deftest neoment-client-unread-fully-read-not-loaded ()
  (neoment-events-test-unread
    (setf (neoment-room-fully-read room) "$unknown")
    (should (neoment-room-unread-p room))))

(ert-deftest neoment-client-unread-no-activity ()
  (neoment-events-test
    (setf (neoment-room-last-activity room) '(:timestamp 1 :event-id "$a" :age 0))
    (should-not (neoment-room-unread-p room))))

(ert-deftest neoment-client-unread-manually-marked ()
  (neoment-events-test-unread
    (setf (neoment-room-read-receipt room) '(:event-id "$act" :ts 100)
          (neoment-room-unread room) t)
    (should (neoment-room-unread-p room))))

(ert-deftest neoment-client-event-timestamp ()
  (neoment-events-test
    (neoment-room-add-message room (neoment-message--create :id "$m" :timestamp 7))
    (puthash "$s" (neoment-test-event "m.room.topic" :id "$s" :ts 9 :state-key "")
             (neoment-room-events room))
    (should (= (neoment-room-event-timestamp room "$m") 7))
    (should (= (neoment-room-event-timestamp room "$s") 9))
    (should-not (neoment-room-event-timestamp room "$unknown"))
    (should-not (neoment-room-event-timestamp room nil))))

;;;; Issue #118: the fully read timestamp

(ert-deftest neoment-client-event-timestamp-pending ()
  (neoment-events-test
    (neoment-test-pending-reaction room "$r" 105)
    (should (= (neoment-room-event-timestamp room "$r") 105))))

(ert-deftest neoment-client-unread-fully-read-pending ()
  (neoment-events-test-unread
    (neoment-test-pending-reaction room "$r" 150)
    (setf (neoment-room-fully-read room) "$r")
    (should-not (neoment-room-unread-p room))))

(ert-deftest neoment-client-unread-fully-read-kept-timestamp ()
  (neoment-events-test-unread
    (neoment-room-set-fully-read room "$r" 150)
    (should-not (neoment-room-event-timestamp room "$r"))
    (should-not (neoment-room-unread-p room))
    ;; A kept timestamp for another id is ignored.
    (setf (neoment-room-fully-read room) "$x")
    (should (neoment-room-unread-p room))
    (should-not (neoment-room-fully-read-timestamp room))))

(ert-deftest neoment-client-set-read-receipt-keeps-event-ts ()
  (neoment-events-test-unread
    (neoment-room-set-read-receipt room '(:event-id "$e" :ts 50 :event-ts 150))
    (should (equal (neoment-room-fully-read room) "$e"))
    (should (equal (neoment-room-fully-read-ts room) '("$e" . 150)))
    ;; Without the receipt's event-ts, the kept fully read timestamp counts.
    (setf (neoment-room-read-receipt room) '(:event-id "$e" :ts 50))
    (should-not (neoment-room-unread-p room))))

(ert-deftest neoment-client-set-fully-read-records-timestamp ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "a" :id "$a" :ts 10))
    (neoment-events-handle room (neoment-events-test-reaction "$r" "$a" "+" 15))
    ;; Loaded reaction.
    (neoment-events-handle
     room (neoment-test-event "m.fully_read" :content '((event_id . "$r"))))
    (should (equal (neoment-room-fully-read-ts room) '("$r" . 15)))
    ;; Pending reaction.
    (neoment-test-pending-reaction room "$p" 20)
    (neoment-api-set-read-markers "!r:s" '(:fully-read "$p"))
    (should (equal (neoment-room-fully-read-ts room) '("$p" . 20)))
    ;; The kept one is reused for the same id once the event is gone.
    (clrhash (neoment-room-pending-events room))
    (neoment-room-set-fully-read room "$p")
    (should (equal (neoment-room-fully-read-ts room) '("$p" . 20)))
    ;; An unknown id drops it.
    (neoment-room-set-fully-read room "$x")
    (should (equal (neoment-room-fully-read room) "$x"))
    (should-not (neoment-room-fully-read-ts room))
    ;; A non-numeric timestamp is not kept.
    (neoment-room-set-fully-read room "$y" "late")
    (should-not (neoment-room-fully-read-ts room))))

(ert-deftest neoment-compose-send-sets-fully-read-ts ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "a" :id "$sent" :ts 30))
    (setf (neoment-room-encryption room) 'unencrypted)
    (neoment-test-with-http (lambda (_) '(:ok ((event_id . "$sent"))))
      (neoment-compose-send "!r:s" "hi"))
    (should (equal (neoment-room-fully-read room) "$sent"))
    (should (equal (neoment-room-fully-read-ts room) '("$sent" . 30)))))

(defun neoment-events-test-sync-fully-read (room-id)
  "Process a sync of ROOM-ID moving fully_read to reaction $r sent at 105.
Its timeline holds message $a at 10, the reaction to it and message $c at 110."
  (neoment-sync--process-joined-room
   room-id
   `((account_data
      . ((events . (((type . "m.fully_read") (content . ((event_id . "$r"))))))))
     (timeline
      . ((events . (,(neoment-events-test-text "a" :id "$a" :ts 10)
                    ,(neoment-events-test-reaction "$r" "$a" "+" 105)
                    ,(neoment-events-test-text "c" :id "$c" :ts 110))))))))

(ert-deftest neoment-events-fully-read-arrives-after-marker ()
  ;; Tracked room.
  (neoment-events-test
    (neoment-events-test-sync-fully-read "!r:s")
    (should (equal (neoment-room-fully-read-ts room) '("$r" . 105)))
    ;; It survives closing the buffer.
    (neoment-room-set-tracked room nil)
    (should-not (gethash "$r" (neoment-room-events room)))
    (should (equal (neoment-room-fully-read-ts room) '("$r" . 105)))
    (setf (neoment-room-unread-activity room)
          '(:timestamp 100 :event-id "$act" :age 0))
    (should-not (neoment-room-unread-p room))
    (setf (neoment-room-unread-activity room)
          '(:timestamp 110 :event-id "$c" :age 0))
    (should (neoment-room-unread-p room)))
  ;; Untracked room.
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (neoment-events-test-sync-fully-read "!r:s")
    (should (equal (neoment-room-fully-read-ts room) '("$r" . 105)))))

(ert-deftest neoment-events-fully-read-arrives-in-state-block ()
  (neoment-events-test
    (neoment-room-set-fully-read room "$s")
    (should-not (neoment-room-fully-read-ts room))
    (neoment-sync--process-joined-room
     "!r:s"
     `((state . ((events . (,(neoment-test-event
                              "m.room.topic" :id "$s" :ts 105 :state-key ""
                              :content '((topic . "t")))))))))
    (should (equal (neoment-room-fully-read-ts room) '("$s" . 105)))))

(ert-deftest neoment-events-fully-read-arrives-in-history ()
  (neoment-events-test
    (neoment-room-set-fully-read room "$r")
    (should-not (neoment-room-fully-read-ts room))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "a" :id "$a" :ts 10)
                (neoment-events-test-reaction "$r" "$a" "+" 105))
     t)
    (should (equal (neoment-room-fully-read-ts room) '("$r" . 105)))))

(ert-deftest neoment-events-fully-read-echo-after-untrack-keeps-timestamp ()
  (neoment-events-test
    ;; A pending event is not remembered on untrack, so only the kept
    ;; cons knows its timestamp.
    (neoment-test-pending-reaction room "$r" 105)
    (neoment-events-handle
     room (neoment-test-event "m.fully_read" :content '((event_id . "$r"))))
    (should (equal (neoment-room-fully-read-ts room) '("$r" . 105)))
    (neoment-room-set-tracked room nil)
    (should-not (neoment-room-event-timestamp room "$r"))
    (neoment-events-handle
     room (neoment-test-event "m.fully_read" :content '((event_id . "$r"))))
    (should (equal (neoment-room-fully-read-ts room) '("$r" . 105)))))

;; The marker moves, in a later sync, to an event seen earlier only as
;; a remembered id: the remembered timestamp is used.
(ert-deftest neoment-events-fully-read-moves-to-remembered-event ()
  ;; Seen while untracked.
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (neoment-sync--process-joined-room
     "!r:s"
     `((timeline . ((events . (,(neoment-events-test-reaction "$r" "$a" "+" 105)))))))
    (should (neoment-room-seen-event-id-p room "$r"))
    (should (= (neoment-room-event-timestamp room "$r") 105))
    (neoment-sync--process-joined-room
     "!r:s"
     `((account_data
        . ((events . (((type . "m.fully_read") (content . ((event_id . "$r"))))))))
       (timeline . ((events . (,(neoment-events-test-reaction "$r" "$a" "+" 105)))))))
    (should (equal (neoment-room-fully-read-ts room) '("$r" . 105))))
  ;; Seen while tracked, then the buffer closed.
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "a" :id "$a" :ts 10))
    (neoment-events-handle room (neoment-events-test-reaction "$r" "$a" "+" 105))
    (neoment-room-set-tracked room nil)
    (should (= (neoment-room-event-timestamp room "$r") 105))
    (neoment-events-handle
     room (neoment-test-event "m.fully_read" :content '((event_id . "$r"))))
    (should (equal (neoment-room-fully-read-ts room) '("$r" . 105)))
    (setf (neoment-room-unread-activity room)
          '(:timestamp 100 :event-id "$act" :age 0))
    (should-not (neoment-room-unread-p room))))

(ert-deftest neoment-events-fully-read-seen-again-fills-timestamp ()
  (neoment-events-test
    (let ((reaction (neoment-events-test-reaction "$r" "$missing" "+" 105)))
      (neoment-events-handle room reaction)
      ;; The marker is set directly, so no timestamp is kept.
      (setf (neoment-room-fully-read room) "$r")
      (clrhash (neoment-room-pending-events room))
      (should-not (neoment-room-fully-read-timestamp room))
      (neoment-events-handle room reaction t)
      (should (equal (neoment-room-fully-read-ts room) '("$r" . 105))))))

;; A receipt on an edit event resolves to the edit's own timestamp,
;; not the edited message's.
(ert-deftest neoment-client-unread-receipt-on-edit-event ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "a" :id "$a" :ts 10))
    (neoment-events-handle room (neoment-events-test-text "b" :id "$b" :ts 20))
    (neoment-events-handle
     room (neoment-events-test-text
           "* a2" :id "$edit" :ts 30
           :extra '((m.new_content . ((msgtype . "m.text") (body . "a2")))
                    (m.relates_to . ((rel_type . "m.replace") (event_id . "$a"))))))
    (should (= (neoment-room-event-timestamp room "$edit") 30))
    (should (equal (plist-get (neoment-room-unread-activity room) :event-id) "$b"))
    (setf (neoment-room-fully-read room) "$edit")
    (should-not (neoment-room-unread-p room))
    (setf (neoment-room-fully-read room) nil
          (neoment-room-read-receipt room) '(:event-id "$edit" :ts 5))
    (should-not (neoment-room-unread-p room))))

;; Moving the marker back, then losing the loaded events, keeps the room
;; unread even though the server echoes the receipt with a later ts.
(ert-deftest neoment-client-unread-receipt-moved-back ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "old" :id "$old" :ts 40))
    (neoment-events-handle room (neoment-events-test-text "act" :id "$act" :ts 100))
    (neoment-api-set-read-markers "!r:s" '(:fully-read "$old" :read "$old"))
    (should (equal (plist-get (neoment-room-read-receipt room) :event-ts) 40))
    (should (neoment-room-unread-p room))
    (neoment-events-handle room (neoment-events-test-receipt "$old" "@me:s" 500))
    (should (equal (neoment-room-read-receipt room)
                   '(:ts 500 :event-id "$old" :event-ts 40)))
    (neoment-room-set-tracked room nil)
    ;; No longer loaded, only remembered with its timestamp.
    (should-not (gethash "$old" (neoment-room-events room)))
    (should (neoment-room-unread-p room))
    ;; A later server receipt for the same event keeps the event ts.
    (neoment-events-handle room (neoment-events-test-receipt "$old" "@me:s" 600))
    (should (equal (plist-get (neoment-room-read-receipt room) :event-ts) 40))
    (should (neoment-room-unread-p room))))

(ert-deftest neoment-events-receipt-records-event-ts ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "a" :id "$a" :ts 40))
    (neoment-events-handle room (neoment-events-test-receipt "$a" "@me:s" 500))
    (should (equal (neoment-room-read-receipt room) '(:ts 500 :event-id "$a" :event-ts 40)))
    ;; A receipt on another unloaded event drops the old event ts.
    (neoment-events-handle room (neoment-events-test-receipt "$x" "@me:s" 600))
    (should (equal (neoment-room-read-receipt room) '(:ts 600 :event-id "$x")))))

(ert-deftest neoment-events-limited-thread-reply-is-unread-activity ()
  (neoment-events-test
    (let ((neoment-events--timeline-limited t))
      (neoment-events-handle
       room (neoment-events-test-text
             "reply" :id "$r" :ts 20
             :extra '((m.relates_to . ((rel_type . "m.thread") (event_id . "$root"))))))
      (neoment-events-handle room (neoment-events-test-text "mine" :id "$m" :ts 30
                                                            :sender "@me:s")))
    (should (equal (neoment-events-test-activity-ids room) '("$m" "$r")))))

(ert-deftest neoment-client-ordering-and-last-activity ()
  (let ((a (neoment-message--create :id "a" :timestamp 10 :age 500))
        (b (neoment-message--create :id "b" :timestamp 10 :age 100))
        (c (neoment-message--create :id "c" :timestamp 5)))
    (should (equal (mapcar #'neoment-message-id
                           (sort (list b c a) #'neoment-message<))
                   '("c" "a" "b"))))
  (neoment-events-test
    (neoment-room-set-last-activity room 10 "$a" 500)
    (neoment-room-set-last-activity room 9 "$old" 0)
    (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$a"))
    (neoment-room-set-last-activity room 10 "$b" 100)
    (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$b"))
    (neoment-room-set-last-activity room 10 "$c" 300)
    (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$b"))))

(ert-deftest neoment-client-unread-activity-tie-rule ()
  (neoment-events-test
    (neoment-room-set-unread-activity room 10 "$a" 500)
    (neoment-room-set-unread-activity room 9 "$old" 0)
    (should (equal (plist-get (neoment-room-unread-activity room) :event-id) "$a"))
    (neoment-room-set-unread-activity room 10 "$b" 100)
    (should (equal (plist-get (neoment-room-unread-activity room) :event-id) "$b"))
    (neoment-room-set-unread-activity room 10 "$c" 300)
    (should (equal (plist-get (neoment-room-unread-activity room) :event-id) "$b"))
    (should-not (neoment-room-last-activity room))))

(defun neoment-events-test-activity-ids (room)
  "Return the last and unread activity event ids of ROOM."
  (list (plist-get (neoment-room-last-activity room) :event-id)
        (plist-get (neoment-room-unread-activity room) :event-id)))

(ert-deftest neoment-events-own-message-not-unread-activity ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "hi" :id "$1" :ts 10))
    (setf (neoment-room-read-receipt room) '(:event-id "$1" :ts 10))
    (neoment-events-handle room (neoment-events-test-text "mine" :id "$2" :ts 20
                                                          :sender "@me:s"))
    (should (equal (neoment-events-test-activity-ids room) '("$2" "$1")))
    (should-not (neoment-room-unread-p room))))

(ert-deftest neoment-events-thread-reply-not-unread-activity ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "hi" :id "$1" :ts 10))
    (setf (neoment-room-read-receipt room) '(:event-id "$1" :ts 10))
    (neoment-events-handle
     room (neoment-events-test-text
           "reply" :id "$2" :ts 20
           :extra '((m.relates_to . ((rel_type . "m.thread") (event_id . "$1"))))))
    (should (equal (neoment-events-test-activity-ids room) '("$2" "$1")))
    (should-not (neoment-room-unread-p room))))

(ert-deftest neoment-events-main-message-moves-unread-activity ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "hi" :id "$1" :ts 10))
    (setf (neoment-room-read-receipt room) '(:event-id "$1" :ts 10))
    (neoment-events-handle room (neoment-events-test-text "new" :id "$2" :ts 20))
    (should (equal (neoment-events-test-activity-ids room) '("$2" "$2")))
    (should (neoment-room-unread-p room))))

(ert-deftest neoment-client-effective-id ()
  (let ((m (neoment-message--create :id "$edit" :edit-data '(:id "$orig" :timestamp 2))))
    (should (equal (neoment-message-effective-id m) "$orig")))
  (should (equal (neoment-message-effective-id (neoment-message--create :id "$x")) "$x")))

(ert-deftest neoment-client-attachment-label ()
  (should-not (neoment-message-attachment-label (neoment-message--create)))
  (dolist (case '((t (:type image :filename "s.webp") "s.webp")
                  (t (:type image) "Sticker")
                  (nil (:type image) "Image")
                  (nil (:type audio) "Audio")
                  (nil (:type video) "Video")
                  (nil (:type location) "Location")
                  (nil (:type file) "File")
                  (nil (:type video :filename "") "Video")))
    (pcase-let ((`(,sticker ,attachment ,label) case))
      (should (equal (neoment-message-attachment-label
                      (neoment-message--create :is-sticker sticker
                                               :attachment attachment))
                     label)))))

;;;; 3.2 Dispatch

(ert-deftest neoment-events-duplicate-ignored ()
  (neoment-events-test
    (let ((e (neoment-events-test-text "hi" :id "$1" :ts 10)))
      (should (neoment-events-handle-multiple room (list e)))
      (should-not (neoment-events-handle-multiple room (list e)))
      (should (= (hash-table-count (neoment-room-messages room)) 1)))))

(ert-deftest neoment-events-reaction-before-target ()
  (neoment-events-test
    (let ((reaction (neoment-test-event
                     "m.reaction" :id "$react" :ts 20 :sender "@bob:s"
                     :content '((m.relates_to . ((rel_type . "m.annotation")
                                                 (event_id . "$msg")
                                                 (key . "👍")))))))
      (neoment-events-handle-multiple room (list reaction))
      (should (gethash "$msg" (neoment-room-pending-events room)))
      (neoment-events-handle-multiple room
                                      (list (neoment-events-test-text "hi" :id "$msg" :ts 10)))
      (should (equal (neoment-message-reactions (neoment-room-get-message room "$msg"))
                     '(("👍" ("$react" . "@bob:s")))))
      (should-not (gethash "$msg" (neoment-room-pending-events room))))))

(ert-deftest neoment-events-batch-sorted ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "late" :id "$2" :ts 20)
                (neoment-events-test-text "early" :id "$1" :ts 10)))
    (should (equal (plist-get (neoment-room-last-activity room) :event-id) "$2"))))

(ert-deftest neoment-events-batch-skips-failing-event ()
  (neoment-events-test
    (let ((debug-on-error nil)
          (skipped nil)
          (handle (symbol-function 'neoment-events-handle)))
      (cl-letf (((symbol-function 'neoment-events-handle)
                 (lambda (room event &optional is-history)
                   (if (equal (alist-get 'event_id event) "$bad")
                       (error "Boom")
                     (funcall handle room event is-history)))))
        (let ((neoment-events-skip-function
               (lambda (r e err) (push (list r e err) skipped))))
          (should (neoment-events-handle-multiple
                   room (list (neoment-events-test-text "a" :id "$a" :ts 10)
                              (neoment-events-test-text "bad" :id "$bad" :ts 20)
                              (neoment-events-test-text "b" :id "$b" :ts 30))))))
      (should (neoment-room-get-message room "$a"))
      (should (neoment-room-get-message room "$b"))
      (should-not (neoment-room-get-message room "$bad"))
      (should (= (length skipped) 1))
      (should (eq (car (car skipped)) room))
      (should (equal (alist-get 'event_id (cadr (car skipped))) "$bad")))))

(ert-deftest neoment-events-batch-skips-non-object ()
  (neoment-events-test
    (let ((debug-on-error nil)
          (skipped 0))
      (let ((neoment-events-skip-function (lambda (&rest _) (cl-incf skipped))))
        (neoment-events-handle-multiple
         room (list "oops" (neoment-events-test-text "a" :id "$a" :ts 10))))
      (should (neoment-room-get-message room "$a"))
      (should (= skipped 1)))))

(ert-deftest neoment-events-batch-drops-nil-silently ()
  ;; `{}' and `null' decode to nil: dropped without a report.
  (neoment-events-test
    (let ((debug-on-error nil)
          (skipped 0))
      (let ((neoment-events-skip-function (lambda (&rest _) (cl-incf skipped))))
        (neoment-events-handle-multiple
         room (list nil (neoment-events-test-text "a" :id "$a" :ts 10) nil)))
      (should (neoment-room-get-message room "$a"))
      (should (= skipped 0)))))

(ert-deftest neoment-events-default-skip-report-is-warn ()
  (neoment-events-test
    (neoment-test-with-messages
      (let ((debug-on-error nil))
        (neoment-events-handle-multiple room (list 42))
        (let ((msg "[Neoment] Skipped an event in !r:s that failed to process: Event is not a JSON object: 42"))
          (should (equal neoment-test--messages (list msg)))
          (should (eq (neoment-test-message-level msg) 'warn)))))))

(ert-deftest neoment-events-batch-failing-pending-release-isolated ()
  ;; A failure while releasing the events waiting on one event must
  ;; not stop the rest of the batch.
  (neoment-events-test
    (let ((debug-on-error nil)
          (skipped 0)
          (multiple (symbol-function 'neoment-events-handle-multiple))
          (reaction (neoment-test-event
                     "m.reaction" :id "$react" :ts 20 :sender "@bob:s"
                     :content '((m.relates_to . ((rel_type . "m.annotation")
                                                 (event_id . "$msg")
                                                 (key . "+")))))))
      (neoment-events-handle-multiple room (list reaction))
      (should (gethash "$msg" (neoment-room-pending-events room)))
      (cl-letf (((symbol-function 'neoment-events-handle-multiple)
                 (lambda (room events &optional is-history)
                   (if (seq-find (lambda (e) (equal (alist-get 'event_id e) "$react"))
                                 events)
                       (error "Boom")
                     (funcall multiple room events is-history)))))
        (let ((neoment-events-skip-function (lambda (&rest _) (cl-incf skipped))))
          (neoment-events-handle-multiple
           room (list (neoment-events-test-text "hi" :id "$msg" :ts 10)
                      (neoment-events-test-text "after" :id "$after" :ts 30)))))
      (should (neoment-room-get-message room "$msg"))
      (should (neoment-room-get-message room "$after"))
      (should (= skipped 1)))))

(ert-deftest neoment-events-batch-non-numeric-timestamp ()
  (neoment-events-test
    (neoment-test-with-messages
      (let ((debug-on-error nil))
        (neoment-events-handle-multiple
         room (list (neoment-events-test-text "x" :id "$x" :ts "x")
                    (neoment-events-test-text "a" :id "$a" :ts 100)))
        (should (neoment-room-get-message room "$x"))
        (should (neoment-room-get-message room "$a"))))))

(ert-deftest neoment-events-invited-empty-name ()
  (neoment-events-test
    (let ((invited (neoment-get-invited-room "!i:s")))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.name" :content '((name . ""))))
      (should (equal (neoment-invited-room-name invited) "!i:s"))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.name" :content '((name . "inv"))))
      (should (equal (neoment-invited-room-name invited) "inv"))))
  (neoment-events-test
    (let ((invited (neoment-get-invited-room "!j:s")))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.canonical_alias"
                                   :content '((alias . "") (alt_aliases . ["#alt:s"]))))
      (should (equal (neoment-room-display-name "!j:s") "#alt:s")))
    (neoment-events-handle
     room (neoment-test-event "m.room.canonical_alias" :content '((alias . ""))))
    (should-not (neoment-room-aliases room))
    (should (equal (neoment-room-name room) (neoment-room-id room)))))

(ert-deftest neoment-events-invited-name-then-alias ()
  (neoment-events-test
    (let ((invited (neoment-get-invited-room "!i:s")))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.name" :content '((name . "Dev"))))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.canonical_alias" :content '((alias . "#dev:s"))))
      (should (equal (neoment-invited-room-alias invited) "#dev:s"))
      (should (equal (neoment-room-display-name "!i:s") "Dev")))))

(ert-deftest neoment-events-invited-alias-then-name ()
  (neoment-events-test
    (let ((invited (neoment-get-invited-room "!i:s")))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.canonical_alias" :content '((alias . "#dev:s"))))
      (should (equal (neoment-room-display-name "!i:s") "#dev:s"))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.name" :content '((name . "Dev"))))
      (should (equal (neoment-room-display-name "!i:s") "Dev")))))

(ert-deftest neoment-events-marked-unread-timeline-ignored ()
  (neoment-events-test
    (should-not (neoment-events-handle
                 room (neoment-test-event "m.marked_unread" :content '((unread . t)))))
    (should-not (neoment-room-unread room))
    (should-not (neoment-events-handle
                 room (neoment-test-event "com.famedly.marked_unread"
                                          :content '((unread . t)))))
    (should-not (neoment-room-unread room))))

(ert-deftest neoment-events-marked-unread-unstable-type ()
  (neoment-events-test
    (let ((neoment-events--account-data t))
      (should (neoment-events-handle
               room (neoment-test-event "com.famedly.marked_unread"
                                        :content '((unread . t)))))
      (should (eq (neoment-room-unread room) t))
      (neoment-events-handle
       room (neoment-test-event "com.famedly.marked_unread"
                                :content '((unread . :false))))
      (should-not (neoment-room-unread room)))))

(ert-deftest neoment-events-account-data-and-state ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event "m.fully_read" :content '((event_id . "$f"))))
    (should (equal (neoment-room-fully-read room) "$f"))
    (let ((neoment-events--account-data t))
      (neoment-events-handle room (neoment-test-event "m.marked_unread" :content '((unread . t)))))
    (should (eq (neoment-room-unread room) t))
    (neoment-events-handle room (neoment-test-event "m.tag" :content '((tags . ((m.favourite . ((order . 0))))))))
    (should (neoment-room-is-favorite room))
    (should-not (neoment-room-is-lowpriority room))
    (neoment-events-handle room (neoment-test-event "m.room.name" :content '((name . "dev"))))
    (should (equal (neoment-room-name room) "dev"))
    (neoment-events-handle room (neoment-test-event "m.room.topic" :content '((topic . "Daily"))))
    (should (equal (neoment-room-topic room) "Daily"))
    (neoment-events-handle room (neoment-test-event "m.room.avatar" :content '((url . "mxc://s/av"))))
    (should (equal (neoment-room-avatar-url room) "mxc://s/av"))
    (neoment-events-handle room (neoment-test-event "m.room.tombstone"
                                                    :content '((replacement_room . "!new:s"))))
    (should (equal (neoment-room-tombstone room)
                   '(:body "This room has been upgraded" :replacement-room "!new:s"
                     :sender "@alice:s")))
    (neoment-events-handle room (neoment-test-event "m.space.child" :state-key "!child:s"
                                                    :content '((via "s"))))
    (should (equal (neoment-room-space-rooms room) '("!child:s")))
    (neoment-events-handle room (neoment-test-event "m.typing" :content '((user_ids "@a:s" "@b:s"))))
    (should (equal (neoment-room-typing room) '("@a:s" "@b:s")))))

(ert-deftest neoment-events-canonical-alias ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@alice:s" "Alice")
    (neoment-events-handle room (neoment-test-event
                                 "m.room.canonical_alias" :id "$c1" :ts 1
                                 :content '((alias . "#a:s") (alt_aliases "#b:s"))))
    (should (equal (neoment-room-aliases room) '("#a:s" "#b:s")))
    (should (equal (neoment-room-name room) "!r:s"))
    (should (equal (neoment-room-display-name "!r:s") "#a:s"))
    (should (equal (neoment-message-content (neoment-room-get-message room "$c1"))
                   "Alice set the room aliases to #a:s, #b:s"))
    (neoment-events-handle room (neoment-test-event "m.room.canonical_alias" :id "$c2" :ts 2
                                                    :content nil))
    (let ((msg (neoment-room-get-message room "$c2")))
      (should (equal (neoment-message-content msg) "Alice removed the room aliases"))
      (should (neoment-message-is-state msg)))
    (should (null (neoment-room-aliases room)))
    (should (equal (neoment-room-name room) "!r:s"))
    (should (equal (neoment-room-display-name "!r:s") "Empty room"))))

;;;; Published addresses (issue #261)

(ert-deftest neoment-events-canonical-alias-from-content ()
  (should (equal (neoment-canonical-alias-from-content
                  '((alias . "#dev:s") (alt_aliases "#d:s" "#e:s")))
                 '(:alias "#dev:s" :alt ("#d:s" "#e:s"))))
  ;; Alternatives only.
  (should (equal (neoment-canonical-alias-from-content '((alt_aliases "#d:s")))
                 '(:alias nil :alt ("#d:s"))))
  ;; Blank entries are dropped and the others trimmed.
  (should (equal (neoment-canonical-alias-from-content
                  '((alias . "  ") (alt_aliases " #d:s " "" "\n")))
                 '(:alias nil :alt ("#d:s"))))
  ;; Values that are not strings are ignored, a vector is accepted.
  (should (equal (neoment-canonical-alias-from-content
                  '((alias . 5) (alt_aliases . [7 "#d:s" nil])))
                 '(:alias nil :alt ("#d:s"))))
  (should (equal (neoment-canonical-alias-from-content '((alt_aliases . "#d:s")))
                 '(:alias nil :alt nil)))
  (should (equal (neoment-canonical-alias-from-content nil) '(:alias nil :alt nil)))
  (should (equal (neoment-canonical-alias-from-content "oops") '(:alias nil :alt nil))))

(ert-deftest neoment-events-canonical-alias-main-and-alternatives ()
  (neoment-events-test
    (should-not (neoment-room-canonical-alias room))
    (neoment-events-handle room (neoment-test-event
                                 "m.room.canonical_alias" :state-key ""
                                 :content '((alias . "#dev:s") (alt_aliases "#d:s"))))
    (should (equal (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt ("#d:s"))))
    (should (equal (neoment-room-aliases room) '("#dev:s" "#d:s")))))

(ert-deftest neoment-events-canonical-alias-alternatives-without-main ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event
                                 "m.room.canonical_alias" :state-key ""
                                 :content '((alt_aliases "#d:s"))))
    (should (equal (neoment-room-canonical-alias room) '(:alias nil :alt ("#d:s"))))
    (should (equal (neoment-room-aliases room) '("#d:s")))))

(ert-deftest neoment-events-canonical-alias-history-page ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event
                                 "m.room.canonical_alias" :ts 2000 :state-key ""
                                 :content '((alias . "#new:s"))))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.canonical_alias" :id "$old" :ts 100
                                    :state-key ""
                                    :content '((alias . "#old:s") (alt_aliases "#o:s"))))
     t)
    (should (equal (neoment-room-canonical-alias room) '(:alias "#new:s" :alt nil)))
    (should (equal (neoment-room-aliases room) '("#new:s")))))

;;;; Alias-derived display name (issue #22)

(ert-deftest neoment-events-alias-change-renames-unnamed-room ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event "m.room.canonical_alias" :ts 1
                                                    :state-key ""
                                                    :content '((alias . "#old:s"))))
    (should (equal (neoment-room-display-name "!r:s") "#old:s"))
    (neoment-events-handle room (neoment-test-event "m.room.canonical_alias" :ts 2
                                                    :state-key ""
                                                    :content '((alias . "#new:s"))))
    (should (equal (neoment-room-display-name "!r:s") "#new:s"))))

(ert-deftest neoment-events-alias-removed-from-unnamed-room ()
  (neoment-events-test
    (dolist (m '("@me:s" "@alice:s"))
      (puthash m t (neoment-room-members room)))
    (neoment-test-set-member-name "!r:s" "@alice:s" "Alice")
    (neoment-events-handle room (neoment-test-event "m.room.canonical_alias" :ts 1
                                                    :state-key ""
                                                    :content '((alias . "#old:s"))))
    (should (equal (neoment-room-display-name "!r:s") "#old:s"))
    (neoment-events-handle room (neoment-test-event "m.room.canonical_alias" :ts 2
                                                    :state-key "" :content nil))
    (should (equal (neoment-room-display-name "!r:s") "Alice"))))

(ert-deftest neoment-events-alias-keeps-explicit-name ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event "m.room.name" :ts 1 :state-key ""
                                                    :content '((name . "dev"))))
    (neoment-events-handle room (neoment-test-event "m.room.canonical_alias" :ts 2
                                                    :state-key ""
                                                    :content '((alias . "#dev:s"))))
    (should (equal (neoment-room-name room) "dev"))
    (should (equal (neoment-room-display-name "!r:s") "dev"))))

(ert-deftest neoment-events-empty-name-falls-back-to-alias ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event "m.room.name" :ts 1 :state-key ""
                                                    :content '((name . "dev"))))
    (neoment-events-handle room (neoment-test-event "m.room.canonical_alias" :ts 2
                                                    :state-key ""
                                                    :content '((alias . "#dev:s"))))
    (neoment-events-handle room (neoment-test-event "m.room.name" :ts 3 :state-key ""
                                                    :content '((name . ""))))
    (should (equal (neoment-room-name room) "!r:s"))
    (should (equal (neoment-room-display-name "!r:s") "#dev:s"))))

;;;; Room state timeline text (issue #32)

(defun neoment-events-test-state-text (room id)
  "Return the content of the state message ID of ROOM, or nil."
  (let ((message (neoment-room-get-message room id)))
    (when message
      (should (neoment-message-is-state message))
      (neoment-message-content message))))

(ert-deftest neoment-events-room-name-text ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.name" :id "$n1" :ts 1 :state-key ""
                                    :content '((name . "Dev")))))
    (should (equal (neoment-room-name room) "Dev"))
    (should (equal (neoment-events-test-state-text room "$n1")
                   "Alice set the room name to Dev"))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.name" :id "$n2" :ts 2 :state-key ""
                                    :content '((name . "")))))
    (should (equal (neoment-events-test-state-text room "$n2")
                   "Alice removed the room name"))))

(ert-deftest neoment-events-room-topic-text ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.topic" :id "$t1" :ts 1 :state-key ""
                                    :content '((topic . "Line one\nLine two")))))
    (should (equal (neoment-room-topic room) "Line one\nLine two"))
    (should (equal (neoment-events-test-state-text room "$t1")
                   "Alice set the room topic to Line one Line two"))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.topic" :id "$t2" :ts 2 :state-key ""
                                    :content '((topic . "A\r\n\nB")))))
    (should (equal (neoment-events-test-state-text room "$t2")
                   "Alice set the room topic to A B"))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.topic" :id "$t3" :ts 3 :state-key ""
                                    :content '((topic . "")))))
    (should (equal (neoment-events-test-state-text room "$t3")
                   "Alice removed the room topic"))))

(ert-deftest neoment-events-room-avatar-text ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.avatar" :id "$a1" :ts 1 :state-key ""
                                    :content '((url . "mxc://s/a")))
                (neoment-test-event "m.room.avatar" :id "$a2" :ts 2 :state-key ""
                                    :content nil)))
    (should (equal (neoment-events-test-state-text room "$a1")
                   "Alice changed the room avatar"))
    (should (equal (neoment-events-test-state-text room "$a2")
                   "Alice removed the room avatar"))
    (should-not (neoment-room-avatar-url room))))

(ert-deftest neoment-events-room-tombstone-text ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.tombstone" :id "$tomb" :ts 1 :state-key ""
                                    :content '((body . "Moved")
                                               (replacement_room . "!new:s")))))
    (should (equal (neoment-events-test-state-text room "$tomb")
                   "Alice upgraded the room"))
    (should (equal (neoment-room-tombstone room)
                   '(:body "Moved" :replacement-room "!new:s" :sender "@alice:s")))))

(ert-deftest neoment-events-room-tombstone-records-sender ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.tombstone" :sender "@admin:s" :state-key ""
                              :content '((replacement_room . "!new:s"))))
    (should (equal (plist-get (neoment-room-tombstone room) :replacement-room) "!new:s"))
    (should (equal (plist-get (neoment-room-tombstone room) :sender) "@admin:s"))))

(ert-deftest neoment-events-untracked-room-no-state-text ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (neoment-events-handle room (neoment-events-test-text "hi" :id "$last" :ts 1))
    (let ((last (neoment-room-last-message room))
          (count (hash-table-count (neoment-room-messages room))))
      (neoment-events-handle-multiple
       room (list (neoment-test-event "m.room.topic" :id "$t" :ts 2 :state-key ""
                                      :content '((topic . "New")))))
      (should (equal (neoment-room-topic room) "New"))
      (should (eq (neoment-room-last-message room) last))
      (should (= (hash-table-count (neoment-room-messages room)) count))
      (should-not (neoment-room-get-message room "$t")))))

;;;; State blocks add no timeline messages (issue #32)

(ert-deftest neoment-events-state-block-name-no-text ()
  (neoment-events-test
    (let ((neoment-events--state-block t))
      (neoment-events-handle-multiple
       room (list (neoment-test-event "m.room.name" :id "$n" :ts 1 :state-key ""
                                      :content '((name . "Dev"))))))
    (should (equal (neoment-room-name room) "Dev"))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-state-block-alias-and-member-no-text ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (let ((alias (neoment-test-event "m.room.canonical_alias" :id "$a" :ts 1
                                     :state-key "" :content '((alias . "#a:s")))))
      (let ((neoment-events--state-block t))
        (neoment-events-handle-multiple
         room (list alias
                    (neoment-events-test-member "join" "@bob:s" "@bob:s" nil
                                                '((displayname . "Bob"))))))
      (should (equal (neoment-room-aliases room) '("#a:s")))
      (should (neoment-room-is-member-p "!r:s" "@bob:s"))
      (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob"))
      (should (zerop (hash-table-count (neoment-room-messages room))))
      (should-not (gethash "$a" (neoment-room-events room)))
      ;; The same event later arrives in a history chunk.
      (neoment-events-handle-multiple room (list alias) t)
      (should (equal (neoment-events-test-state-text room "$a")
                     "Alice set the room aliases to #a:s")))))

;;;; Room state timeline text review fixes (issue #32)

(ert-deftest neoment-events-room-state-text-single-line ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.name" :id "$n" :ts 1 :state-key ""
                                    :content '((name . "Dev\nTeam")))
                (neoment-test-event "m.room.topic" :id "$t1" :ts 2 :state-key ""
                                    :content '((topic . "\n")))
                (neoment-test-event "m.room.topic" :id "$t2" :ts 3 :state-key ""
                                    :content '((topic . "Hello\n")))
                (neoment-test-event "m.room.canonical_alias" :id "$a" :ts 4
                                    :state-key ""
                                    :content '((alias . " #a:s\n")
                                               (alt_aliases . ["\n"])))))
    (should (equal (neoment-events-test-state-text room "$n")
                   "Alice set the room name to Dev Team"))
    (should (equal (neoment-events-test-state-text room "$t1")
                   "Alice removed the room topic"))
    (should (equal (neoment-events-test-state-text room "$t2")
                   "Alice set the room topic to Hello"))
    (should (equal (neoment-events-test-state-text room "$a")
                   "Alice set the room aliases to #a:s"))))

(ert-deftest neoment-events-room-state-arrived-redacted ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-set-display-name "@bob:s" "Bob" 1)
    (neoment-events-handle-multiple
     room (list (neoment-test-event
                 "m.room.topic" :id "$t" :ts 1 :state-key "" :content nil
                 :unsigned '((redacted_because
                              . ((sender . "@bob:s")
                                 (content . ((reason . "spam")))))))
                (neoment-test-event
                 "m.room.name" :id "$n" :ts 2 :state-key "" :content nil
                 :unsigned '((redacted_because . ((sender . "@alice:s")))))))
    (should (equal (neoment-events-test-state-text room "$t")
                   "[Redacted by Bob: spam]"))
    (should (neoment-message-was-redacted (neoment-room-get-message room "$t")))
    (should (equal (neoment-events-test-state-text room "$n") "[Redacted]"))))

(ert-deftest neoment-events-room-state-live-redaction ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.topic" :id "$t" :ts 1 :state-key ""
                                    :content '((topic . "Hi")))))
    (should (equal (neoment-events-test-state-text room "$t")
                   "Alice set the room topic to Hi"))
    (should (neoment-events-handle-multiple
             room (list (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                            :content '((redacts . "$t"))))))
    (should (equal (neoment-events-test-state-text room "$t") "[Redacted]"))
    (should (neoment-message-was-redacted (neoment-room-get-message room "$t")))))

(ert-deftest neoment-events-state-block-releases-pending-normally ()
  (neoment-events-test
    ;; The redaction arrives before its target is known.
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                    :content '((redacts . "$n")))))
    (should (gethash "$n" (neoment-room-pending-events room)))
    (let ((neoment-events--state-block t))
      (neoment-events-handle-multiple
       room (list (neoment-test-event "m.room.name" :id "$n" :ts 1 :state-key ""
                                      :content '((name . "Dev"))))))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))
    ;; The released redaction is a timeline event: it is recorded as seen.
    (should (gethash "$x" (neoment-room-events room)))
    (should-not (gethash "$x" (neoment-room-state-ids room)))))

(ert-deftest neoment-events-state-block-redaction-not-pending ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (let ((name (neoment-test-event "m.room.name" :id "$n" :ts 1 :state-key ""
                                    :content '((name . "Dev")))))
      (let ((neoment-events--state-block t))
        (neoment-events-handle-multiple room (list name)))
      (neoment-events-handle-multiple
       room (list (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                      :content '((redacts . "$n")))))
      ;; The redaction of a state block event is not kept forever.
      (should (zerop (hash-table-count (neoment-room-pending-events room))))
      ;; The same event still adds its message from a history chunk.
      (neoment-events-handle-multiple room (list name) t)
      (should (equal (neoment-events-test-state-text room "$n")
                     "Alice set the room name to Dev")))))

;;;; History keeps current state (issue #13)

(ert-deftest neoment-events-history-keeps-name ()
  (neoment-events-test
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-events-handle room (neoment-test-event "m.room.name" :ts 2000 :state-key ""
                                                    :content '((name . "New"))))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.name" :id "$old" :ts 100 :state-key ""
                                    :content '((name . "Old"))))
     t)
    (should (equal (neoment-room-name room) "New"))
    (should (equal (neoment-message-content (neoment-room-get-message room "$old"))
                   "Alice set the room name to Old"))))

(ert-deftest neoment-events-history-keeps-topic-and-avatar ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event "m.room.topic" :ts 2000 :state-key ""
                                                    :content '((topic . "T2"))))
    (neoment-events-handle room (neoment-test-event "m.room.avatar" :ts 2000 :state-key ""
                                                    :content '((url . "mxc://s/a2"))))
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.topic" :id "$t1" :ts 100 :state-key ""
                                    :content '((topic . "T1")))
                (neoment-test-event "m.room.avatar" :id "$a1" :ts 100 :state-key ""
                                    :content '((url . "mxc://s/a1"))))
     t)
    (should (equal (neoment-room-topic room) "T2"))
    (should (equal (neoment-room-avatar-url room) "mxc://s/a2"))
    (should (equal (neoment-message-content (neoment-room-get-message room "$t1"))
                   "Alice set the room topic to T1"))
    (should (equal (neoment-message-content (neoment-room-get-message room "$a1"))
                   "Alice changed the room avatar"))))

(ert-deftest neoment-events-history-keeps-no-tombstone ()
  (neoment-events-test
    (should-not (neoment-room-tombstone room))
    (neoment-set-display-name "@alice:s" "Alice" 1)
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.tombstone" :id "$tomb" :ts 100 :state-key ""
                                    :content '((replacement_room . "!new:s"))))
     t)
    (should-not (neoment-room-tombstone room))
    (should (equal (neoment-message-content (neoment-room-get-message room "$tomb"))
                   "Alice upgraded the room"))))

(ert-deftest neoment-events-history-keeps-space-rooms ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.space.child" :ts 100 :state-key "!child:s"
                                    :content '((via "s"))))
     t)
    (should-not (member "!child:s" (neoment-room-space-rooms room)))))

(ert-deftest neoment-client-remove-space-child ()
  (neoment-events-test
    (let ((space (neoment-get-room "!sp:s")))
      (neoment-get-room "!child:s")
      (neoment-room-add-space-child space "!child:s")
      (should (eq (neoment-room-space "!child:s") space))
      (should (neoment-room-remove-space-child space "!child:s"))
      (should-not (neoment-room-space-rooms space))
      (should-not (neoment-room-space "!child:s"))
      ;; Removing a room that is not a child changes nothing.
      (should-not (neoment-room-remove-space-child space "!child:s")))))

(defun neoment-events-test-space-child (child content &optional ts)
  "Return an `m.space.child' event for CHILD with CONTENT at TS."
  (neoment-test-event "m.space.child" :state-key child :ts (or ts 1000)
                      :content content))

(ert-deftest neoment-events-space-child-added ()
  (neoment-events-test
    (should (neoment-events-handle
             room (neoment-events-test-space-child
                   "!child:s" (neoment-events-test-json "{\"via\":[\"s\"]}"))))
    (should (equal (neoment-room-space-rooms room) '("!child:s")))))

(ert-deftest neoment-events-space-child-removed ()
  (neoment-events-test
    (neoment-room-add-space-child room "!child:s")
    (should (neoment-events-handle
             room (neoment-events-test-space-child
                   "!child:s" (neoment-events-test-json "{}"))))
    (should-not (member "!child:s" (neoment-room-space-rooms room)))))

(ert-deftest neoment-events-space-child-without-via ()
  (neoment-events-test
    (dolist (json '("{\"suggested\":true}" "{\"via\":[]}" "{\"via\":\"s\"}"
                    "{\"via\":{\"s\":1}}"))
      (neoment-room-add-space-child room "!child:s")
      (neoment-events-handle
       room (neoment-events-test-space-child "!child:s" (neoment-events-test-json json)))
      (should-not (member "!child:s" (neoment-room-space-rooms room))))))

(ert-deftest neoment-events-space-child-removal-in-history-ignored ()
  (neoment-events-test
    (neoment-room-add-space-child room "!child:s")
    (neoment-events-handle-multiple
     room (list (neoment-events-test-space-child
                 "!child:s" (neoment-events-test-json "{}") 100))
     t)
    (should (member "!child:s" (neoment-room-space-rooms room)))))

(ert-deftest neoment-events-history-keeps-aliases ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@alice:s" "Alice")
    (neoment-events-handle room (neoment-test-event "m.room.canonical_alias" :ts 2000
                                                    :state-key ""
                                                    :content '((alias . "#new:s"))))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.canonical_alias" :id "$old" :ts 100
                                    :state-key "" :content '((alias . "#old:s"))))
     t)
    (should (equal (neoment-room-aliases room) '("#new:s")))
    (should (equal (neoment-message-content (neoment-room-get-message room "$old"))
                   "Alice set the room aliases to #old:s"))))

(ert-deftest neoment-events-history-alias-keeps-unnamed-room ()
  (neoment-events-test
    (should (equal (neoment-room-name room) "!r:s"))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.canonical_alias" :ts 100 :state-key ""
                                    :content '((alias . "#old:s"))))
     t)
    (should (equal (neoment-room-name room) "!r:s"))
    (should-not (neoment-room-aliases room))))

(ert-deftest neoment-events-history-keeps-member-on-old-leave ()
  (neoment-events-test
    (puthash "@bob:s" t (neoment-room-members room))
    (let ((leave (neoment-test-event "m.room.member" :id "$leave" :ts 100
                                     :sender "@bob:s" :state-key "@bob:s"
                                     :content '((membership . "leave")))))
      (neoment-events-handle-multiple room (list leave) t))
    (should (neoment-room-is-member-p "!r:s" "@bob:s"))
    (should (string-suffix-p " left the room"
                             (neoment-message-content
                              (neoment-room-get-message room "$leave"))))))

(ert-deftest neoment-events-history-keeps-non-member-on-old-join ()
  (neoment-events-test
    (let ((join (neoment-test-event "m.room.member" :id "$join" :ts 100
                                    :sender "@carol:s" :state-key "@carol:s"
                                    :content '((membership . "join")))))
      (neoment-events-handle-multiple room (list join) t))
    (should-not (neoment-room-is-member-p "!r:s" "@carol:s"))
    (should (string-suffix-p " joined the room"
                             (neoment-message-content
                              (neoment-room-get-message room "$join"))))))

(ert-deftest neoment-events-history-keeps-newer-display-name ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.member" :ts 2000 :sender "@bob:s" :state-key "@bob:s"
                              :content '((membership . "join") (displayname . "Bob2"))))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.member" :ts 100 :sender "@bob:s"
                                    :state-key "@bob:s"
                                    :content '((membership . "join") (displayname . "Bob1"))))
     t)
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob2"))))

(ert-deftest neoment-events-history-keeps-fetched-display-name ()
  ;; A name fetched from the profile is global: an old name from
  ;; history doesn't replace it, but is the name in its room (#35).
  (neoment-events-test
    (remhash "@bob:s" (neoment-client-display-names neoment--client))
    (neoment-test-with-http (lambda (_) '(:ok ((displayname . "Bob2"))))
      (neoment-events-fetch-display-name "@bob:s"))
    (should (equal (neoment-display-name "@bob:s") "Bob2"))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.member" :ts 100 :sender "@bob:s"
                                    :state-key "@bob:s"
                                    :content '((membership . "join") (displayname . "Bob1"))))
     t)
    (should (equal (neoment-display-name "@bob:s") "Bob2"))
    ;; With no room name yet, the old history name doesn't hide the
    ;; known profile name in the room either.
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob2"))))

(ert-deftest neoment-events-history-fills-room-name-over-older-event ()
  ;; History may still replace a room name from an older member event,
  ;; even when a profile name is known.
  (neoment-events-test
    (neoment-events-test-profile "@bob:s" '(:ok ((displayname . "Bob Global"))))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-join "@bob:s" "Bob1" 100)) t)
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob Global"))
    (neoment-room-set-member-name room "@bob:s" "Bob1" 100)
    (neoment-events-handle-multiple
     room (list (neoment-events-test-join "@bob:s" "Bob2" 200)) t)
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob2"))))

(ert-deftest neoment-events-sync-replaces-fetched-display-name ()
  ;; A live member event is current state, even when its server
  ;; timestamp is older than the moment the name was fetched.
  (neoment-events-test
    (remhash "@bob:s" (neoment-client-display-names neoment--client))
    (neoment-test-with-http (lambda (_) '(:ok ((displayname . "Bob Global"))))
      (neoment-events-fetch-display-name "@bob:s"))
    (neoment-events-handle
     room (neoment-test-event "m.room.member" :ts 100 :sender "@bob:s" :state-key "@bob:s"
                              :content '((membership . "join") (displayname . "Bob Room"))))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob Room"))
    (neoment-events-handle
     room (neoment-test-event "m.room.member" :ts (- (neoment--now-ms) 60000)
                              :sender "@bob:s" :state-key "@bob:s"
                              :content '((membership . "join") (displayname . "Robert"))))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Robert"))))

(ert-deftest neoment-events-history-replaces-older-event-name ()
  ;; A name from an older event can still be replaced by history.
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.member" :ts 500 :sender "@bob:s"
                                    :state-key "@bob:s"
                                    :content '((membership . "join") (displayname . "Bob5"))))
     t)
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob5"))))

(ert-deftest neoment-events-failed-fetch-lets-member-event-name ()
  (neoment-events-test
    (remhash "@dan:s" (neoment-client-display-names neoment--client))
    (neoment-test-with-http (lambda (_) '(:error (:status 404 :error "nope")))
      (neoment-events-fetch-display-name "@dan:s"))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.member" :ts 100 :sender "@dan:s"
                                    :state-key "@dan:s"
                                    :content '((membership . "join") (displayname . "Dan"))))
     t)
    (should (equal (neoment-display-name "@dan:s" "!r:s") "Dan"))))

(ert-deftest neoment-events-sync-applies-state-after-history ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.name" :ts 100 :state-key ""
                                    :content '((name . "Old"))))
     t)
    (neoment-events-handle room (neoment-test-event "m.room.name" :ts 2000 :state-key ""
                                                    :content '((name . "New"))))
    (should (equal (neoment-room-name room) "New"))))

;;;; 3.3 Message parsing

(ert-deftest neoment-events-message-content ()
  (neoment-events-test
    (should-not (neoment-events-handle room (neoment-test-event "m.room.message" :content '((msgtype . "m.text")))))
    (neoment-events-handle
     room (neoment-events-test-text
           "*hi*" :id "$1"
           :extra '((format . "org.matrix.custom.html") (formatted_body . "<em>hi</em>")
                    (m.mentions . ((user_ids "@me:s"))))))
    (let ((m (neoment-room-get-message room "$1")))
      (should (equal (neoment-message-content m) "*hi*"))
      (should (equal (neoment-message-formatted-content m) "<em>hi</em>"))
      (should (equal (neoment-message-mentions m) '("@me:s"))))
    (neoment-events-handle
     room (neoment-events-test-text "* x" :id "$2"
                                    :extra '((format . "org.matrix.custom.html")
                                             (formatted_body . "* "))))
    (should-not (neoment-message-formatted-content (neoment-room-get-message room "$2")))
    (neoment-test-set-member-name "!r:s" "@mod:s" "Mod")
    (neoment-events-handle
     room (neoment-events-test-text "gone" :id "$3"
                                    :unsigned '((redacted_because . ((sender . "@mod:s"))))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$3"))
                   "[Redacted by Mod]"))
    (neoment-events-handle
     room (neoment-events-test-text "gone" :id "$4" :sender "@x:s"
                                    :unsigned '((redacted_because . ((sender . "@x:s"))))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$4"))
                   "[Redacted]"))))

(ert-deftest neoment-events-redacted-no-attachment ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$img"
                              :content '((msgtype . "m.image") (body . "pic.png")
                                         (url . "mxc://s/abc"))
                              :unsigned '((redacted_because . ((sender . "@alice:s"))))))
    (let ((m (neoment-room-get-message room "$img")))
      (should (neoment-message-was-redacted m))
      (should-not (neoment-message-attachment m))
      (should (equal (neoment-message-content m) "[Redacted]")))))

(ert-deftest neoment-events-server-redacted-messages ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@mod:s" "Mod")
    ;; Redacted by a moderator: empty content, still shown.
    (should (neoment-events-handle
             room (neoment-test-event "m.room.message" :id "$a" :sender "@a:s"
                                      :unsigned '((redacted_because . ((sender . "@mod:s")))))))
    (let ((m (neoment-room-get-message room "$a")))
      (should (equal (neoment-message-content m) "[Redacted by Mod]"))
      (should (neoment-message-was-redacted m)))
    ;; Redacted by its author.
    (should (neoment-events-handle
             room (neoment-test-event "m.room.message" :id "$b" :sender "@a:s"
                                      :unsigned '((redacted_because . ((sender . "@a:s")))))))
    (let ((m (neoment-room-get-message room "$b")))
      (should (equal (neoment-message-content m) "[Redacted]"))
      (should (neoment-message-was-redacted m)))
    ;; Empty content without redaction: ignored.
    (should-not (neoment-events-handle
                 room (neoment-test-event "m.room.message" :id "$c" :sender "@a:s")))
    (should-not (neoment-room-get-message room "$c"))))

;; A message redacted before it arrived is neither unread nor activity.
(ert-deftest neoment-events-server-redacted-not-activity ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "a" :id "$a" :ts 10))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$r" :ts 20 :sender "@a:s"
                              :unsigned '((redacted_because . ((sender . "@mod:s"))))))
    (should (neoment-room-get-message room "$r"))
    (should (equal (neoment-events-test-activity-ids room) '("$a" "$a")))))

;; A redaction without a known redactor reads as plain [Redacted].
(ert-deftest neoment-events-server-redacted-unknown-redactor ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$r" :sender "@a:s"
                              :unsigned '((redacted_because . ((type . "m.room.redaction"))))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$r"))
                   "[Redacted]"))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$r2" :sender "@a:s"
                              :unsigned '((redacted_because . ((type . "m.room.redaction")
                                                               (content . ((reason . "spam"))))))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$r2"))
                   "[Redacted: spam]"))))

(ert-deftest neoment-events-redaction-text ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@mod:s" "Mod")
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" "@a:s" nil) "[Redacted]"))
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" "@a:s" "oops")
                   "[Redacted: oops]"))
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" "@mod:s" nil)
                   "[Redacted by Mod]"))
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" "@mod:s" "spam")
                   "[Redacted by Mod: spam]"))
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" "@a:s" "") "[Redacted]"))
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" "@mod:s" "")
                   "[Redacted by Mod]"))
    ;; An unknown redactor counts as the author.
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" nil nil) "[Redacted]"))
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" nil "spam")
                   "[Redacted: spam]"))
    ;; A non-string reason is ignored.
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" "@a:s" 42) "[Redacted]"))))

(ert-deftest neoment-events-server-redacted-with-reason ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@mod:s" "Mod")
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$r" :sender "@a:s"
                              :unsigned '((redacted_because
                                           . ((sender . "@mod:s")
                                              (content . ((reason . "spam"))))))))
    (let ((m (neoment-room-get-message room "$r")))
      (should (equal (neoment-message-content m) "[Redacted by Mod: spam]"))
      (should (equal (neoment-message-formatted-content m) "[Redacted by Mod: spam]")))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$o" :sender "@a:s"
                              :unsigned '((redacted_because
                                           . ((sender . "@a:s")
                                              (content . ((reason . "oops"))))))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$o"))
                   "[Redacted: oops]"))))

(ert-deftest neoment-events-live-redaction-by-moderator ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@mod:s" "Mod")
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "a" :id "$a" :ts 1 :sender "@a:s")
                (neoment-events-test-text "b" :id "$b" :ts 2 :sender "@a:s")
                (neoment-events-test-text "c" :id "$c" :ts 3 :sender "@a:s")))
    (neoment-events-handle
     room (neoment-test-event "m.room.redaction" :id "$x1" :ts 10 :sender "@mod:s"
                              :content '((redacts . "$a"))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$a"))
                   "[Redacted by Mod]"))
    (neoment-events-handle
     room (neoment-test-event "m.room.redaction" :id "$x2" :ts 11 :sender "@mod:s"
                              :content '((redacts . "$b") (reason . "spam"))))
    (let ((m (neoment-room-get-message room "$b")))
      (should (equal (neoment-message-content m) "[Redacted by Mod: spam]"))
      (should (equal (neoment-message-formatted-content m) "[Redacted by Mod: spam]")))
    ;; An empty reason by the author adds no suffix.
    (neoment-events-handle
     room (neoment-test-event "m.room.redaction" :id "$x3" :ts 12 :sender "@a:s"
                              :content '((redacts . "$c") (reason . ""))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$c"))
                   "[Redacted]"))))

(ert-deftest neoment-events-pending-redaction-by-moderator ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@mod:s" "Mod")
    (neoment-events-handle
     room (neoment-test-event "m.room.redaction" :id "$x" :ts 1 :sender "@mod:s"
                              :content '((redacts . "$a") (reason . "spam"))))
    (should (gethash "$a" (neoment-room-pending-events room)))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "a" :id "$a" :ts 2 :sender "@a:s")))
    (let ((m (neoment-room-get-message room "$a")))
      (should (equal (neoment-message-content m) "[Redacted by Mod: spam]"))
      (should (neoment-message-was-redacted m)))))

(ert-deftest neoment-events-server-redacted-history ()
  (neoment-events-test
    (should (neoment-events-handle
             room (neoment-test-event "m.room.message" :id "$h" :sender "@a:s"
                                      :unsigned '((redacted_because . ((sender . "@a:s")))))
             t))
    (let ((m (neoment-room-get-message room "$h")))
      (should (equal (neoment-message-content m) "[Redacted]"))
      (should (neoment-message-was-redacted m)))
    ;; A later redaction of the already redacted message is ignored.
    (should-not (neoment-events-handle
                 room (neoment-test-event "m.room.redaction" :id "$x" :ts 2000
                                          :content '((redacts . "$h") (reason . "spam")))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "[Redacted]"))))

(ert-deftest neoment-events-attachments ()
  (neoment-events-test
    (cl-flet ((att (msgtype content &optional type)
                (let ((id (format "$%s" (random 1000000))))
                  (neoment-events-handle
                   room (neoment-test-event (or type "m.room.message") :id id
                                            :content (append `((msgtype . ,msgtype) (body . "b"))
                                                             content)))
                  (neoment-message-attachment (neoment-room-get-message room id)))))
      (let ((img (att "m.image" '((url . "mxc://s/abc") (info . ((mimetype . "image/png") (w . 10) (h . 20)))))))
        (should (equal (plist-get img :url)
                       "https://hs.example/_matrix/client/v1/media/download/s/abc"))
        (should (equal (plist-get img :mxc-url) "mxc://s/abc"))
        (should (eq (plist-get img :type) 'image))
        (should (= (plist-get img :width) 10))
        (should (= (plist-get img :height) 20)))
      ;; An image keeps its thumbnail and a video its size, so an edit or
      ;; forward sends them again.
      (let ((img (att "m.image" '((url . "mxc://s/i")
                                  (info . ((thumbnail_url . "mxc://s/t")
                                           (thumbnail_info . ((w . 3) (h . 4)))))))))
        (should (equal (plist-get (plist-get img :thumbnail) :mxc-url) "mxc://s/t"))
        (should (= (plist-get (plist-get img :thumbnail) :width) 3)))
      (let ((video (att "m.video" '((url . "mxc://s/v") (info . ((w . 1280) (h . 720)))))))
        (should (= (plist-get video :width) 1280))
        (should (= (plist-get video :height) 720)))
      (dolist (size '("10" 0 -5 1.5))
        (let ((video (att "m.video" `((url . "mxc://s/v") (info . ((w . ,size) (h . ,size)))))))
          (should-not (plist-get video :width))
          (should-not (plist-get video :height))))
      (let ((file (att "m.file" '((url . "mxc://s/f") (filename . "a.pdf") (info . ((size . 1536)))))))
        (should (eq (plist-get file :type) 'file))
        (should (equal (plist-get file :filename) "a.pdf"))
        (should (= (plist-get file :size) 1536)))
      (let ((audio (att "m.audio" '((url . "mxc://s/a") (info . ((size . 1) (duration . 61000)))))))
        (should (= (plist-get audio :duration) 61000)))
      (let ((video (att "m.video" '((url . "mxc://s/v")
                                    (info . ((thumbnail_url . "mxc://s/t")
                                             (thumbnail_info . ((w . 1) (h . 2) (mimetype . "image/jpeg")))))))))
        (let ((thumb (plist-get video :thumbnail)))
          (should (equal (plist-get thumb :url)
                         "https://hs.example/_matrix/client/v1/media/download/s/t"))
          (should (= (plist-get thumb :width) 1))
          (should (= (plist-get thumb :height) 2))
          (should (equal (plist-get thumb :mimetype) "image/jpeg"))))
      (let ((loc (att "m.location" '((geo_uri . "geo:-23.5,46.6")))))
        (should (eq (plist-get loc :type) 'location))
        (should (equal (plist-get loc :url) "https://maps.google.com/?q=-23.5,46.6")))
      ;; Altitude and parameters after lat,lon are ignored.
      (should (equal (plist-get (att "m.location" '((geo_uri . "geo:1.5,-2,30;u=10")))
                                :url)
                     "https://maps.google.com/?q=1.5,-2"))
      ;; A location depends on a geo:lat,lon geo_uri, never on url.
      (should-not (att "m.location" '((url . "mxc://s/l"))))
      (dolist (geo '(5 "" "foo" "geo:" "geo:-,-" "geo:1.,2" "xgeo:1,2" "geo:1,2x"))
        (should-not (att "m.location" `((geo_uri . ,geo)))))
      (let ((sticker (att nil '((url . "mxc://s/st")) "m.sticker")))
        (should (eq (plist-get sticker :type) 'image)))
      (should-not (att "m.image" nil))
      ;; A sender-chosen https URL is not media.
      (let ((other (att "m.image" '((url . "https://evil.example/x.png")))))
        (should-not (plist-get other :url))
        (should-not (plist-get other :mxc-url))))))

(ert-deftest neoment-events-attachment-thumbnails ()
  (neoment-events-test
    (let ((n 0))
      (cl-flet ((thumb (msgtype content)
                  (let ((id (format "$thumb%d" (cl-incf n))))
                    (neoment-events-handle
                     room (neoment-test-event "m.room.message" :id id
                                              :content (append `((msgtype . ,msgtype) (body . "b"))
                                                               content)))
                    (plist-get (neoment-message-attachment (neoment-room-get-message room id))
                               :thumbnail))))
        ;; Video thumbnail without thumbnail_info.
        (let ((th (thumb "m.video" '((url . "mxc://s/v")
                                     (info . ((thumbnail_url . "mxc://s/t")))))))
          (should th)
          (should (equal (plist-get th :url)
                         "https://hs.example/_matrix/client/v1/media/download/s/t"))
          (should (equal (plist-get th :mxc-url) "mxc://s/t"))
          (should-not (plist-get th :width))
          (should-not (plist-get th :height))
          (should-not (plist-get th :mimetype)))
        ;; Location thumbnail without thumbnail_info.
        (let ((th (thumb "m.location" '((geo_uri . "geo:1,2")
                                        (info . ((thumbnail_url . "mxc://s/t")))))))
          (should (equal (plist-get th :mxc-url) "mxc://s/t")))
        ;; Malformed thumbnail_info: not an object, or with bad w/h types.
        (dolist (ti '("x" 5 ((w . "1") (h . nil) (mimetype . 3))))
          (let ((th (thumb "m.video" `((url . "mxc://s/v")
                                       (info . ((thumbnail_url . "mxc://s/t")
                                                (thumbnail_info . ,ti)))))))
            (should (equal (plist-get th :mxc-url) "mxc://s/t"))
            (should-not (plist-get th :width))
            (should-not (plist-get th :height))
            (should-not (plist-get th :mimetype))))
        ;; Sizes from thumbnail_info.
        (let ((th (thumb "m.video" '((url . "mxc://s/v")
                                     (info . ((thumbnail_url . "mxc://s/t")
                                              (thumbnail_info . ((w . 1) (h . 2)
                                                                 (mimetype . "image/jpeg")))))))))
          (should (equal (plist-get th :width) 1))
          (should (equal (plist-get th :height) 2))
          (should (equal (plist-get th :mimetype) "image/jpeg")))
        ;; Sizes that are not positive integers are dropped.
        (dolist (size '(0 -5 1.5))
          (let ((th (thumb "m.video" `((url . "mxc://s/v")
                                       (info . ((thumbnail_url . "mxc://s/t")
                                                (thumbnail_info . ((w . ,size) (h . ,size)))))))))
            (should (equal (plist-get th :mxc-url) "mxc://s/t"))
            (should-not (plist-get th :width))
            (should-not (plist-get th :height))))
        ;; An info that is not an object gives no thumbnail and no error.
        (dolist (info '("x" 5 t))
          (should-not (thumb "m.location" `((geo_uri . "geo:1,2") (info . ,info))))
          (should-not (neoment-events--thumbnail `((msgtype . "m.video") (url . "mxc://s/v")
                                                   (info . ,info)))))
        ;; No thumbnail without an mxc thumbnail_url.
        (dolist (url '(nil "https://s/t" 5 "mxc://"))
          (should-not (thumb "m.video" `((url . "mxc://s/v")
                                         (info . ((thumbnail_url . ,url)
                                                  (thumbnail_info . ((w . 1) (h . 2)))))))))))))

;; Issue #67: a malformed `info' or `info' field never signals.
(ert-deftest neoment-events-attachment-malformed-info ()
  (neoment-events-test
    (let ((counter 0))
      (cl-flet ((att (msgtype content &optional type)
                  (let ((id (format "$%d" (cl-incf counter))))
                    (neoment-events-handle
                     room (neoment-test-event (or type "m.room.message") :id id
                                              :content (append `((msgtype . ,msgtype) (body . "b"))
                                                               content)))
                    (neoment-message-attachment (neoment-room-get-message room id)))))
        ;; An info that is not an object is treated as absent.
        (dolist (info '("x" 5 t ("a") :false))
          (dolist (msgtype '("m.image" "m.file" "m.audio" "m.video"))
            (let ((a (att msgtype `((url . "mxc://s/m") (info . ,info)))))
              (should (equal (plist-get a :mxc-url) "mxc://s/m"))
              (dolist (field '(:mimetype :width :height :size :duration))
                (should-not (plist-get a field))))))
        (let ((sticker (att nil '((url . "mxc://s/st") (info . "x")) "m.sticker")))
          (should (eq (plist-get sticker :type) 'image))
          (should (equal (plist-get sticker :mxc-url) "mxc://s/st"))
          (dolist (field '(:mimetype :width :height))
            (should-not (plist-get sticker field))))
        ;; Image sizes that are not positive integers are dropped.
        (dolist (size '("10" :false nil 0 -5 1.5))
          (let ((img (att "m.image" `((url . "mxc://s/i") (info . ((w . ,size) (h . ,size)))))))
            (should (equal (plist-get img :mxc-url) "mxc://s/i"))
            (should-not (plist-get img :width))
            (should-not (plist-get img :height))))
        ;; Sizes and durations that are not non-negative integers are dropped.
        (dolist (value '("1" -1 1.5 :false))
          (dolist (msgtype '("m.audio" "m.video"))
            (let ((a (att msgtype `((url . "mxc://s/a")
                                    (info . ((size . ,value) (duration . ,value)))))))
              (should (equal (plist-get a :mxc-url) "mxc://s/a"))
              (should-not (plist-get a :size))
              (should-not (plist-get a :duration))))
          (let ((f (att "m.file" `((url . "mxc://s/f") (info . ((size . ,value)))))))
            (should (equal (plist-get f :mxc-url) "mxc://s/f"))
            (should-not (plist-get f :size))))
        ;; Image sizes that are not non-negative integers are dropped.
        (dolist (value '("1" -1 1.5 :false))
          (let ((img (att "m.image" `((url . "mxc://s/i") (info . ((size . ,value)))))))
            (should (equal (plist-get img :mxc-url) "mxc://s/i"))
            (should-not (plist-get img :size))))
        (let ((img (att "m.image" '((url . "mxc://s/i") (info . ((size . 0)))))))
          (should (eql (plist-get img :size) 0)))
        ;; File sizes that are non-negative integers are kept.
        (dolist (value '(0 42))
          (let ((f (att "m.file" `((url . "mxc://s/f") (info . ((size . ,value)))))))
            (should (eql (plist-get f :size) value))))
        ;; Zero size and duration are kept.
        (let ((a (att "m.audio" '((url . "mxc://s/a") (info . ((size . 0) (duration . 0)))))))
          (should (eql (plist-get a :size) 0))
          (should (eql (plist-get a :duration) 0)))
        ;; A mimetype that is not a string is dropped.
        (dolist (mimetype '(3 :false ((a . 1))))
          (let ((f (att "m.file" `((url . "mxc://s/f") (info . ((mimetype . ,mimetype)))))))
            (should (equal (plist-get f :mxc-url) "mxc://s/f"))
            (should-not (plist-get f :mimetype))))))))

(ert-deftest neoment-events-attachment-image-and-sticker-size ()
  "An image or sticker keeps a valid `info.size' (issue #132)."
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$img"
                              :content '((msgtype . "m.image") (body . "b")
                                         (url . "mxc://s/i")
                                         (info . ((mimetype . "image/png") (w . 10)
                                                  (h . 20) (size . 300))))))
    (let ((img (neoment-message-attachment (neoment-room-get-message room "$img"))))
      (should (equal (plist-get img :mimetype) "image/png"))
      (should (eql (plist-get img :width) 10))
      (should (eql (plist-get img :height) 20))
      (should (eql (plist-get img :size) 300)))
    (neoment-events-handle
     room (neoment-test-event "m.sticker" :id "$st"
                              :content '((body . "b") (url . "mxc://s/st")
                                         (info . ((size . 42))))))
    (let ((st (neoment-message-attachment (neoment-room-get-message room "$st"))))
      (should (eq (plist-get st :type) 'image))
      (should (eql (plist-get st :size) 42)))))

(ert-deftest neoment-events-edit-malformed-info ()
  (neoment-events-test
    (neoment-events-handle-multiple room (list (neoment-events-test-notice "$n" :ts 1)))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$e" "$n" "m.image" '((url . "mxc://s/e") (info . "x")) 2)))
    (let ((att (neoment-message-attachment (neoment-room-get-message room "$n"))))
      (should (eq (plist-get att :type) 'image))
      (should (equal (plist-get att :mxc-url) "mxc://s/e"))
      (dolist (field '(:mimetype :width :height))
        (should-not (plist-get att field))))))

;; Issue #33: `mxc-p' and `mxc-to-url' share one definition of an mxc URI.
(ert-deftest neoment-events-mxc-uri ()
  (should (neoment-events-mxc-p "mxc://s/abc"))
  (should (equal (neoment-events-mxc-to-url "mxc://s/abc" "https://hs.example")
                 "https://hs.example/_matrix/client/v1/media/download/s/abc"))
  (dolist (url '("mxc://s/" "mxc://s/?x" "mxc://s/#a" "mxc://s/abc?x" "mxc://s/a/b"
                 "mxc:///abc" "https://s/abc" nil 5))
    (should-not (neoment-events-mxc-p url))
    (should-not (neoment-events-mxc-to-url url "https://hs.example"))))

;; Only the Matrix spec grammar reaches the authenticated request URL.
(ert-deftest neoment-events-mxc-uri-grammar ()
  (pcase-dolist (`(,mxc . ,path)
                 '(("mxc://s.example:8448/abc" . "s.example%3A8448/abc")
                   ("mxc://[::1]:8448/abc" . "%5B%3A%3A1%5D%3A8448/abc")
                   ("mxc://[2001:db8::1]/abc" . "%5B2001%3Adb8%3A%3A1%5D/abc")
                   ("mxc://1.2.3.4/a_b-C9" . "1.2.3.4/a_b-C9")))
    (should (neoment-events-mxc-p mxc))
    (should (equal (neoment-events-mxc-to-url mxc "https://hs.example")
                   (concat "https://hs.example/_matrix/client/v1/media/download/"
                           path))))
  (dolist (url '("mxc://s/a\nHost: evil" "mxc://s\r\nX: y/abc" "mxc://s/a b"
                 "mxc://s x/abc" "mxc://s/\u00e9" "mxc://\u00e9.example/abc"
                 "mxc://s/a%2Fb" "mxc://s%2F/abc" "mxc://../.." "mxc://./x"
                 "mxc://../x" "mxc://s/.." "mxc://s/." "mxc://s/a.b"
                 "mxc://s:/abc" "mxc://s:123456/abc" "mxc://[]/abc"
                 "mxc://[::1/abc" "mxc://s/abc\n"))
    (should-not (neoment-events-mxc-p url))
    (should-not (neoment-events-mxc-to-url url "https://hs.example"))))

(ert-deftest neoment-events-mxc-to-url-without-client ()
  (let ((neoment--client nil))
    (should (neoment-events-mxc-p "mxc://s/abc"))
    (should-not (neoment-events-mxc-to-url "mxc://s/abc"))))

(ert-deftest neoment-events-malformed-mxc-attachment ()
  (neoment-events-test
    (cl-flet ((att (id msgtype content)
                (neoment-events-handle
                 room (neoment-test-event "m.room.message" :id id
                                          :content (append `((msgtype . ,msgtype) (body . "b"))
                                                           content)))
                (neoment-message-attachment (neoment-room-get-message room id))))
      ;; A malformed thumbnail_url gives no thumbnail, not one without a url.
      (let ((video (att "$v" "m.video" '((url . "mxc://s/v")
                                         (info . ((thumbnail_url . "mxc://s/?x")
                                                  (thumbnail_info . ((w . 1) (h . 2)))))))))
        (should (plist-get video :url))
        (should-not (plist-get video :thumbnail)))
      ;; A malformed url gives no attachment.
      (should-not (att "$i" "m.image" '((url . "mxc://s/#a")))))))

(ert-deftest neoment-events-threads ()
  (neoment-events-test
    ;; The root and the live reply arrive in separate batches.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "root" :id "$r" :ts 1
                 :unsigned '((m.relations . ((m.thread . ((count . 2)))))))))
    (should (= (neoment-message-thread-replies-count (neoment-room-get-message room "$r")) 2))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "reply" :id "$t1" :ts 2
                 :extra '((m.relates_to . ((rel_type . "m.thread") (event_id . "$r")
                                           (is_falling_back . t)
                                           (m.in_reply_to . ((event_id . "$r")))))))))
    (let ((reply (neoment-room-get-message room "$t1")))
      (should (equal (neoment-message-thread-root-id reply) "$r"))
      (should-not (neoment-message-replying-to reply)))
    (should (= (neoment-message-thread-replies-count (neoment-room-get-message room "$r")) 3))
    ;; The thread fallback does not fetch the replied event.
    (should-not (seq-find (lambda (u) (string-search "/event/" u)) (neoment-test-request-urls)))))

(ert-deftest neoment-events-thread-ignored-reply-not-counted ()
  (neoment-events-test
    (neoment-events-handle-multiple room (list (neoment-events-test-thread-root "$r" 1 1)))
    (neoment-client-set-ignored-users '("@bob:s"))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "reply" :id "$t1" :ts 2 :sender "@bob:s"
                 :extra '((m.relates_to . ((rel_type . "m.thread") (event_id . "$r")))))))
    (should (= (neoment-message-thread-replies-count (neoment-room-get-message room "$r")) 1))
    ;; Another user's reply still counts.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "reply" :id "$t2" :ts 3 :sender "@alice:s"
                 :extra '((m.relates_to . ((rel_type . "m.thread") (event_id . "$r")))))))
    (should (= (neoment-message-thread-replies-count (neoment-room-get-message room "$r")) 2))))

(defun neoment-events-test-thread-root (id count ts)
  "Return a thread root event ID whose server count is COUNT, at TS."
  (neoment-events-test-text "root" :id id :ts ts
                            :unsigned `((m.relations . ((m.thread . ((count . ,count))))))))

(defun neoment-events-test-thread-reply (id root ts)
  "Return a thread reply event ID in thread ROOT at TS."
  (neoment-events-test-text
   "reply" :id id :ts ts
   :extra `((m.relates_to . ((rel_type . "m.thread") (event_id . ,root)
                             (is_falling_back . t)
                             (m.in_reply_to . ((event_id . ,root))))))))

(defun neoment-events-test-thread-count (room id)
  "Return the thread replies count of message ID in ROOM."
  (neoment-message-thread-replies-count (neoment-room-get-message room id)))

(ert-deftest neoment-events-thread-same-batch-not-double-counted ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-thread-reply "$t2" "$r" 3)
                (neoment-events-test-thread-root "$r" 2 1)
                (neoment-events-test-thread-reply "$t1" "$r" 2)))
    (should (= (neoment-events-test-thread-count room "$r") 2))))

(ert-deftest neoment-events-thread-history-not-double-counted ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-thread-root "$r" 2 1)
                (neoment-events-test-thread-reply "$t1" "$r" 2)
                (neoment-events-test-thread-reply "$t2" "$r" 3))
     t)
    (should (= (neoment-events-test-thread-count room "$r") 2)))
  ;; Replies from a newer page, then the root from an older page.
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-thread-reply "$t1" "$r" 2)
                (neoment-events-test-thread-reply "$t2" "$r" 3))
     t)
    (neoment-events-handle-multiple
     room (list (neoment-events-test-thread-root "$r" 2 1)) t)
    (should (= (neoment-events-test-thread-count room "$r") 2))))

(ert-deftest neoment-events-thread-history-root-then-live-reply ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-thread-root "$r" 2 1)
                (neoment-events-test-thread-reply "$t1" "$r" 2))
     t)
    (neoment-events-handle-multiple
     room (list (neoment-events-test-thread-reply "$t2" "$r" 3)))
    (should (= (neoment-events-test-thread-count room "$r") 3))))

(ert-deftest neoment-events-thread-root-with-zero-server-count ()
  ;; A server count of 0 is treated as no count: replies count locally.
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-thread-root "$r" 0 1)
                (neoment-events-test-thread-reply "$t1" "$r" 2)
                (neoment-events-test-thread-reply "$t2" "$r" 3)))
    (should (= (neoment-events-test-thread-count room "$r") 2))))

(ert-deftest neoment-events-thread-edited-root-not-double-counted ()
  ;; A bundled edit changes the root's id; the batch set still matches.
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "root" :id "$r" :ts 1
                 :unsigned `((m.relations
                              . ((m.thread . ((count . 2)))
                                 (m.replace . ,(neoment-events-test-edit
                                                "$re" "$r" "root!" 5))))))
                (neoment-events-test-thread-reply "$t1" "$r" 2)
                (neoment-events-test-thread-reply "$t2" "$r" 3)))
    (should (equal (neoment-message-content (neoment-room-get-message room "$r"))
                   "root!"))
    (should (= (neoment-events-test-thread-count room "$r") 2))))

(ert-deftest neoment-events-thread-root-without-server-count ()
  ;; A server that omits the thread aggregation: replies are counted locally.
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "root" :id "$r" :ts 1)
                (neoment-events-test-thread-reply "$t1" "$r" 2)
                (neoment-events-test-thread-reply "$t2" "$r" 3)))
    (should (= (neoment-events-test-thread-count room "$r") 2)))
  ;; An aggregation without a count does not block local counting.
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "root" :id "$r" :ts 1
                 :unsigned '((m.relations . ((m.thread . ((latest_event . nil)))))))
                (neoment-events-test-thread-reply "$t1" "$r" 2)
                (neoment-events-test-thread-reply "$t2" "$r" 3)))
    (should (= (neoment-events-test-thread-count room "$r") 2))))

;;;; 3.4 Edits, redactions and reactions

(defun neoment-events-test-edit (id target body ts &optional sender)
  "Return an edit event ID of TARGET to BODY at TS by SENDER (default @alice:s)."
  (neoment-events-test-text (concat "* " body) :id id :ts ts
                            :sender (or sender "@alice:s")
                            :extra `((m.new_content . ((msgtype . "m.text") (body . ,body)))
                                     (m.relates_to . ((rel_type . "m.replace")
                                                      (event_id . ,target))))))

(ert-deftest neoment-events-edits ()
  (neoment-events-test
    (neoment-events-handle-multiple room (list (neoment-events-test-text "v1" :id "$m" :ts 1)))
    (neoment-events-handle-multiple room (list (neoment-events-test-edit "$e2" "$m" "v200" 200)))
    (let ((m (neoment-room-get-message room "$m")))
      (should (equal (neoment-message-content m) "v200"))
      (should (equal (neoment-message-id m) "$e2"))
      (should (equal (neoment-message-edit-data m) '(:id "$m" :timestamp 200)))
      (should (equal (neoment-message-effective-id m) "$m")))
    ;; The edited message stays stored under its original id.
    (should (equal (hash-table-keys (neoment-room-messages room)) '("$m")))
    (should-not (neoment-room-get-message room "$e2"))
    (neoment-events-handle-multiple room (list (neoment-events-test-edit "$e1" "$m" "v100" 100)))
    (should (equal (neoment-message-content (neoment-room-get-message room "$m")) "v200"))
    ;; Edit before target is pending.
    (neoment-events-handle-multiple room (list (neoment-events-test-edit "$e3" "$later" "new" 300)))
    (should (gethash "$later" (neoment-room-pending-events room)))
    (neoment-events-handle-multiple room (list (neoment-events-test-text "old" :id "$later" :ts 250)))
    (should (equal (neoment-message-content (neoment-room-get-message room "$later")) "new"))
    ;; Embedded edit.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "orig" :id "$emb" :ts 400
                 :unsigned `((m.relations . ((m.replace . ,(neoment-events-test-edit "$embe" "$emb" "fixed" 401))))))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$emb")) "fixed"))))

(defun neoment-events-test-mentions-edit (id target mentions ts &optional sender top)
  "Return edit ID of TARGET at TS whose `m.new_content' mentions MENTIONS.
A nil MENTIONS leaves `m.mentions' out.  TOP is the edit's top-level
`m.mentions' user ids.  SENDER defaults to @alice:s."
  (neoment-events-test-text
   "* b" :id id :ts ts :sender (or sender "@alice:s")
   :extra `((m.new_content
             . ((msgtype . "m.text") (body . "b")
                ,@(and mentions `((m.mentions . ((user_ids . ,mentions)))))))
            ,@(and top `((m.mentions . ((user_ids . ,top)))))
            (m.relates_to . ((rel_type . "m.replace") (event_id . ,target))))))

(defun neoment-events-test-mentioning (id mentions &rest props)
  "Return a text message ID from @alice:s mentioning MENTIONS, with PROPS."
  (apply #'neoment-events-test-text "hi" :id id
         :extra `((m.mentions . ((user_ids . ,mentions))))
         props))

(ert-deftest neoment-events-edit-mentions ()
  (neoment-events-test
    ;; An edit adds a mention.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hi" :id "$a" :ts 1)
                (neoment-events-test-mentions-edit "$ae" "$a" '("@me:s") 2)))
    (should (equal (neoment-message-mentions (neoment-room-get-message room "$a"))
                   '("@me:s")))
    ;; An edit without `m.mentions' removes them.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-mentioning "$r" '("@me:s") :ts 3)
                (neoment-events-test-mentions-edit "$re" "$r" nil 4)))
    (should-not (neoment-message-mentions (neoment-room-get-message room "$r")))
    ;; The top-level `m.mentions' of the edit is not used.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-mentioning "$t" '("@bob:s") :ts 5)
                (neoment-events-test-mentions-edit
                 "$te" "$t" '("@bob:s" "@carol:s") 6 nil '("@carol:s"))))
    (should (equal (neoment-message-mentions (neoment-room-get-message room "$t"))
                   '("@bob:s" "@carol:s")))))

(ert-deftest neoment-events-edit-mentions-pending-and-embedded ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-mentions-edit "$pe" "$p" '("@me:s") 2)))
    (neoment-events-handle-multiple room (list (neoment-events-test-text "hi" :id "$p" :ts 1)))
    (should (equal (neoment-message-mentions (neoment-room-get-message room "$p"))
                   '("@me:s")))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "hi" :id "$emb" :ts 10
                 :unsigned `((m.relations
                              . ((m.replace
                                  . ,(neoment-events-test-mentions-edit
                                      "$embe" "$emb" '("@me:s") 11))))))))
    (should (equal (neoment-message-mentions (neoment-room-get-message room "$emb"))
                   '("@me:s")))))

(ert-deftest neoment-events-older-edit-keeps-mentions ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hi" :id "$m" :ts 1)
                (neoment-events-test-mentions-edit "$e2" "$m" '("@bob:s") 200)))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-mentions-edit "$e1" "$m" '("@carol:s") 100)))
    (should (equal (neoment-message-mentions (neoment-room-get-message room "$m"))
                   '("@bob:s")))))

(defconst neoment-events-test-malformed-mentions
  '((5 . nil) (t . nil) (:false . nil) ("@me:s" . nil)
    (("@me:s" 5 nil (x) t "@bob:s") . ("@me:s" "@bob:s")))
  "Malformed `m.mentions.user_ids' values and the mentions they give.")

(ert-deftest neoment-events-malformed-mentions ()
  (neoment-events-test
    (let ((n 0))
      (pcase-dolist (`(,ids . ,expected) neoment-events-test-malformed-mentions)
        (let ((id (format "$m%d" (cl-incf n)))
              (edited (format "$e%d" n)))
          ;; A plain message.
          (neoment-events-handle-multiple
           room (list (neoment-events-test-mentioning id ids :ts n)))
          (should (equal (neoment-message-mentions (neoment-room-get-message room id))
                         expected))
          ;; A live edit.
          (neoment-events-handle-multiple
           room (list (neoment-events-test-text "hi" :id edited :ts n)))
          (neoment-events-handle-multiple
           room (list (neoment-events-test-mentions-edit
                       (concat edited "e") edited ids (+ n 100))))
          (let ((m (neoment-room-get-message room edited)))
            (should (equal (neoment-message-content m) "b"))
            (should (equal (neoment-message-mentions m) expected))))))))

(ert-deftest neoment-events-mentions-fresh-list ()
  (let* ((ids (list "@me:s"))
         (mentions (neoment-events--mentions `((m.mentions . ((user_ids . ,ids)))))))
    (should (equal mentions '("@me:s")))
    (should-not (eq mentions ids))))

(ert-deftest neoment-events-stray-new-content-ignored ()
  (neoment-events-test
    (dolist (relates '(nil ((rel_type . "m.thread") (event_id . "$root"))))
      (let ((id (if relates "$th" "$s")))
        (neoment-events-handle
         room (neoment-test-event
               "m.room.message" :id id :ts 1
               :content `((msgtype . "m.image") (body . "pic") (url . "mxc://s/img")
                          (m.mentions . ((user_ids "@bob:s")))
                          (m.new_content
                           . ((msgtype . "m.image") (body . "other")
                              (url . "mxc://s/other")
                              (m.mentions . ((user_ids "@carol:s")))))
                          ,@(and relates `((m.relates_to . ,relates))))))
        (let ((m (neoment-room-get-message room id)))
          (should (equal (neoment-message-content m) "pic"))
          (should (equal (neoment-message-mentions m) '("@bob:s")))
          (should (equal (plist-get (neoment-message-attachment m) :mxc-url)
                         "mxc://s/img")))))))

(defun neoment-events-test-attachment-edit (id target msgtype fields ts &optional sender)
  "Return edit ID of TARGET whose new content has MSGTYPE and FIELDS."
  (neoment-events-test-text
   "* b" :id id :ts ts :sender (or sender "@alice:s")
   :extra `((m.new_content . ((msgtype . ,msgtype) (body . "b") ,@fields))
            (m.relates_to . ((rel_type . "m.replace") (event_id . ,target))))))

(defconst neoment-events-test-video-fields
  '((url . "mxc://s/vid") (filename . "video.mp4")
    (info . ((duration . 12000) (size . 2726771) (w . 480) (h . 864)
             (mimetype . "video/mp4"))))
  "Fields of a video `m.new_content'.")

(defun neoment-events-test-notice (id &rest props)
  "Return an `m.notice' event ID from @alice:s, with PROPS."
  (apply #'neoment-test-event "m.room.message" :id id
         :content '((msgtype . "m.notice") (body . "Decrypting failed"))
         props))

(defun neoment-events-test-should-be-video (message)
  "Check that MESSAGE has the video attachment of the test fields."
  (let ((att (neoment-message-attachment message)))
    (should (eq (plist-get att :type) 'video))
    (should (equal (plist-get att :mxc-url) "mxc://s/vid"))
    (should (= (plist-get att :duration) 12000))
    (should (= (plist-get att :size) 2726771))
    (should (equal (plist-get att :mimetype) "video/mp4"))))

(ert-deftest neoment-events-location-without-url ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$l" :ts 1
                              :content '((msgtype . "m.location") (body . "here")
                                         (geo_uri . "geo:1.5,2.5"))))
    (let ((att (neoment-message-attachment (neoment-room-get-message room "$l"))))
      (should (eq (plist-get att :type) 'location))
      (should (equal (plist-get att :url) "https://maps.google.com/?q=1.5,2.5")))))

(ert-deftest neoment-events-edit-adds-video ()
  (neoment-events-test
    (neoment-events-handle-multiple room (list (neoment-events-test-notice "$n" :ts 1)))
    (should-not (neoment-message-attachment (neoment-room-get-message room "$n")))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$e" "$n" "m.video" neoment-events-test-video-fields 2)))
    (let ((m (neoment-room-get-message room "$n")))
      (neoment-events-test-should-be-video m)
      (should (equal (neoment-message-content m) "b")))))

(ert-deftest neoment-events-edit-adds-video-pending ()
  (neoment-events-test
    ;; Edit first, then the notice.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$pe" "$p" "m.video" neoment-events-test-video-fields 2)))
    (neoment-events-handle-multiple room (list (neoment-events-test-notice "$p" :ts 1)))
    (let ((m (neoment-room-get-message room "$p")))
      (neoment-events-test-should-be-video m)
      (should (equal (neoment-message-id m) "$pe"))
      (should (equal (plist-get (neoment-message-edit-data m) :id) "$p")))))

(ert-deftest neoment-events-edit-adds-video-embedded ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-notice
                 "$emb" :ts 10
                 :unsigned `((m.relations
                              . ((m.replace
                                  . ,(neoment-events-test-attachment-edit
                                      "$embe" "$emb" "m.video"
                                      neoment-events-test-video-fields 11))))))))
    (neoment-events-test-should-be-video (neoment-room-get-message room "$emb"))))

(ert-deftest neoment-events-edit-attachment-keep-and-location ()
  (neoment-events-test
    ;; A text edit keeps the image.
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$i" :ts 1
                              :content '((msgtype . "m.image") (body . "pic")
                                         (url . "mxc://s/img"))))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-edit "$ie" "$i" "caption" 2)))
    (let ((m (neoment-room-get-message room "$i")))
      (should (equal (neoment-message-content m) "caption"))
      (should (eq (plist-get (neoment-message-attachment m) :type) 'image))
      (should (equal (plist-get (neoment-message-attachment m) :mxc-url)
                     "mxc://s/img")))
    ;; A text message edited into a location.
    (neoment-events-handle-multiple room (list (neoment-events-test-text "hi" :id "$t" :ts 3)))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$le" "$t" "m.location" '((geo_uri . "geo:1.5,2.5")) 4)))
    (let ((att (neoment-message-attachment (neoment-room-get-message room "$t"))))
      (should (eq (plist-get att :type) 'location))
      (should (equal (plist-get att :url) "https://maps.google.com/?q=1.5,2.5")))
    ;; Edits with an unusable geo_uri are applied but keep the working location.
    (pcase-dolist (`(,id ,geo ,ts) '(("$le2" 5 5) ("$le3" "" 6) ("$le4" "foo" 7)))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-attachment-edit
                   id "$t" "m.location" `((geo_uri . ,geo)) ts)))
      (let ((m (neoment-room-get-message room "$t")))
        (should (equal (plist-get (neoment-message-edit-data m) :timestamp) ts))
        (should (equal (plist-get (neoment-message-attachment m) :url)
                       "https://maps.google.com/?q=1.5,2.5"))))))

(ert-deftest neoment-events-edit-replaces-attachment ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$i" :ts 1
                              :content '((msgtype . "m.image") (body . "pic")
                                         (url . "mxc://s/img"))))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$e1" "$i" "m.video" neoment-events-test-video-fields 2)))
    (neoment-events-test-should-be-video (neoment-room-get-message room "$i"))
    ;; Another video with different info replaces the first.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$e2" "$i" "m.video"
                 '((url . "mxc://s/vid2")
                   (info . ((duration . 500) (size . 10) (mimetype . "video/webm"))))
                 3)))
    (let ((att (neoment-message-attachment (neoment-room-get-message room "$i"))))
      (should (equal (plist-get att :mxc-url) "mxc://s/vid2"))
      (should (= (plist-get att :duration) 500))
      (should (equal (plist-get att :mimetype) "video/webm")))))

(ert-deftest neoment-events-composed-attachment-edit ()
  ;; An edit built by `neoment-compose-message-content' with an
  ;; attachment replaces the caption and the attachment (issue #73).
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$i" :ts 1 :sender "@me:s"
                              :content '((msgtype . "m.image") (body . "pic")
                                         (url . "mxc://s/img"))))
    (neoment-events-handle-multiple
     room (list (neoment-test-event
                 "m.room.message" :id "$e" :ts 2 :sender "@me:s"
                 :content (neoment-compose-message-content
                           "new caption" :replace "$i"
                           :attachment '(:filename "r.pdf" :url "mxc://s/f"
                                                   :mimetype "application/pdf"
                                                   :size 10)))))
    (let* ((m (neoment-room-get-message room "$i"))
           (att (neoment-message-attachment m)))
      (should (equal (neoment-message-content m) "new caption"))
      (should (equal (plist-get att :mxc-url) "mxc://s/f"))
      (should (equal (plist-get att :filename) "r.pdf")))))

(ert-deftest neoment-events-edit-unusable-attachment-keeps-old ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$i" :ts 1
                              :content '((msgtype . "m.image") (body . "pic")
                                         (url . "mxc://s/img"))))
    (dolist (fields '(((url . "")) ((url . "https://x/y")) ((file . ((url . "mxc://s/enc"))))))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-attachment-edit
                   (format "$e%S" fields) "$i" "m.image" fields
                   (+ 10 (random 1000))))))
    (should (equal (plist-get (neoment-message-attachment
                               (neoment-room-get-message room "$i"))
                              :mxc-url)
                   "mxc://s/img"))))

(ert-deftest neoment-events-edit-attachment-stale-ignored ()
  (neoment-events-test
    (neoment-events-handle-multiple room (list (neoment-events-test-notice "$n" :ts 1)))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-edit "$e1" "$n" "newer" 10)))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$e2" "$n" "m.video" neoment-events-test-video-fields 5)))
    (let ((m (neoment-room-get-message room "$n")))
      (should-not (neoment-message-attachment m))
      (should (equal (neoment-message-content m) "newer")))))

(ert-deftest neoment-events-edit-attachment-state-ignored ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.topic" :id "$s" :ts 1 :state-key ""
                              :content '((topic . "t"))))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$e" "$s" "m.video" neoment-events-test-video-fields 2)))
    (let ((m (neoment-room-get-message room "$s")))
      (when m (should-not (neoment-message-attachment m))))))

(ert-deftest neoment-events-edit-attachment-ignored ()
  (neoment-events-test
    ;; Edit from another sender.
    (neoment-events-handle-multiple room (list (neoment-events-test-text "hello" :id "$m" :ts 1)))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$e" "$m" "m.video" neoment-events-test-video-fields 2 "@mallory:s")))
    (should-not (neoment-message-attachment (neoment-room-get-message room "$m")))
    ;; Edit of a redacted message.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "gone" :id "$r" :ts 3
                 :unsigned '((redacted_because . ((sender . "@alice:s")))))))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$re" "$r" "m.video" neoment-events-test-video-fields 4)))
    (should-not (neoment-message-attachment (neoment-room-get-message room "$r")))))

(ert-deftest neoment-events-same-sender-p ()
  (should (neoment-events--same-sender-p "@a:s" "@a:s"))
  (should-not (neoment-events--same-sender-p "@a:s" "@b:s"))
  (should-not (neoment-events--same-sender-p nil nil)))

(ert-deftest neoment-events-edits-foreign-sender ()
  (neoment-events-test
    ;; Live edit from another sender.
    (neoment-events-handle-multiple room (list (neoment-events-test-text "hello" :id "$m" :ts 1)))
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-events-test-edit "$e" "$m" "hacked" 2 "@mallory:s"))))
    (let ((m (neoment-room-get-message room "$m")))
      (should (equal (neoment-message-content m) "hello"))
      (should (equal (neoment-message-id m) "$m"))
      (should-not (neoment-message-edit-data m)))
    ;; Pending edit from another sender is dropped when the target arrives.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-edit "$pe" "$later" "hacked" 20 "@mallory:s")))
    (should (gethash "$later" (neoment-room-pending-events room)))
    (neoment-events-handle-multiple room (list (neoment-events-test-text "orig" :id "$later" :ts 10)))
    (should (equal (neoment-message-content (neoment-room-get-message room "$later")) "orig"))
    (should-not (gethash "$later" (neoment-room-pending-events room)))
    ;; Embedded edit from another sender.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text
                 "orig" :id "$emb" :ts 30
                 :unsigned `((m.relations
                              . ((m.replace . ,(neoment-events-test-edit
                                                "$embe" "$emb" "hacked" 31 "@mallory:s"))))))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$emb")) "orig"))))

(ert-deftest neoment-events-edits-state-target ()
  (neoment-events-test
    (let ((member (neoment-events-test-member "join" "@alice:s" "@alice:s")))
      (neoment-events-handle-multiple room (list member))
      (let* ((id (alist-get 'event_id member))
             (m (neoment-room-get-message room id))
             (before (neoment-message-content m)))
        (should (neoment-message-is-state m))
        (neoment-events-handle-multiple
         room (list (neoment-events-test-edit "$se" id "hacked" 2000)))
        (should (equal (neoment-message-content (neoment-room-get-message room id)) before))
        (should-not (neoment-message-edit-data (neoment-room-get-message room id)))))))

(ert-deftest neoment-events-redact-foreign-edit ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$m" :ts 1)
                (neoment-events-test-edit "$e" "$m" "hacked" 2 "@mallory:s")))
    (should-not (neoment-events-handle
                 room (neoment-test-event "m.room.redaction" :id "$x" :ts 3 :sender "@mallory:s"
                                          :content '((redacts . "$e")))))
    (let ((m (neoment-room-get-message room "$m")))
      (should m)
      (should (equal (neoment-message-content m) "hello")))))

(ert-deftest neoment-events-redact-state-edit ()
  (neoment-events-test
    (let* ((member (neoment-events-test-member "join" "@alice:s" "@alice:s"))
           (id (alist-get 'event_id member)))
      (neoment-events-handle-multiple
       room (list member (neoment-events-test-edit "$se" id "hacked" 2000)))
      (let ((before (neoment-message-content (neoment-room-get-message room id))))
        (should-not (neoment-events-handle
                     room (neoment-test-event "m.room.redaction" :id "$x" :ts 3000
                                              :content '((redacts . "$se")))))
        (let ((m (neoment-room-get-message room id)))
          (should m)
          (should (equal (neoment-message-content m) before)))))))

(ert-deftest neoment-events-redactions ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hi" :id "$m" :ts 1)
                (neoment-test-event "m.reaction" :id "$re" :ts 2 :sender "@bob:s"
                                    :content '((m.relates_to . ((rel_type . "m.annotation")
                                                                (event_id . "$m") (key . "👍")))))))
    (should (assoc "👍" (neoment-message-reactions (neoment-room-get-message room "$m"))))
    ;; Redact the only reaction.
    (should (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x1" :ts 3
                                                            :content '((redacts . "$re")))))
    (should-not (assoc "👍" (neoment-message-reactions (neoment-room-get-message room "$m"))))
    ;; Redact the message with a reason.
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x2" :ts 4
                                                    :content '((redacts . "$m") (reason . "spam"))))
    (let ((m (neoment-room-get-message room "$m")))
      (should (equal (neoment-message-content m) "[Redacted: spam]"))
      (should (neoment-message-was-redacted m)))
    ;; Already redacted: ignored.
    (should-not (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x3" :ts 5
                                                                :content '((redacts . "$m")))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$m")) "[Redacted: spam]"))
    ;; Unknown target: pending.
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x4" :ts 6
                                                    :content '((redacts . "$unknown"))))
    (should (gethash "$unknown" (neoment-room-pending-events room)))
    ;; Redacting an edit keeps the edited message.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "v1" :id "$m2" :ts 10)
                (neoment-events-test-edit "$ed" "$m2" "v2" 11)))
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x5" :ts 12
                                                    :content '((redacts . "$ed"))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$m2")) "v1"))))

;;;; Relations without a target id

(defmacro neoment-events-test-ignored (&rest body)
  "Run BODY in `neoment-events-test' with `changed' collecting room changes.
A loaded reply quote and a notification candidate are first stored
under the empty id, the key an invalid id would fall back to, and must
be left alone: the quote unchanged and the candidate kept."
  (declare (indent 0))
  `(neoment-events-test
     (let* ((changed nil)
            (neoment-client-room-changed-functions
             (list (lambda (id) (push id changed))))
            (neoment-notify--client nil)
            (neoment-notify--candidates (make-hash-table :test 'equal))
            (neoment-notify--last-notified (make-hash-table :test 'equal))
            (quote (neoment-message--create :id "" :sender "@bob:s"
                                            :content "quoted" :timestamp 1))
            (candidate (neoment-message--create :id "" :sender "@bob:s"
                                                :content "new" :timestamp 1))
            (entry (list :message quote :waiting nil)))
       (puthash "!r:s " entry neoment-events--reply-cache)
       (neoment-notify-add-candidate room candidate)
       ,@body
       (should (zerop (hash-table-count (neoment-room-pending-events room))))
       (should (eq (gethash "!r:s " neoment-events--reply-cache) entry))
       (should (equal (neoment-message-content quote) "quoted"))
       (should-not (neoment-message-was-redacted quote))
       (should (memq candidate (gethash "!r:s" neoment-notify--candidates)))
       (should-not changed))))

(ert-deftest neoment-events-redaction-without-redacts-ignored ()
  (neoment-events-test-ignored
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hi" :id "$m" :ts 1)))
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                                :content '((reason . "spam"))))))
    (let ((m (neoment-room-get-message room "$m")))
      (should (equal (neoment-message-content m) "hi"))
      (should-not (neoment-message-was-redacted m)))))

(ert-deftest neoment-events-redaction-non-string-redacts-ignored ()
  (neoment-events-test-ignored
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                                :content '((redacts . 42))))))
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-test-event "m.room.redaction" :id "$y" :ts 3
                                                :content '((redacts . ""))))))))

(ert-deftest neoment-events-redaction-top-level-redacts ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hi" :id "$m" :ts 1)))
    (should (neoment-events-handle
             room (append (neoment-test-event "m.room.redaction" :id "$x" :ts 2)
                          '((redacts . "$m")))))
    (let ((m (neoment-room-get-message room "$m")))
      (should (equal (neoment-message-content m) "[Redacted]"))
      (should (neoment-message-was-redacted m)))))

(ert-deftest neoment-events-redaction-invalid-top-level-uses-content ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hi" :id "$m" :ts 1)))
    (should (neoment-events-handle
             room (append (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                              :content '((redacts . "$m")))
                          '((redacts . 7)))))
    (should (neoment-message-was-redacted (neoment-room-get-message room "$m")))))

(ert-deftest neoment-events-edit-without-target-ignored ()
  (neoment-events-test-ignored
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-events-test-text
                             "* v2" :id "$e" :ts 2
                             :extra '((m.new_content . ((msgtype . "m.text") (body . "v2")))
                                      (m.relates_to . ((rel_type . "m.replace"))))))))))

(ert-deftest neoment-events-reaction-without-target-ignored ()
  (neoment-events-test-ignored
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-test-event
                             "m.reaction" :id "$re" :ts 2 :sender "@bob:s"
                             :content '((m.relates_to . ((rel_type . "m.annotation")
                                                         (key . "👍"))))))))))

;; Bug #39: the id of a reply's in_reply_to must not reach the cache key.
(ert-deftest neoment-events-reply-invalid-in-reply-to-ignored ()
  (neoment-events-test-ignored
    (dolist (case '(("$r1" . 42) ("$r2" . "")))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text
                   "answer" :id (car case) :ts 10 :sender "@me:s"
                   :extra `((m.relates_to
                             . ((m.in_reply_to . ((event_id . ,(cdr case))))))))))
      (let ((message (neoment-room-get-message room (car case))))
        (should message)
        (should-not (neoment-message-replying-to message))))
    (should-not (seq-some (lambda (url) (string-search "/event/" url))
                          (neoment-test-request-urls)))
    (should (= (hash-table-count neoment-events--reply-cache) 1))
    ;; The messages themselves changed the room; nothing else did.
    (setq changed nil)))

(ert-deftest neoment-events-redaction-of-edit-with-invalid-target ()
  (neoment-events-test-ignored
    (dolist (case '(("$e1" . ((event_id . 42))) ("$e2" . ((event_id . ""))) ("$e3")))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text
                   "* v2" :id (car case) :ts 2
                   :extra `((m.new_content . ((msgtype . "m.text") (body . "v2")))
                            (m.relates_to . ((rel_type . "m.replace")
                                             ,@(cdr case)))))))
      (should (gethash (car case) (neoment-room-events room)))
      (should-not (neoment-events-handle-multiple
                   room (list (neoment-test-event
                               "m.room.redaction" :id (concat "$x" (car case)) :ts 3
                               :content `((redacts . ,(car case))))))))))

(ert-deftest neoment-events-reaction-non-string-target-ignored ()
  (neoment-events-test-ignored
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-test-event
                             "m.reaction" :id "$re" :ts 2 :sender "@bob:s"
                             :content '((m.relates_to . ((rel_type . "m.annotation")
                                                         (event_id . 42)
                                                         (key . "👍"))))))))))

(ert-deftest neoment-events-reaction-non-string-key-ignored ()
  (dolist (key '(42 "" nil))
    (neoment-events-test-with-message
      (neoment-events-handle-multiple
       room (list (neoment-test-event
                   "m.reaction" :id "$re" :ts 2 :sender "@bob:s"
                   :content `((m.relates_to . ((rel_type . "m.annotation")
                                               (event_id . "$m")
                                               (key . ,key)))))))
      (should-not (neoment-message-reactions m)))))

(defun neoment-events-test-redact (room id ts)
  "Redact event ID in ROOM at TS and return the handler's result."
  (neoment-events-handle
   room (neoment-test-event "m.room.redaction" :id (format "$x%s" id) :ts ts
                            :content `((redacts . ,id)))))

(ert-deftest neoment-events-original-kept-once ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$e1" "$h" "one" 10)
                (neoment-events-test-edit "$e2" "$h" "two" 20)))
    (should (equal (plist-get (neoment-message-original
                               (neoment-room-get-message room "$h"))
                              :content)
                   "hello"))))

(ert-deftest neoment-events-redact-only-edit ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$he" "$h" "hi" 10)))
    (should (neoment-events-test-redact room "$he" 11))
    (let ((m (neoment-room-get-message room "$h")))
      (should (equal (neoment-message-content m) "hello"))
      (should-not (neoment-message-edit-data m))
      (should (equal (neoment-message-id m) "$h")))))

(ert-deftest neoment-events-redact-newest-of-two-edits ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$e1" "$h" "one" 10)
                (neoment-events-test-edit "$e2" "$h" "two" 20)))
    (should (neoment-events-test-redact room "$e2" 21))
    (let ((m (neoment-room-get-message room "$h")))
      (should (equal (neoment-message-content m) "one"))
      (should (equal (neoment-message-edit-data m) '(:id "$h" :timestamp 10)))
      (should (equal (neoment-message-id m) "$e1")))))

(ert-deftest neoment-events-redact-older-edit ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$e1" "$h" "one" 10)
                (neoment-events-test-edit "$e2" "$h" "two" 20)))
    (should-not (neoment-events-test-redact room "$e1" 21))
    (let ((m (neoment-room-get-message room "$h")))
      (should (equal (neoment-message-content m) "two"))
      (should (equal (neoment-message-edit-data m) '(:id "$h" :timestamp 20))))))

(ert-deftest neoment-events-redact-both-edits ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$e1" "$h" "one" 10)
                (neoment-events-test-edit "$e2" "$h" "two" 20)))
    (neoment-events-test-redact room "$e2" 21)
    (neoment-events-test-redact room "$e1" 22)
    (let ((m (neoment-room-get-message room "$h")))
      (should (equal (neoment-message-content m) "hello"))
      (should-not (neoment-message-edit-data m)))))

(ert-deftest neoment-events-redact-edit-restores-attachment ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$i" :ts 1
                              :content '((msgtype . "m.image") (body . "pic")
                                         (url . "mxc://s/a"))))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$ie" "$i" "m.image" '((url . "mxc://s/b")) 2)))
    (should (equal (plist-get (neoment-message-attachment
                               (neoment-room-get-message room "$i"))
                              :mxc-url)
                   "mxc://s/b"))
    (neoment-events-test-redact room "$ie" 3)
    (should (equal (plist-get (neoment-message-attachment
                               (neoment-room-get-message room "$i"))
                              :mxc-url)
                   "mxc://s/a"))))

;;;; Encrypted files

(defun neoment-events-test-with-file (file &optional msgtype extra)
  "Return the attachment of a message of MSGTYPE with the `file' FILE and EXTRA."
  (let ((room (neoment-get-room "!r:s"))
        (id (format "$file%d" (random 1000000))))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id id
                              :content `((msgtype . ,(or msgtype "m.image")) (body . "b")
                                         (file . ,file) ,@extra)))
    (should (equal (neoment-message-content (neoment-room-get-message room id)) "b"))
    (neoment-message-attachment (neoment-room-get-message room id))))

(defun neoment-events-test-encrypted-as-p (attachment mxc)
  "Return non-nil when ATTACHMENT is MXC with the encryption of the tests."
  (and (equal (plist-get attachment :mxc-url) mxc)
       (equal (plist-get attachment :url) (neoment-events-mxc-to-url mxc))
       (equal (plist-get attachment :encryption) neoment-test-encryption)))

(ert-deftest neoment-events-encrypted-file ()
  (neoment-events-test
    (let ((file (neoment-test-file "mxc://s/enc")))
      (dolist (case '(("m.image" . image) ("m.file" . file) ("m.audio" . audio)
                      ("m.video" . video)))
        (let ((att (neoment-events-test-with-file
                    file (car case) '((filename . "cat.png")
                                      (info . ((w . 640) (h . 480) (size . 10)))))))
          (should (neoment-events-test-encrypted-as-p att "mxc://s/enc"))
          (should (eq (plist-get att :type) (cdr case)))
          (should (equal (plist-get att :filename) "cat.png"))
          (should (= (plist-get att :size) 10))
          (when (memq (cdr case) '(image video))
            (should (= (plist-get att :width) 640))
            (should (= (plist-get att :height) 480)))))
      ;; It wins over a plain URL.
      (should (neoment-events-test-encrypted-as-p
               (neoment-events-test-with-file file nil '((url . "mxc://s/plain")))
               "mxc://s/enc"))
      (neoment-events-handle
       room (neoment-test-event "m.sticker" :id "$st" :content `((body . "s") (file . ,file))))
      (let ((att (neoment-message-attachment (neoment-room-get-message room "$st"))))
        (should (eq (plist-get att :type) 'image))
        (should (neoment-events-test-encrypted-as-p att "mxc://s/enc"))))))

(ert-deftest neoment-events-encrypted-file-values ()
  (neoment-events-test
    (cl-flet ((with (value &rest keys)
                ;; A copy of the file object with VALUE at KEYS.
                (let ((file (copy-tree (neoment-test-file "mxc://s/enc"))))
                  (if (cdr keys)
                      (setf (alist-get (cadr keys) (alist-get (car keys) file)) value)
                    (setf (alist-get (car keys) file) value))
                  (neoment-events-test-with-file file "m.file" '((url . "mxc://s/plain"))))))
      ;; The padding is optional, and dropped.
      (pcase-dolist (`(,property ,padding . ,keys)
                     '((:key "=" key k) (:iv "==" iv) (:sha256 "=" hashes sha256)))
        (let ((value (plist-get neoment-test-encryption property)))
          (should (neoment-events-test-encrypted-as-p
                   (apply #'with (concat value padding) keys) "mxc://s/enc"))
          (dolist (bad (list (substring value 1) (concat value "A") (concat value "\n")
                             (concat (substring value 1) "?") (concat (substring value 1) "\u212a")
                             "" 5 nil t :false '("x") '((x . "y"))))
            (should-not (apply #'with bad keys)))))
      ;; Each value has its own alphabet.
      (should-not (with (concat (make-string 42 ?A) "+") 'key 'k))
      (should-not (with (concat (make-string 21 ?A) "-") 'iv))
      (should-not (with (concat (make-string 42 ?A) "_") 'hashes 'sha256))
      (dolist (bad '("v3" "v1" 2 nil))
        (should-not (with bad 'v)))
      (dolist (bad '("A256GCM" nil 5))
        (should-not (with bad 'key 'alg)))
      (dolist (bad '("x" 5 nil ("x")))
        (should-not (with bad 'key))
        (should-not (with bad 'hashes)))
      (dolist (bad '("https://evil.example/x" "mxc://" nil 5))
        (should-not (with bad 'url))))
    ;; A value that is not an object counts as absent.
    (dolist (file '(5 "x" nil t ("x")))
      (let ((att (neoment-events-test-with-file file nil '((url . "mxc://s/plain")))))
        (should (equal (plist-get att :mxc-url) "mxc://s/plain"))
        (should-not (plist-get att :encryption))))))

(ert-deftest neoment-events-encrypted-thumbnail ()
  (neoment-events-test
    (let ((info `((info . ((thumbnail_file . ,(neoment-test-file "mxc://s/t"))
                           (thumbnail_url . "mxc://s/plain")
                           (thumbnail_info . ((w . 1) (h . 2))))))))
      (dolist (att (list (neoment-events-test-with-file
                          (neoment-test-file "mxc://s/v") "m.video" info)
                         ;; A plain video with an encrypted thumbnail.
                         (neoment-events-test-with-file
                          nil "m.video" (cons '(url . "mxc://s/v") info))
                         (neoment-events-test-with-file
                          nil "m.location" (cons '(geo_uri . "geo:1,2") info))))
        (let ((thumbnail (plist-get att :thumbnail)))
          (should (neoment-events-test-encrypted-as-p thumbnail "mxc://s/t"))
          (should (= (plist-get thumbnail :width) 1))
          (should (= (plist-get thumbnail :height) 2)))))
    (should-not (plist-get (neoment-events-test-with-file
                            (neoment-test-file "mxc://s/v") "m.video"
                            '((info . ((thumbnail_file . ((url . "mxc://s/t")))
                                       (thumbnail_url . "mxc://s/plain")))))
                           :thumbnail))))

(ert-deftest neoment-events-encrypted-file-in-edits ()
  (let ((fields (lambda (mxc) `((file . ,(neoment-test-file mxc)))))
        (image (lambda (id &rest props)
                 (apply #'neoment-test-event "m.room.message" :id id :ts 1
                        :content `((msgtype . "m.image") (body . "pic")
                                   (file . ,(neoment-test-file "mxc://s/a")))
                        props))))
    (neoment-events-test
      (cl-flet ((should-have (id mxc type)
                  (let ((att (neoment-message-attachment (neoment-room-get-message room id))))
                    (should (neoment-events-test-encrypted-as-p att mxc))
                    (should (eq (plist-get att :type) type)))))
        ;; Live, and an edit with an unusable file changes nothing.
        (neoment-events-handle room (funcall image "$i"))
        (neoment-events-handle-multiple
         room (list (neoment-events-test-attachment-edit
                     "$e1" "$i" "m.file" (funcall fields "mxc://s/b") 2)
                    (neoment-events-test-attachment-edit
                     "$e2" "$i" "m.file" '((file . ((url . "mxc://s/c"))) (url . "mxc://s/c")) 3)))
        (should-have "$i" "mxc://s/b" 'file)
        ;; Both redacted.
        (neoment-events-test-redact room "$e2" 4)
        (should-have "$i" "mxc://s/b" 'file)
        (neoment-events-test-redact room "$e1" 5)
        (should-have "$i" "mxc://s/a" 'image)
        ;; Pending.
        (neoment-events-handle-multiple
         room (list (neoment-events-test-attachment-edit
                     "$pe" "$p" "m.file" (funcall fields "mxc://s/b") 2)))
        (neoment-events-handle-multiple room (list (funcall image "$p")))
        (should-have "$p" "mxc://s/b" 'file)
        ;; Bundled.
        (neoment-events-handle-multiple
         room (list (funcall image "$b" :unsigned
                             `((m.relations
                                . ((m.replace
                                    . ,(neoment-events-test-attachment-edit
                                        "$be" "$b" "m.file" (funcall fields "mxc://s/b") 2))))))))
        (should-have "$b" "mxc://s/b" 'file)
        ;; Quoted.
        (neoment-events-handle
         room (neoment-events-test-text "re" :id "$r" :ts 9 :extra
                                        '((m.relates_to . ((m.in_reply_to . ((event_id . "$b"))))))))
        (should (neoment-events-test-encrypted-as-p
                 (neoment-message-attachment
                  (neoment-message-replying-to (neoment-room-get-message room "$r")))
                 "mxc://s/b"))))))

(ert-deftest neoment-storage-encrypted-file-round-trip ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event
           "m.room.message" :id "$v"
           :content `((msgtype . "m.video") (body . "b") (filename . "v.mp4")
                      (file . ,(neoment-test-file "mxc://s/v"))
                      (info . ((w . 1) (h . 2) (size . 3) (duration . 4) (mimetype . "video/mp4")
                               (thumbnail_file . ,(neoment-test-file "mxc://s/t"))
                               (thumbnail_info . ((w . 1) (h . 2) (mimetype . "image/png"))))))))
    (let ((loaded (neoment-room-get-message (neoment-events-test-round-trip room) "$v"))
          (att (neoment-message-attachment (neoment-room-get-message room "$v"))))
      (should (plist-get (plist-get att :thumbnail) :encryption))
      (setf (plist-get (plist-get att :thumbnail) :type) "image")
      (should (equal (neoment-message-attachment loaded) att)))))

;; Reverting to a remaining edit drops the redacted edit's attachment:
;; it takes that edit's own, else the original's (issue #123).
(defun neoment-events-test-revert-attachment (room message-event e1)
  "Edit MESSAGE-EVENT in ROOM twice, redact the second edit, return the message.
MESSAGE-EVENT is $h or $i.  E1 is the first edit, at ts 10; the second is
$e2, an image edit with url mxc://s/b at ts 20, redacted at ts 30."
  (let ((id (alist-get 'event_id message-event)))
    (neoment-events-handle room message-event)
    (neoment-events-handle-multiple
     room (list e1 (neoment-events-test-attachment-edit
                    "$e2" id "m.image" '((url . "mxc://s/b")) 20)))
    (let ((m (neoment-room-get-message room id)))
      (should (equal (plist-get (neoment-message-attachment m) :mxc-url)
                     "mxc://s/b"))
      (neoment-events-test-redact room "$e2" 30)
      m)))

(ert-deftest neoment-events-revert-to-text-edit-drops-attachment ()
  (neoment-events-test
    (let ((m (neoment-events-test-revert-attachment
              room (neoment-events-test-text "hello" :id "$h" :ts 1)
              (neoment-events-test-edit "$e1" "$h" "v1" 10))))
      (should (equal (neoment-message-content m) "v1"))
      (should-not (neoment-message-attachment m)))))

(ert-deftest neoment-events-revert-to-text-edit-restores-original-attachment ()
  (neoment-events-test
    (let ((m (neoment-events-test-revert-attachment
              room (neoment-test-event "m.room.message" :id "$i" :ts 1
                                       :content '((msgtype . "m.image") (body . "pic")
                                                  (url . "mxc://s/a")))
              (neoment-events-test-edit "$e1" "$i" "v1" 10))))
      (should (equal (neoment-message-content m) "v1"))
      (should (equal (plist-get (neoment-message-attachment m) :mxc-url)
                     "mxc://s/a")))))

(ert-deftest neoment-events-revert-to-attachment-edit ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$i" :ts 1
                              :content '((msgtype . "m.image") (body . "pic")
                                         (url . "mxc://s/a"))))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-attachment-edit
                 "$e1" "$i" "m.image" '((url . "mxc://s/b")) 10)
                (neoment-events-test-attachment-edit
                 "$e2" "$i" "m.image" '((url . "mxc://s/c")) 20)))
    (neoment-events-test-redact room "$e2" 30)
    (should (equal (plist-get (neoment-message-attachment
                               (neoment-room-get-message room "$i"))
                              :mxc-url)
                   "mxc://s/b"))))

(ert-deftest neoment-events-untracked-revert-to-text-edit-drops-attachment ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (let ((m (neoment-events-test-revert-attachment
              room (neoment-events-test-text "hello" :id "$h" :ts 1)
              (neoment-events-test-edit "$e1" "$h" "v1" 10))))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$h")))
      (should (equal (neoment-message-content m) "v1"))
      (should-not (neoment-message-attachment m)))))

(ert-deftest neoment-events-redact-edit-restores-mentions ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-mentioning "$h" '("@bob:s") :ts 1)
                (neoment-events-test-mentions-edit "$he" "$h" '("@me:s") 10)))
    (should (equal (neoment-message-mentions (neoment-room-get-message room "$h"))
                   '("@me:s")))
    (should (neoment-events-test-redact room "$he" 11))
    (should (equal (neoment-message-mentions (neoment-room-get-message room "$h"))
                   '("@bob:s")))))

(ert-deftest neoment-events-redaction-clears-mentions ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-mentioning "$h" '("@bob:s") :ts 1)))
    (should (neoment-events-test-redact room "$h" 2))
    (let ((m (neoment-room-get-message room "$h")))
      (should (neoment-message-was-redacted m))
      (should-not (neoment-message-mentions m)))))

(ert-deftest neoment-events-redaction-clears-msgtype ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event "m.room.message" :id "$e" :ts 1
                                                    :content '((msgtype . "m.emote")
                                                               (body . "waves"))))
    (should (neoment-events-test-redact room "$e" 2))
    (let ((m (neoment-room-get-message room "$e")))
      (should (neoment-message-was-redacted m))
      (should-not (neoment-message-msgtype m)))))

(ert-deftest neoment-events-redact-newest-edit-restores-previous-mentions ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-mentions-edit "$e1" "$h" '("@bob:s") 10)
                (neoment-events-test-mentions-edit "$e2" "$h" '("@me:s") 20)))
    (should (neoment-events-test-redact room "$e2" 21))
    (should (equal (neoment-message-mentions (neoment-room-get-message room "$h"))
                   '("@bob:s")))))

(ert-deftest neoment-events-redact-edit-untracked-room ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$he" "$h" "hi" 10)))
    (should (equal (neoment-message-content (neoment-room-get-message room "$h")) "hi"))
    (should (neoment-events-test-redact room "$he" 11))
    (let ((m (neoment-room-get-message room "$h")))
      (should m)
      (should (equal (neoment-message-content m) "hello"))
      (should-not (neoment-message-edit-data m)))))

(ert-deftest neoment-events-redact-edit-without-original ()
  ;; A message restored from the cache has edit data but no original.
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$he" "$h" "hi" 10)))
    (setf (neoment-message-original (neoment-room-get-message room "$h")) nil)
    (neoment-events-test-redact room "$he" 11)
    (should (equal (neoment-message-content (neoment-room-get-message room "$h")) "hi"))))

(ert-deftest neoment-events-redact-sticker ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.sticker" :id "$st" :ts 1
                              :content '((body . "s") (url . "mxc://s/st"))))
    (should (neoment-message-attachment (neoment-room-get-message room "$st")))
    (should (neoment-events-handle
             room (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                      :content '((redacts . "$st") (reason . "oops")))))
    (let ((m (neoment-room-get-message room "$st")))
      (should (equal (neoment-message-content m) "[Redacted: oops]"))
      (should (neoment-message-was-redacted m))
      (should-not (neoment-message-attachment m)))))

(ert-deftest neoment-events-sticker-is-marked ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.sticker" :id "$st" :ts 1
                              :content '((body . "s") (url . "mxc://s/st"))))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$i" :ts 2
                              :content '((msgtype . "m.image") (body . "i")
                                         (url . "mxc://s/i"))))
    (let ((sticker (neoment-room-get-message room "$st"))
          (image (neoment-room-get-message room "$i")))
      (should (neoment-message-is-sticker sticker))
      (should (eq (plist-get (neoment-message-attachment sticker) :type) 'image))
      (should-not (neoment-message-is-sticker image))
      (should (eq (plist-get (neoment-message-attachment image) :type) 'image)))))

(ert-deftest neoment-events-edit-keeps-sticker-mark ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.sticker" :id "$st" :ts 1
                              :content '((body . "s") (url . "mxc://s/st"))))
    (neoment-events-handle room (neoment-events-test-edit "$e" "$st" "new" 2))
    (should (neoment-message-is-sticker (neoment-room-get-message room "$st")))))

(ert-deftest neoment-events-revert-edit-keeps-sticker-mark ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.sticker" :id "$st" :ts 1
                              :content '((body . "s") (url . "mxc://s/st"))))
    (neoment-events-handle room (neoment-events-test-edit "$e" "$st" "new" 2))
    (neoment-events-test-redact room "$e" 3)
    (should (neoment-message-is-sticker (neoment-room-get-message room "$st")))))

(defun neoment-events-test-typed (msgtype body &rest props)
  "Return an m.room.message event of MSGTYPE with BODY and PROPS."
  (apply #'neoment-test-event "m.room.message"
         :content `((msgtype . ,msgtype) (body . ,body))
         props))

(ert-deftest neoment-events-msgtype-emote ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-typed "m.emote" "waves" :id "$e" :ts 1))
    (should (equal (neoment-message-msgtype (neoment-room-get-message room "$e"))
                   "m.emote"))))

(ert-deftest neoment-events-msgtype-not-a-string ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-typed 5 "hi" :id "$m" :ts 1))
    (let ((m (neoment-room-get-message room "$m")))
      (should m)
      (should (equal (neoment-message-content m) "hi"))
      (should-not (neoment-message-msgtype m)))))

(ert-deftest neoment-events-msgtype-edit-changes-it ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-typed "m.notice" "n" :id "$n" :ts 1))
    (neoment-events-handle room (neoment-events-test-edit "$x" "$n" "new" 2))
    (should (equal (neoment-message-msgtype (neoment-room-get-message room "$n"))
                   "m.text"))))

(ert-deftest neoment-events-msgtype-revert-restores-it ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-typed "m.emote" "waves" :id "$e" :ts 1))
    (neoment-events-handle room (neoment-events-test-edit "$x" "$e" "new" 2))
    (should (equal (neoment-message-msgtype (neoment-room-get-message room "$e"))
                   "m.text"))
    (neoment-events-test-redact room "$x" 3)
    (let ((m (neoment-room-get-message room "$e")))
      (should (equal (neoment-message-content m) "waves"))
      (should (equal (neoment-message-msgtype m) "m.emote")))))

(ert-deftest neoment-events-pending-redaction-of-sticker ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.redaction" :id "$x" :ts 1
                                    :content '((redacts . "$st")))))
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.sticker" :id "$st" :ts 2
                                    :content '((body . "s") (url . "mxc://s/st")))))
    (let ((m (neoment-room-get-message room "$st")))
      (should (equal (neoment-message-content m) "[Redacted]"))
      (should (neoment-message-was-redacted m))
      (should-not (neoment-message-attachment m)))))

(ert-deftest neoment-events-edit-after-redaction ()
  (neoment-events-test
    (neoment-events-handle-multiple room (list (neoment-events-test-text "secret" :id "$s" :ts 1)))
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                                    :content '((redacts . "$s"))))
    ;; An edit handled after the redaction does not bring the text back.
    (should-not (neoment-events-handle room (neoment-events-test-edit "$e" "$s" "secret2" 3)))
    (let ((m (neoment-room-get-message room "$s")))
      (should (equal (neoment-message-content m) "[Redacted]"))
      (should (neoment-message-was-redacted m))
      (should (equal (neoment-message-id m) "$s"))
      (should-not (neoment-message-edit-data m)))))

(ert-deftest neoment-events-edit-of-event-redacted-on-arrival ()
  (neoment-events-test
    ;; The event arrives already redacted (`unsigned.redacted_because').
    (neoment-events-handle
     room (neoment-events-test-text "secret" :id "$s"
                                    :unsigned '((redacted_because . ((sender . "@alice:s"))))))
    (should (neoment-message-was-redacted (neoment-room-get-message room "$s")))
    (should-not (neoment-events-handle room (neoment-events-test-edit "$e" "$s" "secret2" 3)))
    (let ((m (neoment-room-get-message room "$s")))
      (should (equal (neoment-message-content m) "[Redacted]"))
      (should (equal (neoment-message-id m) "$s"))
      (should-not (neoment-message-edit-data m)))))

(ert-deftest neoment-events-redaction-after-edit ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "secret" :id "$s" :ts 1)
                (neoment-events-test-edit "$e" "$s" "secret2" 2)))
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x" :ts 3
                                                    :content '((redacts . "$s"))))
    ;; The redacted message is not shown as edited and keeps its id.
    (let ((m (neoment-room-get-message room "$s")))
      (should (equal (neoment-message-content m) "[Redacted]"))
      (should (equal (neoment-message-id m) "$s"))
      (should-not (neoment-message-edit-data m)))))

(ert-deftest neoment-events-redacting-ignored-edit-keeps-placeholder ()
  (neoment-events-test
    (neoment-events-handle-multiple room (list (neoment-events-test-text "secret" :id "$s" :ts 1)))
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                                    :content '((redacts . "$s"))))
    (neoment-events-handle room (neoment-events-test-edit "$e" "$s" "secret2" 3))
    ;; Redacting the ignored edit leaves the placeholder in place.
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x2" :ts 4
                                                    :content '((redacts . "$e"))))
    (let ((m (neoment-room-get-message room "$s")))
      (should m)
      (should (equal (neoment-message-content m) "[Redacted]")))))

(ert-deftest neoment-events-pending-redaction-then-history-edit ()
  (neoment-events-test
    ;; The redaction arrives through sync before its target is known.
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$x" :ts 30
                                                    :content '((redacts . "$s"))))
    (should (gethash "$s" (neoment-room-pending-events room)))
    ;; A history page then delivers the original and its later edit.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "secret" :id "$s" :ts 10)
                (neoment-events-test-edit "$e" "$s" "secret2" 20))
     t)
    (let ((m (neoment-room-get-message room "$s")))
      (should (equal (neoment-message-content m) "[Redacted]"))
      (should (neoment-message-was-redacted m)))))

(ert-deftest neoment-events-reactions-two-users ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hi" :id "$m" :ts 1)
                (neoment-test-event "m.reaction" :id "$r1" :ts 2 :sender "@a:s"
                                    :content '((m.relates_to . ((rel_type . "m.annotation") (event_id . "$m") (key . "👍")))))
                (neoment-test-event "m.reaction" :id "$r2" :ts 3 :sender "@b:s"
                                    :content '((m.relates_to . ((rel_type . "m.annotation") (event_id . "$m") (key . "👍")))))))
    (should (= (length (cdr (assoc "👍" (neoment-message-reactions (neoment-room-get-message room "$m"))))) 2))))

;;;; 3.5 Membership text

(ert-deftest neoment-events-membership-table ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@mod:s" "Mod")
    (cl-flet ((text (membership sender &optional prev content)
                ;; As in `neoment-events-handle': store the name, then
                ;; build the text.
                (let ((event (neoment-events-test-member
                              membership "@t:s" sender prev content)))
                  (neoment-events--store-member-name room event nil)
                  (neoment-message-content
                   (neoment-events-member-message "!r:s" event)))))
      (should (equal (text "join" "@t:s") "Membership: @t:s joined the room"))
      (should (equal (text "join" "@t:s" '((membership . "leave"))) "Membership: @t:s joined the room"))
      (should (equal (text "join" "@t:s" '((membership . "join") (displayname . "A"))
                           '((displayname . "B")))
                     "Membership: B changed display name from A to B"))
      (should (equal (text "join" "@t:s" '((membership . "join"))
                           '((displayname . "C")))
                     "Membership: C changed display name to C"))
      (should (string-suffix-p "removed their display name"
                               (text "join" "@t:s" '((membership . "join") (displayname . "C")))))
      (should (string-suffix-p "changed avatar picture"
                               (text "join" "@t:s" '((membership . "join") (avatar_url . "mxc://s/a"))
                                     '((avatar_url . "mxc://s/b")))))
      ;; Unchanged join -> join produces no message (issue #36).
      (should-not (neoment-events-member-message
                   "!r:s"
                   (neoment-events-test-member
                    "join" "@t:s" "@t:s"
                    '((membership . "join") (displayname . "T") (avatar_url . "mxc://s/a"))
                    '((displayname . "T") (avatar_url . "mxc://s/a")))))
      (should-not (neoment-events-member-message
                   "!r:s"
                   (neoment-events-test-member "join" "@t:s" "@t:s" '((membership . "join")))))
      (should (string-suffix-p " left the room" (text "leave" "@t:s")))
      (should (string-suffix-p "had their invite to the room revoked by Mod"
                               (text "leave" "@mod:s" '((membership . "invite")))))
      (should (string-suffix-p "rejected the invite to the room"
                               (text "leave" "@t:s" '((membership . "invite")))))
      (should (string-suffix-p "was removed from the room by Mod"
                               (text "leave" "@mod:s" '((membership . "join")))))
      (should (string-suffix-p " left the room" (text "leave" "@t:s" '((membership . "join")))))
      (should (string-suffix-p "was unbanned from the room by Mod"
                               (text "leave" "@mod:s" '((membership . "ban")))))
      (should (string-suffix-p "had their knock to the room denied by Mod"
                               (text "leave" "@mod:s" '((membership . "knock")))))
      (should (string-suffix-p "retracted their knock to the room"
                               (text "leave" "@t:s" '((membership . "knock")))))
      (should (string-suffix-p "was invited to the room" (text "invite" "@mod:s")))
      (should (string-suffix-p "was re-invited to the room"
                               (text "invite" "@mod:s" '((membership . "leave")))))
      (should (string-suffix-p "had their knock to the room accepted by Mod"
                               (text "invite" "@mod:s" '((membership . "knock")))))
      (should (string-suffix-p "was banned from the room by Mod" (text "ban" "@mod:s")))
      (should (string-suffix-p "was kicked and banned from the room by Mod"
                               (text "ban" "@mod:s" '((membership . "join")))))
      (should (string-suffix-p "is knocking on the room" (text "knock" "@t:s")))
      (should (string-suffix-p "is re-knocking on the room"
                               (text "knock" "@t:s" '((membership . "invite")))))
      (should-not (neoment-events-member-message
                   "!r:s" (neoment-events-test-member "weird" "@t:s" "@t:s"))))))

;;;; Non-string display names (issue #76)

(ert-deftest neoment-events-membership-non-string-displayname ()
  (neoment-events-test
    (cl-flet ((text (prev content)
                ;; As in `neoment-events-handle': store the name, then
                ;; build the text.
                (let ((event (neoment-events-test-member
                              "join" "@t:s" "@t:s" prev content)))
                  (neoment-events--store-member-name room event nil)
                  (let ((message (neoment-events-member-message "!r:s" event)))
                    (and message (neoment-message-content message))))))
      ;; String -> number: the name is removed.
      (neoment-test-set-member-name "!r:s" "@t:s" "Bob")
      (should (equal (text '((membership . "join") (displayname . "Bob"))
                           '((displayname . 5)))
                     "Membership: @t:s removed their display name"))
      (should-not (car (gethash "@t:s" (neoment-room-member-names room))))
      ;; Number -> string: the name is set, with no "from".
      (should (equal (text '((membership . "join") (displayname . 5))
                           '((displayname . "T")))
                     "Membership: T changed display name to T"))
      ;; Non-string on both sides, same avatar: unchanged.
      (should-not (text '((membership . "join") (displayname . 5)
                          (avatar_url . "mxc://s/a"))
                        '((displayname . t) (avatar_url . "mxc://s/a"))))
      ;; Non-string -> none: unchanged.
      (should-not (text '((membership . "join") (displayname . (("a"))))
                        nil))
      (should-not (text `((membership . "join") (displayname . ,(vector "a")))
                        nil)))
    ;; Through the dispatcher: the message is added and nothing signals.
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob")
    (neoment-events-handle
     room (neoment-test-event "m.room.member" :id "$m76" :ts 2000
                              :sender "@bob:s" :state-key "@bob:s"
                              :content '((membership . "join") (displayname . 5))
                              :unsigned '((prev_content . ((membership . "join")
                                                           (displayname . "Bob"))))))
    (should (equal (neoment-events-test-state-text room "$m76")
                   "Membership: @bob:s removed their display name"))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "@bob:s"))))

(ert-deftest neoment-events-member-add-remove ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-member "join" "@a:s" "@a:s" nil '((displayname . "A"))))
    (should (neoment-room-is-member-p "!r:s" "@a:s"))
    (should (equal (neoment-display-name "@a:s" "!r:s") "A"))
    (neoment-events-handle room (neoment-events-test-member "leave" "@a:s" "@a:s"))
    (should-not (neoment-room-is-member-p "!r:s" "@a:s"))
    ;; The room name outlives the membership (issue #35).
    (should (equal (neoment-display-name "@a:s" "!r:s") "A"))))

;;;; Per-room display names (issue #35)

(defun neoment-events-test-join (target name ts &optional prev-name)
  "Return a self `join' of TARGET with display NAME (nil: none) at TS.
PREV-NAME, when non-nil, is the previous join's display name."
  (neoment-test-event "m.room.member" :ts ts :sender target :state-key target
                      :content (append '((membership . "join"))
                                       (and name `((displayname . ,name))))
                      :unsigned (and prev-name
                                     `((prev_content . ((membership . "join")
                                                        (displayname . ,prev-name)))))))

(defun neoment-events-test-profile (user result)
  "Fetch the profile name of USER, answered with RESULT."
  (neoment-test-with-http (lambda (_) result)
    (neoment-events-fetch-display-name user)))

(ert-deftest neoment-events-untrack-keeps-member-names ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob")
    (neoment-room-set-tracked room nil)
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob"))))

(ert-deftest neoment-events-member-name-ordering ()
  (neoment-events-test
    (neoment-room-set-member-name room "@bob:s" "Bob1" 100)
    (neoment-room-set-member-name room "@bob:s" "Bob2" 200)
    (should (equal (gethash "@bob:s" (neoment-room-member-names room)) '("Bob2" . 200)))
    ;; Older is ignored.
    (neoment-room-set-member-name room "@bob:s" "Bob0" 50)
    (should (equal (gethash "@bob:s" (neoment-room-member-names room)) '("Bob2" . 200)))
    ;; A clear follows the same ordering.
    (neoment-room-set-member-name room "@bob:s" nil 150)
    (should (equal (gethash "@bob:s" (neoment-room-member-names room)) '("Bob2" . 200)))
    (neoment-room-set-member-name room "@bob:s" nil 300)
    (should (equal (gethash "@bob:s" (neoment-room-member-names room)) '(nil . 300)))
    ;; A non-string name clears.
    (neoment-room-set-member-name room "@bob:s" 42 400)
    (should (equal (gethash "@bob:s" (neoment-room-member-names room)) '(nil . 400)))
    ;; History fills an unknown or older non-zero entry only.
    (should (neoment-room-history-may-set-member-name-p room "@new:s" 1))
    (should (neoment-room-history-may-set-member-name-p room "@bob:s" 400))
    (should-not (neoment-room-history-may-set-member-name-p room "@bob:s" 399))
    (neoment-room-set-member-name room "@cur:s" "Cur" 0)
    (should-not (neoment-room-history-may-set-member-name-p room "@cur:s" 9999))))

(ert-deftest neoment-events-different-names-in-two-rooms ()
  (neoment-events-test
    (let ((b (neoment-get-room "!b:s")))
      (neoment-events-handle (neoment-get-room "!a:s")
                             (neoment-events-test-join "@bob:s" "Bob A" 100))
      (neoment-events-handle b (neoment-events-test-join "@bob:s" "Bob B" 200))
      (should (equal (neoment-display-name "@bob:s" "!a:s") "Bob A"))
      (should (equal (neoment-display-name "@bob:s" "!b:s") "Bob B"))
      (should (neoment-has-display-name "@bob:s" "!a:s"))
      ;; Another user's member events never write the global table.
      (should-not (car (gethash "@bob:s" (neoment-client-display-names neoment--client)))))))

(ert-deftest neoment-events-profile-name-fallback ()
  (neoment-events-test
    (neoment-events-test-profile "@bob:s" '(:ok ((displayname . "Bob Global"))))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob Global"))
    (should (neoment-has-display-name "@bob:s" "!r:s"))
    ;; A cleared room name falls back to the profile name.
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob Room")
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob Room"))
    (neoment-test-set-member-name "!r:s" "@bob:s" nil 2)
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob Global"))))

(ert-deftest neoment-events-other-room-name-not-used ()
  (neoment-events-test
    (neoment-test-set-member-name "!a:s" "@bob:s" "Bob A")
    (neoment-get-room "!b:s")
    (neoment-events-test-profile "@bob:s" '(:error (:status 404 :error "nope")))
    (should (equal (neoment-display-name "@bob:s" "!b:s") "@bob:s"))
    (should-not (neoment-has-display-name "@bob:s" "!b:s"))
    (should (equal (neoment-display-name "@bob:s") "@bob:s"))))

(ert-deftest neoment-events-profile-fetch-keeps-room-name ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob Room")
    (neoment-events-test-profile "@bob:s" '(:ok ((displayname . "Bob Global"))))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob Room"))
    (should (equal (neoment-display-name "@bob:s") "Bob Global"))))

(ert-deftest neoment-events-invited-room-member-names ()
  (neoment-events-test
    (let ((invited (neoment-get-invited-room "!i:s")))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.member" :sender "@bob:s" :state-key "@bob:s"
                                   :content '((membership . "join") (displayname . "Bob I"))))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.member" :sender "@x:s" :state-key "@x:s"
                                   :content '((membership . "join"))))
      (neoment-events-test-profile "@x:s" '(:error (:status 404 :error "nope")))
      (should (equal (neoment-display-name "@bob:s" "!i:s") "Bob I"))
      (should-not (neoment-has-display-name "@x:s" "!i:s")))))

(ert-deftest neoment-events-invited-member-non-string-displayname ()
  (neoment-events-test
    (let ((invited (neoment-get-invited-room "!i:s")))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.member" :sender "@bob:s" :state-key "@bob:s"
                                   :content '((membership . "join") (displayname . 5))))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.member" :sender "@carol:s" :state-key "@carol:s"
                                   :content '((membership . "join") (displayname . "Carol"))))
      (should (equal (neoment-room-display-name "!i:s") "@bob:s, Carol"))
      (should (equal (assoc "@bob:s" (neoment-invited-room-members invited))
                     '("@bob:s" . "@bob:s")))
      ;; A non-string `state_key' adds no member, and saving still works.
      (should (neoment-events-handle-invited
               invited (neoment-test-event "m.room.member" :sender "@x:s" :state-key 5
                                           :content '((membership . "join")))))
      (should-not (assoc 5 (neoment-invited-room-members invited)))
      (should (equal (length (neoment-invited-room-members invited)) 2))
      (should (stringp (neoment-json-encode (neoment-storage-cache-json)))))))

(ert-deftest neoment-events-room-name-from-members ()
  (neoment-events-test
    (let ((d (neoment-get-room "!d:s")))
      (dolist (m '("@me:s" "@bob:s"))
        (puthash m t (neoment-room-members d)))
      (neoment-events-handle d (neoment-events-test-join "@bob:s" "Bobby" 100))
      (neoment-events-handle room (neoment-events-test-join "@bob:s" "Bob" 900))
      (should (equal (neoment-room-display-name "!d:s") "Bobby"))
      ;; Heroes and other members use the room too.
      (setf (neoment-room-summary d) '(:heroes ("@bob:s") :joined 2 :invited 0))
      (should (equal (neoment-room-display-name "!d:s") "Bobby"))
      (should (equal (neoment-room-other-members d) '(("@bob:s" . "Bobby")))))))

(ert-deftest neoment-events-display-name-removed ()
  (neoment-events-test
    (neoment-events-test-profile "@bob:s" '(:error (:status 404 :error "nope")))
    (neoment-events-handle room (neoment-events-test-join "@bob:s" "Bob" 100))
    (neoment-events-handle room (let ((e (neoment-events-test-join "@bob:s" nil 200 "Bob")))
                                  (setf (alist-get 'event_id e) "$rm")
                                  e))
    (should (equal (neoment-message-content (neoment-room-get-message room "$rm"))
                   "Membership: @bob:s removed their display name"))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "@bob:s"))))

;; The user's own member events never forget the cached profile name,
;; which the rooms list header shows; a rename fetches it again (#266).
(ert-deftest neoment-events-own-rename-updates-profile-name ()
  ;; A rename from another client reaches the header, which uses the
  ;; global name (#35 review): the profile name is fetched again, never
  ;; set from the member event (#266).
  (neoment-events-test
    (neoment-events-test-profile "@me:s" '(:ok ((displayname . "Old Me"))))
    (should (equal (neoment-display-name "@me:s") "Old Me"))
    (let ((request nil))
      (neoment-test-with-http (lambda (args) (setq request args) 'pending)
        (neoment-events-handle room (neoment-events-test-join "@me:s" "New Me" 100 "Old Me")))
      (should (string-search "/profile/%40me%3As" (plist-get request :url)))
      ;; Meanwhile the old name is kept.
      (should (equal (neoment-display-name "@me:s") "Old Me"))
      (should (equal (neoment-display-name "@me:s" "!r:s") "New Me"))
      (funcall (plist-get request :callback) '(:ok ((displayname . "New Me")))))
    (should (equal (neoment-display-name "@me:s") "New Me"))
    ;; History never changes it.
    (neoment-events-handle-multiple
     room (list (neoment-events-test-join "@me:s" "Ancient Me" 50)) t)
    (should (equal (neoment-display-name "@me:s") "New Me"))))

(ert-deftest neoment-events-own-rename-fetches-profile ()
  (neoment-events-test
    (neoment-events-test-profile "@me:s" '(:ok ((displayname . "Old Me"))))
    ;; Without previous content the event counts as a rename too.
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-events-handle room (neoment-events-test-join "@me:s" "New Me" 100))
      (should (seq-find (lambda (url) (string-search "/profile/%40me%3As" url))
                        (neoment-test-request-urls)))
      ;; The header keeps the cached name, never the user id.
      (should (equal (neoment-display-name "@me:s") "Old Me")))))

(ert-deftest neoment-events-own-room-nickname-keeps-global-name ()
  (neoment-events-test
    (neoment-events-test-profile "@me:s" '(:ok ((displayname . "Me"))))
    (neoment-test-with-http (lambda (_) '(:ok ((displayname . "Me"))))
      (neoment-events-handle room (neoment-events-test-join "@me:s" "Captain" 100 "Me"))
      (should (equal (neoment-display-name "@me:s" "!r:s") "Captain"))
      ;; The header and rooms without a room name keep the profile name.
      (should (equal (neoment-display-name "@me:s") "Me"))
      (should (equal (neoment-display-name "@me:s" "!other:s") "Me"))
      (should (equal (gethash "@me:s" (neoment-client-display-names neoment--client))
                     '("Me" . 0))))))

(ert-deftest neoment-events-own-nickname-failed-fetch-keeps-global-name ()
  ;; A transient failure of the fetch keeps the cached name.
  (neoment-events-test
    (neoment-events-test-profile "@me:s" '(:ok ((displayname . "Me"))))
    (neoment-test-with-http (lambda (_) '(:error (:status 502 :error "Bad gateway")))
      (neoment-events-handle room (neoment-events-test-join "@me:s" "Captain" 100 "Me")))
    (should (equal (neoment-display-name "@me:s") "Me"))))

(ert-deftest neoment-events-own-avatar-change-no-fetch ()
  ;; An avatar-only change in a room with a nickname is no rename.
  (neoment-events-test
    (neoment-events-test-profile "@me:s" '(:ok ((displayname . "Me"))))
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-events-handle room (neoment-events-test-join "@me:s" "Captain" 100 "Captain"))
      (should-not neoment-test--requests))
    (should (equal (neoment-display-name "@me:s") "Me"))
    (should (equal (neoment-display-name "@me:s" "!r:s") "Captain"))))

(ert-deftest neoment-events-removed-name-forgets-cached-profile ()
  ;; A live removal must not fall back to the cached, now stale, profile
  ;; name: it is fetched again (#35 review).
  (neoment-events-test
    (neoment-events-test-profile "@bob:s" '(:ok ((displayname . "Bob"))))
    (neoment-events-handle room (neoment-events-test-join "@bob:s" "Bob" 100))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob"))
    (neoment-events-handle room (neoment-events-test-join "@bob:s" nil 200 "Bob"))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "@bob:s"))
    ;; The profile is fetched again.
    (should (seq-find (lambda (url) (string-search "/profile/" url))
                      (neoment-test-request-urls)))))

(ert-deftest neoment-events-rename-forgets-cached-profile ()
  (neoment-events-test
    (neoment-events-test-profile "@bob:s" '(:ok ((displayname . "Bob"))))
    (neoment-events-handle room (neoment-events-test-join "@bob:s" "Robert" 100 "Bob"))
    (should-not (gethash "@bob:s" (neoment-client-display-names neoment--client)))
    ;; The same name keeps it, and history never forgets it.
    (neoment-events-test-profile "@bob:s" '(:ok ((displayname . "Robert"))))
    (neoment-events-handle room (neoment-events-test-join "@bob:s" "Robert" 200))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-join "@bob:s" "Bobby" 50)) t)
    (should (equal (neoment-display-name "@bob:s") "Robert"))))

(ert-deftest neoment-events-leave-keeps-room-name ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-join "@bob:s" "Bob" 100))
    (neoment-events-handle
     room (neoment-test-event "m.room.member" :id "$l" :ts 200 :sender "@bob:s"
                              :state-key "@bob:s" :content '((membership . "leave"))
                              :unsigned '((prev_content . ((membership . "join"))))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$l"))
                   "Membership: Bob left the room"))
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob"))))

(ert-deftest neoment-events-older-removal-in-history ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-join "@bob:s" "Bob2" 2000))
    (neoment-events-handle-multiple room (list (neoment-events-test-join "@bob:s" nil 100)) t)
    (should (equal (neoment-display-name "@bob:s" "!r:s") "Bob2"))
    ;; A live removal isn't undone by an older history join either.
    (neoment-events-handle room (neoment-events-test-join "@bob:s" nil 3000 "Bob2"))
    (neoment-events-handle-multiple room (list (neoment-events-test-join "@bob:s" "Bob1" 150)) t)
    (should-not (neoment-has-display-name "@bob:s" "!r:s"))))

(ert-deftest neoment-events-redactor-and-alias-names-from-room ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@mod:s" "Mod Here")
    (neoment-test-set-member-name "!o:s" "@mod:s" "Mod There" 5)
    (should (equal (neoment-events--redaction-text "!r:s" "@a:s" "@mod:s" nil)
                   "[Redacted by Mod Here]"))
    (neoment-events-handle room (neoment-events-test-text "a" :id "$a" :ts 1 :sender "@a:s"))
    (neoment-events-handle
     room (neoment-test-event "m.room.redaction" :id "$x" :ts 2 :sender "@mod:s"
                              :content '((redacts . "$a"))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$a"))
                   "[Redacted by Mod Here]"))
    (neoment-events-handle
     room (neoment-test-event "m.room.canonical_alias" :id "$c" :ts 3 :sender "@mod:s"
                              :state-key "" :content '((alias . "#a:s"))))
    (should (equal (neoment-message-content (neoment-room-get-message room "$c"))
                   "Mod Here set the room aliases to #a:s"))))

(defun neoment-events-test-hidden-join (name &optional ts)
  "Return a join over a join of @t:s keeping NAME, sent at TS."
  (neoment-test-event "m.room.member" :sender "@t:s" :state-key "@t:s"
                      :ts (or ts 1000)
                      :content `((membership . "join") (displayname . ,name))
                      :unsigned `((prev_content . ((membership . "join")
                                                   (displayname . ,name))))))

(ert-deftest neoment-events-member-noop-join ()
  (neoment-events-test
    (puthash "@t:s" t (neoment-room-members room))
    (should (equal (neoment-display-name "@t:s" "!r:s") "@t:s"))
    (let ((before (hash-table-count (neoment-room-messages room))))
      ;; The name was unknown: no message, but the room needs a re-render.
      (should (neoment-events-handle
               room (neoment-events-test-hidden-join "T")))
      (should (= (hash-table-count (neoment-room-messages room)) before))
      ;; The same name again changes nothing.
      (should-not (neoment-events-handle
                   room (neoment-events-test-hidden-join "T")))
      (should (= (hash-table-count (neoment-room-messages room)) before)))
    (should (neoment-room-is-member-p "!r:s" "@t:s"))
    (should (equal (neoment-display-name "@t:s" "!r:s") "T"))))

(ert-deftest neoment-events-member-noop-join-marks-changed ()
  (neoment-events-test
    (should (neoment-events-handle-multiple
             room (list (neoment-events-test-hidden-join "T"))))
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-events-test-hidden-join "T"))))))

(ert-deftest neoment-events-member-noop-join-history-fills-name ()
  (neoment-events-test
    (let ((before (hash-table-count (neoment-room-messages room))))
      (neoment-events-handle room (neoment-events-test-hidden-join "T") t)
      (should (= (hash-table-count (neoment-room-messages room)) before)))
    (should (equal (neoment-display-name "@t:s" "!r:s") "T"))))

(ert-deftest neoment-events-member-noop-join-history-keeps-current-name ()
  (neoment-events-test
    ;; Timestamp 0: the name came from joined_members or the profile.
    (neoment-set-display-name "@t:s" "Current" 0)
    (should-not (neoment-events-handle
                 room (neoment-events-test-hidden-join "Old" 5000) t))
    (should (equal (neoment-display-name "@t:s" "!r:s") "Current"))))

;;;; 3.6 Receipts

(defun neoment-events-test-receipt (event-id user &optional ts thread)
  "Return an m.receipt event for USER on EVENT-ID."
  (neoment-test-event
   "m.receipt"
   :content `((,(intern event-id)
               . ((m.read . ((,(intern user)
                              . ,(append (and ts `((ts . ,ts)))
                                         (and thread `((thread_id . ,thread))))))))))))

(ert-deftest neoment-events-receipts ()
  (neoment-events-test
    ;; Other users are ignored.
    (neoment-events-handle room (neoment-events-test-receipt "$o" "@other:s" 5))
    (should-not (neoment-room-read-receipt room))
    ;; Own receipt; sets fully_read when unset.
    (neoment-events-handle room (neoment-events-test-receipt "$a" "@me:s" 100))
    (should (equal (neoment-room-read-receipt room) '(:ts 100 :event-id "$a")))
    (should (equal (neoment-room-fully-read room) "$a"))
    ;; Thread receipt ignored, main accepted.
    (neoment-events-handle room (neoment-events-test-receipt "$t" "@me:s" 200 "$root"))
    (should (equal (plist-get (neoment-room-read-receipt room) :event-id) "$a"))
    (neoment-events-handle room (neoment-events-test-receipt "$m" "@me:s" 150 "main"))
    (should (equal (plist-get (neoment-room-read-receipt room) :event-id) "$m"))
    ;; Older receipt ignored.
    (neoment-events-handle room (neoment-events-test-receipt "$old" "@me:s" 10))
    (should (equal (plist-get (neoment-room-read-receipt room) :event-id) "$m"))
    ;; Receipt without ts moves and keeps ts.
    (neoment-events-handle room (neoment-events-test-receipt "$nots" "@me:s"))
    (should (equal (neoment-room-read-receipt room) '(:ts 150 :event-id "$nots")))
    ;; A local receipt is replaced by the server's, even if older.
    (setf (neoment-room-read-receipt room) '(:event-id "$local" :ts 2000 :is-local t))
    (neoment-events-handle room (neoment-events-test-receipt "$srv" "@me:s" 1000))
    (should (equal (neoment-room-read-receipt room) '(:ts 1000 :event-id "$srv")))))

;; Member read receipts

(defun neoment-events-test-member-receipt (event-id user ts &optional thread type)
  "Return an m.receipt event of TYPE (default m.read) for USER on EVENT-ID."
  (neoment-test-event
   "m.receipt"
   :content `((,(intern event-id)
               . ((,(or type 'm.read)
                   . ((,(intern user)
                       . ,(append (and ts `((ts . ,ts)))
                                  (and thread `((thread_id . ,thread))))))))))))

(defun neoment-events-test-kept-receipt (room thread user)
  "Return USER's kept receipt of THREAD in ROOM."
  (let ((users (neoment-room-thread-receipts room thread)))
    (and users (gethash user users))))

(ert-deftest neoment-events-member-receipts-merge ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-member-receipt "$b" "@bob:s" 100))
    (neoment-events-handle room (neoment-events-test-member-receipt "$c" "@carol:s" 100))
    ;; A sync with only Bob's receipt keeps Carol's.
    (should (neoment-events-handle
             room (neoment-events-test-member-receipt "$b2" "@bob:s" 200)))
    (should (equal (neoment-events-test-kept-receipt room "main" "@bob:s")
                   '(:ts 200 :event-id "$b2")))
    (should (equal (neoment-events-test-kept-receipt room "main" "@carol:s")
                   '(:ts 100 :event-id "$c")))))

(ert-deftest neoment-events-member-receipts-threads ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-member-receipt "$a" "@bob:s" 100))
    (neoment-events-handle
     room (neoment-events-test-member-receipt "$r1" "@bob:s" 200 "$root"))
    (should (equal (plist-get (neoment-events-test-kept-receipt room "main" "@bob:s")
                              :event-id)
                   "$a"))
    (should (equal (plist-get (neoment-events-test-kept-receipt room "$root" "@bob:s")
                              :event-id)
                   "$r1"))
    ;; "main" is the main thread.
    (neoment-events-handle
     room (neoment-events-test-member-receipt "$m" "@bob:s" 300 "main"))
    (should (equal (plist-get (neoment-events-test-kept-receipt room "main" "@bob:s")
                              :event-id)
                   "$m"))))

(ert-deftest neoment-events-member-receipts-types ()
  (neoment-events-test
    ;; The current user's private thread receipt is kept.
    (neoment-events-handle
     room (neoment-events-test-member-receipt "$r1" "@me:s" 100 "$root" 'm.read.private))
    (should (equal (plist-get (neoment-events-test-kept-receipt room "$root" "@me:s")
                              :event-id)
                   "$r1"))
    ;; Other receipt types are ignored.
    (neoment-events-handle
     room (neoment-events-test-member-receipt "$x" "@bob:s" 100 nil 'm.other))
    (should-not (neoment-events-test-kept-receipt room "main" "@bob:s"))))

(ert-deftest neoment-events-member-receipts-event-ts ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "hi" :id "$a" :ts 40))
    (neoment-events-handle room (neoment-events-test-member-receipt "$a" "@bob:s" 500))
    (should (equal (neoment-events-test-kept-receipt room "main" "@bob:s")
                   '(:ts 500 :event-id "$a" :event-ts 40)))
    ;; Not loaded: kept with no event timestamp.
    (neoment-events-handle room (neoment-events-test-member-receipt "$x" "@bob:s" 600))
    (should (equal (neoment-events-test-kept-receipt room "main" "@bob:s")
                   '(:ts 600 :event-id "$x")))))

(ert-deftest neoment-events-member-receipts-forward-only ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-member-receipt "$a" "@bob:s" 1000))
    (neoment-events-handle room (neoment-events-test-member-receipt "$b" "@bob:s" 2000))
    (should (equal (plist-get (neoment-events-test-kept-receipt room "main" "@bob:s")
                              :event-id)
                   "$b"))
    ;; Older and equal receipts are ignored and change nothing.
    (should-not (neoment-events-handle
                 room (neoment-events-test-member-receipt "$old" "@bob:s" 1000)))
    (should-not (neoment-events-handle
                 room (neoment-events-test-member-receipt "$eq" "@bob:s" 2000)))
    (should (equal (plist-get (neoment-events-test-kept-receipt room "main" "@bob:s")
                              :event-id)
                   "$b"))
    ;; A receipt without ts moves.
    (neoment-events-handle room (neoment-events-test-member-receipt "$nots" "@bob:s" nil))
    (should (equal (plist-get (neoment-events-test-kept-receipt room "main" "@bob:s")
                              :event-id)
                   "$nots"))))

(ert-deftest neoment-events-member-receipts-greatest-in-event ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event
           "m.receipt"
           :content '(($late . ((m.read . ((@bob:s . ((ts . 300)))))))
                      ($early . ((m.read . ((@bob:s . ((ts . 100))))))))))
    (should (equal (plist-get (neoment-events-test-kept-receipt room "main" "@bob:s")
                              :event-id)
                   "$late"))))

(ert-deftest neoment-events-another-member-receipt ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "hi" :id "$a" :ts 100))
    (let ((unread (neoment-room-unread-p room)))
      (neoment-events-handle room (neoment-events-test-member-receipt "$a" "@bob:s" 200))
      (should-not (neoment-room-read-receipt room))
      (should (eq (neoment-room-unread-p room) unread)))))

(ert-deftest neoment-events-member-receipts-untracked-no-change ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    ;; Kept, but an untracked room does not report a change for it.
    (should-not (neoment-events-handle
                 room (neoment-events-test-member-receipt "$a" "@bob:s" 200)))
    (should (neoment-events-test-kept-receipt room "main" "@bob:s"))))

;;;; 3.7 Async replies and display names

(ert-deftest neoment-events-async-reply ()
  (let ((neoment--client nil) (changed nil) (pending nil))
    (neoment-test-new-client)
    (neoment-events-reset-caches)
    (let ((room (neoment-get-room "!r:s"))
          (neoment-client-room-changed-functions (list (lambda (id) (push id changed)))))
      (neoment-room-set-tracked room t)
      (neoment-test-with-http (lambda (args) (push args pending) 'pending)
        (neoment-events-handle
         room (neoment-events-test-text
               "answer" :id "$reply" :ts 10
               :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
        (let* ((msg (neoment-room-get-message room "$reply"))
               (replied (neoment-message-replying-to msg)))
          (should (neoment-message-placeholder replied))
          (should (equal (neoment-message-id replied) "$orig"))
          (let ((req (seq-find (lambda (r) (string-search "/event/" (plist-get r :url))) pending)))
            (should (equal (plist-get req :url)
                           "https://hs.example/_matrix/client/v3/rooms/%21r%3As/event/%24orig"))
            (funcall (plist-get req :callback)
                     `(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
                            (origin_server_ts . 5)
                            (content . ((body . "question") (m.mentions . ((user_ids "@me:s")))))
                            (unsigned . ((m.relations
                                          . ((m.replace
                                              . ((type . "m.room.message") (event_id . "$e")
                                                 (sender . "@bob:s") (origin_server_ts . 6)
                                                 (content . ((body . "* q2")
                                                             (m.new_content . ((body . "q2")))
                                                             (m.relates_to
                                                              . ((rel_type . "m.replace")
                                                                 (event_id . "$orig")))))))))))))))
          (should-not (neoment-message-placeholder replied))
          (should (equal (neoment-message-sender replied) "@bob:s"))
          (should (equal (neoment-message-content replied) "q2"))
          (should (equal (neoment-message-id replied) "$orig"))
          (should (member "!r:s" changed)))))))

(ert-deftest neoment-events-async-reply-foreign-replacement ()
  (let ((neoment--client nil) (pending nil))
    (neoment-test-new-client)
    (neoment-events-reset-caches)
    (let ((room (neoment-get-room "!r:s"))
          (neoment-client-room-changed-functions nil))
      (neoment-room-set-tracked room t)
      (neoment-test-with-http (lambda (args) (push args pending) 'pending)
        (neoment-events-handle
         room (neoment-events-test-text
               "answer" :id "$reply" :ts 10
               :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
        (let ((replied (neoment-message-replying-to (neoment-room-get-message room "$reply")))
              (req (seq-find (lambda (r) (string-search "/event/" (plist-get r :url))) pending)))
          (funcall (plist-get req :callback)
                   `(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
                          (origin_server_ts . 5)
                          (content . ((body . "question")))
                          (unsigned . ((m.relations
                                        . ((m.replace
                                            . ((type . "m.room.message") (event_id . "$e")
                                               (sender . "@mallory:s") (origin_server_ts . 6)
                                               (content . ((body . "* hacked")
                                                           (m.new_content . ((body . "hacked"))))))))))))))
          (should (equal (neoment-message-sender replied) "@bob:s"))
          (should (equal (neoment-message-content replied) "question")))))))

(defun neoment-events-test-reply-fetch (fetched &rest props)
  "Handle a reply $reply, answer its fetch with FETCHED and return the reply.
PROPS are passed to `neoment-events-test-text'; their :extra is added to
the reply relation.  PROPS may also hold :target, the replied event id
\(default $orig), and :ts, the reply's timestamp (default 10)."
  (let ((pending nil) (room (neoment-get-room "!r:s")))
    (neoment-test-with-http (lambda (args) (push args pending) 'pending)
      (neoment-events-handle
       room (apply #'neoment-events-test-text
                   "answer" :id "$reply" :ts (or (plist-get props :ts) 10)
                   :extra (cons `(m.relates_to
                                  . ((m.in_reply_to
                                      . ((event_id . ,(or (plist-get props :target)
                                                          "$orig"))))))
                                (plist-get props :extra))
                   props))
      ;; A reply to a loaded message sends no request.
      (when-let* ((req (seq-find (lambda (r) (string-search "/event/" (plist-get r :url)))
                                 pending)))
        (funcall (plist-get req :callback) fetched)))
    (neoment-room-get-message room "$reply")))

(ert-deftest neoment-events-async-reply-redacted ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@mod:s" "Mod")
    (let* ((reply (neoment-events-test-reply-fetch
                   '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
                          (origin_server_ts . 5) (content)
                          (unsigned . ((redacted_because . ((sender . "@mod:s")))))))))
           (replied (neoment-message-replying-to reply)))
      (should replied)
      (should-not (neoment-message-placeholder replied))
      (should (equal (neoment-message-sender replied) "@bob:s"))
      (should (equal (neoment-message-content replied) "[Redacted by Mod]"))
      (should (neoment-message-was-redacted replied)))))

;; A bundled edit does not override the redaction of a fetched reply.
(ert-deftest neoment-events-async-reply-redacted-with-bundled-edit ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch
                   '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
                          (origin_server_ts . 5) (content)
                          (unsigned
                           . ((redacted_because . ((sender . "@bob:s")))
                              (m.relations
                               . ((m.replace
                                   . ((type . "m.room.message") (event_id . "$e")
                                      (sender . "@bob:s") (origin_server_ts . 6)
                                      (content
                                       . ((msgtype . "m.text") (body . "* secret")
                                          (m.new_content
                                           . ((msgtype . "m.text") (body . "secret")))))))))))))))
           (replied (neoment-message-replying-to reply)))
      (should (equal (neoment-message-content replied) "[Redacted]"))
      (should (neoment-message-was-redacted replied)))))

(ert-deftest neoment-events-async-reply-unavailable ()
  (neoment-events-test
    (let ((reply (neoment-events-test-reply-fetch
                  '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
                         (origin_server_ts . 5) (content))))))
      (should-not (neoment-message-replying-to reply)))))

;; A reply's mentions are only its own `m.mentions', never the replied message's.
(ert-deftest neoment-events-reply-loaded-mentions-not-inherited ()
  (neoment-events-test
    (neoment-events-test-reply-fetch
     '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
            (origin_server_ts . 5)
            (content . ((body . "hey @me") (m.mentions . ((user_ids "@me:s"))))))))
    ;; $orig is now loaded in the reply cache.
    (neoment-events-handle
     room (neoment-events-test-text
           "answer 2" :id "$reply2" :ts 11
           :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
    (let ((reply (neoment-room-get-message room "$reply2")))
      (should-not (neoment-message-placeholder (neoment-message-replying-to reply)))
      (should-not (neoment-message-mentions reply)))))

(ert-deftest neoment-events-reply-fetched-mentions-not-inherited ()
  (neoment-events-test
    (let ((reply (neoment-events-test-reply-fetch
                  '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
                         (origin_server_ts . 5)
                         (content . ((body . "hey @me") (m.mentions . ((user_ids "@me:s")))))))
                  :extra '((m.mentions . ((user_ids "@carol:s")))))))
      (should-not (neoment-message-placeholder (neoment-message-replying-to reply)))
      (should (equal (neoment-message-mentions reply) '("@carol:s"))))))

(ert-deftest neoment-events-reply-to-own-message-no-implicit-mention ()
  (neoment-events-test
    (let ((reply (neoment-events-test-reply-fetch
                  '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@me:s")
                         (origin_server_ts . 5) (content . ((body . "question")))))
                  :sender "@bob:s")))
      (should (equal (neoment-message-sender reply) "@bob:s"))
      (should (equal (neoment-message-sender (neoment-message-replying-to reply)) "@me:s"))
      (should-not (neoment-message-mentions reply)))))

(defun neoment-events-test-shown (room quote)
  "Return the message a reply quoting QUOTE shows in ROOM.
That is the room's message while ROOM stores it, else QUOTE."
  (neoment-room-replied-message
   room (neoment-message--create :id "$any-reply" :replying-to quote)))

(ert-deftest neoment-events-room-replied-message ()
  (neoment-events-test
    (let* ((quote (neoment-message--create :id "$orig" :content "old"))
           (reply (neoment-message--create :id "$reply" :replying-to quote)))
      ;; Not loaded: the quote.
      (should (eq (neoment-room-replied-message room reply) quote))
      ;; Loaded: the room's message, found by the quote's id even when it
      ;; shows an edit whose id it holds.
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s")
                  (neoment-events-test-edit "$e" "$orig" "new" 6 "@bob:s")))
      (let ((stored (neoment-room-get-message room "$orig")))
        (should (equal (neoment-message-id stored) "$e"))
        (should (eq (neoment-room-replied-message room reply) stored)))
      ;; No reply.
      (should-not (neoment-room-replied-message
                   room (neoment-message--create :id "$plain"))))))

(ert-deftest neoment-events-messages-removing-hook ()
  (neoment-events-test
    (let* ((calls nil)
           (neoment-client-messages-removing-functions
            (list (lambda (r messages)
                    ;; Run before the removal: the room still stores them.
                    (should (seq-every-p
                             (lambda (m)
                               (eq (neoment-room-get-message
                                    r (neoment-message-effective-id m))
                                   m))
                             messages))
                    (push (cons r (sort (mapcar #'neoment-message-id messages)
                                        #'string<))
                          calls)))))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text "a" :id "$a" :ts 5)
                  (neoment-events-test-text "b" :id "$b" :ts 6)))
      ;; Untracking removes all but the kept message.
      (neoment-room-set-tracked room nil)
      (should (equal calls (list (cons room '("$a")))))
      ;; A newer message replaces the kept one.
      (setq calls nil)
      (neoment-events-handle room (neoment-events-test-text "c" :id "$c" :ts 7))
      (should (equal calls (list (cons room '("$b")))))
      ;; An older message replaces nothing.
      (setq calls nil)
      (neoment-events-handle room (neoment-events-test-text "z" :id "$z" :ts 1))
      (should-not calls)
      ;; Tracking again removes every message.
      (neoment-room-set-tracked room t)
      (should (equal calls (list (cons room '("$c")))))
      (should (zerop (hash-table-count (neoment-room-messages room)))))))

(defconst neoment-events-test-fetched-orig
  '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
         (origin_server_ts . 5) (content . ((msgtype . "m.text") (body . "question")))))
  "Fetch result of the replied event $orig, sent by @bob:s.")

;; $orig is loaded in the room and quoted by $reply.
(ert-deftest neoment-events-reply-quote-follows-edit ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      ;; The handler reports the change, so the quote is rendered again.
      (should (neoment-events-handle
               room (neoment-events-test-edit "$e" "$orig" "new" 20 "@bob:s")))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "new"))
      (should (equal (neoment-message-id quote) "$orig"))
      (should (eq quote (neoment-message-replying-to
                         (neoment-room-get-message room "$reply")))))))

;; The rendered quote of a reply shows the room's message, not the
;; cached quote.
(ert-deftest neoment-events-reply-quote-rendered-from-loaded-message ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (setf (neoment-message-content quote) "old")
      (neoment-events-handle
       room (neoment-events-test-edit "$e" "$orig" "new" 20 "@bob:s"))
      (should (eq (neoment-room-replied-message room reply)
                  (neoment-room-get-message room "$orig")))
      (should (equal (neoment-message-content quote) "old")))))

(ert-deftest neoment-events-reply-quote-follows-redaction ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (should (neoment-events-handle
               room (neoment-test-event "m.room.redaction" :id "$x" :ts 20
                                        :content '((redacts . "$orig") (reason . "spam")))))
      (let ((shown (neoment-events-test-shown room quote)))
        ;; The default sender @alice:s is not the author @bob:s.
        (should (equal (neoment-message-content shown) "[Redacted by @alice:s: spam]"))
        (should (neoment-message-was-redacted shown))
        (should-not (neoment-message-attachment shown))))))

;; A quote filled from the room's message, when the message leaves the
;; room, takes its edit state, as a live edit applied to the quote of an
;; unloaded message would set it.
(ert-deftest neoment-events-reply-quote-filled-keeps-edit-state ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
      (should (neoment-events-handle
               room (neoment-events-test-edit "$e" "$orig" "new" 20 "@bob:s")))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "new"))
      ;; Redacting the only edit reverts the room's $orig, which the
      ;; quote shows.
      (should (neoment-events-test-redact room "$e" 30))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "question"))
      ;; Edited again, then the room keeps $reply only: the quote takes
      ;; the version and edit state $orig shows.
      (neoment-events-handle
       room (neoment-events-test-edit "$e2" "$orig" "newer" 40 "@bob:s"))
      (neoment-room-set-tracked room nil)
      (should-not (neoment-room-get-message room "$orig"))
      (should (equal (neoment-message-content quote) "newer"))
      (should (equal (neoment-message-id quote) "$orig"))
      (should (equal (neoment-message-edit-data quote)
                     '(:id "$orig" :timestamp 40 :edit-id "$e2")))
      ;; Redacting that edit reverts the quote, which records no edit.
      (neoment-events-test-redact room "$e2" 50)
      (should (equal (neoment-message-content quote) "question"))
      (should (equal (neoment-message-id quote) "$orig"))
      (should-not (neoment-message-edit-data quote)))))

;; Once the room drops $orig, the edit state taken from it still orders
;; later live edits of the quote.
(ert-deftest neoment-events-reply-quote-filled-ignores-older-edit ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
      (neoment-events-handle
       room (neoment-events-test-edit "$e" "$orig" "new" 20 "@bob:s"))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "new"))
      ;; The untracked room keeps only its last message, $reply then $n.
      (neoment-room-set-tracked room nil)
      (neoment-events-handle room (neoment-events-test-text "later" :id "$n" :ts 25))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$n")))
      (neoment-events-handle
       room (neoment-events-test-edit "$e0" "$orig" "older" 15 "@bob:s"))
      (should (equal (neoment-message-content quote) "new"))
      (neoment-events-handle
       room (neoment-events-test-edit "$e2" "$orig" "newer" 30 "@bob:s"))
      (should (equal (neoment-message-content quote) "newer")))))

;; $orig is known only through the fetched quote.
(ert-deftest neoment-events-reply-quote-unloaded-target ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-edit "$e" "$orig" "new" 20 "@bob:s"))
      (should (equal (neoment-message-content quote) "new"))
      (should (equal (neoment-message-id quote) "$orig"))
      ;; An older edit does not override it.
      (neoment-events-handle
       room (neoment-events-test-edit "$e0" "$orig" "older" 10 "@bob:s"))
      (should (equal (neoment-message-content quote) "new"))
      (neoment-events-handle
       room (neoment-test-event "m.room.redaction" :id "$x" :ts 30
                                :content '((redacts . "$orig"))))
      ;; The default sender @alice:s is not the author @bob:s.
      (should (equal (neoment-message-content quote) "[Redacted by @alice:s]"))
      (should (neoment-message-was-redacted quote))
      ;; A later edit does not undo the redaction.
      (neoment-events-handle
       room (neoment-events-test-edit "$e2" "$orig" "again" 40 "@bob:s"))
      (should (equal (neoment-message-content quote) "[Redacted by @alice:s]")))))

(ert-deftest neoment-events-reply-quote-follows-edit-mentions ()
  ;; Loaded target.
  (neoment-events-test
    (neoment-events-handle
     room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))))
      (neoment-events-handle
       room (neoment-events-test-mentions-edit "$e" "$orig" '("@me:s") 20 "@bob:s"))
      (should (equal (neoment-message-mentions (neoment-events-test-shown room quote))
                     '("@me:s")))))
  ;; Unloaded target.
  (neoment-events-test
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))))
      (neoment-events-handle
       room (neoment-events-test-mentions-edit "$e" "$orig" '("@me:s") 20 "@bob:s"))
      (should (equal (neoment-message-mentions quote) '("@me:s"))))))

(defun neoment-events-test-fetched-replaced-image (new-content)
  "Return the fetch result of image $orig by @bob:s replaced by NEW-CONTENT.
The replacement's top-level content mentions @dan:s."
  `(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
         (origin_server_ts . 5)
         (content . ((msgtype . "m.image") (body . "pic") (url . "mxc://s/old")))
         (unsigned
          . ((m.relations
              . ((m.replace
                  . ((type . "m.room.message") (event_id . "$e")
                     (sender . "@bob:s") (origin_server_ts . 6)
                     (content
                      . ((msgtype . "m.image") (body . "* pic") (url . "mxc://s/img")
                         (m.mentions . ((user_ids "@dan:s")))
                         (m.new_content . ,new-content)
                         (m.relates_to . ((rel_type . "m.replace")
                                          (event_id . "$orig"))))))))))))))

(ert-deftest neoment-events-fetched-replacement-mentions-and-attachment ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch
                   (neoment-events-test-fetched-replaced-image
                    '((msgtype . "m.image") (body . "pic") (url . "mxc://s/new")
                      (m.mentions . ((user_ids "@carol:s" "@dan:s")))))
                   :sender "@bob:s"
                   :extra '((m.mentions . ((user_ids "@carol:s"))))))
           (quote (neoment-message-replying-to reply)))
      (should (equal (neoment-message-mentions quote) '("@carol:s" "@dan:s")))
      (should (equal (plist-get (neoment-message-attachment quote) :mxc-url)
                     "mxc://s/new"))
      (should (equal (neoment-message-mentions reply) '("@carol:s"))))))

(ert-deftest neoment-events-fetched-replacement-malformed-mentions ()
  (pcase-dolist (`(,ids . ,expected) neoment-events-test-malformed-mentions)
    (neoment-events-test
      (let ((quote (neoment-message-replying-to
                    (neoment-events-test-reply-fetch
                     (neoment-events-test-fetched-replaced-image
                      `((msgtype . "m.image") (body . "new") (url . "mxc://s/new")
                        (m.mentions . ((user_ids . ,ids)))))))))
        (should (equal (neoment-message-content quote) "new"))
        (should (equal (neoment-message-mentions quote) expected))))))

(ert-deftest neoment-events-fetched-replacement-without-replace-relation ()
  (neoment-events-test
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch
                   '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
                          (origin_server_ts . 5)
                          (content . ((body . "question") (m.mentions . ((user_ids "@me:s")))))
                          (unsigned
                           . ((m.relations
                               . ((m.replace
                                   . ((type . "m.room.message") (event_id . "$e")
                                      (sender . "@bob:s") (origin_server_ts . 6)
                                      (content . ((body . "* q2")
                                                  (m.new_content
                                                   . ((body . "q2")
                                                      (m.mentions . ((user_ids "@x:s")))))))))))))))))))
      (should (equal (neoment-message-content quote) "question"))
      (should (equal (neoment-message-mentions quote) '("@me:s"))))))

(ert-deftest neoment-events-fetched-replacement-unusable-attachment ()
  (neoment-events-test
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch
                   (neoment-events-test-fetched-replaced-image
                    '((msgtype . "m.image") (body . "pic")))))))
      (should (eq (plist-get (neoment-message-attachment quote) :type) 'image))
      (should (equal (plist-get (neoment-message-attachment quote) :mxc-url)
                     "mxc://s/img")))))

(ert-deftest neoment-events-reply-quote-invalid-edit-ignored ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-edit "$e" "$orig" "hacked" 20 "@mallory:s"))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "question"))
      (should (equal (neoment-message-content quote) "question")))))

(ert-deftest neoment-events-reply-quote-invalid-edit-ignored-unloaded ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-edit "$e" "$orig" "hacked" 20 "@mallory:s"))
      (should (equal (neoment-message-content quote) "question")))))

;;;; Issue #46: stale reply quotes

(defmacro neoment-events-test-changed (&rest body)
  "Run BODY recording the ids of changed rooms in `changed', newest first."
  (declare (indent 0))
  `(let* ((changed nil)
          (neoment-client-room-changed-functions
           (list (lambda (id) (push id changed)))))
     ,@body))

(ert-deftest neoment-events-reply-quote-untracked-redaction ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-room-set-tracked room nil)
      (neoment-events-test-changed
        (neoment-events-handle
         room (neoment-test-event "m.room.redaction" :id "$x" :ts 20
                                  :content '((redacts . "$orig") (reason . "spam"))))
        (should (equal (neoment-message-content quote) "[Redacted by @alice:s: spam]"))
        (should (neoment-message-was-redacted quote))
        (should (zerop (hash-table-count (neoment-room-pending-events room))))
        (should (member "!r:s" changed))))))

(ert-deftest neoment-events-reply-quote-untracked-redacts-kept-message ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-room-set-tracked room nil)
      ;; The room now keeps $orig, newer than $reply, as its last message.
      (neoment-events-handle
       room (neoment-events-test-text "question" :id "$orig" :ts 15 :sender "@bob:s"))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$orig")))
      (should (neoment-events-test-redact room "$orig" 20))
      (should (neoment-message-was-redacted (neoment-room-get-message room "$orig")))
      (let ((shown (neoment-events-test-shown room quote)))
        (should (neoment-message-was-redacted shown))
        (should (equal (neoment-message-content shown) "[Redacted by @alice:s]")))
      ;; A newer message replaces $orig: the quote keeps its version.
      (neoment-events-handle room (neoment-events-test-text "later" :id "$n" :ts 25))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$n")))
      (should (neoment-message-was-redacted quote))
      (should (equal (neoment-message-content quote) "[Redacted by @alice:s]")))))


(ert-deftest neoment-events-reply-quote-untracked-redacted-edit ()
  (neoment-events-test
    ;; The quote is fetched while the room is tracked, since an
    ;; untracked room does not fetch replies.  $reply is older than $h,
    ;; so the untracked room then keeps $h as its last message.
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch
                   '(:ok ((type . "m.room.message") (event_id . "$h") (sender . "@bob:s")
                          (origin_server_ts . 5)
                          (content . ((msgtype . "m.text") (body . "hello")))))
                   :target "$h" :ts 3))))
      (neoment-room-set-tracked room nil)
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text "hello" :id "$h" :ts 5 :sender "@bob:s")
                  (neoment-events-test-edit "$he" "$h" "hi" 10 "@bob:s")))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$h")))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "hi"))
      (neoment-events-test-changed
        (should (neoment-events-test-redact room "$he" 11))
        (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                       "hello"))
        (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                       "hello"))
        (should (zerop (hash-table-count (neoment-room-pending-events room)))))
      ;; A newer message replaces $h: the quote keeps its version.
      (neoment-events-handle room (neoment-events-test-text "later" :id "$n" :ts 25))
      (should (equal (neoment-message-content quote) "hello"))
      (should-not (neoment-message-edit-data quote)))))

;; Spec: Untracked room replaces its kept replied message.
(ert-deftest neoment-events-reply-quote-untracked-kept-message-replaced ()
  (neoment-events-test
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch
                   '(:ok ((type . "m.room.message") (event_id . "$h") (sender . "@bob:s")
                          (origin_server_ts . 5)
                          (content . ((msgtype . "m.text") (body . "hello")))))
                   :target "$h" :ts 3))))
      (neoment-room-set-tracked room nil)
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text "hello" :id "$h" :ts 5 :sender "@bob:s")
                  (neoment-events-test-edit "$he" "$h" "hi" 10 "@bob:s")))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$h")))
      (should (equal (neoment-message-content quote) "hello"))
      (neoment-events-handle room (neoment-events-test-text "later" :id "$n" :ts 25))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$n")))
      (should (equal (neoment-message-content quote) "hi"))
      (should (equal (neoment-message-id quote) "$h"))
      ;; It follows later changes as the quote of an unloaded message.
      (neoment-events-test-redact room "$he" 30)
      (should (equal (neoment-message-content quote) "hello")))))

;; Spec: Quote shows a pending edit released when the message loads.
(ert-deftest neoment-events-reply-quote-pending-edit-released-on-load ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-edit "$e" "$orig" "new" 20 "@bob:s"))
      (should-not (neoment-room-get-message room "$orig"))
      (should (equal (neoment-message-content quote) "new"))
      (should (gethash "$orig" (neoment-room-pending-events room)))
      ;; Pending events are released only when handling several events.
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text "question" :id "$orig" :ts 5
                                            :sender "@bob:s")))
      (let ((shown (neoment-room-replied-message room reply)))
        (should (eq shown (neoment-room-get-message room "$orig")))
        (should (equal (neoment-message-content shown) "new")))
      (neoment-room-set-tracked room nil)
      (should (equal (neoment-message-content quote) "new")))))

;; Tracking a room again snapshots its kept message into the quote.
(ert-deftest neoment-events-reply-quote-retrack-fills-from-kept-message ()
  (neoment-events-test
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch
                   '(:ok ((type . "m.room.message") (event_id . "$h") (sender . "@bob:s")
                          (origin_server_ts . 5)
                          (content . ((msgtype . "m.text") (body . "hello")))))
                   :target "$h" :ts 3))))
      (neoment-room-set-tracked room nil)
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text "hello" :id "$h" :ts 5 :sender "@bob:s")
                  (neoment-events-test-edit "$he" "$h" "hi" 10 "@bob:s")))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$h")))
      (should (equal (neoment-message-content quote) "hello"))
      (should (gethash "!r:s $h" neoment-events--reply-cache))
      (neoment-room-set-tracked room t)
      (should (zerop (hash-table-count (neoment-room-messages room))))
      (should (equal (neoment-message-content quote) "hi"))
      (should (equal (neoment-message-id quote) "$h")))))

;; $orig is known only through the fetched quote, which shows the edit $e.
(ert-deftest neoment-events-reply-quote-unloaded-redacted-edit ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-edit "$e" "$orig" "new" 20 "@bob:s"))
      (should (equal (neoment-message-content quote) "new"))
      ;; Redacting an edit the quote does not show changes nothing.
      (neoment-events-handle
       room (neoment-events-test-edit "$e0" "$orig" "older" 10 "@bob:s"))
      (neoment-events-test-redact room "$e0" 25)
      (should (equal (neoment-message-content quote) "new"))
      (neoment-events-test-changed
        (neoment-events-test-redact room "$e" 30)
        (should (equal (neoment-message-content quote) "question"))
        (should-not (neoment-message-edit-data quote))
        (should (equal (neoment-message-id quote) "$orig"))
        (should (member "!r:s" changed)))
      ;; Loading $orig later applies the pending edit and its redaction.
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s")))
      (should (equal (neoment-message-content (neoment-room-get-message room "$orig"))
                     "question"))
      (should (equal (neoment-message-content quote) "question")))))

(ert-deftest neoment-events-reply-quote-untracked-unloaded-redacted-edit ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      ;; The untracked room keeps $reply, not $orig.
      (neoment-room-set-tracked room nil)
      (neoment-events-handle
       room (neoment-events-test-edit "$e" "$orig" "new" 20 "@bob:s"))
      (should (equal (neoment-message-content quote) "new"))
      (neoment-events-test-changed
        (neoment-events-test-redact room "$e" 30)
        (should (equal (neoment-message-content quote) "question"))
        (should (equal (neoment-message-content reply) "answer"))
        (should (zerop (hash-table-count (neoment-room-pending-events room))))
        (should (member "!r:s" changed))))))

;; A quote filled from the loaded message follows that message's edit.
(ert-deftest neoment-events-reply-quote-loaded-then-unloaded-redacted-edit ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s")
                (neoment-events-test-edit "$e" "$orig" "new" 6 "@bob:s")))
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      ;; The quote shows the room's message.
      (neoment-events-handle
       room (neoment-events-test-edit "$e2" "$orig" "newer" 7 "@bob:s"))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "newer"))
      ;; The room is untracked and keeps $reply only.
      (neoment-room-set-tracked room nil)
      (should-not (neoment-room-get-message room "$orig"))
      ;; The quote copied the room's earlier edit $e, and reverts to it.
      (neoment-events-test-redact room "$e2" 30)
      (should (equal (neoment-message-content quote) "new"))
      (should (equal (neoment-message-id quote) "$orig")))))

(ert-deftest neoment-events-reply-quote-reopen-redacted ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-room-set-tracked room nil)
      (neoment-room-set-tracked room t)
      (neoment-events-handle-multiple
       room (list (neoment-test-event
                   "m.room.message" :id "$orig" :ts 5 :sender "@bob:s"
                   :unsigned '((redacted_because
                                . ((type . "m.room.redaction") (sender . "@alice:s")
                                   (content . ((redacts . "$orig"))))))))
       t)
      (let ((shown (neoment-events-test-shown room quote)))
        (should (eq shown (neoment-room-get-message room "$orig")))
        (should (neoment-message-was-redacted shown))
        (should-not (equal (neoment-message-content shown) "question"))))))

(ert-deftest neoment-events-reply-quote-bundled-edit ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      ;; The buffer is closed and opened again.
      (neoment-room-set-tracked room nil)
      (neoment-room-set-tracked room t)
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text
                   "question" :id "$orig" :ts 5 :sender "@bob:s"
                   :unsigned `((m.relations
                                . ((m.replace
                                    . ,(neoment-events-test-edit
                                        "$e" "$orig" "new" 6 "@bob:s"))))))
                  (neoment-events-test-text
                   "answer" :id "$reply" :ts 10
                   :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
       t)
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "new"))
      (should (equal (neoment-message-id quote) "$orig"))
      (should (eq quote (neoment-message-replying-to
                         (neoment-room-get-message room "$reply"))))
      ;; The quote knows the edit it shows: redacting it after the room
      ;; is closed, when the room keeps $reply only, reverts the quote.
      (neoment-room-set-tracked room nil)
      (should (equal (neoment-message-content quote) "new"))
      (neoment-events-test-redact room "$e" 30)
      (should (equal (neoment-message-content quote) "question")))))

(defconst neoment-events-test-fetched-orig-bundled-edit
  `(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
         (origin_server_ts . 5) (content . ((msgtype . "m.text") (body . "question")))
         (unsigned . ((m.relations
                       . ((m.replace
                           . ,(neoment-events-test-edit "$e" "$orig" "new" 20 "@bob:s"))))))))
  "Fetch result of $orig from @bob:s, bundling its edit $e to \"new\" at ts 20.")

;; The fetched quote records the bundled edit it shows, and keeps the
;; edited event's own id and timestamp.
(ert-deftest neoment-events-reply-quote-fetched-bundled-edit-state ()
  (neoment-events-test
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch
                   neoment-events-test-fetched-orig-bundled-edit))))
      (should (equal (neoment-message-content quote) "new"))
      (should (equal (neoment-message-id quote) "$orig"))
      (should (equal (neoment-message-timestamp quote) 5))
      (should (equal (neoment-message-edit-data quote)
                     '(:id "$orig" :timestamp 20 :edit-id "$e")))
      (should (equal (plist-get (neoment-message-original quote) :content)
                     "question")))))

;; A live edit older than the bundled edit does not change the quote.
(ert-deftest neoment-events-reply-quote-fetched-bundled-edit-ordering ()
  (neoment-events-test
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch
                   neoment-events-test-fetched-orig-bundled-edit))))
      (neoment-events-handle
       room (neoment-events-test-edit "$e0" "$orig" "older" 15 "@bob:s"))
      (should (equal (neoment-message-content quote) "new"))
      (neoment-events-handle
       room (neoment-events-test-edit "$e2" "$orig" "newer" 30 "@bob:s"))
      (should (equal (neoment-message-content quote) "newer"))
      (should (equal (neoment-message-id quote) "$orig")))))

;; Redacting the bundled edit reverts the fetched quote.
(ert-deftest neoment-events-reply-quote-fetched-bundled-edit-redacted ()
  (neoment-events-test
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch
                   neoment-events-test-fetched-orig-bundled-edit))))
      (neoment-events-test-changed
        (neoment-events-test-redact room "$e" 30)
        (should (equal (neoment-message-content quote) "question"))
        (should (equal (neoment-message-id quote) "$orig"))
        (should-not (neoment-message-edit-data quote))
        (should (member "!r:s" changed))))))

;; A quote whose fetch failed is filled when its message is loaded.
(ert-deftest neoment-events-reply-quote-failed-fetch-filled-on-load ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch '(:error (:status 500))))
           (quote (neoment-message-replying-to reply))
           (entry (gethash "!r:s $orig" neoment-events--reply-cache)))
      (should (neoment-message-placeholder quote))
      (should (plist-get entry :failed))
      (should (neoment-events-handle
               room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s")))
      (let ((shown (neoment-events-test-shown room quote)))
        (should-not (neoment-message-placeholder shown))
        (should (equal (neoment-message-content shown) "question"))
        (should (equal (neoment-message-sender shown) "@bob:s")))
      ;; A new reply to the loaded $orig fetches nothing.
      (neoment-test-with-http (lambda (_) 'pending)
        (neoment-events-handle
         room (neoment-events-test-text
               "again" :id "$reply2" :ts 11
               :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
        (should-not (neoment-test-request-urls)))
      (should (eq (neoment-message-replying-to (neoment-room-get-message room "$reply2"))
                  quote))
      (should-not (plist-get entry :failed))
      (should-not (memq (neoment-room-get-message room "$reply2")
                        (plist-get entry :waiting)))
      ;; When $orig leaves the room, the quote keeps its version.
      (neoment-room-set-tracked room nil)
      (should-not (neoment-message-placeholder quote))
      (should (equal (neoment-message-content quote) "question"))
      (should-not (plist-get entry :waiting)))))

;; A fetch answered after the message was loaded keeps the room's version.
(ert-deftest neoment-events-reply-quote-late-fetch-after-load ()
  (neoment-events-test
    (let ((pending nil))
      (neoment-test-with-http (lambda (args) (push args pending) 'pending)
        (neoment-events-handle
         room (neoment-events-test-text
               "answer" :id "$reply" :ts 10
               :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
        (let ((quote (neoment-message-replying-to (neoment-room-get-message room "$reply"))))
          (neoment-events-handle-multiple
           room (list (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s")
                      (neoment-events-test-edit "$e" "$orig" "new" 6 "@bob:s")))
          (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                         "new"))
          (funcall (plist-get (seq-find (lambda (r) (string-search "/event/" (plist-get r :url)))
                                        pending)
                              :callback)
                   neoment-events-test-fetched-orig)
          (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                         "new"))
          ;; The answer filled the quote from the room's message.
          (should-not (neoment-message-placeholder quote))
          (should (equal (neoment-message-content quote) "new"))
          (should (equal (neoment-message-id quote) "$orig"))
          (should-not (plist-get (gethash "!r:s $orig" neoment-events--reply-cache)
                                 :waiting)))))))

;; Spec: A late final failure keeps the quote of a loaded message.
(ert-deftest neoment-events-reply-quote-late-not-found-after-load ()
  (neoment-events-test
    (let ((pending nil))
      (neoment-test-with-http (lambda (args) (push args pending) 'pending)
        (neoment-events-handle
         room (neoment-events-test-text
               "answer" :id "$reply" :ts 10
               :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
        (let* ((reply (neoment-room-get-message room "$reply"))
               (quote (neoment-message-replying-to reply)))
          (neoment-events-handle
           room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
          (funcall (plist-get (seq-find (lambda (r) (string-search "/event/" (plist-get r :url)))
                                        pending)
                              :callback)
                   '(:error (:status 404)))
          (should (eq (neoment-message-replying-to reply) quote))
          (should (gethash "!r:s $orig" neoment-events--reply-cache))
          (should (equal (neoment-message-content (neoment-room-replied-message room reply))
                         "question"))
          (should (equal (neoment-message-content quote) "question")))))))

;; Spec: Reply to a loaded message.
(ert-deftest neoment-events-reply-to-loaded-message-not-fetched ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-events-handle
       room (neoment-events-test-text
             "answer" :id "$reply" :ts 10
             :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
      (should-not (member neoment-events-test-orig-url (neoment-test-request-urls))))
    (let* ((reply (neoment-room-get-message room "$reply"))
           (quote (neoment-message-replying-to reply))
           (entry (gethash "!r:s $orig" neoment-events--reply-cache)))
      (should-not (neoment-message-placeholder quote))
      (should (equal (neoment-message-content quote) "question"))
      (should (equal (neoment-message-sender quote) "@bob:s"))
      (should (equal (neoment-message-id quote) "$orig"))
      (should (eq (plist-get entry :message) quote))
      (should-not (plist-get entry :waiting))
      (should (equal (neoment-message-content (neoment-room-replied-message room reply))
                     "question")))))

;; Spec: Closing the buffer keeps the loaded message's version.
(ert-deftest neoment-events-reply-quote-close-keeps-loaded-version ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s")
                (neoment-events-test-edit "$e" "$orig" "new" 6 "@bob:s")
                (neoment-events-test-edit "$e2" "$orig" "newer" 7 "@bob:s")
                (neoment-events-test-text
                 "answer" :id "$reply" :ts 10
                 :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig")))))))))
    (let ((quote (neoment-message-replying-to (neoment-room-get-message room "$reply"))))
      (neoment-room-set-tracked room nil)
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$reply")))
      (should (equal (neoment-message-content quote) "newer"))
      (neoment-events-test-redact room "$e2" 30)
      (should (equal (neoment-message-content quote) "new"))
      (should (equal (neoment-message-id quote) "$orig")))))

(ert-deftest neoment-events-display-name-fetch ()
  (let ((neoment--client nil) (requests 0) (changed nil))
    (neoment-test-new-client)
    (neoment-events-reset-caches)
    (let ((neoment-client-room-changed-functions (list (lambda (id) (push id changed)))))
      (neoment-test-with-http (lambda (_) (cl-incf requests) '(:ok ((displayname . "Bob"))))
        (should (equal (neoment-display-name "@bob:s") "@bob:s"))
        (should (equal (neoment-display-name "@bob:s") "Bob"))
        (should (= requests 1))
        (should (member nil changed))))))

;;;; Caches follow the client

(defun neoment-events-test-switch-client ()
  "Reset the client, log in as @other:s and track \"!r:s\" again.
Return the room of the new client."
  (neoment-client-reset "https://hs.example")
  (setf (neoment-client-user-id neoment--client) "@other:s"
        (neoment-client-access-token neoment--client) "TOKEN2")
  (let ((room (neoment-get-room "!r:s")))
    (neoment-room-set-tracked room t)
    room))

(defun neoment-events-test-handle-reply (room id)
  "Handle in ROOM the message ID that replies to $orig and return it."
  (neoment-events-handle
   room (neoment-events-test-text
         "answer" :id id :ts 10
         :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
  (neoment-room-get-message room id))

(defmacro neoment-events-test-capture-api (&rest body)
  "Run BODY recording `neoment-api-request' calls in `api-calls', newest first.
Each entry is (PATH . CALLBACK); nothing is sent."
  (declare (indent 0))
  `(let ((api-calls nil))
     (cl-letf (((symbol-function 'neoment-api-request)
                (lambda (_method path &rest args)
                  (push (cons path (plist-get args :callback)) api-calls))))
       ,@body)))

(defconst neoment-events-test-orig-url
  "https://hs.example/_matrix/client/v3/rooms/%21r%3As/event/%24orig"
  "URL of the fetch of the replied event $orig in !r:s.")

(ert-deftest neoment-events-reply-preview-after-switching-accounts ()
  (neoment-events-test
    (let ((req (lambda ()
                 (seq-find (lambda (r) (equal (plist-get r :url)
                                              neoment-events-test-orig-url))
                           (reverse neoment-test--requests)))))
      (neoment-events-test-handle-reply room "$reply")
      (funcall (plist-get (funcall req) :callback)
               '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
                      (origin_server_ts . 5) (content . ((body . "secret"))))))
      (should (gethash "!r:s $orig" neoment-events--reply-cache))
      (let* ((room (neoment-events-test-switch-client))
             (replied (neoment-message-replying-to
                       (neoment-events-test-handle-reply room "$reply2"))))
        (should (= (cl-count neoment-events-test-orig-url (neoment-test-request-urls)
                             :test #'equal)
                   2))
        (should (neoment-message-placeholder replied))
        (should-not (neoment-message-content replied))))))

(defmacro neoment-events-test-late-reply (&rest body)
  "Run BODY after a reply fetch, a client switch and a new fetch of $orig.
BODY sees `old', the previous client's callback, `reply', the new
client's message, `replied', its placeholder, and `entry', its cache
entry."
  (declare (indent 0))
  `(neoment-events-test
     (neoment-events-test-capture-api
       (neoment-events-test-handle-reply room "$reply")
       (let* ((old (cdr (seq-find (lambda (c) (string-search "/event/" (car c)))
                                  api-calls)))
              (room (neoment-events-test-switch-client))
              (_ (should (zerop (hash-table-count neoment-events--reply-cache))))
              (reply (neoment-events-test-handle-reply room "$reply2"))
              (replied (neoment-message-replying-to reply))
              (entry (gethash "!r:s $orig" neoment-events--reply-cache)))
         (should entry)
         ,@body))))

(ert-deftest neoment-events-late-reply-error-from-previous-client ()
  (neoment-events-test-late-reply
    ;; A late failure must not drop the new client's in-flight entry.
    (funcall old '(:error (:error "x")))
    (should (eq (gethash "!r:s $orig" neoment-events--reply-cache) entry))
    (should (memq reply (plist-get entry :waiting)))
    (should (eq (neoment-message-replying-to reply) replied))))

(ert-deftest neoment-events-late-reply-success-from-previous-client ()
  (neoment-events-test-late-reply
    ;; A late success must not touch the new client's entry or waiters.
    (let ((mentions (copy-sequence (neoment-message-mentions reply))))
      (funcall old '(:ok ((type . "m.room.message") (event_id . "$orig")
                          (sender . "@bob:s") (origin_server_ts . 5)
                          (content . ((body . "secret")
                                      (m.mentions . ((user_ids "@old:s"))))))))
      (should (eq (gethash "!r:s $orig" neoment-events--reply-cache) entry))
      (should (memq reply (plist-get entry :waiting)))
      (should (equal (neoment-message-mentions reply) mentions))
      (should (neoment-message-placeholder replied))
      (should-not (neoment-message-content replied)))))

(ert-deftest neoment-events-late-display-name-response-keeps-new-fetch ()
  (neoment-events-test
    (neoment-events-test-capture-api
      (neoment-events-fetch-display-name "@u:s")
      (let ((old (cdar api-calls)))
        (neoment-events-test-switch-client)
        (neoment-events-fetch-display-name "@u:s")
        (funcall old '(:ok ((displayname . "Old"))))
        (should (gethash "@u:s" neoment-events--profile-requests))
        (neoment-events-fetch-display-name "@u:s")
        (should (= (cl-count-if (lambda (c) (string-search "/profile/" (car c)))
                                api-calls)
                   2))
        (should-not (neoment-has-display-name "@u:s"))))))

;; Issue #332: the order of a page decides between events with the same
;; timestamp and age.
(ert-deftest neoment-events-history-page-equal-timestamps ()
  (neoment-events-test
    (neoment-events-handle-history-page
     room `((chunk . ,(mapcar (lambda (id) (neoment-events-test-text id :id id :ts 5))
                              '("$4" "$3")))
            (end . "e1")))
    ;; Also across pages.
    (neoment-events-handle-history-page
     room `((chunk . ,(mapcar (lambda (id) (neoment-events-test-text id :id id :ts 5))
                              '("$2" "$1")))))
    (should (equal (mapcar #'neoment-message-id (neoment-room-sorted-messages room))
                   '("$1" "$2" "$3" "$4")))))

;;;; 3.8 Tracking

(ert-deftest neoment-events-room-tracking ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        ;; Untracked: only the newest non-state message.
        (neoment-events-handle-multiple
         room (list (neoment-events-test-text "a" :id "$1" :ts 1)
                    (neoment-events-test-text "b" :id "$2" :ts 2)
                    (neoment-events-test-text "c" :id "$3" :ts 3)
                    (neoment-events-test-member "join" "@x:s" "@x:s")))
        (should (equal (hash-table-keys (neoment-room-messages room)) '("$3")))
        (should (zerop (hash-table-count (neoment-room-events room))))
        ;; Open: tracked and cleared.
        (neoment-room-set-tracked room t)
        (should (zerop (hash-table-count (neoment-room-messages room))))
        (neoment-events-handle-multiple
         room (list (neoment-events-test-text "d" :id "$4" :ts 4)
                    (neoment-events-test-text "e" :id "$5" :ts 5)))
        (setf (neoment-room-prev-batch room) "tok")
        (puthash "$x" '(1) (neoment-room-pending-events room))
        (should (= (hash-table-count (neoment-room-messages room)) 2))
        ;; Close: last message only, events cleared.
        (neoment-room-set-tracked room nil)
        (should (equal (hash-table-keys (neoment-room-messages room)) '("$5")))
        (should (zerop (hash-table-count (neoment-room-events room))))
        (should (zerop (hash-table-count (neoment-room-pending-events room))))
        (should-not (neoment-room-prev-batch room))))))

;; Issue #18: closing a buffer must keep an edited message under its original id.
(ert-deftest neoment-events-close-keeps-edited-message-key ()
  (neoment-events-test
    (neoment-events-handle-multiple room (list (neoment-events-test-text "v1" :id "$o" :ts 1)))
    (neoment-events-handle-multiple room (list (neoment-events-test-edit "$oe" "$o" "v2" 2)))
    (neoment-room-set-tracked room nil)
    (should (equal (hash-table-keys (neoment-room-messages room)) '("$o")))
    (neoment-events-handle
     room (neoment-test-event "m.reaction" :id "$r" :ts 3 :sender "@bob:s"
                              :content '((m.relates_to . ((rel_type . "m.annotation")
                                                          (event_id . "$o")
                                                          (key . "👍"))))))
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$o"))
                   '(("👍" ("$r" . "@bob:s")))))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))))

(defun neoment-events-test-reaction (id target key ts &optional sender)
  "Return a reaction ID with KEY to TARGET at TS by SENDER (default @bob:s)."
  (neoment-test-event "m.reaction" :id id :ts ts :sender (or sender "@bob:s")
                      :content `((m.relates_to . ((rel_type . "m.annotation")
                                                  (event_id . ,target)
                                                  (key . ,key))))))

(defmacro neoment-events-test-untracked (&rest body)
  "Run BODY with `room' untracked, keeping `$last' from @alice:s.
The room also saw the older message `$old' while it was tracked."
  (declare (indent 0))
  `(neoment-events-test
     (neoment-events-handle-multiple
      room (list (neoment-events-test-text "old" :id "$old" :ts 1)
                 (neoment-events-test-text "last" :id "$last" :ts 2)))
     (neoment-room-set-tracked room nil)
     (should (equal (hash-table-keys (neoment-room-messages room)) '("$last")))
     ,@body))

;; Issue #19: an untracked room must not keep relations to messages it
;; does not keep.
(ert-deftest neoment-events-untracked-drops-unknown-relations ()
  (neoment-events-test-untracked
    (should-not
     (neoment-events-handle-multiple
      room (list (neoment-events-test-edit "$e" "$old" "new" 10)
                 (neoment-events-test-reaction "$re" "$old" "👍" 11)
                 (neoment-test-event "m.room.redaction" :id "$x" :ts 12
                                     :content '((redacts . "$old"))))))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))
    (should (equal (hash-table-keys (neoment-room-messages room)) '("$last")))
    (let ((m (neoment-room-get-message room "$last")))
      (should (equal (neoment-message-content m) "last"))
      (should (equal (neoment-message-id m) "$last"))
      (should-not (neoment-message-reactions m))
      (should-not (neoment-message-was-redacted m)))))

(ert-deftest neoment-events-untracked-edits-kept-message ()
  (neoment-events-test-untracked
    (neoment-events-handle-multiple
     room (list (neoment-events-test-edit "$le" "$last" "fixed" 10)))
    (should (equal (neoment-message-content (neoment-room-get-message room "$last"))
                   "fixed"))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))))

(ert-deftest neoment-events-untracked-redacts-kept-message ()
  (neoment-events-test-untracked
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.redaction" :id "$x" :ts 10
                                    :content '((redacts . "$last")))))
    (let ((m (neoment-room-get-message room "$last")))
      (should (equal (neoment-message-content m) "[Redacted]"))
      (should (neoment-message-was-redacted m)))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))))

(ert-deftest neoment-events-untracked-dropped-reaction-on-open ()
  (neoment-events-test-untracked
    (neoment-events-handle-multiple
     room (list (neoment-events-test-reaction "$re" "$old" "👍" 10)))
    (neoment-room-set-tracked room t)
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "old" :id "$old" :ts 1)
                (neoment-events-test-reaction "$re" "$old" "👍" 10))
     t)
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$old"))
                   '(("👍" ("$re" . "@bob:s")))))))

;; Issue #37: untracked rooms remember recent event ids.
(ert-deftest neoment-client-recent-event-ids ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (neoment-room-remember-event-id room "$a")
    (should (neoment-room-seen-event-id-p room "$a"))
    (should-not (neoment-room-seen-event-id-p room "$b"))
    (dotimes (i neoment-room-recent-event-ids-capacity)
      (neoment-room-remember-event-id room (format "$n%d" i)))
    (should-not (neoment-room-seen-event-id-p room "$a"))
    (should (neoment-room-seen-event-id-p room "$n0"))
    (should (= (hash-table-count (car (neoment-room-recent-event-ids room)))
               neoment-room-recent-event-ids-capacity))
    (should (= (ring-length (cdr (neoment-room-recent-event-ids room)))
               neoment-room-recent-event-ids-capacity))
    (neoment-room-forget-event-ids room)
    (should-not (neoment-room-seen-event-id-p room "$n0"))
    (should (zerop (hash-table-count (car (neoment-room-recent-event-ids room)))))))

(ert-deftest neoment-client-recent-event-ids-timestamp ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (neoment-room-remember-event-id room "$a" 105)
    (neoment-room-remember-event-id room "$b")
    (neoment-room-remember-event-id room "$c" "late")
    (should (neoment-room-seen-event-id-p room "$b"))
    (should (= (neoment-room-remembered-event-timestamp room "$a") 105))
    (should (= (neoment-room-event-timestamp room "$a") 105))
    (should-not (neoment-room-remembered-event-timestamp room "$b"))
    (should-not (neoment-room-remembered-event-timestamp room "$c"))
    (should-not (neoment-room-remembered-event-timestamp room "$x"))
    ;; A later timestamp fills in a missing one, without a new slot.
    (neoment-room-remember-event-id room "$b" 7)
    (should (= (neoment-room-remembered-event-timestamp room "$b") 7))
    (should (= (ring-length (cdr (neoment-room-recent-event-ids room))) 3))
    ;; A missing timestamp does not erase a known one.
    (neoment-room-remember-event-id room "$a")
    (should (= (neoment-room-remembered-event-timestamp room "$a") 105))))

(ert-deftest neoment-client-set-tracked-forgets-event-ids ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (neoment-room-remember-event-id room "$a")
    (neoment-room-set-tracked room t)
    (should-not (neoment-room-seen-event-id-p room "$a"))
    (neoment-room-remember-event-id room "$b")
    (neoment-room-set-tracked room nil)
    (should-not (neoment-room-seen-event-id-p room "$b"))))

;; Issue #329: tracking a room that is already tracked keeps its data.
(ert-deftest neoment-client-set-tracked-again-keeps-data ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$m" :ts 10)))
    (puthash "$root" '(:next "t2") (neoment-room-thread-batches room))
    (let* ((gap (neoment-gap--create :from "g1" :to "s0" :ts 5))
           (batches (neoment-room-thread-batches room))
           (generation (neoment-room-history-generation room))
           (removed nil)
           (neoment-client-messages-removing-functions
            (list (lambda (_room messages) (setq removed (append messages removed))))))
      (setf (neoment-room-prev-batch room) "t1"
            (neoment-room-gaps room) (list gap))
      (should (gethash "$m" (neoment-room-events room)))
      (should (eq (neoment-room-set-tracked room t) room))
      (should (neoment-room-is-tracked room))
      (should (neoment-room-get-message room "$m"))
      (should (gethash "$m" (neoment-room-events room)))
      (should (eq (neoment-room-thread-batches room) batches))
      (should (equal (gethash "$root" batches) '(:next "t2")))
      (should (equal (neoment-room-prev-batch room) "t1"))
      (should (equal (neoment-room-gaps room) (list gap)))
      (should (= (neoment-room-history-generation room) generation))
      (should-not removed))))

(ert-deftest neoment-events-untracked-duplicate-reaction ()
  (neoment-events-test-untracked
    (should (neoment-events-handle-multiple
             room (list (neoment-events-test-reaction "$r" "$last" "👍" 10))))
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-events-test-reaction "$r" "$last" "👍" 10))))
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$last"))
                   '(("👍" ("$r" . "@bob:s")))))))

;; Issue #72: an untracked room redacts reactions on its kept message.
(ert-deftest neoment-events-remove-reaction ()
  (let ((m (neoment-message--create
            :id "$m" :reactions '(("👍" ("$a" . "@a:s"))
                                  ("🎉" ("$b" . "@b:s") ("$c" . "@c:s"))))))
    (should-not (neoment-events--remove-reaction m "$x"))
    (should-not (neoment-events--remove-reaction m "$a" "🎉"))
    (should (equal (neoment-message-reactions m)
                   '(("👍" ("$a" . "@a:s"))
                     ("🎉" ("$b" . "@b:s") ("$c" . "@c:s")))))
    (should (neoment-events--remove-reaction m "$b"))
    (should (equal (neoment-message-reactions m)
                   '(("👍" ("$a" . "@a:s")) ("🎉" ("$c" . "@c:s")))))
    (should (neoment-events--remove-reaction m "$a" "👍"))
    (should (equal (neoment-message-reactions m) '(("🎉" ("$c" . "@c:s")))))))

(defun neoment-events-test-redaction (id redacts ts)
  "Return a redaction ID of REDACTS at TS."
  (neoment-test-event "m.room.redaction" :id id :ts ts
                      :content `((redacts . ,redacts))))

(defun neoment-events-test-sync-timeline (&rest events)
  "Sync EVENTS in the timeline of `!r:s'.  Return the changed room ids."
  (neoment-sync--process-joined `((!r:s . ((timeline . ((events . ,events))))))))

(ert-deftest neoment-events-redacts-unlisted-reaction ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hi" :id "$m" :ts 1)
                (neoment-events-test-reaction "$re" "$m" "👍" 2)
                (neoment-events-test-reaction "$re2" "$m" "👍" 3 "@carol:s")))
    ;; The raw `$re2' is kept, but its entry is no longer listed under
    ;; its existing key.
    (setf (neoment-message-reactions (neoment-room-get-message room "$m"))
          (list (list "👍" (cons "$re" "@bob:s"))))
    (should-not (neoment-events-handle room (neoment-events-test-redaction "$x" "$re2" 4)))
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$m"))
                   '(("👍" ("$re" . "@bob:s")))))))

(ert-deftest neoment-events-untracked-redacts-only-reaction ()
  (neoment-events-test-untracked
    (neoment-events-handle-multiple
     room (list (neoment-events-test-reaction "$r" "$last" "👍" 10)))
    ;; A sync marks the room as changed when the redaction changed it.
    (should (equal (neoment-events-test-sync-timeline
                    (neoment-events-test-redaction "$x" "$r" 11))
                   '("!r:s")))
    (should-not (assoc "👍" (neoment-message-reactions
                            (neoment-room-get-message room "$last"))))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))))

(ert-deftest neoment-events-untracked-redacts-one-of-several-reactions ()
  (neoment-events-test-untracked
    (neoment-events-handle-multiple
     room (list (neoment-events-test-reaction "$r1" "$last" "👍" 10)
                (neoment-events-test-reaction "$r2" "$last" "👍" 11 "@carol:s")))
    (should (equal (neoment-events-test-sync-timeline
                    (neoment-events-test-redaction "$x" "$r1" 12))
                   '("!r:s")))
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$last"))
                   '(("👍" ("$r2" . "@carol:s")))))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))))

(ert-deftest neoment-events-untracked-redacts-reaction-on-redacted-message ()
  (neoment-events-test-untracked
    (neoment-events-handle-multiple
     room (list (neoment-events-test-reaction "$r" "$last" "👍" 10)))
    (neoment-events-handle room (neoment-events-test-redaction "$x1" "$last" 11))
    (should (neoment-message-was-redacted (neoment-room-get-message room "$last")))
    (neoment-events-handle room (neoment-events-test-redaction "$x2" "$r" 12))
    (should-not (assoc "👍" (neoment-message-reactions
                            (neoment-room-get-message room "$last"))))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))))

(ert-deftest neoment-events-untracked-redacts-reaction-applied-while-tracked ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "last" :id "$last" :ts 1)
                (neoment-events-test-reaction "$r" "$last" "👍" 2)))
    (neoment-room-set-tracked room nil)
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$last"))
                   '(("👍" ("$r" . "@bob:s")))))
    (should (equal (neoment-events-test-sync-timeline
                    (neoment-events-test-redaction "$x" "$r" 3))
                   '("!r:s")))
    (should-not (neoment-message-reactions (neoment-room-get-message room "$last")))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))))

(ert-deftest neoment-events-untracked-redacts-unknown-reaction ()
  (neoment-events-test-untracked
    (neoment-events-handle-multiple
     room (list (neoment-events-test-reaction "$r" "$last" "👍" 10)))
    (neoment-events-test-changed
      (should-not (neoment-events-test-sync-timeline
                   (neoment-events-test-redaction "$x" "$other" 11)))
      (should-not (member "!r:s" changed)))
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$last"))
                   '(("👍" ("$r" . "@bob:s")))))
    (should (zerop (hash-table-count (neoment-room-pending-events room))))))

(ert-deftest neoment-events-untracked-redacted-reaction-not-cached ()
  (neoment-events-test-untracked
    (neoment-events-handle-multiple
     room (list (neoment-events-test-reaction "$r" "$last" "👍" 10)))
    (should (assoc "👍" (alist-get 'reactions (neoment-storage--message-to-json
                                               (neoment-room-get-message room "$last")))))
    (neoment-events-handle room (neoment-events-test-redaction "$x" "$r" 11))
    (should-not (assoc "👍" (alist-get 'reactions
                                       (neoment-storage--message-to-json
                                        (neoment-room-get-message room "$last")))))))

(defmacro neoment-events-test-with-candidates (&rest body)
  "Run BODY with empty, isolated desktop notification candidates."
  (declare (indent 0))
  `(let ((neoment-notify--candidates (make-hash-table :test 'equal))
         (neoment-notify--last-notified (make-hash-table :test 'equal))
         (neoment-notify--client neoment--client))
     ,@body))

(defun neoment-events-test-candidate-count (room id)
  "Return how many notification candidates of ROOM have the id ID."
  (seq-count (lambda (m) (equal (neoment-message-id m) id))
             (gethash (neoment-room-id room) neoment-notify--candidates)))

(ert-deftest neoment-events-untracked-duplicate-message ()
  (neoment-events-test-untracked
    (neoment-events-test-with-candidates
      (should (neoment-events-handle
               room (neoment-events-test-text "new" :id "$new" :ts 5)))
      (should-not (neoment-events-handle
                   room (neoment-events-test-text "new" :id "$new" :ts 5)))
      (should (= (neoment-events-test-candidate-count room "$new") 1)))))

(ert-deftest neoment-events-message-redelivered-after-close ()
  (neoment-events-test
    (neoment-events-test-with-candidates
      (should (neoment-events-handle
               room (neoment-events-test-text "hi" :id "$m" :ts 5)))
      (neoment-room-set-tracked room nil)
      (should (neoment-room-seen-event-id-p room "$m"))
      (should-not (neoment-events-handle
                   room (neoment-events-test-text "hi" :id "$m" :ts 5)))
      (should (= (neoment-events-test-candidate-count room "$m") 1)))))

(ert-deftest neoment-client-close-keeps-newest-event-ids ()
  (neoment-events-test
    (dotimes (i (1+ neoment-room-recent-event-ids-capacity))
      (let ((id (format "$e%d" i)))
        (puthash id `((event_id . ,id) (origin_server_ts . ,(- 1000 i)))
                 (neoment-room-events room))))
    (neoment-room-set-tracked room nil)
    (should (neoment-room-seen-event-id-p room "$e0"))
    (should (neoment-room-seen-event-id-p
             room (format "$e%d" (1- neoment-room-recent-event-ids-capacity))))
    (should-not (neoment-room-seen-event-id-p
                 room (format "$e%d" neoment-room-recent-event-ids-capacity)))
    (neoment-room-set-tracked room t)
    (should-not (neoment-room-seen-event-id-p room "$e0"))))

(ert-deftest neoment-events-untracked-open-does-not-ignore-history ()
  (neoment-events-test-untracked
    (should (neoment-events-handle-multiple
             room (list (neoment-events-test-text "new" :id "$e" :ts 5))))
    (neoment-room-set-tracked room t)
    (should (neoment-events-handle-multiple
             room (list (neoment-events-test-text "new" :id "$e" :ts 5))
             t))
    (should (equal (neoment-message-content (neoment-room-get-message room "$e"))
                   "new"))))

(ert-deftest neoment-events-reaction-redelivered-after-close ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "last" :id "$last" :ts 2)
                (neoment-events-test-reaction "$r" "$last" "👍" 10)))
    (neoment-room-set-tracked room nil)
    (should-not (neoment-events-handle
                 room (neoment-events-test-reaction "$r" "$last" "👍" 10)))
    (should (equal (neoment-message-reactions (neoment-room-get-message room "$last"))
                   '(("👍" ("$r" . "@bob:s")))))))

(ert-deftest neoment-client-add-message-keys-by-effective-id ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (neoment-room-add-message
     room (neoment-message--create :id "$oe" :timestamp 2 :content "v2"
                                   :edit-data '(:id "$o" :timestamp 2)))
    (should (equal (hash-table-keys (neoment-room-messages room)) '("$o")))
    (neoment-room-set-tracked room t)
    (neoment-room-add-message
     room (neoment-message--create :id "$pe" :timestamp 3 :content "v2"
                                   :edit-data '(:id "$p" :timestamp 3)))
    (should (equal (hash-table-keys (neoment-room-messages room)) '("$p")))))

;;;; 3.10 Cache

(ert-deftest neoment-storage-cache-compact-room ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (neoment-room-set-tracked room t)
        (setf (neoment-room-name room) "dev"
              (neoment-room-is-favorite room) t
              (neoment-room-read-receipt room) '(:event-id "$1" :ts 1 :is-local t))
        (puthash "@me:s" t (neoment-room-members room))
        (dotimes (i 50)
          (neoment-events-handle
           room (neoment-events-test-text (format "m%d" i) :id (format "$%d" i) :ts (+ 10 i))))
        (should (= (hash-table-count (neoment-room-messages room)) 50))
        (setf (neoment-client-sync-token neoment--client) "s123")
        (let* ((json (neoment-json-encode (neoment-storage-cache-json)))
               (data (neoment-json-decode json))
               (saved (cdr (assq '!r:s (alist-get 'rooms data)))))
          (should (= (length (alist-get 'messages saved)) 1))
          (should (eq (alist-get 'is_tracked saved) :false))
          (should (null (alist-get 'events saved)))
          (neoment-test-new-client)
          (neoment-storage-load-cache-json data)
          (let ((back (neoment-has-room "!r:s")))
            (should (equal (neoment-client-sync-token neoment--client) "s123"))
            (should (equal (neoment-room-name back) "dev"))
            (should (neoment-room-is-favorite back))
            (should-not (neoment-room-is-tracked back))
            (should (= (hash-table-count (neoment-room-messages back)) 1))
            (should (equal (neoment-message-content (neoment-room-last-message back)) "m49"))
            (should (equal (neoment-room-read-receipt back) '(:event-id "$1" :ts 1 :is-local t)))
            (should (neoment-room-is-member-p "!r:s"))))))))

(defun neoment-events-test-sorted-keys (alist)
  "Return the keys of ALIST as sorted strings."
  (sort (mapcar (lambda (pair) (symbol-name (car pair))) alist) #'string<))

(ert-deftest neoment-storage-cache-saved-room-fields ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (neoment-room-set-tracked room t)
        (neoment-events-handle room (neoment-events-test-text "hi" :id "$1" :ts 10))
        (let* ((data (neoment-json-decode
                      (neoment-json-encode (neoment-storage-cache-json))))
               (saved (cdr (assq '!r:s (alist-get 'rooms data)))))
          (should (equal (neoment-events-test-sorted-keys data)
                         '("invited_rooms" "knocked_rooms" "rooms" "sync_token")))
          (should (equal (neoment-events-test-sorted-keys saved)
                         (sort (list "id" "name" "explicit_name" "aliases" "tombstone"
                                     "avatar_url" "topic" "messages" "last_activity"
                                     "unread_activity" "is_direct" "is_favorite"
                                     "is_lowpriority" "space_rooms" "members"
                                     "unread_notifications" "unread_highlights"
                                     "joined_member_count" "unread" "read_receipt"
                                     "receipts" "fully_read" "fully_read_ts" "summary"
                                     "power_levels" "creators" "creators_known"
                                     "room_type" "join_rules" "room_version"
                                     "history_visibility" "guest_access" "canonical_alias"
                                     "predecessor" "pinned_events" "encrypted" "image_packs"
                                     "call_members" "events"
                                     "pending_events" "typing"
                                     "is_tracked")
                               #'string<)))
          (should (null (alist-get 'events saved)))
          (should (null (alist-get 'pending_events saved)))
          (should (null (alist-get 'typing saved)))
          (should (eq (alist-get 'is_tracked saved) :false))
          (should-not (assq 'prev_batch saved)))))))

(ert-deftest neoment-storage-cache-saved-invited-room-fields ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (puthash "!i:s" (neoment-invited-room--create
                     :id "!i:s" :name "invite" :alias "#i:s" :topic "t"
                     :members '(("@a:s" . "A")) :avatar-url "mxc://s/a"
                     :inviter "@a:s")
             (neoment-client-invited-rooms neoment--client))
    (let* ((data (neoment-json-decode
                  (neoment-json-encode (neoment-storage-cache-json))))
           (saved (cdr (assq '!i:s (alist-get 'invited_rooms data)))))
      (should (equal (neoment-events-test-sorted-keys saved)
                     (sort (list "id" "name" "alias" "topic" "members" "avatar_url"
                                 "inviter")
                           #'string<)))
      (should (equal (alist-get 'inviter saved) "@a:s")))))

(ert-deftest neoment-storage-cache-ignored-users-survive-restart ()
  (let ((neoment--client nil)
        (neoment-client-ignored-users-changed-functions nil))
    (neoment-test-new-client)
    (setf (neoment-invited-room-inviter (neoment-get-invited-room "!i:s")) "@a:s")
    (neoment-client-set-ignored-users '("@b:s"))
    (let ((data (neoment-events-test-cache-round-trip)))
      (should (equal (alist-get 'ignored_users data) '("@b:s")))
      (should (equal (neoment-ignored-users) '("@b:s")))
      (should (equal (neoment-invited-room-inviter (neoment-has-invited-room "!i:s"))
                     "@a:s")))
    ;; An empty list survives as known and empty.
    (neoment-client-set-ignored-users nil)
    (let ((data (neoment-json-decode (neoment-json-encode (neoment-storage-cache-json)))))
      (should (assq 'ignored_users data))
      (neoment-test-new-client)
      (neoment-storage-load-cache-json data)
      (should (neoment-ignored-users-known-p))
      (should-not (neoment-ignored-users)))
    ;; An unknown list is not saved.
    (neoment-test-new-client)
    (should-not (assq 'ignored_users (neoment-storage-cache-json)))))

(ert-deftest neoment-storage-cache-ignored-inviter-dropped-on-load ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-storage-load-cache-json
     '((sync_token . "s1")
       (invited_rooms . ((!i:s . ((id . "!i:s") (name . "i") (inviter . "@b:s")))
                         (!j:s . ((id . "!j:s") (name . "j") (inviter . "@a:s")))))
       (ignored_users . ("@b:s"))))
    (should-not (neoment-has-invited-room "!i:s"))
    (should (neoment-has-invited-room "!j:s"))))

(ert-deftest neoment-storage-cache-without-ignored-users ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-storage-load-cache-json
     '((sync_token . "s1")
       (invited_rooms . ((!i:s . ((id . "!i:s") (name . "invite")))))))
    (should-not (neoment-ignored-users-known-p))
    (should (neoment-has-invited-room "!i:s"))
    (should-not (neoment-invited-room-inviter (neoment-has-invited-room "!i:s")))))

(ert-deftest neoment-storage-cache-knocked-rooms-survive-restart ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-client-set-knocked "!club:s" "Club")
    (let ((data (neoment-json-decode
                 (neoment-json-encode (neoment-storage-cache-json)))))
      (should (equal (alist-get 'knocked_rooms data) '((!club:s . "Club"))))
      (neoment-test-new-client)
      (should-not (neoment-room-knocked-p "!club:s"))
      (neoment-storage-load-cache-json data)
      (should (neoment-room-knocked-p "!club:s"))
      (should (equal (neoment-knocked-room-name "!club:s") "Club"))
      (should (equal (neoment-knocked-room-ids) '("!club:s")))
      ;; Knocked rooms are neither joined nor invited.
      (should-not (neoment-has-room "!club:s"))
      (should-not (neoment-has-invited-room "!club:s")))))

(ert-deftest neoment-storage-cache-without-knocked-rooms ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-storage-load-cache-json
     '((sync_token . "s1")
       (rooms . ((!r:s . ((id . "!r:s") (name . "dev")))))
       (invited_rooms)))
    (should (neoment-has-room "!r:s"))
    (should-not (neoment-knocked-room-ids))))

(defun neoment-events-test-cache-round-trip ()
  "Save the cache to JSON and load it into a fresh client.  Return the data."
  (let ((data (neoment-json-decode (neoment-json-encode (neoment-storage-cache-json)))))
    (neoment-test-new-client)
    (neoment-storage-load-cache-json data)
    data))

(ert-deftest neoment-storage-cache-receipts-survive-restart ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (neoment-room-set-tracked room t)
        (neoment-events-handle room (neoment-events-test-text "hi" :id "$a" :ts 10))
        (neoment-events-handle room (neoment-events-test-member-receipt "$a" "@bob:s" 1000))
        (neoment-events-handle
         room (neoment-events-test-member-receipt "$x" "@carol:s" nil "$root"))
        (let* ((data (neoment-events-test-cache-round-trip))
               (saved (cdr (assq '!r:s (alist-get 'rooms data))))
               (back (neoment-has-room "!r:s")))
          ;; Thread order follows the hash table; accept either.
          (should (or (equal (alist-get 'receipts saved)
                         '((main . ((@bob:s . ((event_id . "$a") (ts . 1000) (event_ts . 10)))))
                           ($root . ((@carol:s . ((event_id . "$x") (ts) (event_ts)))))))
                  (equal (alist-get 'receipts saved)
                         '(($root . ((@carol:s . ((event_id . "$x") (ts) (event_ts)))))
                           (main . ((@bob:s . ((event_id . "$a") (ts . 1000) (event_ts . 10)))))))))
          (should (equal (gethash "@bob:s" (neoment-room-thread-receipts back "main"))
                         '(:event-id "$a" :ts 1000 :event-ts 10)))
          (should (equal (gethash "@carol:s" (neoment-room-thread-receipts back "$root"))
                         '(:event-id "$x" :ts nil)))
          ;; Shown under $a once the room is opened and $a is loaded.
          (neoment-room-set-tracked back t)
          (neoment-events-handle back (neoment-events-test-text "hi" :id "$a" :ts 10))
          (neoment-test-set-member-name "!r:s" "@bob:s" "Bob")
          (should (string-search "Read by Bob" (neoment-room-render "!r:s"))))))))

(ert-deftest neoment-storage-cache-receipts-skip-local ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (neoment-events-handle
         room (neoment-events-test-member-receipt "$r0" "@bob:s" 1000 "$root"))
        ;; The own thread receipt stored locally when sent.
        (neoment-api-send-receipt "!r:s" "m.read" "$r1" "$root")
        (should (plist-get (neoment-events-test-kept-receipt room "$root" "@me:s") :is-local))
        (let* ((data (neoment-events-test-cache-round-trip))
               (saved (cdr (assq '!r:s (alist-get 'rooms data))))
               (back (neoment-has-room "!r:s")))
          (should (equal (alist-get 'receipts saved)
                         '(($root . ((@bob:s . ((event_id . "$r0") (ts . 1000) (event_ts))))))))
          (should-not (neoment-events-test-kept-receipt back "$root" "@me:s"))
          (should (neoment-events-test-kept-receipt back "$root" "@bob:s")))))))

(ert-deftest neoment-storage-cache-receipts-older-version ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-storage-load-cache-json
     '((sync_token . "s1")
       (rooms . ((!r:s . ((id . "!r:s") (name . "dev")))))))
    (should (= (hash-table-count (neoment-room-receipts (neoment-has-room "!r:s"))) 0))
    ;; Malformed entries are skipped.
    (neoment-test-new-client)
    (neoment-storage-load-cache-json
     '((sync_token . "s1")
       (rooms . ((!r:s . ((id . "!r:s") (name . "dev")
                          (receipts . ((main . ((@bob:s . ((ts . 5)))
                                                (@ok:s . ((event_id . "$a") (ts . "x")))
                                                (@bad:s . "oops")))
                                       ($t . "nope")))))))))
    (let ((users (neoment-room-thread-receipts (neoment-has-room "!r:s") "main")))
      (should (equal (hash-table-keys users) '("@ok:s")))
      (should (equal (gethash "@ok:s" users) '(:event-id "$a" :ts nil))))
    (neoment-test-new-client)
    (neoment-storage-load-cache-json
     '((sync_token . "s1")
       (rooms . ((!r:s . ((id . "!r:s") (name . "dev") (receipts . 42)))))))
    (should (neoment-has-room "!r:s"))))

(ert-deftest neoment-storage-cache-unnamed-room-follows-alias ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (neoment-events-handle room (neoment-test-event "m.room.canonical_alias" :ts 1
                                                        :state-key ""
                                                        :content '((alias . "#old:s"))))
        (let* ((data (neoment-events-test-cache-round-trip))
               (saved (cdr (assq '!r:s (alist-get 'rooms data))))
               (back (neoment-has-room "!r:s")))
          (should (assq 'explicit_name saved))
          (should (null (alist-get 'explicit_name saved)))
          ;; `name' is still written for older versions reading the cache.
          (should (equal (alist-get 'name saved) "!r:s"))
          (should (equal (neoment-room-name back) "!r:s"))
          (should (equal (neoment-room-display-name "!r:s") "#old:s"))
          (neoment-events-handle back (neoment-test-event "m.room.canonical_alias" :ts 2
                                                          :state-key ""
                                                          :content '((alias . "#new:s"))))
          (should (equal (neoment-room-display-name "!r:s") "#new:s")))))))

(defun neoment-events-test-load-legacy-room (name aliases)
  "Load a legacy cache holding room !r:s with NAME and ALIASES, no explicit_name."
  (neoment-test-new-client)
  (neoment-storage-load-cache-json
   `((sync_token . "s1")
     (rooms . ((!r:s . ((id . "!r:s") (name . ,name) (aliases . ,aliases))))))))

(ert-deftest neoment-storage-cache-legacy-alias-name ()
  (let ((neoment--client nil))
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-events-test-load-legacy-room "#old:s" '("#old:s"))
      (let ((back (neoment-has-room "!r:s")))
        (should (equal (neoment-room-name back) "!r:s"))
        (neoment-events-handle back (neoment-test-event "m.room.canonical_alias" :ts 2
                                                        :state-key ""
                                                        :content '((alias . "#new:s"))))
        (should (equal (neoment-room-display-name "!r:s") "#new:s"))))))

(ert-deftest neoment-storage-cache-legacy-explicit-name ()
  (let ((neoment--client nil))
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-events-test-load-legacy-room "Dev" '("#dev:s"))
      (should (equal (neoment-room-name (neoment-has-room "!r:s")) "Dev")))))

(ert-deftest neoment-storage-cache-invited-alias-round-trip ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-events-handle-invited
       (neoment-get-invited-room "!i:s")
       (neoment-test-event "m.room.canonical_alias" :content '((alias . "#dev:s"))))
      (neoment-events-test-cache-round-trip)
      (should (equal (neoment-invited-room-alias (neoment-has-invited-room "!i:s"))
                     "#dev:s"))
      (should (equal (neoment-room-display-name "!i:s") "#dev:s")))))

(ert-deftest neoment-storage-cache-invited-non-string-member-name ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      ;; A cache written before issue #76 may hold a non-string name.
      (neoment-storage-load-cache-json
       '((sync_token . "s1")
         (invited_rooms . ((!i:s . ((id . "!i:s")
                                    (members . ((@bob:s . 5)
                                                (@carol:s . "Carol")))))))))
      (should (equal (neoment-room-display-name "!i:s") "@bob:s, Carol")))))

(ert-deftest neoment-storage-cache-invited-member-name-round-trip ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-events-handle-invited
       (neoment-get-invited-room "!i:s")
       (neoment-test-event "m.room.member" :sender "@bob:s" :state-key "@bob:s"
                           :content '((membership . "join") (displayname . "Bob I"))))
      (neoment-events-test-cache-round-trip)
      (should (equal (neoment-display-name "@bob:s" "!i:s") "Bob I")))))

(ert-deftest neoment-storage-cache-unread-activity-round-trip ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (puthash "@me:s" t (neoment-room-members room))
        (setf (neoment-room-last-activity room) '(:timestamp 20 :event-id "$mine" :age 0)
              (neoment-room-unread-activity room) '(:timestamp 10 :event-id "$a" :age 0)
              (neoment-room-read-receipt room) '(:event-id "$a" :ts 10 :is-local nil))
        (should-not (neoment-room-unread-p room))
        (neoment-events-test-cache-round-trip)
        (let ((back (neoment-has-room "!r:s")))
          (should (equal (neoment-room-unread-activity back)
                         '(:timestamp 10 :event-id "$a" :age 0)))
          (should (equal (neoment-room-last-activity back)
                         '(:timestamp 20 :event-id "$mine" :age 0)))
          (should-not (neoment-room-unread-p back)))))))

(ert-deftest neoment-storage-cache-null-unread-activity ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (puthash "@me:s" t (neoment-room-members room))
        (setf (neoment-room-last-activity room) '(:timestamp 20 :event-id "$reply" :age 0)
              (neoment-room-read-receipt room) '(:event-id "$a" :ts 10 :is-local nil))
        (should-not (neoment-room-unread-p room))
        (neoment-events-test-cache-round-trip)
        (let ((back (neoment-has-room "!r:s")))
          (should-not (neoment-room-unread-activity back))
          (should-not (neoment-room-unread-p back)))))))

(ert-deftest neoment-storage-cache-without-unread-activity ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (puthash "@me:s" t (neoment-room-members room))
        (setf (neoment-room-last-activity room) '(:timestamp 20 :event-id "$b" :age 0))
        (let* ((data (neoment-json-decode
                      (neoment-json-encode (neoment-storage-cache-json))))
               (saved (cdr (assq '!r:s (alist-get 'rooms data)))))
          ;; Drop the key, as in a cache written by an older version.
          (setcdr (assq '!r:s (alist-get 'rooms data))
                  (assq-delete-all 'unread_activity saved))
          (neoment-test-new-client)
          (neoment-storage-load-cache-json data)
          (let ((back (neoment-has-room "!r:s")))
            (should (equal (neoment-room-unread-activity back)
                           (neoment-room-last-activity back)))
            (should (equal (plist-get (neoment-room-unread-activity back) :event-id)
                           "$b"))))))))

(ert-deftest neoment-storage-cache-fully-read-ts-round-trip ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (puthash "@me:s" t (neoment-room-members room))
        (setf (neoment-room-unread-activity room) '(:timestamp 100 :event-id "$a" :age 0))
        (neoment-room-set-fully-read room "$r" 105)
        (let* ((data (neoment-events-test-cache-round-trip))
               (saved (cdr (assq '!r:s (alist-get 'rooms data))))
               (back (neoment-has-room "!r:s")))
          (should (equal (alist-get 'fully_read saved) "$r"))
          (should (equal (alist-get 'fully_read_ts saved) 105))
          (should (equal (neoment-room-fully-read back) "$r"))
          (should (equal (neoment-room-fully-read-ts back) '("$r" . 105)))
          (should-not (neoment-room-unread-p back))
          (setf (neoment-room-unread-activity back)
                '(:timestamp 110 :event-id "$c" :age 0))
          (should (neoment-room-unread-p back)))))))

(ert-deftest neoment-storage-cache-fully-read-ts-live ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (neoment-room-set-tracked room t)
        (neoment-events-handle room (neoment-events-test-text "a" :id "$a" :ts 10))
        (neoment-events-handle room (neoment-events-test-reaction "$r" "$a" "+" 105))
        ;; Set directly, so only the loaded event knows the timestamp.
        (setf (neoment-room-fully-read room) "$r")
        (should-not (neoment-room-fully-read-ts room))
        (let* ((data (neoment-events-test-cache-round-trip))
               (saved (cdr (assq '!r:s (alist-get 'rooms data)))))
          (should (equal (alist-get 'fully_read_ts saved) 105))
          (should (equal (neoment-room-fully-read-ts (neoment-has-room "!r:s"))
                         '("$r" . 105))))))))

(ert-deftest neoment-storage-cache-fully-read-ts-null ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (neoment-room-set-fully-read room "$r")
        ;; A kept timestamp for another id is not saved.
        (setf (neoment-room-fully-read-ts room) '("$old" . 5))
        (let* ((data (neoment-events-test-cache-round-trip))
               (saved (cdr (assq '!r:s (alist-get 'rooms data)))))
          (should (equal (alist-get 'fully_read saved) "$r"))
          (should (assq 'fully_read_ts saved))
          (should (null (alist-get 'fully_read_ts saved)))
          (should-not (neoment-room-fully-read-ts (neoment-has-room "!r:s"))))))))

(ert-deftest neoment-storage-cache-fully-read-ts-missing-or-invalid ()
  (let ((neoment--client nil))
    (neoment-test-with-http (lambda (_) 'pending)
      (dolist (extra '(nil ((fully_read_ts)) ((fully_read_ts . "105"))))
        (neoment-test-new-client)
        (neoment-storage-load-cache-json
         `((sync_token . "s1")
           (rooms . ((!r:s . ((id . "!r:s") (fully_read . "$r") ,@extra))))))
        (let ((back (neoment-has-room "!r:s")))
          (should (equal (neoment-room-fully-read back) "$r"))
          (should-not (neoment-room-fully-read-ts back))))
      ;; fully_read_ts without fully_read is ignored.
      (neoment-test-new-client)
      (neoment-storage-load-cache-json
       '((sync_token . "s1")
         (rooms . ((!r:s . ((id . "!r:s") (fully_read_ts . 105)))))))
      (should-not (neoment-room-fully-read-ts (neoment-has-room "!r:s"))))))

;; Issue #18: an edited last message must survive a save/load cycle.
(ert-deftest neoment-storage-cache-edited-message-key ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (neoment-room-set-tracked room t)
        (neoment-events-handle room (neoment-events-test-text "v1" :id "$o" :ts 1))
        (neoment-events-handle room (neoment-events-test-edit "$oe" "$o" "v2" 2))
        (let* ((data (neoment-json-decode
                      (neoment-json-encode (neoment-storage-cache-json))))
               (saved (cdr (assq '!r:s (alist-get 'rooms data)))))
          (should (equal (mapcar #'car (alist-get 'messages saved)) '($o)))
          (neoment-test-new-client)
          (neoment-storage-load-cache-json data)
          (let ((m (neoment-room-get-message (neoment-has-room "!r:s") "$o")))
            (should m)
            (should (equal (neoment-message-content m) "v2"))
            (should (equal (neoment-message-id m) "$oe"))
            (should (equal (neoment-message-edit-data m) '(:id "$o" :timestamp 2)))))))))

(ert-deftest neoment-storage-load-heals-edit-id-key ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (let* ((msg (neoment-message--create :id "$oe" :timestamp 2 :content "v2"
                                         :sender "@a:s"
                                         :edit-data '(:id "$o" :timestamp 2)))
           (data (neoment-json-decode
                  (neoment-json-encode
                   `((id . "!r:s")
                     (messages . (($oe . ,(neoment-storage--message-to-json msg))))))))
           (room (neoment-storage--room-from-json data)))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$o")))
      (should (equal (neoment-message-content (neoment-room-get-message room "$o")) "v2")))))

(ert-deftest neoment-storage-sticker-round-trip ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.sticker" :id "$st" :ts 1
                              :content '((body . "s") (url . "mxc://s/st"))))
    (should (eq (alist-get 'is_sticker
                           (neoment-storage--message-to-json
                            (neoment-room-get-message room "$st")))
                t))
    (let ((m (neoment-room-get-message (neoment-events-test-round-trip room) "$st")))
      (should m)
      (should (neoment-message-is-sticker m)))))

(ert-deftest neoment-storage-older-cache-message-is-not-sticker ()
  ;; A message cached before `is_sticker' was saved.
  (let ((m (neoment-storage--message-from-json
            (neoment-json-decode
             "{\"id\": \"$i\", \"sender\": \"@a:s\", \"content\": \"i\",
               \"timestamp\": 1, \"is_state\": false}"))))
    (should (equal (neoment-message-id m) "$i"))
    (should-not (neoment-message-is-sticker m))))

(ert-deftest neoment-storage-msgtype-round-trip ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-typed "m.notice" "n" :id "$n" :ts 1))
    (should (equal (alist-get 'msgtype
                              (neoment-storage--message-to-json
                               (neoment-room-get-message room "$n")))
                   "m.notice"))
    (let ((m (neoment-room-get-message (neoment-events-test-round-trip room) "$n")))
      (should m)
      (should (equal (neoment-message-msgtype m) "m.notice")))))

(ert-deftest neoment-storage-msgtype-nil-saved-as-null ()
  (should (eq (alist-get 'msgtype
                         (neoment-storage--message-to-json
                          (neoment-message--create :id "$m" :content "m")))
              :null)))

(ert-deftest neoment-storage-older-cache-message-has-no-msgtype ()
  ;; A message cached before `msgtype' was saved.
  (let ((m (neoment-storage--message-from-json
            (neoment-json-decode
             "{\"id\": \"$i\", \"sender\": \"@a:s\", \"content\": \"i\",
               \"timestamp\": 1, \"is_state\": false}"))))
    (should (equal (neoment-message-id m) "$i"))
    (should-not (neoment-message-msgtype m))))

(ert-deftest neoment-storage-non-string-msgtype-loads-as-none ()
  (let ((m (neoment-storage--message-from-json
            (neoment-json-decode
             "{\"id\": \"$i\", \"content\": \"i\", \"timestamp\": 1, \"msgtype\": 5}"))))
    (should-not (neoment-message-msgtype m))))

(defun neoment-events-test-fetched-edit (edit-content)
  "Return the message of a fetched event replaced by an edit with EDIT-CONTENT."
  (neoment-events--event-message-fields
   "!r:s"
   `((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
     (origin_server_ts . 5)
     (content . ((msgtype . "m.text") (body . "old")
                 (format . "org.matrix.custom.html") (formatted_body . "<b>old</b>")))
     (unsigned . ((m.relations
                   . ((m.replace
                       . ((type . "m.room.message") (event_id . "$e") (sender . "@bob:s")
                          (origin_server_ts . 6) (content . ,edit-content))))))))))

(ert-deftest neoment-events-fetched-edit-msgtype ()
  (neoment-events-test
    (let ((msg (neoment-events-test-fetched-edit
                '((msgtype . "m.notice") (body . "* new")
                  (m.new_content . ((msgtype . "m.notice") (body . "new")))
                  (m.relates_to . ((rel_type . "m.replace") (event_id . "$orig")))))))
      (should (equal (neoment-message-content msg) "new"))
      (should (equal (neoment-message-msgtype msg) "m.notice"))
      (should (equal (plist-get (neoment-message-original msg) :msgtype) "m.text")))))

(ert-deftest neoment-events-fetched-plain-edit-drops-fallback ()
  (neoment-events-test
    (let ((msg (neoment-events-test-fetched-edit
                '((msgtype . "m.text") (body . "* new")
                  (format . "org.matrix.custom.html") (formatted_body . "* <b>old</b>")
                  (m.new_content . ((msgtype . "m.text") (body . "new")))
                  (m.relates_to . ((rel_type . "m.replace") (event_id . "$orig")))))))
      (should (equal (neoment-message-content msg) "new"))
      (should-not (neoment-message-formatted-content msg)))))

(ert-deftest neoment-events-fetched-formatted-edit ()
  (neoment-events-test
    (let ((msg (neoment-events-test-fetched-edit
                '((msgtype . "m.text") (body . "* new")
                  (format . "org.matrix.custom.html") (formatted_body . "* <i>new</i>")
                  (m.new_content . ((msgtype . "m.text") (body . "new")
                                    (format . "org.matrix.custom.html")
                                    (formatted_body . "<i>new</i>")))
                  (m.relates_to . ((rel_type . "m.replace") (event_id . "$orig")))))))
      (should (equal (neoment-message-content msg) "new"))
      (should (equal (neoment-message-formatted-content msg) "<i>new</i>")))))

(ert-deftest neoment-events-fetched-edit-format-from-new-content ()
  (neoment-events-test
    (let ((msg (neoment-events-test-fetched-edit
                '((msgtype . "m.text") (body . "* new")
                  (format . "org.matrix.custom.html") (formatted_body . "* <i>new</i>")
                  (m.new_content . ((msgtype . "m.text") (body . "new")
                                    (formatted_body . "<i>new</i>")))
                  (m.relates_to . ((rel_type . "m.replace") (event_id . "$orig")))))))
      (should (equal (neoment-message-content msg) "new"))
      (should-not (neoment-message-formatted-content msg)))))

;; The live handler gives the same result as a fetched replacement.
(defun neoment-events-test-live-edit (edit-content)
  "Return the message of a live event edited by an edit with EDIT-CONTENT."
  (neoment-events-test
    (neoment-events-handle
     room (neoment-events-test-text
           "old" :id "$orig" :ts 5
           :extra '((format . "org.matrix.custom.html") (formatted_body . "<b>old</b>"))))
    (neoment-events-handle
     room (neoment-test-event "m.room.message" :id "$e" :ts 6 :content edit-content))
    (neoment-room-get-message room "$orig")))

(ert-deftest neoment-events-live-plain-edit-drops-fallback ()
  (let ((msg (neoment-events-test-live-edit
              '((msgtype . "m.text") (body . "* new")
                (format . "org.matrix.custom.html") (formatted_body . "* <b>old</b>")
                (m.new_content . ((msgtype . "m.text") (body . "new")))
                (m.relates_to . ((rel_type . "m.replace") (event_id . "$orig")))))))
    (should (equal (neoment-message-content msg) "new"))
    (should-not (neoment-message-formatted-content msg))))

(ert-deftest neoment-events-live-formatted-edit ()
  (let ((msg (neoment-events-test-live-edit
              '((msgtype . "m.text") (body . "* new")
                (format . "org.matrix.custom.html") (formatted_body . "* <i>new</i>")
                (m.new_content . ((msgtype . "m.text") (body . "new")
                                  (format . "org.matrix.custom.html")
                                  (formatted_body . "<i>new</i>")))
                (m.relates_to . ((rel_type . "m.replace") (event_id . "$orig")))))))
    (should (equal (neoment-message-content msg) "new"))
    (should (equal (neoment-message-formatted-content msg) "<i>new</i>"))))

(ert-deftest neoment-events-live-edit-format-from-new-content ()
  (let ((msg (neoment-events-test-live-edit
              '((msgtype . "m.text") (body . "* new")
                (format . "org.matrix.custom.html") (formatted_body . "* <i>new</i>")
                (m.new_content . ((msgtype . "m.text") (formatted_body . "<i>new</i>")
                                  (body . "new")))
                (m.relates_to . ((rel_type . "m.replace") (event_id . "$orig")))))))
    (should (equal (neoment-message-content msg) "new"))
    (should-not (neoment-message-formatted-content msg))))

;; An edit whose `m.new_content' has no body is ignored on both paths.
(defconst neoment-events-test-bodyless-edit
  '((msgtype . "m.text") (body . "* new")
    (format . "org.matrix.custom.html") (formatted_body . "* <i>new</i>")
    (m.new_content . ((msgtype . "m.text") (format . "org.matrix.custom.html")
                      (formatted_body . "<i>new</i>")))
    (m.relates_to . ((rel_type . "m.replace") (event_id . "$orig"))))
  "An edit whose `m.new_content' has no `body'.")

(ert-deftest neoment-events-live-bodyless-edit-ignored ()
  (let ((msg (neoment-events-test-live-edit neoment-events-test-bodyless-edit)))
    (should (equal (neoment-message-content msg) "old"))
    (should (equal (neoment-message-formatted-content msg) "<b>old</b>"))
    (should-not (neoment-message-edit-data msg))))

(ert-deftest neoment-events-fetched-bodyless-edit-ignored ()
  (neoment-events-test
    (let ((msg (neoment-events-test-fetched-edit neoment-events-test-bodyless-edit)))
      (should (equal (neoment-message-content msg) "old"))
      (should (equal (neoment-message-formatted-content msg) "<b>old</b>")))))

;;;; Transient fetch failures

(defun neoment-events-test-event-callbacks (api-calls)
  "Return the callbacks of the event fetches in API-CALLS, oldest first."
  (nreverse (mapcar #'cdr (seq-filter (lambda (c) (string-search "/event/" (car c)))
                                      api-calls))))

(ert-deftest neoment-events-reply-fetch-timeout-keeps-placeholder ()
  (neoment-events-test
    (neoment-events-test-capture-api
      (let* ((reply (neoment-events-test-handle-reply room "$reply"))
             (placeholder (neoment-message-replying-to reply)))
        (funcall (car (neoment-events-test-event-callbacks api-calls))
                 '(:error (:status nil :error "timeout")))
        (should (eq (neoment-message-replying-to reply) placeholder))
        (should (neoment-message-placeholder placeholder))))))

(ert-deftest neoment-events-reply-fetch-retry-fills-all-waiting ()
  (neoment-events-test
    (neoment-events-test-capture-api
      (let* ((first (neoment-events-test-handle-reply room "$r1"))
             (placeholder (neoment-message-replying-to first)))
        (funcall (car (neoment-events-test-event-callbacks api-calls))
                 '(:error (:status 500 :error "boom")))
        (let ((second (neoment-events-test-handle-reply room "$r2")))
          (should (= (length (neoment-events-test-event-callbacks api-calls)) 2))
          (funcall (cadr (neoment-events-test-event-callbacks api-calls))
                   '(:ok ((type . "m.room.message") (event_id . "$orig")
                          (sender . "@bob:s") (origin_server_ts . 5)
                          (content . ((msgtype . "m.text") (body . "hello"))))))
          (should-not (neoment-message-placeholder placeholder))
          (dolist (msg (list first second))
            (should (equal (neoment-message-content (neoment-message-replying-to msg))
                           "hello"))))))))

(ert-deftest neoment-events-reply-fetch-not-found-drops ()
  (neoment-events-test
    (neoment-events-test-capture-api
      (let ((reply (neoment-events-test-handle-reply room "$reply")))
        (funcall (car (neoment-events-test-event-callbacks api-calls))
                 '(:error (:status 404 :errcode "M_NOT_FOUND" :error "no")))
        (should-not (neoment-message-replying-to reply))
        (should-not (gethash "!r:s $orig" neoment-events--reply-cache))))))

;;;; Replies in untracked rooms

(defun neoment-events-test-orig-requests ()
  "Return how many fetches of $orig in !r:s were sent."
  (cl-count neoment-events-test-orig-url (neoment-test-request-urls) :test #'equal))

(ert-deftest neoment-events-untracked-reply-not-fetched ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (let ((reply (neoment-events-test-handle-reply room "$reply")))
      (should reply)
      (should (zerop (neoment-events-test-orig-requests)))
      (should-not (gethash "!r:s $orig" neoment-events--reply-cache))
      (should-not (neoment-message-replying-to reply)))))

(ert-deftest neoment-events-untracked-reply-preview-and-notify ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (neoment-events-handle
     room (neoment-events-test-text
           "answer" :id "$reply" :ts 10 :sender "@bob:s"
           :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
    (let ((last (neoment-room-last-message room)))
      (should (equal (neoment-message-id last) "$reply"))
      (should (equal (neoment-message-content last) "answer"))
      (should (memq last (gethash "!r:s" neoment-notify--candidates))))))

(ert-deftest neoment-events-untracked-reply-resolved-after-opening ()
  (neoment-events-test
    (neoment-room-set-tracked room nil)
    (let ((event (neoment-events-test-text
                  "answer" :id "$reply" :ts 10
                  :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig")))))))))
      (neoment-events-handle room event)
      (neoment-room-set-tracked room t)
      (neoment-events-handle room event t)
      (let ((replied (neoment-message-replying-to
                      (neoment-room-get-message room "$reply"))))
        (should (neoment-message-placeholder replied))
        (should (equal (neoment-message-id replied) "$orig"))
        (should (= (neoment-events-test-orig-requests) 1))))))

(ert-deftest neoment-events-untracked-reply-no-retry-of-failed-fetch ()
  (neoment-events-test
    (neoment-events-test-capture-api
      (neoment-events-test-handle-reply room "$reply")
      (funcall (car (neoment-events-test-event-callbacks api-calls))
               '(:error (:status nil :error "timeout")))
      (neoment-room-set-tracked room nil)
      (neoment-events-handle
       room (neoment-events-test-text
             "again" :id "$reply2" :ts 20
             :extra '((m.relates_to . ((m.in_reply_to . ((event_id . "$orig"))))))))
      (should-not (neoment-message-replying-to
                   (neoment-room-get-message room "$reply2")))
      (should (= (length (neoment-events-test-event-callbacks api-calls)) 1)))))

(ert-deftest neoment-events-display-name-transient-failure-cooldown ()
  (neoment-events-test
    (remhash "@bob:s" (neoment-client-display-names neoment--client))
    (neoment-test-with-http (lambda (_) '(:error (:status nil :error "network")))
      (neoment-events-fetch-display-name "@bob:s")
      (should-not (gethash "@bob:s" (neoment-client-display-names neoment--client)))
      (neoment-events-fetch-display-name "@bob:s")
      (should (= (length neoment-test--requests) 1))
      (puthash "@bob:s" (- (float-time) 1) neoment-events--profile-retry-at)
      (neoment-events-fetch-display-name "@bob:s")
      (should (= (length neoment-test--requests) 2)))))

(ert-deftest neoment-events-display-name-not-found-is-final ()
  (neoment-events-test
    (remhash "@bob:s" (neoment-client-display-names neoment--client))
    (neoment-test-with-http (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND")))
      (neoment-events-fetch-display-name "@bob:s")
      (should (gethash "@bob:s" (neoment-client-display-names neoment--client)))
      (should-not (gethash "@bob:s" neoment-events--profile-retry-at)))))

;;;; Reply quotes follow tracking

(defun neoment-events-test-reply-in (room id target &optional ts)
  "Handle in ROOM the message ID at TS (default 10) that replies to TARGET."
  (neoment-events-handle
   room (neoment-events-test-text
         "answer" :id id :ts (or ts 10)
         :extra `((m.relates_to . ((m.in_reply_to . ((event_id . ,target)))))))))

(defun neoment-events-test-newer-plain (room)
  "Handle in ROOM a message $n, newer than the test replies and not a reply."
  (neoment-events-handle room (neoment-events-test-text "later" :id "$n" :ts 20)))

(ert-deftest neoment-events-untrack-drops-room-reply-quotes ()
  (neoment-events-test
    (let ((other (neoment-get-room "!o:s"))
          (similar (neoment-get-room "!r:s2")))
      (neoment-room-set-tracked other t)
      (neoment-room-set-tracked similar t)
      (neoment-events-test-reply-in room "$ra" "$a")
      (neoment-events-test-reply-in room "$rb" "$b")
      (neoment-events-test-newer-plain room)
      (neoment-events-test-reply-in other "$rc" "$c")
      (neoment-events-test-reply-in similar "$rd" "$d")
      (let ((kept-c (gethash "!o:s $c" neoment-events--reply-cache))
            (kept-d (gethash "!r:s2 $d" neoment-events--reply-cache)))
        (should (gethash "!r:s $a" neoment-events--reply-cache))
        (should (gethash "!r:s $b" neoment-events--reply-cache))
        (neoment-room-set-tracked room nil)
        (should-not (gethash "!r:s $a" neoment-events--reply-cache))
        (should-not (gethash "!r:s $b" neoment-events--reply-cache))
        (should (eq (gethash "!o:s $c" neoment-events--reply-cache) kept-c))
        (should (eq (gethash "!r:s2 $d" neoment-events--reply-cache) kept-d))
        (should (= (hash-table-count neoment-events--reply-cache) 2))))))

(ert-deftest neoment-events-untrack-keeps-kept-message-quote ()
  (neoment-events-test
    (neoment-events-test-reply-in room "$ra" "$a")
    (neoment-events-test-reply-in room "$rb" "$b" 11)
    (let ((entry (gethash "!r:s $b" neoment-events--reply-cache)))
      (should entry)
      (neoment-room-set-tracked room nil)
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$rb")))
      (should-not (gethash "!r:s $a" neoment-events--reply-cache))
      (should (eq (gethash "!r:s $b" neoment-events--reply-cache) entry))
      (should (eq (neoment-message-replying-to (neoment-room-get-message room "$rb"))
                  (plist-get entry :message)))
      (should (= (hash-table-count neoment-events--reply-cache) 1)))))

(ert-deftest neoment-events-reopen-refetches-reply ()
  (neoment-events-test
    (neoment-events-test-handle-reply room "$reply")
    (funcall (plist-get (seq-find (lambda (r) (equal (plist-get r :url)
                                                     neoment-events-test-orig-url))
                                  neoment-test--requests)
                        :callback)
             '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
                    (origin_server_ts . 5) (content . ((body . "question"))))))
    (should (gethash "!r:s $orig" neoment-events--reply-cache))
    (neoment-events-test-newer-plain room)
    (neoment-room-set-tracked room nil)
    (should-not (gethash "!r:s $orig" neoment-events--reply-cache))
    (neoment-room-set-tracked room t)
    (let ((replied (neoment-message-replying-to
                    (neoment-events-test-handle-reply room "$reply"))))
      (should (neoment-message-placeholder replied))
      (should (= (neoment-events-test-orig-requests) 2)))))

(ert-deftest neoment-events-late-reply-after-untrack ()
  (neoment-events-test
    (neoment-events-test-capture-api
      (neoment-events-test-handle-reply room "$reply")
      (let ((old (car (neoment-events-test-event-callbacks api-calls))))
        (neoment-events-test-newer-plain room)
        (neoment-room-set-tracked room nil)
        (funcall old '(:ok ((type . "m.room.message") (event_id . "$orig")
                            (sender . "@bob:s") (origin_server_ts . 5)
                            (content . ((body . "question"))))))
        (should-not (gethash "!r:s $orig" neoment-events--reply-cache))))))

(ert-deftest neoment-events-late-reply-fills-kept-quote ()
  (neoment-events-test
    (neoment-events-test-capture-api
      (let ((reply (neoment-events-test-handle-reply room "$reply")))
        (neoment-room-set-tracked room nil)
        (should (eq (neoment-room-get-message room "$reply") reply))
        (funcall (car (neoment-events-test-event-callbacks api-calls))
                 '(:ok ((type . "m.room.message") (event_id . "$orig")
                        (sender . "@bob:s") (origin_server_ts . 5)
                        (content . ((body . "question"))))))
        (let ((quote (neoment-message-replying-to reply)))
          (should-not (neoment-message-placeholder quote))
          (should (equal (neoment-message-content quote) "question"))
          (should (eq (plist-get (gethash "!r:s $orig" neoment-events--reply-cache)
                                 :message)
                      quote)))))))

(ert-deftest neoment-events-late-reply-keeps-reopened-entry ()
  (dolist (result '((:error (:status 404 :errcode "M_NOT_FOUND" :error "no"))
                    (:error (:status 500 :error "boom"))
                    (:ok ((type . "m.room.message") (event_id . "$orig")
                          (sender . "@bob:s") (origin_server_ts . 5)
                          (content . ((body . "old")))))))
    (neoment-events-test
      (neoment-events-test-capture-api
        (neoment-events-test-handle-reply room "$reply")
        (let ((old (car (neoment-events-test-event-callbacks api-calls))))
          (neoment-events-test-newer-plain room)
          (neoment-room-set-tracked room nil)
          (should-not (gethash "!r:s $orig" neoment-events--reply-cache))
          (neoment-room-set-tracked room t)
          (let* ((reply (neoment-events-test-handle-reply room "$reply2"))
                 (replied (neoment-message-replying-to reply))
                 (entry (gethash "!r:s $orig" neoment-events--reply-cache)))
            (should entry)
            (should (= (length (neoment-events-test-event-callbacks api-calls)) 2))
            (funcall old result)
            (should (eq (gethash "!r:s $orig" neoment-events--reply-cache) entry))
            (should (memq reply (plist-get entry :waiting)))
            (should-not (plist-get entry :failed))
            (should (eq (plist-get entry :message) replied))
            (should (eq (neoment-message-replying-to reply) replied))
            (should (neoment-message-placeholder replied))
            (should-not (neoment-message-content replied))))))))

;; The kept entry no longer lists the replies of the closed buffer, but
;; the kept message still follows its fetch.
(ert-deftest neoment-events-untrack-trims-kept-quote-waiting ()
  (dolist (result '((:error (:status 404 :errcode "M_NOT_FOUND" :error "no"))
                    (:ok ((type . "m.room.message") (event_id . "$b")
                          (sender . "@bob:s") (origin_server_ts . 5)
                          (content . ((body . "question")))))))
    (neoment-events-test
      (neoment-events-test-capture-api
        (neoment-events-test-reply-in room "$r1" "$b")
        (neoment-events-test-reply-in room "$r2" "$b" 11)
        (neoment-events-test-reply-in room "$rb" "$b" 12)
        (let ((entry (gethash "!r:s $b" neoment-events--reply-cache))
              (rb (neoment-room-get-message room "$rb"))
              (fetch (car (neoment-events-test-event-callbacks api-calls))))
          (should (= (length (plist-get entry :waiting)) 3))
          (neoment-room-set-tracked room nil)
          (should (eq (gethash "!r:s $b" neoment-events--reply-cache) entry))
          (should (equal (plist-get entry :waiting) (list rb)))
          (funcall fetch result)
          (should-not (plist-get entry :waiting))
          (if (plist-get result :ok)
              (should (equal (neoment-message-content
                              (neoment-message-replying-to rb))
                             "question"))
            (should-not (neoment-message-replying-to rb))
            (should-not (gethash "!r:s $b" neoment-events--reply-cache))))))))

;; A filled kept quote has no waiting replies.
(ert-deftest neoment-events-untrack-filled-kept-quote-waits-for-nothing ()
  (neoment-events-test
    (let ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig)))
      (neoment-room-set-tracked room nil)
      (let ((entry (gethash "!r:s $orig" neoment-events--reply-cache)))
        (should (eq (plist-get entry :message) (neoment-message-replying-to reply)))
        (should-not (plist-get entry :waiting))))))

;; Tracking the room again reuses the kept entry: new replies wait for
;; the fetch that is still in flight.
(ert-deftest neoment-events-retrack-reuses-kept-quote ()
  (neoment-events-test
    (neoment-events-test-capture-api
      (let* ((reply (neoment-events-test-handle-reply room "$reply"))
             (placeholder (neoment-message-replying-to reply)))
        (neoment-room-set-tracked room nil)
        (neoment-room-set-tracked room t)
        (let* ((reply2 (neoment-events-test-handle-reply room "$reply2"))
               (entry (gethash "!r:s $orig" neoment-events--reply-cache)))
          (should (eq (neoment-message-replying-to reply2) placeholder))
          (should (memq reply2 (plist-get entry :waiting)))
          (should (= (length (neoment-events-test-event-callbacks api-calls)) 1))
          (funcall (car (neoment-events-test-event-callbacks api-calls))
                   '(:ok ((type . "m.room.message") (event_id . "$orig")
                          (sender . "@bob:s") (origin_server_ts . 5)
                          (content . ((body . "question"))))))
          (should (equal (neoment-message-content placeholder) "question"))
          (should-not (plist-get entry :waiting)))))))

(ert-deftest neoment-events-untrack-kept-quote-follows-changes ()
  (neoment-events-test
    (neoment-events-test-reply-in room "$ra" "$a" 5)
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-room-set-tracked room nil)
      (should-not (gethash "!r:s $a" neoment-events--reply-cache))
      (should (= (hash-table-count neoment-events--reply-cache) 1))
      (neoment-events-handle
       room (neoment-events-test-edit "$e" "$orig" "edited" 15 "@bob:s"))
      (should (equal (neoment-message-content quote) "edited"))
      (neoment-events-test-changed
        (neoment-events-test-redact room "$orig" 20)
        (should (neoment-message-was-redacted quote))
        (should (member "!r:s" changed))))))

;;;; Custom reaction shortcodes

(defun neoment-events-test-custom-reaction (id target key ts &rest fields)
  "Return a reaction ID with KEY to TARGET at TS and the extra content FIELDS.
FIELDS is an alist of content fields such as ((shortcode . \":party:\"))."
  (neoment-test-event "m.reaction" :id id :ts ts :sender "@bob:s"
                      :content `((m.relates_to . ((rel_type . "m.annotation")
                                                  (event_id . ,target)
                                                  (key . ,key)))
                                 ,@(car fields))))

(defmacro neoment-events-test-with-message (&rest body)
  "Run BODY in a tracked `room' holding the message `$m', bound to `m'."
  (declare (indent 0))
  `(neoment-events-test
     (neoment-events-handle-multiple
      room (list (neoment-events-test-text "hi" :id "$m" :ts 1)))
     (let ((m (neoment-room-get-message room "$m")))
       ,@body)))

(ert-deftest neoment-events-reaction-shortcode-recorded ()
  (neoment-events-test-with-message
    (neoment-events-handle-multiple
     room (list (neoment-events-test-custom-reaction
                 "$r" "$m" "mxc://s/a" 2 '((shortcode . ":party:")))))
    (should (equal (neoment-message-reaction-shortcodes m)
                   '(("mxc://s/a" . ":party:"))))))

(ert-deftest neoment-events-reaction-shortcode-prefixed-fallback ()
  (neoment-events-test-with-message
    (neoment-events-handle-multiple
     room (list (neoment-events-test-custom-reaction
                 "$r" "$m" "mxc://s/a" 2
                 '((com.beeper.reaction.shortcode . " party ")))))
    (should (equal (neoment-message-reaction-shortcodes m)
                   '(("mxc://s/a" . "party"))))))

(ert-deftest neoment-events-reaction-shortcode-first-wins ()
  (neoment-events-test-with-message
    (neoment-events-handle-multiple
     room (list (neoment-events-test-custom-reaction
                 "$r1" "$m" "mxc://s/a" 2 '((shortcode . ":party:")))
                (neoment-events-test-custom-reaction
                 "$r2" "$m" "mxc://s/a" 3 '((shortcode . ":fiesta:")))))
    (should (equal (neoment-message-reaction-shortcodes m)
                   '(("mxc://s/a" . ":party:"))))
    (should (equal (mapcar #'car (cdr (assoc "mxc://s/a" (neoment-message-reactions m))))
                   '("$r1" "$r2")))))

(ert-deftest neoment-events-reaction-shortcode-filled-later ()
  (neoment-events-test-with-message
    (neoment-events-handle-multiple
     room (list (neoment-events-test-custom-reaction "$r1" "$m" "mxc://s/a" 2)
                (neoment-events-test-custom-reaction
                 "$r2" "$m" "mxc://s/a" 3 '((shortcode . ":party:")))))
    (should (equal (neoment-message-reaction-shortcodes m)
                   '(("mxc://s/a" . ":party:"))))))

(ert-deftest neoment-events-reaction-shortcode-invalid-ignored ()
  (dolist (bad (list "a\nb" "  " 42 (string ?a 127 ?b) (string ?a #x85 ?b)
                    (string #x202e ?a ?b) (string ?a #x2066 ?b)))
    (neoment-events-test-with-message
      (neoment-events-handle-multiple
       room (list (neoment-events-test-custom-reaction
                   "$r" "$m" "mxc://s/a" 2 `((shortcode . ,bad)))))
      (should-not (neoment-message-reaction-shortcodes m))
      (should (assoc "mxc://s/a" (neoment-message-reactions m))))))

(ert-deftest neoment-events-reaction-shortcode-not-for-emoji ()
  (neoment-events-test-with-message
    (neoment-events-handle-multiple
     room (list (neoment-events-test-custom-reaction
                 "$r" "$m" "👍" 2 '((shortcode . ":thumbsup:")))))
    (should-not (neoment-message-reaction-shortcodes m))
    (should (assoc "👍" (neoment-message-reactions m)))))

(ert-deftest neoment-events-reaction-shortcode-dropped-with-last-reaction ()
  (neoment-events-test-with-message
    (neoment-events-handle-multiple
     room (list (neoment-events-test-custom-reaction
                 "$r" "$m" "mxc://s/a" 2 '((shortcode . ":party:")))))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-redaction "$x" "$r" 3)))
    (should-not (assoc "mxc://s/a" (neoment-message-reactions m)))
    (should-not (neoment-message-reaction-shortcodes m))))

(ert-deftest neoment-events-reaction-shortcode-kept-while-key-remains ()
  (neoment-events-test-with-message
    (neoment-events-handle-multiple
     room (list (neoment-events-test-custom-reaction
                 "$r1" "$m" "mxc://s/a" 2 '((shortcode . ":party:")))
                (neoment-events-test-custom-reaction "$r2" "$m" "mxc://s/a" 3)))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-redaction "$x" "$r1" 4)))
    (should (equal (neoment-message-reaction-shortcodes m)
                   '(("mxc://s/a" . ":party:"))))))

(ert-deftest neoment-events-untracked-reaction-shortcode-dropped ()
  (neoment-events-test-untracked
    (neoment-events-handle-multiple
     room (list (neoment-events-test-custom-reaction
                 "$r" "$last" "mxc://s/a" 10 '((shortcode . ":party:")))))
    (let ((m (neoment-room-get-message room "$last")))
      (should (equal (neoment-message-reaction-shortcodes m)
                     '(("mxc://s/a" . ":party:"))))
      (neoment-events-handle room (neoment-events-test-redaction "$x" "$r" 11))
      (should-not (neoment-message-reactions m))
      (should-not (neoment-message-reaction-shortcodes m)))))

(ert-deftest neoment-storage-cache-reaction-shortcode-round-trip ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (puthash "@me:s" t (neoment-room-members room))
        (neoment-events-handle-multiple
         room (list (neoment-events-test-text "hi" :id "$m" :ts 1)
                    (neoment-events-test-custom-reaction
                     "$r" "$m" "mxc://s/a" 2 '((shortcode . ":party:")))))
        (neoment-events-test-cache-round-trip)
        (let ((back (neoment-room-last-message (neoment-has-room "!r:s"))))
          (should (equal (neoment-message-reactions back)
                         '(("mxc://s/a" ("$r" . "@bob:s")))))
          (should (equal (neoment-message-reaction-shortcodes back)
                         '(("mxc://s/a" . ":party:")))))))))

(ert-deftest neoment-storage-cache-without-reaction-shortcodes ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (neoment-test-with-http (lambda (_) 'pending)
      (let ((room (neoment-get-room "!r:s")))
        (puthash "@me:s" t (neoment-room-members room))
        (neoment-events-handle-multiple
         room (list (neoment-events-test-text "hi" :id "$m" :ts 1)
                    (neoment-events-test-custom-reaction
                     "$r" "$m" "mxc://s/a" 2 '((shortcode . ":party:")))))
        (let* ((data (neoment-json-decode
                      (neoment-json-encode (neoment-storage-cache-json))))
               (saved (cdr (assq '!r:s (alist-get 'rooms data)))))
          ;; Drop the field, as in a cache written by an older version.
          (dolist (entry (alist-get 'messages saved))
            (setcdr entry (assq-delete-all 'reaction_shortcodes (cdr entry))))
          (should-not (seq-some (lambda (entry) (assq 'reaction_shortcodes (cdr entry)))
                                (alist-get 'messages saved)))
          (neoment-test-new-client)
          (neoment-storage-load-cache-json data)
          (let ((back (neoment-room-last-message (neoment-has-room "!r:s"))))
            (should (equal (neoment-message-reactions back)
                           '(("mxc://s/a" ("$r" . "@bob:s")))))
            (should-not (neoment-message-reaction-shortcodes back))))))))

;;;; Issue #90: remembered edits

(defun neoment-events-test-edit-ids (message)
  "Return the ids of the edits MESSAGE remembers, in order."
  (mapcar (lambda (entry) (plist-get entry :edit-id))
          (neoment-message-edits message)))

(defun neoment-events-test-untracked-edits (&rest edits)
  "Untrack `!r:s', then handle `$h' (`hello', ts 1) and EDITS.
Each element of EDITS is (ID BODY TS).  Return the room."
  (let ((room (neoment-get-room "!r:s")))
    (neoment-room-set-tracked room nil)
    (neoment-events-handle-multiple
     room (cons (neoment-events-test-text "hello" :id "$h" :ts 1)
                (mapcar (lambda (edit)
                          (neoment-events-test-edit
                           (nth 0 edit) "$h" (nth 1 edit) (nth 2 edit)))
                        edits)))
    room))

(ert-deftest neoment-events-remember-edit-orders-and-bounds ()
  (let ((m (neoment-message--create :id "$h")))
    (dolist (ts '(5 1 9 3 7 2 8 4 6))
      (neoment-events--remember-edit m (format "$e%d" ts) ts
                                     `((body . ,(format "v%d" ts)))))
    (should (equal (neoment-events-test-edit-ids m)
                   '("$e9" "$e8" "$e7" "$e6" "$e5" "$e4" "$e3" "$e2")))
    (should (equal (plist-get (car (neoment-message-edits m)) :new-content)
                   '((body . "v9"))))))

(ert-deftest neoment-events-remember-edit-replaces-same-id ()
  (let ((m (neoment-message--create :id "$h")))
    (neoment-events--remember-edit m "$e1" 10 '((body . "v1")))
    (neoment-events--remember-edit m "$e2" 20 '((body . "v2")))
    (neoment-events--remember-edit m "$e1" 30 '((body . "v1b")))
    (should (equal (neoment-events-test-edit-ids m) '("$e1" "$e2")))
    (should (equal (plist-get (car (neoment-message-edits m)) :new-content)
                   '((body . "v1b"))))
    (should (neoment-events--forget-edit m "$e1"))
    (should-not (neoment-events--forget-edit m "$e1"))
    (should (equal (neoment-events-test-edit-ids m) '("$e2")))))

(ert-deftest neoment-events-edit-remembered-when-older ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$e2" "$h" "v2" 20)
                (neoment-events-test-edit "$e1" "$h" "v1" 10)))
    (let ((m (neoment-room-get-message room "$h")))
      (should (equal (neoment-message-content m) "v2"))
      (should (equal (neoment-events-test-edit-ids m) '("$e2" "$e1"))))))

(defun neoment-events-test-typed-edit (id target msgtype body ts)
  "Return an edit event ID of TARGET to BODY of MSGTYPE at TS."
  (neoment-events-test-text (concat "* " body) :id id :ts ts
                            :extra `((m.new_content . ((msgtype . ,msgtype) (body . ,body)))
                                     (m.relates_to . ((rel_type . "m.replace")
                                                      (event_id . ,target))))))

(ert-deftest neoment-events-msgtype-revert-to-remaining-edit ()
  (dolist (tracked '(t nil))
    (neoment-events-test
      ;; An untracked room reverts from its remembered edits.
      (neoment-room-set-tracked room tracked)
      (neoment-events-handle-multiple
       room (list (neoment-events-test-typed "m.emote" "waves" :id "$e" :ts 1)
                  (neoment-events-test-typed-edit "$x1" "$e" "m.emote" "nods" 10)
                  (neoment-events-test-typed-edit "$x2" "$e" "m.text" "hi" 20)))
      (should (equal (neoment-message-msgtype (neoment-room-get-message room "$e"))
                     "m.text"))
      (should (neoment-events-test-redact room "$x2" 21))
      (let ((m (neoment-room-get-message room "$e")))
        (should (equal (neoment-message-content m) "nods"))
        (should (equal (neoment-message-msgtype m) "m.emote"))))))

(ert-deftest neoment-events-msgtype-edit-not-a-string ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-typed "m.emote" "waves" :id "$e" :ts 1)
                (neoment-events-test-typed-edit "$x" "$e" 5 "new" 2)))
    (let ((m (neoment-room-get-message room "$e")))
      (should (equal (neoment-message-content m) "new"))
      (should-not (neoment-message-msgtype m)))))

(ert-deftest neoment-events-foreign-edit-not-remembered ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$m" "$h" "bad" 10 "@mallory:s")))
    (should-not (neoment-message-edits (neoment-room-get-message room "$h")))
    (neoment-room-add-message
     room (neoment-message--create :id "$s" :sender "@alice:s" :content "state"
                                   :timestamp 2 :is-state t))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-edit "$se" "$s" "edited" 11)))
    (let ((state (neoment-room-get-message room "$s")))
      (should (equal (neoment-message-content state) "state"))
      (should-not (neoment-message-edits state)))))

(ert-deftest neoment-events-untracked-redaction-forgets-edits ()
  (neoment-events-test
    (neoment-events-test-untracked-edits '("$e1" "v1" 10) '("$e2" "v2" 20))
    (should (neoment-events-test-redact room "$h" 30))
    (let* ((m (neoment-room-get-message room "$h"))
           (text (neoment-message-content m)))
      (should (neoment-message-was-redacted m))
      (should-not (neoment-message-edits m))
      (neoment-events-test-redact room "$e2" 31)
      (should (equal (neoment-message-content m) text))
      (should-not (neoment-message-edit-data m)))))

(ert-deftest neoment-events-untracked-redact-newest-of-two-edits ()
  (neoment-events-test
    (neoment-events-test-untracked-edits '("$e1" "v1" 10) '("$e2" "v2" 20))
    ;; The sync marks the room as changed.
    (should (equal (neoment-events-test-sync-timeline
                    (neoment-events-test-redaction "$x" "$e2" 21))
                   '("!r:s")))
    (let ((m (neoment-room-get-message room "$h")))
      (should (equal (neoment-message-content m) "v1"))
      (should (equal (neoment-message-edit-data m) '(:id "$h" :timestamp 10)))
      (should (equal (neoment-message-id m) "$e1")))))

(ert-deftest neoment-events-untracked-redact-both-edits ()
  (neoment-events-test
    (neoment-events-test-untracked-edits '("$e1" "v1" 10) '("$e2" "v2" 20))
    (neoment-events-test-redact room "$e2" 21)
    (neoment-events-test-redact room "$e1" 22)
    (let ((m (neoment-room-get-message room "$h")))
      (should (equal (neoment-message-content m) "hello"))
      (should-not (neoment-message-edit-data m))
      (should (equal (neoment-message-id m) "$h")))))

(ert-deftest neoment-events-untracked-late-older-edit ()
  (neoment-events-test
    (neoment-events-test-untracked-edits '("$e2" "v2" 20) '("$e1" "v1" 10))
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "v2"))
    (neoment-events-test-redact room "$e2" 21)
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "v1"))))

(ert-deftest neoment-events-untracked-edits-from-tracked-time ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$e1" "$h" "v1" 10)
                (neoment-events-test-edit "$e2" "$h" "v2" 20)))
    (neoment-room-set-tracked room nil)
    (should (equal (hash-table-keys (neoment-room-messages room)) '("$h")))
    (should (neoment-events-test-redact room "$e2" 21))
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "v1"))))

(ert-deftest neoment-events-untracked-invalid-edit-not-reverted-to ()
  (neoment-events-test
    (neoment-events-test-untracked-edits)
    (neoment-events-handle-multiple
     room (list (neoment-events-test-edit "$m" "$h" "bad" 10 "@mallory:s")
                (neoment-events-test-edit "$e" "$h" "v1" 20)))
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "v1"))
    (neoment-events-test-redact room "$e" 21)
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "hello"))))

(ert-deftest neoment-events-untracked-new-kept-message-starts-empty ()
  (neoment-events-test
    (neoment-events-test-untracked-edits '("$e1" "v1" 10))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "new" :id "$n" :ts 30)))
    (should (equal (hash-table-keys (neoment-room-messages room)) '("$n")))
    (let ((n (neoment-room-get-message room "$n")))
      (should-not (neoment-message-edits n))
      (should-not (neoment-events-test-redact room "$e1" 31))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$n")))
      (should (equal (neoment-message-content n) "new"))
      (should-not (neoment-message-edit-data n)))))

(ert-deftest neoment-events-untracked-edits-bounded ()
  (neoment-events-test
    (apply #'neoment-events-test-untracked-edits
           (mapcar (lambda (i) (list (format "$e%d" i) (format "v%d" i) (+ 1 i)))
                   (number-sequence 1 9)))
    (let ((m (neoment-room-get-message room "$h")))
      (should (equal (neoment-message-content m) "v9"))
      (dolist (i (number-sequence 9 3 -1))
        (neoment-events-test-redact room (format "$e%d" i) (+ 100 i))
        (should (equal (neoment-message-content m) (format "v%d" (1- i)))))
      ;; $e1 was not remembered, so the last revert shows the original.
      (neoment-events-test-redact room "$e2" 102)
      (should (equal (neoment-message-content m) "hello"))
      (should-not (neoment-message-edit-data m)))))

(ert-deftest neoment-events-untracked-redact-older-then-newest-edit ()
  (neoment-events-test
    (neoment-events-test-untracked-edits '("$e1" "v1" 10) '("$e2" "v2" 20))
    (should-not (neoment-events-test-sync-timeline
                 (neoment-events-test-redaction "$x1" "$e1" 21)))
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "v2"))
    (neoment-events-test-redact room "$e2" 22)
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "hello"))))

(ert-deftest neoment-events-tracked-redacted-older-edit-forgotten-after-untrack ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "hello" :id "$h" :ts 1)
                (neoment-events-test-edit "$e1" "$h" "v1" 10)
                (neoment-events-test-edit "$e2" "$h" "v2" 20)))
    (neoment-events-test-redact room "$e1" 21)
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "v2"))
    (neoment-room-set-tracked room nil)
    (neoment-events-test-redact room "$e2" 22)
    (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                   "hello"))))

(ert-deftest neoment-events-fill-message-copies-edits ()
  (let ((m (neoment-message--create :id "$h" :content "v2"))
        (quote (neoment-message--create :id "$h" :placeholder t)))
    (neoment-events--remember-edit m "$e1" 10 '((body . "v1")))
    (neoment-events--remember-edit m "$e2" 20 '((body . "v2")))
    (neoment-events--fill-message quote m)
    (should (equal (neoment-message-edits quote) (neoment-message-edits m)))
    (neoment-events--forget-edit quote "$e1")
    (should (equal (neoment-events-test-edit-ids quote) '("$e2")))
    (should (equal (neoment-events-test-edit-ids m) '("$e2" "$e1")))))

(ert-deftest neoment-events-fill-message-copies-msgtype ()
  (let ((m (neoment-message--create :id "$h" :content "waves" :msgtype "m.emote"))
        (quote (neoment-message--create :id "$h" :placeholder t)))
    (neoment-events--fill-message quote m)
    (should (equal (neoment-message-msgtype quote) "m.emote"))))

(ert-deftest neoment-events-reply-quote-unloaded-redact-newest-of-two ()
  (dolist (tracked '(t nil))
    (neoment-events-test
      (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
             (quote (neoment-message-replying-to reply)))
        (unless tracked
          (neoment-room-set-tracked room nil))
        (neoment-events-handle-multiple
         room (list (neoment-events-test-edit "$e1" "$orig" "v1" 10 "@bob:s")
                    (neoment-events-test-edit "$e2" "$orig" "v2" 20 "@bob:s")))
        (should (equal (neoment-message-content quote) "v2"))
        (neoment-events-test-changed
          (neoment-events-test-redact room "$e2" 30)
          (should (equal (neoment-message-content quote) "v1"))
          (should (equal (neoment-message-id quote) "$orig"))
          (should (equal (neoment-message-edit-data quote)
                         '(:id "$orig" :timestamp 10 :edit-id "$e1")))
          (should (member "!r:s" changed)))))))

(ert-deftest neoment-events-reply-quote-unloaded-redact-older-then-newest ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-edit "$e1" "$orig" "v1" 10 "@bob:s")
                  (neoment-events-test-edit "$e2" "$orig" "v2" 20 "@bob:s")))
      (neoment-events-test-redact room "$e1" 30)
      (should (equal (neoment-message-content quote) "v2"))
      (neoment-events-test-redact room "$e2" 31)
      (should (equal (neoment-message-content quote) "question"))
      (should-not (neoment-message-edit-data quote))
      (should (equal (neoment-message-id quote) "$orig")))))

(ert-deftest neoment-events-reply-quote-untracked-kept-message-reverts-to-previous-edit ()
  (neoment-events-test
    (let ((quote (neoment-message-replying-to
                  (neoment-events-test-reply-fetch
                   '(:ok ((type . "m.room.message") (event_id . "$h") (sender . "@bob:s")
                          (origin_server_ts . 5)
                          (content . ((msgtype . "m.text") (body . "hello")))))
                   :target "$h" :ts 3))))
      (neoment-room-set-tracked room nil)
      (neoment-events-handle-multiple
       room (list (neoment-events-test-text "hello" :id "$h" :ts 5 :sender "@bob:s")
                  (neoment-events-test-edit "$e1" "$h" "v1" 10 "@bob:s")
                  (neoment-events-test-edit "$e2" "$h" "v2" 20 "@bob:s")))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$h")))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "v2"))
      (should (neoment-events-test-redact room "$e2" 21))
      (should (equal (neoment-message-content (neoment-room-get-message room "$h"))
                     "v1"))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "v1"))
      ;; A newer message replaces $h: the quote keeps its version.
      (neoment-events-handle room (neoment-events-test-text "later" :id "$n" :ts 25))
      (should (equal (neoment-message-content quote) "v1"))
      (should (equal (neoment-message-id quote) "$h")))))

(ert-deftest neoment-events-reply-quote-filled-only-edit-reverts-to-original ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-edit "$e2" "$orig" "newer" 7 "@bob:s"))
      (should (equal (neoment-message-content (neoment-events-test-shown room quote))
                     "newer"))
      (neoment-room-set-tracked room nil)
      (should-not (neoment-room-get-message room "$orig"))
      (should (equal (neoment-message-content quote) "newer"))
      (neoment-events-test-redact room "$e2" 30)
      (should (equal (neoment-message-content quote) "question"))
      (should (equal (neoment-message-id quote) "$orig")))))

;; The quote forgets a redacted edit the message showed none of, so a
;; later revert in an untracked room never falls back to it.
(ert-deftest neoment-events-reply-quote-forgets-redacted-unapplied-edit ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s")
                (neoment-events-test-edit "$e" "$orig" "new" 6 "@bob:s")))
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-edit "$e2" "$orig" "newer" 7 "@bob:s"))
      (let ((shown (neoment-events-test-shown room quote)))
        (should (equal (neoment-message-content shown) "newer"))
        (should (equal (neoment-events-test-edit-ids shown) '("$e2" "$e")))
        ;; Redacting the edit that is not shown changes nothing shown.
        (neoment-events-test-changed
          (should-not (neoment-events-test-redact room "$e" 20))
          (should-not changed))
        (should (equal (neoment-events-test-edit-ids shown) '("$e2"))))
      (neoment-room-set-tracked room nil)
      (should (equal (neoment-events-test-edit-ids quote) '("$e2")))
      (neoment-events-test-redact room "$e2" 30)
      (should (equal (neoment-message-content quote) "question")))))

;; An older edit arriving after the applied one reaches the quote too.
(ert-deftest neoment-events-reply-quote-remembers-late-older-edit ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-events-test-text "question" :id "$orig" :ts 5 :sender "@bob:s"))
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle
       room (neoment-events-test-edit "$e2" "$orig" "newer" 7 "@bob:s"))
      (let ((shown (neoment-events-test-shown room quote)))
        (should (equal (neoment-message-content shown) "newer"))
        (neoment-events-test-changed
          (should-not (neoment-events-handle
                       room (neoment-events-test-edit "$e1" "$orig" "new" 6 "@bob:s")))
          (should-not changed))
        (should (equal (neoment-message-content shown) "newer"))
        (should (equal (neoment-events-test-edit-ids shown) '("$e2" "$e1"))))
      (neoment-room-set-tracked room nil)
      (should (equal (neoment-message-content quote) "newer"))
      (should (equal (neoment-events-test-edit-ids quote) '("$e2" "$e1")))
      (neoment-events-test-redact room "$e2" 30)
      (should (equal (neoment-message-content quote) "new")))))

;; Reverting the quote of an unloaded message to a text edit drops the
;; redacted edit's attachment (issue #123).
(ert-deftest neoment-events-reply-quote-unloaded-revert-drops-attachment ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch neoment-events-test-fetched-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-edit "$e1" "$orig" "v1" 10 "@bob:s")
                  (neoment-events-test-attachment-edit
                   "$e2" "$orig" "m.image" '((url . "mxc://s/b")) 20 "@bob:s")))
      (should (equal (plist-get (neoment-message-attachment quote) :mxc-url)
                     "mxc://s/b"))
      (neoment-events-test-redact room "$e2" 30)
      (should (equal (neoment-message-content quote) "v1"))
      (should-not (neoment-message-attachment quote))
      (should (equal (neoment-message-id quote) "$orig")))))

(defconst neoment-events-test-fetched-image-orig
  '(:ok ((type . "m.room.message") (event_id . "$orig") (sender . "@bob:s")
         (origin_server_ts . 5)
         (content . ((msgtype . "m.image") (body . "pic") (url . "mxc://s/a")))))
  "Fetch result of the replied image event $orig, sent by @bob:s.")

;; Reverting the quote of an unloaded image message to a text edit shows
;; the original's attachment (issue #123).
(ert-deftest neoment-events-reply-quote-unloaded-revert-restores-original-attachment ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch
                   neoment-events-test-fetched-image-orig))
           (quote (neoment-message-replying-to reply)))
      (should (equal (plist-get (neoment-message-attachment quote) :mxc-url)
                     "mxc://s/a"))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-edit "$e1" "$orig" "v1" 10 "@bob:s")
                  (neoment-events-test-attachment-edit
                   "$e2" "$orig" "m.image" '((url . "mxc://s/b")) 20 "@bob:s")))
      (should (equal (plist-get (neoment-message-attachment quote) :mxc-url)
                     "mxc://s/b"))
      (neoment-events-test-redact room "$e2" 30)
      (should (equal (neoment-message-content quote) "v1"))
      (should (equal (plist-get (neoment-message-attachment quote) :mxc-url)
                     "mxc://s/a"))
      (should (equal (neoment-message-id quote) "$orig")))))

;; Reverting the quote of an unloaded message to an image edit shows that
;; edit's attachment (issue #123).
(ert-deftest neoment-events-reply-quote-unloaded-revert-to-attachment-edit ()
  (neoment-events-test
    (let* ((reply (neoment-events-test-reply-fetch
                   neoment-events-test-fetched-image-orig))
           (quote (neoment-message-replying-to reply)))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-attachment-edit
                   "$e1" "$orig" "m.image" '((url . "mxc://s/b")) 10 "@bob:s")
                  (neoment-events-test-attachment-edit
                   "$e2" "$orig" "m.image" '((url . "mxc://s/c")) 20 "@bob:s")))
      (should (equal (plist-get (neoment-message-attachment quote) :mxc-url)
                     "mxc://s/c"))
      (neoment-events-test-redact room "$e2" 30)
      (should (equal (plist-get (neoment-message-attachment quote) :mxc-url)
                     "mxc://s/b"))
      (should (equal (neoment-message-id quote) "$orig")))))

(ert-deftest neoment-events-remember-edit-non-number-timestamp ()
  (let ((m (neoment-message--create :id "$h")))
    (neoment-events--remember-edit m "$e1" "soon" '((body . "v1")))
    (neoment-events--remember-edit m "$e2" nil '((body . "v2")))
    (neoment-events--remember-edit m "$e3" 10 '((body . "v3")))
    (should (equal (car (neoment-events-test-edit-ids m)) "$e3"))
    (should (seq-every-p (lambda (entry) (numberp (plist-get entry :timestamp)))
                         (neoment-message-edits m)))))

;;;; Power levels and send permission

(defun neoment-events-test-levels (content)
  "Set the power levels of room !r:s from the parsed JSON CONTENT."
  (setf (neoment-room-power-levels (neoment-get-room "!r:s"))
        (neoment-power-levels-from-content content)))

(defun neoment-events-test-json (string)
  "Return the parsed JSON STRING."
  (neoment-json-decode string))

(ert-deftest neoment-power-levels-normalize-integer-levels ()
  (should (equal (neoment-power-levels-from-content
                  (neoment-events-test-json
                   "{\"users\": {\"@me:s\": 50}, \"users_default\": 10,
                     \"events\": {\"m.reaction\": 0}, \"events_default\": 20}"))
                 '(:users (("@me:s" . 50)) :users-default 10
                   :events (("m.reaction" . 0)) :events-default 20
                   :state-default 50 :invite 0 :kick 50 :ban 50 :redact 50
                   :notifications (("room" . 50))))))

(ert-deftest neoment-power-levels-normalize-string-levels ()
  (should (equal (neoment-power-levels-from-content
                  (neoment-events-test-json
                   "{\"users\": {\"@me:s\": \"50\"}, \"events_default\": \"-5\"}"))
                 '(:users (("@me:s" . 50)) :users-default nil
                   :events nil :events-default -5 :state-default 50
                   :invite 0 :kick 50 :ban 50 :redact 50
                   :notifications (("room" . 50))))))

(ert-deftest neoment-power-levels-normalize-padded-string-levels ()
  (should (equal (neoment-power-levels-from-content
                  (neoment-events-test-json
                   "{\"users\": {\"@me:s\": \" 50 \"}, \"events_default\": \"\\t60\\n\"}"))
                 '(:users (("@me:s" . 50)) :users-default nil
                   :events nil :events-default 60 :state-default 50
                   :invite 0 :kick 50 :ban 50 :redact 50
                   :notifications (("room" . 50))))))

(ert-deftest neoment-power-levels-normalize-malformed-levels ()
  (should (equal (neoment-power-levels-from-content
                  (neoment-events-test-json
                   "{\"users\": {\"@me:s\": \"high\", \"@b:s\": 1.5, \"@c:s\": 7},
                     \"users_default\": true, \"events\": [1, 2],
                     \"events_default\": {\"x\": 1}}"))
                 '(:users (("@c:s" . 7)) :users-default nil
                   :events nil :events-default nil :state-default 50
                   :invite 0 :kick 50 :ban 50 :redact 50
                   :notifications (("room" . 50))))))

(ert-deftest neoment-power-levels-normalize-empty-content ()
  (let ((levels (neoment-power-levels-from-content nil)))
    (should levels)
    (should (equal levels '(:users nil :users-default nil
                            :events nil :events-default nil
                            :state-default 50
                            :invite 0 :kick 50 :ban 50 :redact 50
                            :notifications (("room" . 50)))))))

(ert-deftest neoment-power-levels-state-default-integer ()
  (should (equal (plist-get (neoment-power-levels-from-content
                             (neoment-events-test-json "{\"state_default\": 0}"))
                            :state-default)
                 0)))

(ert-deftest neoment-power-levels-state-default-string ()
  (should (equal (plist-get (neoment-power-levels-from-content
                             (neoment-events-test-json "{\"state_default\": \"75\"}"))
                            :state-default)
                 75)))

(ert-deftest neoment-power-levels-state-default-absent ()
  (should (equal (plist-get (neoment-power-levels-from-content
                             (neoment-events-test-json "{\"users_default\": 0}"))
                            :state-default)
                 50)))

(ert-deftest neoment-power-levels-state-default-invalid ()
  (should (equal (plist-get (neoment-power-levels-from-content
                             (neoment-events-test-json "{\"state_default\": \"high\"}"))
                            :state-default)
                 50)))

(ert-deftest neoment-power-levels-moderation-levels ()
  (let ((levels (neoment-power-levels-from-content
                 (neoment-events-test-json
                  "{\"invite\": 50, \"kick\": \"75\", \"ban\": 100}"))))
    (should (equal (plist-get levels :invite) 50))
    (should (equal (plist-get levels :kick) 75))
    (should (equal (plist-get levels :ban) 100))
    (should (equal (plist-get levels :redact) 50))))

(ert-deftest neoment-power-levels-room-notification-level ()
  (let ((levels (neoment-power-levels-from-content
                 (neoment-events-test-json "{\"notifications\": {\"room\": 25}}"))))
    (should (equal (neoment--levels-notification-level levels "room") 25))))

(ert-deftest neoment-power-levels-missing-notifications ()
  (let ((levels (neoment-power-levels-from-content
                 (neoment-events-test-json "{\"ban\": 50}"))))
    (should (equal (neoment--levels-notification-level levels "room") 50))))

(ert-deftest neoment-power-levels-malformed-notification-level ()
  (let ((levels (neoment-power-levels-from-content
                 (neoment-events-test-json "{\"notifications\": {\"room\": \"all\"}}"))))
    (should (equal (neoment--levels-notification-level levels "room") 50))))

(ert-deftest neoment-power-levels-empty-notification-default ()
  (should (equal (neoment--levels-notification-level
                  (neoment-power-levels-from-content nil) "room")
                 50)))

(ert-deftest neoment-power-levels-malformed-moderation-level ()
  (let ((levels (neoment-power-levels-from-content
                 (neoment-events-test-json "{\"kick\": \"high\"}"))))
    (should (equal (plist-get levels :kick) 50))
    (should (equal (plist-get levels :invite) 0))))

(ert-deftest neoment-power-levels-empty-moderation-defaults ()
  (let ((levels (neoment-power-levels-from-content nil)))
    (should (equal (list (plist-get levels :invite) (plist-get levels :kick)
                         (plist-get levels :ban) (plist-get levels :redact))
                   '(0 50 50 50)))))

(ert-deftest neoment-creators-version-12 ()
  (should (equal (neoment-creators-from-create-event
                  (neoment-test-event "m.room.create" :sender "@a:s" :state-key ""
                                      :content '((room_version . "12")
                                                 (additional_creators "@b:s"))))
                 '("@a:s" "@b:s"))))

(ert-deftest neoment-creators-version-10 ()
  (should-not (neoment-creators-from-create-event
               (neoment-test-event "m.room.create" :sender "@a:s" :state-key ""
                                   :content '((room_version . "10"))))))

(ert-deftest neoment-creators-non-numeric-version ()
  (should-not (neoment-creators-from-create-event
               (neoment-test-event "m.room.create" :sender "@a:s" :state-key ""
                                   :content '((room_version . "org.example.12"))))))

(ert-deftest neoment-can-send-below-events-default ()
  (neoment-events-test
    (neoment-events-test-levels
     (neoment-events-test-json "{\"events_default\": 50, \"users\": {\"@me:s\": 0}}"))
    (should-not (neoment-room-can-send-p room "m.room.message"))))

(ert-deftest neoment-can-send-event-specific-level ()
  (neoment-events-test
    (neoment-events-test-levels
     (neoment-events-test-json "{\"events_default\": 50, \"events\": {\"m.reaction\": 0}}"))
    (should (neoment-room-can-send-p room "m.reaction"))
    (should-not (neoment-room-can-send-p room "m.room.message"))))

(ert-deftest neoment-can-send-users-default ()
  (neoment-events-test
    (neoment-events-test-levels
     (neoment-events-test-json "{\"events_default\": 10, \"users_default\": 10}"))
    (should (neoment-room-can-send-p room "m.room.message"))))

(ert-deftest neoment-can-send-unknown-levels ()
  (neoment-events-test
    (should-not (neoment-room-power-levels room))
    (should (neoment-room-can-send-p room "m.room.message"))))

(ert-deftest neoment-can-send-empty-levels ()
  (neoment-events-test
    (neoment-events-test-levels nil)
    (should (neoment-room-power-levels room))
    (should (neoment-room-can-send-p room "m.room.message"))))

(ert-deftest neoment-can-send-string-level ()
  (neoment-events-test
    (neoment-events-test-levels
     (neoment-events-test-json
      "{\"events_default\": \"50\", \"users\": {\"@me:s\": \"50\"}}"))
    (should (neoment-room-can-send-p room "m.room.message"))))

(ert-deftest neoment-can-send-v12-creator ()
  (neoment-events-test
    (neoment-events-test-levels (neoment-events-test-json "{\"events_default\": 100}"))
    (should-not (neoment-room-can-send-p room "m.room.message"))
    (setf (neoment-room-creators room) '("@me:s"))
    (should (neoment-room-can-send-p room "m.room.message"))))

(ert-deftest neoment-can-send-state-default-moderator ()
  (neoment-events-test
    (neoment-events-test-levels (neoment-events-test-json "{\"users\": {\"@me:s\": 0}}"))
    (should-not (neoment-room-can-send-state-p room "m.space.child"))
    ;; Messages still fall back to events_default (0).
    (should (neoment-room-can-send-p room "m.room.message"))))

(ert-deftest neoment-can-send-state-explicit-event-level ()
  (neoment-events-test
    (neoment-events-test-levels
     (neoment-events-test-json
      "{\"state_default\": 50, \"events\": {\"m.space.child\": 0}}"))
    (should (neoment-room-can-send-state-p room "m.space.child"))))

(ert-deftest neoment-can-send-state-admin ()
  (neoment-events-test
    (neoment-events-test-levels (neoment-events-test-json "{\"users\": {\"@me:s\": 100}}"))
    (should (neoment-room-can-send-state-p room "m.space.child"))))

(ert-deftest neoment-can-send-state-unknown-levels ()
  (neoment-events-test
    (should-not (neoment-room-power-levels room))
    (should (neoment-room-can-send-state-p room "m.space.child"))))

(ert-deftest neoment-can-send-state-no-power-levels-event ()
  (neoment-events-test
    (setf (neoment-room-power-levels room)
          (plist-put (neoment-power-levels-from-content nil) :state-default 0))
    (should (neoment-room-can-send-state-p room "m.space.child"))))

(ert-deftest neoment-can-send-state-v12-creator ()
  (neoment-events-test
    (neoment-events-test-levels (neoment-events-test-json "{\"state_default\": 100}"))
    (should-not (neoment-room-can-send-state-p room "m.space.child"))
    (setf (neoment-room-creators room) '("@me:s"))
    (should (neoment-room-can-send-state-p room "m.space.child"))))

(ert-deftest neoment-can-send-state-legacy-plist ()
  ;; A plist built before `:state-default' existed requires 50.
  (neoment-events-test
    (setf (neoment-room-power-levels room)
          '(:users (("@me:s" . 49)) :users-default nil :events nil :events-default 0))
    (should-not (neoment-room-can-send-state-p room "m.space.child"))
    (setf (neoment-room-power-levels room)
          '(:users (("@me:s" . 50)) :users-default nil :events nil :events-default 0))
    (should (neoment-room-can-send-state-p room "m.space.child"))))

(defun neoment-events-test-power-event (events-default &optional ts)
  "Return an `m.room.power_levels' event with EVENTS-DEFAULT at TS."
  (neoment-test-event "m.room.power_levels" :state-key "" :ts (or ts 1000)
                      :content `((events_default . ,events-default))))

(ert-deftest neoment-events-power-levels-from-sync-state-block ()
  (neoment-events-test
    (neoment-sync--process-joined-room
     "!r:s" `((state . ((events . (,(neoment-events-test-power-event 50)
                                   ,(neoment-test-event
                                     "m.room.create" :sender "@me:s" :state-key ""
                                     :content '((room_version . "12")))))))))
    (should (equal (plist-get (neoment-room-power-levels room) :events-default) 50))
    (should (equal (neoment-room-creators room) '("@me:s")))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-power-levels-from-timeline ()
  (neoment-events-test
    (should (neoment-events-handle-multiple
             room (list (neoment-events-test-power-event 50))))
    (should (equal (plist-get (neoment-room-power-levels room) :events-default) 50))
    (should-not (neoment-room-can-send-p room "m.room.message"))
    ;; The same content again changes nothing.
    (should-not (neoment-events-handle
                 room (neoment-events-test-power-event 50 2000)))))

(ert-deftest neoment-events-power-levels-history-keeps-current ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-power-event 0 2000))
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-events-test-power-event 50 1000)
                            (neoment-test-event
                             "m.room.create" :sender "@me:s" :state-key ""
                             :content '((room_version . "12"))))
                 t))
    (should (equal (plist-get (neoment-room-power-levels room) :events-default) 0))
    (should-not (neoment-room-creators room))))

(ert-deftest neoment-events-power-levels-add-no-message ()
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-power-event 50)
                (neoment-test-event "m.room.create" :state-key ""
                                    :content '((room_version . "12")))))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-redacted-power-levels-become-empty ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-power-event 50))
    (neoment-events-handle room (neoment-test-event "m.room.power_levels"
                                                    :state-key "" :ts 2000))
    (should (neoment-room-power-levels room))
    (should (neoment-room-can-send-p room "m.room.message"))))

;; Redaction keeps the keys the algorithm preserves, such as
;; `events_default' and `users', and only drops the others.
(ert-deftest neoment-events-redacted-power-levels-keep-remaining-content ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.power_levels" :state-key "" :ts 1000
                              :content '((events_default . 0)
                                         (notifications . ((room . 50))))))
    (neoment-events-handle
     room (neoment-test-event "m.room.power_levels" :state-key "" :ts 2000
                              :content '((events_default . 50)
                                         (users . ((@me:s . 0))))
                              :unsigned '((redacted_because . ((type . "m.room.redaction"))))))
    (should (equal (plist-get (neoment-room-power-levels room) :events-default) 50))
    (should-not (neoment-room-can-send-p room "m.room.message"))))

(ert-deftest neoment-events-create-marks-creators-known ()
  (neoment-events-test
    (should-not (neoment-room-creators-known room))
    ;; A pre-12 room has no creators, but they are known.
    (neoment-events-handle room (neoment-test-event
                                 "m.room.create" :sender "@a:s" :state-key ""
                                 :content '((room_version . "10"))))
    (should (neoment-room-creators-known room))
    (should-not (neoment-room-creators room))))

(ert-deftest neoment-events-history-create-leaves-creators-unknown ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event
                                 "m.room.create" :sender "@a:s" :state-key ""
                                 :content '((room_version . "12")))
                           t)
    (should-not (neoment-room-creators-known room))))

(ert-deftest neoment-events-create-sets-room-type ()
  (neoment-events-test
    (should-not (neoment-room-room-type room))
    ;; From history, the type is left unknown.
    (neoment-events-handle room (neoment-test-event
                                 "m.room.create" :sender "@a:s" :state-key ""
                                 :content '((room_version . "10") (type . "m.space")))
                           t)
    (should-not (neoment-room-room-type room))
    (should-not (neoment-room-is-space "!r:s"))
    (should (neoment-events-handle room (neoment-test-event
                                         "m.room.create" :sender "@a:s" :state-key ""
                                         :content '((room_version . "10") (type . "m.space")))))
    (should (equal (neoment-room-room-type room) "m.space"))
    ;; A space without children is still a space.
    (should-not (neoment-room-space-rooms room))
    (should (neoment-room-is-space "!r:s"))
    ;; A type that is not a string is no type.
    (neoment-events-handle room (neoment-test-event
                                 "m.room.create" :sender "@a:s" :state-key ""
                                 :content '((room_version . "10") (type . 5))))
    (should-not (neoment-room-room-type room))))

;;;; Join rules and room version

(defun neoment-events-test-join-rules (content &optional ts)
  "Return an `m.room.join_rules' event with CONTENT at TS."
  (neoment-test-event "m.room.join_rules" :state-key "" :ts (or ts 1000)
                      :content content))

(ert-deftest neoment-join-rules-from-content-parses ()
  (should (equal (neoment-join-rules-from-content '((join_rule . "invite")))
                 '(:rule "invite" :allow nil)))
  (should (equal (neoment-join-rules-from-content
                  (neoment-json-decode
                   "{\"join_rule\":\"restricted\",\"allow\":[{\"type\":\"m.room_membership\",\"room_id\":\"!space:s\"},{\"type\":\"org.example.other\"},{\"type\":\"m.room_membership\",\"room_id\":5}]}"))
                 '(:rule "restricted" :allow ("!space:s"))))
  (should-not (neoment-join-rules-from-content '((join_rule . 5))))
  (should-not (neoment-join-rules-from-content nil))
  ;; An `allow' that is an object, not an array, allows nothing.
  (should (equal (neoment-join-rules-from-content
                  '((join_rule . "restricted") (allow . ((type . "m.room_membership")))))
                 '(:rule "restricted" :allow nil))))

(ert-deftest neoment-room-version-from-create-content-parses ()
  (should (equal (neoment-room-version-from-create-content '((room_version . "10"))) "10"))
  (should (equal (neoment-room-version-from-create-content '((creator . "@a:s"))) "1"))
  (should (equal (neoment-room-version-from-create-content nil) "1"))
  (should-not (neoment-room-version-from-create-content '((room_version . 10)))))

(ert-deftest neoment-join-rule-supported-by-version ()
  (let ((supported (lambda (version)
                     (seq-filter (lambda (rule) (neoment-join-rule-supported-p rule version))
                                 '("public" "invite" "knock" "restricted"
                                   "knock_restricted")))))
    (should (equal (funcall supported "6") '("public" "invite")))
    (should (equal (funcall supported "7") '("public" "invite" "knock")))
    (should (equal (funcall supported "8") '("public" "invite" "knock" "restricted")))
    (should (equal (funcall supported "9") '("public" "invite" "knock" "restricted")))
    (should (equal (funcall supported "10")
                   '("public" "invite" "knock" "restricted" "knock_restricted")))
    (should (equal (funcall supported "org.example.v1")
                   '("public" "invite" "knock" "restricted" "knock_restricted")))
    (should (equal (funcall supported nil)
                   '("public" "invite" "knock" "restricted" "knock_restricted")))))

(ert-deftest neoment-join-rules-access-labels ()
  (neoment-events-test
    (let ((team (neoment-get-room "!t:s")))
      (setf (neoment-room-name team) "Team"))
    (should (equal (neoment-join-rules-access-label nil) "Unknown"))
    (should (equal (neoment-join-rules-access-label '(:rule "public"))
                   "Public (anyone can join)"))
    (should (equal (neoment-join-rules-access-label '(:rule "invite")) "Invite only"))
    (should (equal (neoment-join-rules-access-label '(:rule "knock")) "Ask to join"))
    (should (equal (neoment-join-rules-access-label
                    '(:rule "restricted" :allow ("!t:s" "!x:s")))
                   "Members of Team, !x:s"))
    (should (equal (neoment-join-rules-access-label
                    '(:rule "knock_restricted" :allow ("!t:s")))
                   "Members of Team, or ask to join"))
    (should (equal (neoment-join-rules-access-label '(:rule "private"))
                   "Other (private)"))))

(ert-deftest neoment-join-rules-access-labels-no-space ()
  (should (equal (neoment-join-rules-access-label '(:rule "restricted" :allow nil))
                 "Space members"))
  (should (equal (neoment-join-rules-access-label '(:rule "knock_restricted"))
                 "Space members, or ask to join")))

(ert-deftest neoment-events-join-rule-from-sync ()
  (neoment-events-test
    (neoment-sync--process-joined-room
     "!r:s" `((state . ((events . (,(neoment-events-test-join-rules
                                     '((join_rule . "invite")))))))))
    (should (equal (neoment-room-join-rules room) '(:rule "invite" :allow nil)))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-restricted-join-rule ()
  (neoment-events-test
    (should (neoment-events-handle
             room (neoment-events-test-join-rules
                   (neoment-json-decode
                    "{\"join_rule\":\"restricted\",\"allow\":[{\"type\":\"m.room_membership\",\"room_id\":\"!space:s\"},{\"type\":\"org.example.other\"}]}"))))
    (should (equal (neoment-room-join-rules room) '(:rule "restricted" :allow ("!space:s"))))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-history-keeps-join-rule ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-join-rules
                                 '((join_rule . "public")) 2000))
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-events-test-join-rules '((join_rule . "invite"))))
                 t))
    (should (equal (plist-get (neoment-room-join-rules room) :rule) "public"))))

(ert-deftest neoment-events-join-rule-other-state-key-ignored ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event
                                 "m.room.join_rules" :state-key "x"
                                 :content '((join_rule . "public"))))
    (should-not (neoment-room-join-rules room))))

(ert-deftest neoment-events-join-rule-without-string ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-join-rules '((join_rule . "invite"))))
    (should-not (neoment-events-handle
                 room (neoment-events-test-join-rules '((join_rule . 5)) 2000)))
    (should (equal (plist-get (neoment-room-join-rules room) :rule) "invite"))))

(ert-deftest neoment-events-create-sets-room-version ()
  (neoment-events-test
    (should (neoment-events-handle room (neoment-test-event
                                         "m.room.create" :sender "@a:s" :state-key ""
                                         :content '((room_version . "10")))))
    (should (equal (neoment-room-room-version room) "10"))))

(ert-deftest neoment-events-create-without-version ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event
                                 "m.room.create" :sender "@a:s" :state-key ""
                                 :content '((creator . "@a:s"))))
    (should (equal (neoment-room-room-version room) "1"))))

(ert-deftest neoment-events-history-keeps-room-version ()
  (neoment-events-test
    (neoment-events-handle room (neoment-test-event
                                 "m.room.create" :sender "@a:s" :state-key ""
                                 :content '((room_version . "10"))))
    (neoment-events-handle room (neoment-test-event
                                 "m.room.create" :sender "@a:s" :state-key ""
                                 :content '((room_version . "6")))
                           t)
    (should (equal (neoment-room-room-version room) "10"))))

(ert-deftest neoment-events-apply-fetched-create-reports-changes ()
  (neoment-events-test
    (let ((event '((type . "m.room.create") (sender . "@a:s") (state_key . "")
                   (content . ((room_version . "12") (type . "m.space"))))))
      (should (equal (neoment-events-apply-fetched-create room event)
                     '(:creators-changed t :type-changed t :version-changed t
                       :predecessor-changed nil)))
      (should (neoment-room-creators-known room))
      (should (equal (neoment-room-creators room) '("@a:s")))
      (should (equal (neoment-room-room-type room) "m.space"))
      (should (equal (neoment-room-room-version room) "12"))
      (should (equal (neoment-events-apply-fetched-create room event)
                     '(:creators-changed nil :type-changed nil :version-changed nil
                       :predecessor-changed nil))))))

;;;; Room predecessor (issue #301)

(defun neoment-events-test-create (content &rest props)
  "Return an `m.room.create' event from @admin:s with CONTENT and PROPS."
  (apply #'neoment-test-event "m.room.create" :sender "@admin:s" :state-key ""
         :content content props))

(ert-deftest neoment-room-predecessor-from-create-event ()
  (should (equal (neoment-room-predecessor-from-create-event
                  (neoment-events-test-create
                   '((room_version . "10")
                     (predecessor . ((room_id . "!old:s") (event_id . "$tomb"))))))
                 '(:room-id "!old:s" :event-id "$tomb" :sender "@admin:s")))
  (should (equal (neoment-room-predecessor-from-create-event
                  (neoment-events-test-create
                   '((room_version . "12") (predecessor . ((room_id . "!old"))))))
                 '(:room-id "!old" :sender "@admin:s")))
  ;; A content-only event (format=event ignored) has no sender.
  (should (equal (neoment-room-predecessor-from-create-event
                  '((content . ((predecessor . ((room_id . "!old:s") (event_id . 5)))))))
                 '(:room-id "!old:s")))
  (dolist (content '(((room_version . "10"))
                     ((predecessor . "!old:s"))
                     ((predecessor . ("!old:s" "x")))
                     ((predecessor . 5))
                     ((predecessor . ((room_id . 5))))
                     ((predecessor . ((room_id . ""))))
                     ((predecessor . ((event_id . "$tomb"))))
                     nil))
    (should-not (neoment-room-predecessor-from-create-event
                 (neoment-events-test-create content))))
  (should-not (neoment-room-predecessor-from-create-event
               '((content . "x")))))

(ert-deftest neoment-events-create-sets-predecessor ()
  (neoment-events-test
    (should (neoment-events-handle
             room (neoment-events-test-create
                   '((room_version . "10")
                     (predecessor . ((room_id . "!old:s") (event_id . "$tomb")))))))
    (should (equal (neoment-room-predecessor room)
                   '(:room-id "!old:s" :event-id "$tomb" :sender "@admin:s")))
    ;; The same content again changes nothing.
    (should-not (neoment-events-handle
                 room (neoment-events-test-create
                       '((room_version . "10")
                         (predecessor . ((room_id . "!old:s") (event_id . "$tomb")))))))
    ;; A malformed predecessor counts as none, without an error.
    (should (neoment-events-handle
             room (neoment-events-test-create
                   '((room_version . "10") (predecessor . "!old:s")))))
    (should-not (neoment-room-predecessor room))))

(ert-deftest neoment-events-history-create-keeps-no-predecessor ()
  (neoment-events-test
    (should-not (neoment-events-handle
                 room (neoment-events-test-create
                       '((room_version . "10")
                         (predecessor . ((room_id . "!old:s")))))
                 t))
    (should-not (neoment-room-predecessor room))
    ;; A state key other than "" changes nothing either.
    (neoment-events-handle
     room (neoment-test-event "m.room.create" :sender "@admin:s" :state-key "x"
                              :content '((predecessor . ((room_id . "!old:s"))))))
    (should-not (neoment-room-predecessor room))))

(ert-deftest neoment-events-apply-fetched-create-sets-predecessor ()
  (neoment-events-test
    (let ((event (neoment-events-test-create
                  '((room_version . "10") (predecessor . ((room_id . "!old:s")))))))
      (should (plist-get (neoment-events-apply-fetched-create room event)
                         :predecessor-changed))
      (should (equal (neoment-room-predecessor room)
                     '(:room-id "!old:s" :sender "@admin:s")))
      (should-not (plist-get (neoment-events-apply-fetched-create room event)
                             :predecessor-changed)))))

(ert-deftest neoment-storage-predecessor-round-trip ()
  (neoment-events-test
    (setf (neoment-room-creators-known room) t
          (neoment-room-room-version room) "10")
    ;; No predecessor is saved as null, and stays known.
    (should (eq (alist-get 'predecessor (neoment-storage--room-to-json room)) :null))
    (let ((restored (neoment-events-test-round-trip room)))
      (should-not (neoment-room-predecessor restored))
      (should (neoment-room-creators-known restored)))
    (setf (neoment-room-predecessor room)
          '(:room-id "!old:s" :event-id "$tomb" :sender "@admin:s"))
    (let ((restored (neoment-events-test-round-trip room)))
      (should (equal (neoment-room-predecessor restored)
                     '(:room-id "!old:s" :event-id "$tomb" :sender "@admin:s")))
      (should (neoment-room-creators-known restored)))))

(ert-deftest neoment-storage-predecessor-drops-empty-event-id ()
  (neoment-events-test
    (should (equal (neoment-room-predecessor
                    (neoment-storage--room-from-json
                     (neoment-json-decode
                      "{\"id\": \"!r:s\", \"predecessor\":
                        {\"room_id\": \"!old:s\", \"event_id\": \"\"}}")))
                   '(:room-id "!old:s")))))

(ert-deftest neoment-storage-tombstone-sender-round-trip ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.tombstone" :sender "@admin:s" :state-key ""
                              :content '((replacement_room . "!new:s"))))
    (let ((tombstone (neoment-room-tombstone (neoment-events-test-round-trip room))))
      (should (equal (plist-get tombstone :replacement-room) "!new:s"))
      (should (equal (plist-get tombstone :sender) "@admin:s")))))

(ert-deftest neoment-storage-older-cache-without-predecessor ()
  ;; A cache written before the predecessor was saved: the create event
  ;; is fetched again on open.
  (neoment-events-test
    (let ((restored (neoment-storage--room-from-json
                     (neoment-json-decode
                      "{\"id\": \"!r:s\", \"creators_known\": true,
                        \"room_type\": null, \"room_version\": \"10\"}"))))
      (should-not (neoment-room-predecessor restored))
      (should (equal (neoment-room-room-version restored) "10"))
      (should-not (neoment-room-creators-known restored)))))

(ert-deftest neoment-storage-malformed-predecessor-loads-as-none ()
  (neoment-events-test
    (dolist (json '("5" "\"!old:s\"" "[\"!old:s\"]" "{\"room_id\": 5}" "{}"))
      (should-not (neoment-room-predecessor
                   (neoment-storage--room-from-json
                    (neoment-json-decode
                     (format "{\"id\": \"!r:s\", \"predecessor\": %s}" json))))))))

(defun neoment-events-test-round-trip (room)
  "Return ROOM after saving it to JSON and loading it back."
  (neoment-storage--room-from-json
   (neoment-json-decode
    (neoment-json-encode (neoment-storage--room-to-json room)))))

(ert-deftest neoment-storage-power-levels-round-trip ()
  (neoment-events-test
    (neoment-events-test-levels
     (neoment-events-test-json "{\"events_default\": 50, \"users\": {\"@x:s\": 100}}"))
    (let ((restored (neoment-events-test-round-trip room)))
      (should (equal (neoment-room-power-levels restored)
                     (neoment-room-power-levels room)))
      (should-not (neoment-room-can-send-p restored "m.room.message")))))

(ert-deftest neoment-storage-empty-power-levels-stay-known ()
  (neoment-events-test
    (neoment-events-test-levels nil)
    (let ((restored (neoment-events-test-round-trip room)))
      (should (equal (neoment-room-power-levels restored)
                     '(:users nil :users-default nil :events nil :events-default nil
                       :state-default 50 :invite 0 :kick 50 :ban 50 :redact 50
                       :notifications (("room" . 50))))))))

(ert-deftest neoment-storage-unknown-power-levels-saved-as-null ()
  (neoment-events-test
    (let ((json (neoment-storage--room-to-json room)))
      (should (eq (alist-get 'power_levels json) :null))
      (should-not (neoment-room-power-levels (neoment-events-test-round-trip room))))))

(ert-deftest neoment-storage-older-cache-has-unknown-power-levels ()
  (neoment-events-test
    (let ((restored (neoment-storage--room-from-json
                     (neoment-json-decode "{\"id\": \"!r:s\"}"))))
      (should-not (neoment-room-power-levels restored))
      (should-not (neoment-room-creators restored)))))

(ert-deftest neoment-storage-notification-levels-round-trip ()
  (neoment-events-test
    (neoment-events-test-levels
     (neoment-events-test-json "{\"notifications\": {\"room\": 100}}"))
    (let ((restored (neoment-events-test-round-trip room)))
      (should (equal (neoment--levels-notification-level
                      (neoment-room-power-levels restored) "room")
                     100)))))

(ert-deftest neoment-storage-older-cache-without-notification-levels ()
  (neoment-events-test
    (let ((restored (neoment-storage--room-from-json
                     (neoment-json-decode
                      "{\"id\": \"!r:s\",
                        \"power_levels\": {\"state_default\": 50, \"redact\": 50}}"))))
      (should-not (neoment-room-power-levels restored))
      (setf (neoment-room-creators-known restored) t)
      (puthash "!r:s" restored (neoment-client-rooms neoment--client))
      (neoment-room--fetch-power-levels "!r:s")
      (should (seq-some (lambda (url) (string-search "m.room.power_levels" url))
                        (neoment-test-request-urls))))))

(ert-deftest neoment-storage-creators-round-trip ()
  (neoment-events-test
    (setf (neoment-room-creators room) '("@a:s"))
    (should (equal (neoment-room-creators (neoment-events-test-round-trip room))
                   '("@a:s")))))

(ert-deftest neoment-storage-creators-known-round-trip ()
  (neoment-events-test
    (should-not (neoment-room-creators-known (neoment-events-test-round-trip room)))
    (setf (neoment-room-creators-known room) t)
    (should (neoment-room-creators-known (neoment-events-test-round-trip room)))))

(ert-deftest neoment-storage-older-cache-has-unknown-creators ()
  ;; A cache written before creators were tracked as known.
  (neoment-events-test
    (let ((restored (neoment-storage--room-from-json
                     (neoment-json-decode
                      "{\"id\": \"!r:s\",
                        \"power_levels\": {\"events_default\": 50, \"state_default\": 50,
                                         \"redact\": 50,
                                         \"notifications\": {\"room\": 50}},
                        \"creators\": []}"))))
      (should (neoment-room-power-levels restored))
      (should-not (neoment-room-creators-known restored)))))

(ert-deftest neoment-storage-room-type-round-trip ()
  (neoment-events-test
    (setf (neoment-room-creators-known room) t)
    (let ((restored (neoment-events-test-round-trip room)))
      (should-not (neoment-room-room-type restored))
      (should (neoment-room-creators-known restored)))
    (setf (neoment-room-room-type room) "m.space")
    (let ((restored (neoment-events-test-round-trip room)))
      (should (equal (neoment-room-room-type restored) "m.space"))
      (should (neoment-room-creators-known restored))
      (puthash "!r:s" restored (neoment-client-rooms neoment--client))
      (should (neoment-room-is-space "!r:s")))))

(ert-deftest neoment-storage-older-cache-without-room-type ()
  ;; A cache written before the room type was saved: the create event is
  ;; fetched again, and a room with children is still a space.
  (neoment-events-test
    (let ((restored (neoment-storage--room-from-json
                     (neoment-json-decode
                      "{\"id\": \"!r:s\", \"creators_known\": true,
                        \"space_rooms\": [\"!c:s\"]}"))))
      (should-not (neoment-room-room-type restored))
      (should-not (neoment-room-creators-known restored))
      (puthash "!r:s" restored (neoment-client-rooms neoment--client))
      (should (neoment-room-is-space "!r:s")))))

(ert-deftest neoment-storage-join-rules-round-trip ()
  (neoment-events-test
    (setf (neoment-room-join-rules room) '(:rule "restricted" :allow ("!space:s"))
          (neoment-room-room-version room) "10"
          (neoment-room-creators-known room) t)
    (let ((restored (neoment-events-test-round-trip room)))
      (should (equal (neoment-room-join-rules restored)
                     '(:rule "restricted" :allow ("!space:s"))))
      (should (equal (neoment-room-room-version restored) "10"))
      (should (neoment-room-creators-known restored)))
    ;; Unknown values are saved as null and load unknown.
    (setf (neoment-room-join-rules room) nil
          (neoment-room-room-version room) nil)
    (let ((json (neoment-storage--room-to-json room)))
      (should (eq (alist-get 'join_rules json) :null))
      (should (eq (alist-get 'room_version json) :null)))
    (let ((restored (neoment-events-test-round-trip room)))
      (should-not (neoment-room-join-rules restored))
      (should-not (neoment-room-room-version restored)))
    ;; A rule without allowed spaces is saved with an empty array.
    (setf (neoment-room-join-rules room) '(:rule "invite" :allow nil))
    (should (equal (neoment-room-join-rules (neoment-events-test-round-trip room))
                   '(:rule "invite" :allow nil)))))

(ert-deftest neoment-storage-older-cache-without-join-rules ()
  (neoment-events-test
    (let ((restored (neoment-storage--room-from-json
                     (neoment-json-decode
                      "{\"id\": \"!r:s\", \"creators_known\": true,
                        \"room_type\": null, \"room_version\": \"10\",
                        \"predecessor\": null}"))))
      (should-not (neoment-room-join-rules restored))
      (should (equal (neoment-room-room-version restored) "10"))
      (should (neoment-room-creators-known restored)))))

(ert-deftest neoment-storage-older-cache-without-room-version ()
  ;; A cache written before the room version was saved: the create
  ;; event is fetched again on open.
  (neoment-events-test
    (let ((restored (neoment-storage--room-from-json
                     (neoment-json-decode
                      "{\"id\": \"!r:s\", \"creators_known\": true,
                        \"room_type\": \"m.space\"}"))))
      (should-not (neoment-room-room-version restored))
      (should (equal (neoment-room-room-type restored) "m.space"))
      (should-not (neoment-room-creators-known restored)))))
;;;; History visibility (issue #259)

(defun neoment-events-test-visibility (value &optional ts)
  "Return an `m.room.history_visibility' event with VALUE at TS.
VALUE nil gives empty content."
  (neoment-test-event "m.room.history_visibility" :state-key "" :ts (or ts 1000)
                      :content (and value `((history_visibility . ,value)))))

(ert-deftest neoment-events-history-visibility-from-sync ()
  (neoment-events-test
    (neoment-sync--process-joined-room
     "!r:s" `((timeline . ((events . (,(neoment-events-test-visibility "joined")))))))
    (should (equal (neoment-room-history-visibility room) "joined"))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-history-visibility-from-state-block ()
  (neoment-events-test
    (neoment-sync--process-joined-room
     "!r:s" `((state . ((events . (,(neoment-events-test-visibility "invited")))))))
    (should (equal (neoment-room-history-visibility room) "invited"))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-history-visibility-history-page-keeps-current ()
  (neoment-events-test
    (should (neoment-events-handle room (neoment-events-test-visibility "joined" 2000)))
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-events-test-visibility "shared" 1000)) t))
    (should (equal (neoment-room-history-visibility room) "joined"))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-history-visibility-missing-value ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-visibility nil))
    (should (equal (neoment-room-history-visibility room) "shared"))
    (neoment-events-handle room (neoment-events-test-visibility "joined" 2000))
    (neoment-events-handle room (neoment-events-test-visibility "" 3000))
    (should (equal (neoment-room-history-visibility room) "shared"))
    (neoment-events-handle room (neoment-events-test-visibility 5 4000))
    (should (equal (neoment-room-history-visibility room) "shared"))))

(ert-deftest neoment-events-history-visibility-unknown-value-kept ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-visibility "org.example.custom"))
    (should (equal (neoment-room-history-visibility room) "org.example.custom"))))

(ert-deftest neoment-events-history-visibility-unknown-until-seen ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "hi"))
    (should-not (neoment-room-history-visibility room))))

(ert-deftest neoment-events-history-visibility-other-state-key-ignored ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.history_visibility" :state-key "x"
                              :content '((history_visibility . "joined"))))
    (should-not (neoment-room-history-visibility room))))

(ert-deftest neoment-storage-history-visibility-round-trip ()
  (neoment-events-test
    (should (eq (alist-get 'history_visibility (neoment-storage--room-to-json room))
                :null))
    (should-not (neoment-room-history-visibility (neoment-events-test-round-trip room)))
    (setf (neoment-room-history-visibility room) "invited")
    (should (equal (neoment-room-history-visibility (neoment-events-test-round-trip room))
                   "invited"))))

(ert-deftest neoment-storage-older-cache-without-history-visibility ()
  (neoment-events-test
    (should-not (neoment-room-history-visibility
                 (neoment-storage--room-from-json
                  (neoment-json-decode "{\"id\": \"!r:s\"}"))))
    (should-not (neoment-room-history-visibility
                 (neoment-storage--room-from-json
                  (neoment-json-decode
                   "{\"id\": \"!r:s\", \"history_visibility\": 3}"))))))

(ert-deftest neoment-storage-published-addresses-survive-a-restart ()
  (neoment-events-test
    (setf (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt ("#d:s"))
          (neoment-room-aliases room) '("#dev:s" "#d:s"))
    (should (equal (neoment-json-encode
                    (alist-get 'canonical_alias (neoment-storage--room-to-json room)))
                   "{\"alias\":\"#dev:s\",\"alt_aliases\":[\"#d:s\"]}"))
    (let ((back (neoment-events-test-round-trip room)))
      (should (equal (neoment-room-canonical-alias back)
                     '(:alias "#dev:s" :alt ("#d:s"))))
      (should (equal (neoment-room-aliases back) '("#dev:s" "#d:s"))))
    ;; No main address, no alternatives.
    (setf (neoment-room-canonical-alias room) '(:alias nil :alt nil))
    (should (equal (neoment-json-encode
                    (alist-get 'canonical_alias (neoment-storage--room-to-json room)))
                   "{\"alias\":null,\"alt_aliases\":[]}"))
    (should (equal (neoment-room-canonical-alias (neoment-events-test-round-trip room))
                   '(:alias nil :alt nil)))
    ;; Unknown.
    (setf (neoment-room-canonical-alias room) nil)
    (should (eq (alist-get 'canonical_alias (neoment-storage--room-to-json room)) :null))
    (should-not (neoment-room-canonical-alias (neoment-events-test-round-trip room)))))

(ert-deftest neoment-storage-older-cache-without-canonical-alias ()
  (neoment-events-test
    (let ((back (neoment-storage--room-from-json
                 (neoment-json-decode "{\"id\": \"!r:s\", \"aliases\": [\"#dev:s\"]}"))))
      (should-not (neoment-room-canonical-alias back))
      (should (equal (neoment-room-aliases back) '("#dev:s"))))))

(ert-deftest neoment-storage-directory-visibility-not-cached ()
  (neoment-events-test
    (setf (neoment-room-directory-visibility room) "public"
          (neoment-room-local-aliases room) '("#dev:s"))
    (let ((json (neoment-storage--room-to-json room))
          (back (neoment-events-test-round-trip room)))
      (should-not (assq 'directory_visibility json))
      (should-not (assq 'local_aliases json))
      (should-not (neoment-room-directory-visibility back))
      (should (eq (neoment-room-local-aliases back) :unknown)))))

;;;; Guest access (issue #260)

(defun neoment-events-test-guest-access (value &optional ts)
  "Return an `m.room.guest_access' event with VALUE at TS.
VALUE nil gives empty content."
  (neoment-test-event "m.room.guest_access" :state-key "" :ts (or ts 1000)
                      :content (and value `((guest_access . ,value)))))

(ert-deftest neoment-events-guest-access-from-sync ()
  (neoment-events-test
    (neoment-sync--process-joined-room
     "!r:s" `((timeline . ((events . (,(neoment-events-test-guest-access "can_join")))))))
    (should (equal (neoment-room-guest-access room) "can_join"))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-guest-access-from-state-block ()
  (neoment-events-test
    (neoment-sync--process-joined-room
     "!r:s" `((state . ((events . (,(neoment-events-test-guest-access "can_join")))))))
    (should (equal (neoment-room-guest-access room) "can_join"))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-guest-access-history-page-keeps-current ()
  (neoment-events-test
    (should (neoment-events-handle room (neoment-events-test-guest-access "can_join" 2000)))
    (should-not (neoment-events-handle-multiple
                 room (list (neoment-events-test-guest-access "forbidden" 1000)) t))
    (should (equal (neoment-room-guest-access room) "can_join"))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-guest-access-missing-value ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-guest-access nil))
    (should (equal (neoment-room-guest-access room) "forbidden"))
    (neoment-events-handle room (neoment-events-test-guest-access "can_join" 2000))
    (neoment-events-handle room (neoment-events-test-guest-access "" 3000))
    (should (equal (neoment-room-guest-access room) "forbidden"))
    (neoment-events-handle room (neoment-events-test-guest-access "can_join" 4000))
    (neoment-events-handle room (neoment-events-test-guest-access 5 5000))
    (should (equal (neoment-room-guest-access room) "forbidden"))))

(ert-deftest neoment-events-guest-access-unknown-value-kept ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-guest-access "org.example.custom"))
    (should (equal (neoment-room-guest-access room) "org.example.custom"))))

(ert-deftest neoment-events-guest-access-unknown-until-seen ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "hi"))
    (should-not (neoment-room-guest-access room))))

(ert-deftest neoment-events-guest-access-other-state-key-ignored ()
  (neoment-events-test
    (neoment-events-handle
     room (neoment-test-event "m.room.guest_access" :state-key "x"
                              :content '((guest_access . "can_join"))))
    (should-not (neoment-room-guest-access room))))

(ert-deftest neoment-storage-guest-access-round-trip ()
  ;; Guest access survives a restart.
  (neoment-events-test
    (should (eq (alist-get 'guest_access (neoment-storage--room-to-json room))
                :null))
    (should-not (neoment-room-guest-access (neoment-events-test-round-trip room)))
    (setf (neoment-room-guest-access room) "can_join")
    (should (equal (alist-get 'guest_access (neoment-storage--room-to-json room))
                   "can_join"))
    (should (equal (neoment-room-guest-access (neoment-events-test-round-trip room))
                   "can_join"))))

(ert-deftest neoment-storage-older-cache-without-guest-access ()
  (neoment-events-test
    (should-not (neoment-room-guest-access
                 (neoment-storage--room-from-json
                  (neoment-json-decode "{\"id\": \"!r:s\"}"))))
    (should-not (neoment-room-guest-access
                 (neoment-storage--room-from-json
                  (neoment-json-decode
                   "{\"id\": \"!r:s\", \"guest_access\": true}"))))))

;;;; Non-string event text fields (issue #166)

(defmacro neoment-events-test-rendering (&rest body)
  "Run BODY like `neoment-events-test', ready to render and save.
The cache is written to a temporary directory, the last sync is
finished, so the room list shows its rooms, and the user is a member
of `room'."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (let ((neoment-sync--status-client nil)
           (neoment-rooms--fold-sections nil)
           (neoment-rooms--fold-spaces nil)
           (neoment-rooms--fold-loaded nil)
           (neoment-room-time-zone "UTC0")
           (neoment-icons neoment-default-icons)
           (neoment--bubble-edges neoment-faces-bubble-edges-nerd))
       (neoment-events-test
         (clrhash neoment-room--style-cache)
         (neoment-sync-status)
         (neoment-sync--set-status :kind 'stopped
                                   :last-sync (truncate (float-time)))
         (puthash "@me:s" t (neoment-room-members room))
         ,@body))))

(defun neoment-events-test-json (json)
  "Return the value of the JSON text, decoded as an event field is."
  (alist-get 'v (neoment-json-decode (format "{\"v\": %s}" json))))

(defconst neoment-events-test-non-strings '("5" "{\"a\": 1}" "[\"x\"]")
  "JSON texts of a number, an object and an array.")

(ert-deftest neoment-events-fetched-reply-non-string-body ()
  (dolist (json neoment-events-test-non-strings)
    (neoment-events-test-rendering
      (let* ((reply (neoment-events-test-reply-fetch
                     `(:ok ((type . "m.room.message") (event_id . "$orig")
                            (sender . "@bob:s") (origin_server_ts . 5)
                            (content . ((msgtype . "m.text")
                                        (body . ,(neoment-events-test-json json))))))))
             (replied (neoment-message-replying-to reply)))
        (should-not (neoment-message-placeholder replied))
        (should (equal (neoment-message-sender replied) "@bob:s"))
        (should-not (neoment-message-content replied))
        (should (stringp (neoment-room-render "!r:s")))))))

(ert-deftest neoment-events-attachment-non-string-filename ()
  (dolist (filename (list 5 (neoment-events-test-json "true")
                          (neoment-events-test-json "[\"a.txt\"]") ["a.txt"]))
    (neoment-events-test-rendering
      (neoment-events-handle
       room (neoment-test-event "m.room.message" :id "$f" :ts 10
                                :content `((msgtype . "m.file") (body . "a.txt")
                                           (url . "mxc://s/f")
                                           (filename . ,filename))))
      (let ((attachment (neoment-message-attachment
                         (neoment-room-get-message room "$f"))))
        (should (equal (plist-get attachment :mxc-url) "mxc://s/f"))
        (should (plist-member attachment :filename))
        (should-not (plist-get attachment :filename)))
      (should (stringp (neoment-room-render "!r:s")))
      (should (stringp (neoment-rooms-render))))))

(ert-deftest neoment-events-room-non-string-topic ()
  (dolist (json neoment-events-test-non-strings)
    (neoment-events-test-rendering
      (neoment-set-display-name "@alice:s" "Alice" 1)
      (neoment-events-handle-multiple
       room (list (neoment-test-event "m.room.topic" :id "$t1" :ts 1 :state-key ""
                                      :content '((topic . "Old")))))
      (should (equal (neoment-room-topic room) "Old"))
      (neoment-events-handle-multiple
       room (list (neoment-test-event
                   "m.room.topic" :id "$t2" :ts 2 :state-key ""
                   :content `((topic . ,(neoment-events-test-json json))))))
      (should (equal (neoment-room-topic room) ""))
      (should (equal (neoment-events-test-state-text room "$t2")
                     "Alice removed the room topic"))
      (should (stringp (neoment-room-render "!r:s")))
      (should (stringp (neoment-room-info-render "!r:s"))))))

(ert-deftest neoment-events-room-non-string-avatar-url ()
  (dolist (json '("5" "{\"a\": 1}"))
    (neoment-events-test-rendering
      (neoment-set-display-name "@alice:s" "Alice" 1)
      (neoment-events-handle-multiple
       room (list (neoment-test-event "m.room.avatar" :id "$a1" :ts 1 :state-key ""
                                      :content '((url . "mxc://s/a")))))
      (should (equal (neoment-room-avatar-url room) "mxc://s/a"))
      (neoment-events-handle-multiple
       room (list (neoment-test-event
                   "m.room.avatar" :id "$a2" :ts 2 :state-key ""
                   :content `((url . ,(neoment-events-test-json json))))))
      (should-not (neoment-room-avatar-url room))
      (should (equal (neoment-events-test-state-text room "$a2")
                     "Alice removed the room avatar"))
      (should (stringp (neoment-room-info-render "!r:s")))
      (should (neoment-storage-save-session)))))

(ert-deftest neoment-events-room-non-string-tombstone-body ()
  (neoment-events-test-rendering
    (neoment-events-handle-multiple
     room (list (neoment-test-event "m.room.tombstone" :id "$tomb" :ts 1 :state-key ""
                                    :content '((body . 5)))))
    (should (equal (neoment-room-tombstone room)
                   '(:body "This room has been upgraded" :replacement-room nil
                     :sender "@alice:s")))
    (should (string-search "This room has been upgraded"
                           (neoment-room-render "!r:s")))))

(ert-deftest neoment-events-room-non-string-tombstone-replacement ()
  (dolist (replacement '(5 "" ((a . 1)) :false))
    (neoment-events-test-rendering
      (neoment-events-handle-multiple
       room (list (neoment-test-event "m.room.tombstone" :id "$tomb" :ts 1 :state-key ""
                                      :content `((body . "Moved")
                                                 (replacement_room . ,replacement)))))
      (should (neoment-room-tombstone room))
      (should-not (plist-get (neoment-room-tombstone room) :replacement-room))
      (let ((text (neoment-room-render "!r:s")))
        (should (string-search "Moved" text))
        (should-not (string-search "New room:" text))))))

(ert-deftest neoment-events-invited-non-string-topic-and-avatar ()
  (dolist (json '("5" "[\"x\"]"))
    (neoment-events-test-rendering
      (let ((invited (neoment-get-invited-room "!i:s")))
        (neoment-events-handle-invited
         invited (neoment-test-event
                  "m.room.topic" :state-key ""
                  :content `((topic . ,(neoment-events-test-json json)))))
        (should (equal (neoment-invited-room-topic invited) ""))
        (should (stringp (neoment-room-info-render "!i:s")))
        (should (neoment-storage-save-session)))))
  (dolist (json '("5" "{\"a\": 1}"))
    (neoment-events-test-rendering
      (let ((invited (neoment-get-invited-room "!i:s")))
        (neoment-events-handle-invited
         invited (neoment-test-event
                  "m.room.avatar" :state-key ""
                  :content `((url . ,(neoment-events-test-json json)))))
        (should-not (neoment-invited-room-avatar-url invited))
        (should (stringp (neoment-room-info-render "!i:s")))
        (should (neoment-storage-save-session))))))

(ert-deftest neoment-events-invited-non-string-name-and-alias ()
  (neoment-events-test-rendering
    (let ((invited (neoment-get-invited-room "!i:s")))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.name" :state-key ""
                                   :content '((name . 5))))
      (neoment-events-handle-invited
       invited (neoment-test-event
                "m.room.canonical_alias" :state-key ""
                :content `((alias . ,(neoment-events-test-json "{\"a\": 1}")))))
      (neoment-events-handle-invited
       invited (neoment-test-event "m.room.member" :sender "@bob:s" :state-key "@bob:s"
                                   :content '((membership . "join") (displayname . "Bob"))))
      (should (equal (neoment-invited-room-name invited) "!i:s"))
      (should-not (neoment-invited-room-alias invited))
      (should (equal (neoment-room-display-name "!i:s") "Bob"))
      (should (string-search "Bob" (neoment-rooms-render))))))

;;;; Pinned messages (issue #305)

(ert-deftest neoment-events-pinned-from-content ()
  (should (equal (neoment-events-pinned-from-content '((pinned "$a" "$b")))
                 '("$a" "$b")))
  (should (equal (neoment-events-pinned-from-content '((pinned "$a" 3 "$a" "$b")))
                 '("$a" "$b")))
  (should (equal (neoment-events-pinned-from-content '((pinned . ["$b" "$a"])))
                 '("$b" "$a")))
  (dolist (content '(nil ((pinned . "$a")) ((pinned . 5)) ((other "$a")) "x"))
    (should-not (neoment-events-pinned-from-content content))))

(ert-deftest neoment-events-pinned-diff ()
  (should (equal (neoment-events-pinned-diff '("$a") '("$a" "$b")) '(("$b"))))
  (should (equal (neoment-events-pinned-diff '("$a" "$b") '("$a")) '(nil "$b")))
  (should (equal (neoment-events-pinned-diff '("$a" "$b") '("$c" "$d"))
                 '(("$c" "$d") "$a" "$b")))
  (should (equal (neoment-events-pinned-diff '("$a" "$b") '("$b" "$a")) '(nil)))
  (should (equal (neoment-events-pinned-diff '("$a") '("$a")) '(nil))))

(ert-deftest neoment-events-toggle-pinned ()
  (should (equal (neoment-events-toggle-pinned '("$a") "$b") '("$a" "$b")))
  (should (equal (neoment-events-toggle-pinned '("$a" "$b") "$a") '("$b")))
  (should (equal (neoment-events-toggle-pinned '("$a") "$a") nil))
  (should (equal (neoment-events-toggle-pinned nil "$a") '("$a")))
  ;; An alias (the edit's id) counts as the message: every id present
  ;; is removed, and a pin uses ID.
  (should (equal (neoment-events-toggle-pinned '("$x" "$edit") "$a" "$edit") '("$x")))
  (should (equal (neoment-events-toggle-pinned '("$a" "$x" "$edit") "$a" "$edit") '("$x")))
  (should (equal (neoment-events-toggle-pinned '("$a") "$a" "$edit") nil))
  (should (equal (neoment-events-toggle-pinned '("$x") "$a" "$edit") '("$x" "$a")))
  (should (equal (neoment-events-toggle-pinned '("$a") "$a" "$a") nil)))

(ert-deftest neoment-events-pinned-content-json ()
  (should (equal (neoment-json-encode (neoment-events-pinned-content nil))
                 "{\"pinned\":[]}"))
  (should (equal (neoment-json-encode (neoment-events-pinned-content '("$a" "$b")))
                 "{\"pinned\":[\"$a\",\"$b\"]}")))

(defun neoment-events-test-pins (pinned &rest props)
  "Return an `m.room.pinned_events' event from @bob:s with PINNED and PROPS.
PROPS are those of `neoment-test-event'; :prev is the previous list."
  (let ((prev (plist-member props :prev)))
    (apply #'neoment-test-event "m.room.pinned_events"
           :sender "@bob:s" :state-key (if (plist-member props :state-key)
                                           (plist-get props :state-key)
                                         "")
           :content `((pinned . ,pinned))
           :unsigned (and prev `((prev_content . ((pinned . ,(cadr prev))))))
           props)))

(defun neoment-events-test-notices (room)
  "Return (TEXT . PINNED-ID) of the state messages of ROOM, oldest first."
  (mapcar (lambda (m) (cons (neoment-message-content m) (neoment-message-pinned-id m)))
          (seq-filter #'neoment-message-is-state (neoment-room-sorted-messages room))))

(ert-deftest neoment-events-pinned-state-block ()
  (neoment-events-test
    (let ((neoment-events--state-block t))
      (should (neoment-events-handle-multiple
               room (list (neoment-events-test-pins '("$a" "$b") :id "$p")))))
    (should (equal (neoment-room-pinned-events room) '("$a" "$b")))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-pinned-invalid-entries ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-pins '("$a" 3 "$a" "$b")))
    (should (equal (neoment-room-pinned-events room) '("$a" "$b")))
    (neoment-events-handle room (neoment-events-test-pins "$a"))
    (should-not (neoment-room-pinned-events room))))

(ert-deftest neoment-events-pinned-history-keeps-list ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob")
    (setf (neoment-room-pinned-events room) '("$a"))
    (should (neoment-events-handle room (neoment-events-test-pins '("$x") :id "$h") t))
    (should (equal (neoment-room-pinned-events room) '("$a")))
    ;; No previous content in history: the old list is empty.
    (should (equal (neoment-events-test-notices room)
                   '(("Bob pinned a message" . "$x"))))))

(ert-deftest neoment-events-pinned-other-state-key ()
  (neoment-events-test
    (setf (neoment-room-pinned-events room) '("$a"))
    (should-not (neoment-events-handle
                 room (neoment-events-test-pins '("$x") :state-key "x")))
    (should (equal (neoment-room-pinned-events room) '("$a")))
    (should-not (neoment-events-test-notices room))))

(ert-deftest neoment-events-pinned-timeline-text ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob")
    (should (neoment-events-handle
             room (neoment-events-test-pins '("$a" "$b") :id "$1" :ts 1 :prev '("$a"))))
    (should (equal (neoment-room-pinned-events room) '("$a" "$b")))
    (neoment-events-handle
     room (neoment-events-test-pins '("$a") :id "$2" :ts 2 :prev '("$a" "$b")))
    (neoment-events-handle
     room (neoment-events-test-pins '("$c") :id "$3" :ts 3 :prev '("$a" "$b")))
    (should (equal (neoment-room-pinned-events room) '("$c")))
    (should (equal (neoment-events-test-notices room)
                   '(("Bob pinned a message" . "$b")
                     ("Bob unpinned a message" . "$b")
                     ("Bob changed the pinned messages"))))))

(ert-deftest neoment-events-pinned-live-without-prev-content ()
  (neoment-events-test
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob")
    (setf (neoment-room-pinned-events room) '("$a"))
    (should (neoment-events-handle room (neoment-events-test-pins nil :id "$1")))
    (should-not (neoment-room-pinned-events room))
    (should (equal (neoment-events-test-notices room)
                   '(("Bob unpinned a message" . "$a"))))))

(ert-deftest neoment-storage-pinned-events-round-trip ()
  (neoment-events-test
    (setf (neoment-room-pinned-events room) '("$a" "$b"))
    (should (equal (neoment-room-pinned-events (neoment-events-test-round-trip room))
                   '("$a" "$b")))
    ;; No pins are saved as an empty array.
    (setf (neoment-room-pinned-events room) nil)
    (should (string-search "\"pinned_events\":[]"
                           (neoment-json-encode (neoment-storage--room-to-json room))))
    (should-not (neoment-room-pinned-events (neoment-events-test-round-trip room)))))

(ert-deftest neoment-storage-older-cache-without-pinned-events ()
  (neoment-events-test
    (dolist (json '("{\"id\": \"!r:s\"}"
                    "{\"id\": \"!r:s\", \"pinned_events\": \"$a\"}"
                    "{\"id\": \"!r:s\", \"pinned_events\": {\"a\": 1}}"))
      (should-not (neoment-room-pinned-events
                   (neoment-storage--room-from-json (neoment-json-decode json)))))
    (should (equal (neoment-room-pinned-events
                    (neoment-storage--room-from-json
                     (neoment-json-decode
                      "{\"id\": \"!r:s\", \"pinned_events\": [\"$a\", 1, \"$a\"]}")))
                   '("$a")))))

;;;; Local echoes (issue #328)

(ert-deftest neoment-echo-list ()
  (let ((neoment-echo--list nil)
        (neoment-echo--event-ids (make-hash-table :test 'equal)))
    (let ((one (neoment-echo--create :txn-id "1" :room-id "!r:s"))
          (other (neoment-echo--create :txn-id "2" :room-id "!b:s"))
          (two (neoment-echo--create :txn-id "3" :room-id "!r:s")))
      (mapc #'neoment-echo-add (list one other two))
      (should (equal (neoment-echo-in-room "!r:s") (list one two)))
      (should (eq (neoment-echo-find "2") other))
      (neoment-echo-remove one "$1")
      (neoment-echo-remove other)
      (should (equal neoment-echo--list (list two)))
      (should-not (neoment-echo-find "1"))
      (should (equal (neoment-echo-replacement "1") "$1"))
      (should-not (neoment-echo-replacement "2"))
      (neoment-echo-drop-all)
      (should-not neoment-echo--list)
      (should-not (neoment-echo-replacement "1")))))

(ert-deftest neoment-echo-message-is-as-received ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "olá 👋" :id "$a"))
    (neoment-test-set-member-name "!r:s" "@bob:s" "Bob")
    (dolist (args `((:reply-to "$a" :reply-sender "@alice:s")
                    (:thread-root-id "$a")
                    (:thread-root-id "$a" :reply-to "$a")
                    (:attachment (:filename "a.png" :url "mxc://s/a" :size 5
                                  :mimetype "image/png" :width 4 :height 3
                                  :thumbnail (:mxc-url "mxc://s/t" :width 2)))))
      (let* ((echo (apply #'neoment-test-send "**ação** 👍 @bob:s\nmore" args))
             (sent (neoment-echo-message echo))
             (event (neoment-test-echo-event echo "$1" :no-txn t))
             (received (neoment-events--resolved-message room event)))
        (should (equal (neoment-message-id sent) (neoment-echo-txn-id echo)))
        (should (equal (neoment-message-sender sent) "@me:s"))
        (should (< (abs (- (neoment-message-timestamp sent) (neoment--now-ms))) 5000))
        (should (member "@bob:s" (neoment-message-mentions sent)))
        (should (equal (and (neoment-message-replying-to sent) t)
                       (and (plist-get args :reply-to) t)))
        (setf (neoment-message-id sent) "$1"
              (neoment-message-timestamp sent) 1000)
        (should (equal sent received))))
    ;; Compose sends no emotes, but the content is converted as any other.
    (let ((emote '((msgtype . "m.emote") (body . "waves"))))
      (should (equal (neoment-message-msgtype
                      (neoment-events-echo-message room emote "t"))
                     "m.emote")))))

(ert-deftest neoment-echo-sync-before-answer ()
  (dolist (tracked '(t nil))
    (neoment-events-test
      (neoment-room-set-tracked room tracked)
      (let ((echo (neoment-test-send "hello")))
        (should (equal (neoment-echo-in-room "!r:s") (list echo)))
        (should-not (neoment-room-last-message room))
        (should-not (neoment-room-last-activity room))
        (neoment-events-handle room (neoment-test-echo-event echo "$1"))
        (should-not neoment-echo--list)
        (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
        (should-not neoment-echo--list)
        (should (= (hash-table-count (neoment-room-messages room)) 1))
        ;; The success still moves the fully read marker.
        (should (equal (neoment-room-fully-read room) "$1"))))))

(ert-deftest neoment-echo-answer-before-sync ()
  (dolist (tracked '(t nil))
    (dolist (no-txn '(nil t))
      (neoment-events-test
        (neoment-room-set-tracked room tracked)
        (let ((echo (neoment-test-send "hello")))
          (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
          (should (eq (neoment-echo-state echo) 'sent))
          (should (equal neoment-echo--list (list echo)))
          (should-not (neoment-room-last-message room))
          (neoment-events-handle room (neoment-test-echo-event echo "$1" :no-txn no-txn))
          (should-not neoment-echo--list)
          (should (= (hash-table-count (neoment-room-messages room)) 1)))))))

(ert-deftest neoment-echo-server-without-transaction-ids ()
  (dolist (tracked '(t nil))
    (neoment-events-test
      (neoment-room-set-tracked room tracked)
      (let ((echo (neoment-test-send "hello")))
        (neoment-events-handle room (neoment-test-echo-event echo "$1" :no-txn t))
        (should neoment-echo--list)
        (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
        (should-not neoment-echo--list)
        (should (equal (neoment-echo-replacement (neoment-echo-txn-id echo)) "$1"))))))

(ert-deftest neoment-echo-room-opened-again ()
  (neoment-events-test
    (let ((echo (neoment-test-send "hello")))
      (neoment-test-answer-send 0 '(:ok ((event_id . "$1"))))
      (neoment-room-set-tracked room nil)
      (neoment-room-set-tracked room t)
      (should neoment-echo--list)
      (neoment-events-handle-multiple
       room (list (neoment-test-echo-event echo "$1" :no-txn t)) t)
      (should-not neoment-echo--list)
      (should (neoment-room-get-message room "$1")))))

(ert-deftest neoment-echo-kept-for-other-events ()
  (neoment-events-test
    (let* ((echo (neoment-test-send "hello"))
           (event (neoment-test-echo-event echo "$1")))
      ;; Another user, and another room.
      (neoment-events-handle room (cons '(sender . "@bob:s")
                                        (assq-delete-all 'sender (copy-alist event))))
      (should neoment-echo--list)
      (neoment-events-handle (neoment-get-room "!b:s") event)
      (should neoment-echo--list)
      ;; The user's own messages without a transaction id.
      (neoment-events-handle room (neoment-events-test-text "x" :id "$2" :sender "@me:s"))
      (should neoment-echo--list))))

(ert-deftest neoment-echo-never-saved-or-read ()
  (neoment-test-with-temp-dir
    (neoment-events-test
      (setf (neoment-client-sync-token neoment--client) "s1")
      (neoment-events-handle
       room (neoment-events-test-text "from bob" :id "$b" :sender "@bob:s" :ts 5000))
      (neoment-test-send "unconfirmed")
      (neoment-storage-save-session)
      (let ((cache (directory-files-recursively user-emacs-directory "cache\\.json\\'")))
        (should cache)
        (with-temp-buffer
          (insert-file-contents (car cache))
          (should (string-search "from bob" (buffer-string)))
          (should-not (string-search "unconfirmed" (buffer-string)))
          (should-not (string-search "neoment-el-" (buffer-string)))))
      (should (equal (neoment-message-id (neoment-room-last-message room)) "$b"))
      (neoment-room-mark-read "!r:s")
      (let ((markers (car (neoment-test-requests-to "/read_markers"))))
        (should markers)
        (should (equal (alist-get 'm.fully_read (plist-get markers :json)) "$b"))
        (should (equal (alist-get 'm.read (plist-get markers :json)) "$b"))))))

;;;; Room encryption (issue #317)

(defun neoment-events-test-encryption (&optional state-key ts)
  "Return an `m.room.encryption' event with STATE-KEY (default \"\") at TS."
  (neoment-test-event "m.room.encryption" :state-key (or state-key "")
                      :ts (or ts 1000)
                      :content '((algorithm . "m.megolm.v1.aes-sha2"))))

(ert-deftest neoment-events-encryption-unknown-until-seen ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "hi"))
    (should-not (neoment-room-encryption room))))

(ert-deftest neoment-events-encryption-from-state-block ()
  (neoment-events-test
    (neoment-sync--process-joined-room
     "!r:s" `((state . ((events . (,(neoment-events-test-encryption)))))))
    (should (eq (neoment-room-encryption room) 'encrypted))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-encryption-from-history ()
  (neoment-events-test
    (should (neoment-events-handle-multiple
             room (list (neoment-events-test-encryption)) t))
    (should (eq (neoment-room-encryption room) 'encrypted))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-encryption-turned-on-later ()
  (neoment-events-test
    (setf (neoment-room-encryption room) 'unencrypted)
    (neoment-sync--process-joined-room
     "!r:s" `((timeline . ((events . (,(neoment-events-test-encryption)))))))
    (should (eq (neoment-room-encryption room) 'encrypted))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-events-encryption-changed-only-once ()
  (neoment-events-test
    (should (neoment-events-handle room (neoment-events-test-encryption nil 1000)))
    ;; Already encrypted: nothing to re-render.
    (should-not (neoment-events-handle room (neoment-events-test-encryption nil 2000)))
    (should (eq (neoment-room-encryption room) 'encrypted))))

(ert-deftest neoment-events-encryption-other-state-key-ignored ()
  (neoment-events-test
    (should-not (neoment-events-handle room (neoment-events-test-encryption "x")))
    (should-not (neoment-room-encryption room))
    (setf (neoment-room-encryption room) 'unencrypted)
    (neoment-events-handle room (neoment-events-test-encryption "x" 2000))
    (should (eq (neoment-room-encryption room) 'unencrypted))))

(ert-deftest neoment-room-set-encryption-never-downgrades ()
  (neoment-events-test
    (should (neoment-room-set-encryption room 'unencrypted))
    (should-not (neoment-room-set-encryption room 'unencrypted))
    (should (neoment-room-set-encryption room 'encrypted))
    (should-not (neoment-room-set-encryption room 'unencrypted))
    (should (eq (neoment-room-encryption room) 'encrypted))))

(ert-deftest neoment-storage-encryption-round-trip ()
  (neoment-events-test
    (should (eq (alist-get 'encrypted (neoment-storage--room-to-json room)) :null))
    (should-not (neoment-room-encryption (neoment-events-test-round-trip room)))
    (setf (neoment-room-encryption room) 'encrypted)
    (should (eq (alist-get 'encrypted (neoment-storage--room-to-json room)) t))
    (should (eq (neoment-room-encryption (neoment-events-test-round-trip room))
                'encrypted))
    (setf (neoment-room-encryption room) 'unencrypted)
    (should (eq (alist-get 'encrypted (neoment-storage--room-to-json room)) :false))
    (should (eq (neoment-room-encryption (neoment-events-test-round-trip room))
                'unencrypted))))

(ert-deftest neoment-storage-older-cache-without-encrypted ()
  (neoment-events-test
    (setf (neoment-room-encryption room) 'encrypted)
    (let ((load (lambda (json)
                  (neoment-storage--room-from-json
                   (neoment-json-decode (neoment-json-encode json)))))
          (json (neoment-storage--room-to-json room)))
      (should-not (neoment-room-encryption
                   (funcall load (assq-delete-all 'encrypted (copy-sequence json)))))
      (setf (alist-get 'encrypted json) "yes")
      (should-not (neoment-room-encryption (funcall load json))))))

;;;; Room image packs

(defun neoment-events-test-pack-event (key content &rest props)
  "Return an `im.ponies.room_emotes' event with state KEY, CONTENT and PROPS."
  (apply #'neoment-test-event "im.ponies.room_emotes" :state-key key
         :content content props))

(defconst neoment-events-test-pack-content
  '((images . ((c . ((url . "mxc://s/c"))))))
  "A pack content with one image.")

(ert-deftest neoment-events-room-packs-state-and-timeline ()
  (neoment-events-test
    ;; From a state block.
    (let ((neoment-events--state-block t))
      (neoment-events-handle-multiple
       room (list (neoment-events-test-pack-event "" neoment-events-test-pack-content
                                                  :id "$e")
                  (neoment-events-test-pack-event "cats" neoment-events-test-pack-content
                                                  :id "$c"))))
    (should (equal (mapcar #'car (neoment-room-image-packs room)) '("" "cats")))
    (should (equal (plist-get (cdr (assoc "cats" (neoment-room-image-packs room)))
                              :event-id)
                   "$c"))
    ;; A live event replaces the pack, keeping its place, and adds no message.
    (let ((count (hash-table-count (neoment-room-messages room))))
      (neoment-events-handle room (neoment-events-test-pack-event
                                   "" '((images . ((d . ((url . "mxc://s/d"))))))
                                   :id "$e2" :ts 2000))
      (should (= count (hash-table-count (neoment-room-messages room)))))
    (should (equal (mapcar #'car (neoment-room-image-packs room)) '("" "cats")))
    (should (assq 'd (alist-get 'images (plist-get (cdr (assoc "" (neoment-room-image-packs room)))
                                                   :content))))
    ;; Empty content removes the pack.
    (neoment-events-handle room (neoment-events-test-pack-event "" nil :id "$e3" :ts 3000))
    (should (equal (mapcar #'car (neoment-room-image-packs room)) '("cats")))
    ;; Content that is not an object removes it too.
    (neoment-events-handle room (neoment-events-test-pack-event "cats" "x" :id "$c2" :ts 3000))
    (should-not (neoment-room-image-packs room))
    ;; A redacted event removes the pack.
    (neoment-events-handle room (neoment-events-test-pack-event
                                 "dogs" neoment-events-test-pack-content :id "$d" :ts 4000))
    (should (assoc "dogs" (neoment-room-image-packs room)))
    (neoment-events-handle room (neoment-events-test-pack-event
                                 "dogs" neoment-events-test-pack-content :id "$d2" :ts 5000
                                 :unsigned '((redacted_because . ((event_id . "$r"))))))
    (should-not (assoc "dogs" (neoment-room-image-packs room)))
    ;; A state key that is not a string is ignored.
    (neoment-events-handle room (neoment-events-test-pack-event
                                 5 neoment-events-test-pack-content :id "$n" :ts 6000))
    (should-not (neoment-room-image-packs room))))

(ert-deftest neoment-events-room-packs-history-ignored ()
  (neoment-events-test
    (neoment-events-handle-history-page
     room `((chunk . (,(neoment-events-test-pack-event
                        "dogs" neoment-events-test-pack-content :id "$h")))
            (state . (,(neoment-events-test-pack-event
                        "cats" neoment-events-test-pack-content :id "$s")))))
    (should-not (neoment-room-image-packs room))))

(ert-deftest neoment-events-room-packs-redaction ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-pack-event
                                 "cats" neoment-events-test-pack-content :id "$p"))
    (neoment-events-handle room (neoment-events-test-pack-event
                                 "dogs" neoment-events-test-pack-content :id "$q"))
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$r" :ts 2000
                                                    :content '((redacts . "$p"))))
    (should (equal (mapcar #'car (neoment-room-image-packs room)) '("dogs"))))
  ;; Also when the pack event was seen only in a state block.
  (neoment-events-test
    (let ((neoment-events--state-block t))
      (neoment-events-handle room (neoment-events-test-pack-event
                                   "cats" neoment-events-test-pack-content :id "$p")))
    (neoment-events-handle room (neoment-test-event "m.room.redaction" :id "$r" :ts 2000
                                                    :content '((redacts . "$p"))))
    (should-not (neoment-room-image-packs room))))

(ert-deftest neoment-storage-cache-image-packs-survive-restart ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    (let ((room (neoment-get-room "!a:s")))
      (neoment-client-set-image-pack-data
       "im.ponies.user_emotes" '((images . ((wave . ((url . "mxc://s/w")))))))
      (neoment-client-set-image-pack-data "im.ponies.emote_rooms" nil)
      (neoment-events-handle room (neoment-events-test-pack-event
                                   "cats" neoment-events-test-pack-content :id "$p"))
      (neoment-events-handle room (neoment-events-test-pack-event
                                   "" neoment-events-test-pack-content :id "$e"))
      (let ((user (neoment-client-user-image-packs neoment--client))
            (packs (neoment-room-image-packs room)))
        (neoment-events-test-cache-round-trip)
        (should (equal (neoment-client-user-image-packs neoment--client) user))
        (should (neoment-client-image-pack-data-known-p))
        (should (equal (neoment-room-image-packs (neoment-has-room "!a:s")) packs)))
      ;; A room with no packs stays known and empty.
      (neoment-test-new-client)
      (neoment-get-room "!b:s")
      (neoment-events-test-cache-round-trip)
      (should (neoment-room-image-packs-known-p (neoment-has-room "!b:s")))
      (should-not (neoment-room-image-packs (neoment-has-room "!b:s"))))))

(ert-deftest neoment-storage-cache-image-packs-unknown ()
  (let ((neoment--client nil))
    (neoment-test-new-client)
    ;; A cache from an older version: unknown, without error.
    (neoment-storage-load-cache-json
     '((sync_token . "s1") (rooms . ((!a:s . ((id . "!a:s") (name . "a")))))))
    (should-not (neoment-client-image-pack-data-known-p))
    (should-not (neoment-room-image-packs-known-p (neoment-has-room "!a:s")))
    ;; Unknown data is not saved, so it loads as unknown again.
    (let ((data (neoment-json-decode (neoment-json-encode (neoment-storage-cache-json)))))
      (should-not (assq 'image_packs data))
      (should-not (assq 'image_packs (cdr (assq '!a:s (alist-get 'rooms data)))))
      (neoment-test-new-client)
      (neoment-storage-load-cache-json data)
      (should-not (neoment-client-image-pack-data-known-p))
      (should-not (neoment-room-image-packs-known-p (neoment-has-room "!a:s"))))
    ;; Only the known type is saved.
    (neoment-client-set-image-pack-data "im.ponies.user_emotes" nil)
    (let ((data (neoment-events-test-cache-round-trip)))
      (should (equal (alist-get 'image_packs data) '((user_emotes))))
      (should (neoment-client-image-pack-data-known-p "im.ponies.user_emotes"))
      (should-not (neoment-client-image-pack-data-known-p "im.ponies.emote_rooms")))))

;;;; Calls

(defun neoment-events-test-call (type id ts sender &rest content)
  "Return a call event of TYPE with id ID at TS from SENDER.
CONTENT is an alist of extra content; `call_id' defaults to \"c1\"
unless CONTENT has the key `call_id'."
  (neoment-test-event type :id id :ts ts :sender sender
                      :content (if (assq 'call_id (car content))
                                   (car content)
                                 (cons '(call_id . "c1") (car content)))))

(defconst neoment-events-test-audio-sdp
  "v=0\r\no=- 1 2 IN IP4 0.0.0.0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n")

(defconst neoment-events-test-video-sdp
  "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\n")

(defmacro neoment-events-test-calls (&rest body)
  "Run BODY in `neoment-events-test' with Alice and Bob named."
  (declare (indent 0))
  `(neoment-events-test
     (neoment-set-display-name "@alice:s" "Alice" 1)
     (neoment-set-display-name "@bob:s" "Bob" 1)
     ,@body))

(ert-deftest neoment-events-call-invite-voice ()
  (neoment-events-test-calls
    (should (neoment-events-handle
             room (neoment-events-test-call
                   "m.call.invite" "$i" 1 "@alice:s"
                   `((offer . ((type . "offer")
                               (sdp . ,neoment-events-test-audio-sdp)))))))
    (should (equal (neoment-events-test-state-text room "$i")
                   "Alice started a voice call"))))

(ert-deftest neoment-events-call-invite-video ()
  (neoment-events-test-calls
    (neoment-events-handle
     room (neoment-events-test-call
           "m.call.invite" "$i" 1 "@alice:s"
           `((offer . ((type . "offer") (sdp . ,neoment-events-test-video-sdp))))))
    (should (equal (neoment-events-test-state-text room "$i")
                   "Alice started a video call"))
    ;; A leading `m=video' line counts too.
    (neoment-events-handle
     room (neoment-events-test-call
           "m.call.invite" "$j" 2 "@alice:s"
           '((call_id . "c2") (offer . ((sdp . "m=video 9 RTP/AVP 96")))))
     )
    (should (equal (neoment-events-test-state-text room "$j")
                   "Alice started a video call"))))

(ert-deftest neoment-events-call-invite-without-offer ()
  (neoment-events-test-calls
    (neoment-events-handle
     room (neoment-events-test-call "m.call.invite" "$i" 1 "@alice:s"))
    (should (equal (neoment-events-test-state-text room "$i")
                   "Alice started a voice call"))
    ;; An SDP that is not a string is a voice call.
    (neoment-events-handle
     room (neoment-events-test-call "m.call.invite" "$j" 2 "@alice:s"
                                    '((call_id . "c2") (offer . ((sdp . 5))))))
    (should (equal (neoment-events-test-state-text room "$j")
                   "Alice started a voice call"))))

(ert-deftest neoment-events-call-answer-adds-nothing ()
  (neoment-events-test-calls
    (should-not (neoment-events-handle
                 room (neoment-events-test-call "m.call.answer" "$a" 1 "@bob:s")))
    (should-not (neoment-room-get-message room "$a"))
    (should (equal (plist-get (gethash "c1" (neoment-room-calls room)) :answer-ts)
                   1))))

(ert-deftest neoment-events-call-signalling-adds-nothing ()
  (neoment-events-test-calls
    (dolist (type '("m.call.candidates" "m.call.select_answer" "m.call.negotiate"
                    "m.call.sdp_stream_metadata_changed"))
      (let ((id (concat "$" type)))
        (should-not (neoment-events-handle-multiple
                     room (list (neoment-events-test-call type id 1 "@alice:s"))))
        (should-not (neoment-room-get-message room id))))
    (should (zerop (hash-table-count (neoment-room-calls room))))))

(defun neoment-events-test-call-flow (room &rest events)
  "Handle EVENTS in ROOM one batch at a time; return the last one's text."
  (dolist (event events)
    (neoment-events-handle-multiple room (list event)))
  (neoment-events-test-state-text room (alist-get 'event_id (car (last events)))))

(ert-deftest neoment-events-call-hangup-answered ()
  (neoment-events-test-calls
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.invite" "$i" 1 "@alice:s")
                    (neoment-events-test-call "m.call.answer" "$a" 10000 "@bob:s")
                    (neoment-events-test-call "m.call.hangup" "$h" 190000 "@alice:s"
                                              '((reason . "user_hangup"))))
                   "Call ended, 3 min"))
    ;; The entry is dropped after the hangup.
    (should-not (gethash "c1" (neoment-room-calls room)))))

(ert-deftest neoment-events-call-hangup-timeout ()
  (neoment-events-test-calls
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.invite" "$i" 1 "@alice:s")
                    (neoment-events-test-call "m.call.hangup" "$h" 60000 "@alice:s"
                                              '((reason . "invite_timeout"))))
                   "Missed call from Alice"))))

(ert-deftest neoment-events-call-hangup-caller-cancels ()
  (neoment-events-test-calls
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.invite" "$i" 1 "@alice:s")
                    (neoment-events-test-call "m.call.hangup" "$h" 5000 "@alice:s"
                                              '((reason . "user_hangup"))))
                   "Missed call from Alice"))))

(ert-deftest neoment-events-call-hangup-timeout-unknown-invite ()
  (neoment-events-test-calls
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.hangup" "$h" 5000 "@alice:s"
                                              '((call_id . "c9")
                                                (reason . "invite_timeout"))))
                   "Missed call from Alice"))))

(ert-deftest neoment-events-call-hangup-unknown-invite ()
  (neoment-events-test-calls
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.hangup" "$h" 5000 "@bob:s"
                                              '((call_id . "c9")
                                                (reason . "user_hangup"))))
                   "Bob ended the call"))))

(ert-deftest neoment-events-call-hangup-callee-busy ()
  (neoment-events-test-calls
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.invite" "$i" 1 "@alice:s")
                    (neoment-events-test-call "m.call.hangup" "$h" 5000 "@bob:s"
                                              '((reason . "user_busy"))))
                   "Bob ended the call"))))

(ert-deftest neoment-events-call-duration-format ()
  (should (equal (neoment-events--call-duration (- 43500 1000)) "42 sec"))
  (should (equal (neoment-events--call-duration 150000) "3 min"))
  (should (equal (neoment-events--call-duration 149999) "2 min"))
  (should (equal (neoment-events--call-duration (* 75 60000)) "75 min"))
  (should (equal (neoment-events--call-duration 59999) "59 sec"))
  (should (equal (neoment-events--call-duration 60000) "1 min"))
  (should (equal (neoment-events--call-duration -500) "0 sec")))

(ert-deftest neoment-events-call-duration-in-text ()
  (neoment-events-test-calls
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.invite" "$i" 1 "@alice:s")
                    (neoment-events-test-call "m.call.answer" "$a" 1000 "@bob:s")
                    (neoment-events-test-call "m.call.hangup" "$h" 43500 "@bob:s"))
                   "Call ended, 42 sec"))
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.invite" "$i2" 0 "@alice:s"
                                              '((call_id . "c2")))
                    (neoment-events-test-call "m.call.answer" "$a2" 0 "@bob:s"
                                              '((call_id . "c2")))
                    (neoment-events-test-call "m.call.hangup" "$h2" (* 75 60000)
                                              "@bob:s" '((call_id . "c2"))))
                   "Call ended, 75 min"))))

(ert-deftest neoment-events-call-reject ()
  (neoment-events-test-calls
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.invite" "$i" 1 "@alice:s")
                    (neoment-events-test-call "m.call.reject" "$r" 2 "@bob:s"))
                   "Bob declined the call"))
    (should-not (gethash "c1" (neoment-room-calls room)))))

(ert-deftest neoment-events-call-missing-call-id ()
  (neoment-events-test-calls
    (dolist (call-id '(nil "" 5))
      (let ((event (neoment-test-event "m.call.hangup" :id "$h" :ts 1
                                       :sender "@alice:s"
                                       :content (and call-id
                                                     `((call_id . ,call-id))))))
        (should-not (neoment-events-handle room event))
        (should-not (neoment-room-get-message room "$h"))
        (remhash "$h" (neoment-room-events room))))))

(ert-deftest neoment-events-call-untracked-room ()
  (neoment-events-test-untracked
    (let ((last (neoment-room-last-message room)))
      (should-not (neoment-events-handle
                   room (neoment-events-test-call "m.call.invite" "$i" 5 "@alice:s")))
      (should (equal (hash-table-keys (neoment-room-messages room)) '("$last")))
      (should (eq (neoment-room-last-message room) last))
      (should (zerop (hash-table-count (neoment-room-calls room)))))))

(ert-deftest neoment-events-call-table-cleared-on-untrack ()
  (neoment-events-test-calls
    (neoment-events-handle
     room (neoment-events-test-call "m.call.invite" "$i" 1 "@alice:s"))
    (should (gethash "c1" (neoment-room-calls room)))
    (neoment-room-set-tracked room nil)
    (should (zerop (hash-table-count (neoment-room-calls room))))
    (neoment-room-set-tracked room t)
    (should (equal (neoment-events-test-call-flow
                    room
                    (neoment-events-test-call "m.call.hangup" "$h" 5000 "@bob:s"
                                              '((reason . "user_hangup"))))
                   "Bob ended the call"))))

(ert-deftest neoment-events-call-history-page ()
  (neoment-events-test-calls
    (neoment-events-handle-history-page
     room `((chunk . ,(list (neoment-events-test-call
                             "m.call.hangup" "$h" 60000 "@alice:s"
                             '((reason . "invite_timeout")))
                            (neoment-events-test-call
                             "m.call.invite" "$i" 1 "@alice:s")))))
    (should (equal (neoment-events-test-state-text room "$i")
                   "Alice started a voice call"))
    (should (equal (neoment-events-test-state-text room "$h")
                   "Missed call from Alice"))))

(ert-deftest neoment-events-call-not-notified ()
  (neoment-events-test-calls
    (neoment-events-test-with-candidates
      (neoment-room-set-tracked room nil)
      (neoment-sync--process-joined
       `((!r:s . ((timeline . ((events . ,(vector (neoment-events-test-call
                                                    "m.call.invite" "$i" 5
                                                    "@alice:s")))))))))
      (should (zerop (hash-table-count neoment-notify--candidates)))
      (neoment-room-set-tracked room t)
      (neoment-sync--process-joined
       `((!r:s . ((timeline . ((events . ,(vector (neoment-events-test-call
                                                    "m.call.invite" "$j" 6
                                                    "@alice:s"
                                                    '((call_id . "c2")))))))))))
      (should (neoment-room-get-message room "$j"))
      (should (zerop (hash-table-count neoment-notify--candidates))))))

(ert-deftest neoment-events-call-arrived-redacted ()
  (neoment-events-test-calls
    (should (neoment-events-handle
             room (neoment-test-event "m.call.invite" :id "$i" :ts 1
                                      :sender "@alice:s" :content nil
                                      :unsigned '((redacted_because
                                                   . ((sender . "@alice:s")))))))
    (should (equal (neoment-events-test-state-text room "$i") "[Redacted]"))
    (should (neoment-message-was-redacted (neoment-room-get-message room "$i")))
    (neoment-events-handle
     room (neoment-test-event "m.call.hangup" :id "$h" :ts 2
                              :sender "@alice:s" :content nil
                              :unsigned '((redacted_because
                                           . ((sender . "@bob:s")
                                              (content . ((reason . "spam"))))))))
    (should (equal (neoment-events-test-state-text room "$h")
                   "[Redacted by Bob: spam]"))))

(ert-deftest neoment-events-call-redacted-live ()
  (neoment-events-test-calls
    (neoment-events-handle-multiple
     room (list (neoment-events-test-call "m.call.invite" "$i" 1 "@alice:s")))
    (should (equal (neoment-events-test-state-text room "$i")
                   "Alice started a voice call"))
    (should (neoment-events-handle-multiple
             room (list (neoment-test-event "m.room.redaction" :id "$x" :ts 2
                                            :sender "@alice:s"
                                            :content '((redacts . "$i"))))))
    (should (equal (neoment-events-test-state-text room "$i") "[Redacted]"))
    (should (neoment-message-was-redacted (neoment-room-get-message room "$i")))))

;;;; Call members

(defmacro neoment-events-test-at (now &rest body)
  "Run BODY with `neoment--now-ms' returning NOW."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'neoment--now-ms) (lambda () ,now)))
     ,@body))

(defun neoment-events-test-call-member (key ts content &optional type)
  "Return a call member state event of TYPE for KEY at TS with CONTENT.
TYPE defaults to `org.matrix.msc3401.call.member'."
  (neoment-test-event (or type "org.matrix.msc3401.call.member")
                      :ts ts :sender "@alice:s" :state-key key :content content))

(defconst neoment-events-test-session
  '((application . "m.call") (call_id . "") (device_id . "DEV")
    (focus_active . ((type . "livekit"))) (scope . "m.room"))
  "A session call member content without `expires'.")

(ert-deftest neoment-room-call-active-p-entries ()
  (neoment-events-test
    (neoment-events-test-at 1000
      (should-not (neoment-room-call-active-p room))
      (puthash "a" 500 (neoment-room-call-members room))
      (should-not (neoment-room-call-active-p room))
      ;; The check is read-only: the expired entry stays.
      (should (= (hash-table-count (neoment-room-call-members room)) 1))
      (puthash "b" 2000 (neoment-room-call-members room))
      (should (neoment-room-call-active-p room))
      ;; NOW-MS is the time judged at.
      (should (neoment-room-call-active-p room 400))
      (should-not (neoment-room-call-active-p room 2000))
      (should (= (hash-table-count (neoment-room-call-members room)) 2))
      ;; Pruning drops the expired entry only.
      (neoment-room-prune-call-members room)
      (should (equal (hash-table-keys (neoment-room-call-members room)) '("b"))))))

(ert-deftest neoment-events-call-member-prunes-expired ()
  (neoment-events-test
    (neoment-events-test-at 2000
      (puthash "old" 1500 (neoment-room-call-members room))
      (neoment-events-handle
       room (neoment-events-test-call-member "_@alice:s_DEV" 1000
                                             neoment-events-test-session))
      (should (equal (hash-table-keys (neoment-room-call-members room))
                     '("_@alice:s_DEV"))))))

(ert-deftest neoment-events-call-member-joins ()
  (neoment-events-test
    (neoment-events-test-at 2000
      (should (neoment-events-handle-multiple
               room (list (neoment-events-test-call-member
                           "_@alice:s_DEV" 1000 neoment-events-test-session))))
      (should (neoment-room-call-active-p room))
      (should (zerop (hash-table-count (neoment-room-messages room)))))))

(ert-deftest neoment-events-call-member-state-block ()
  (neoment-events-test
    (neoment-events-test-at 2000
      (neoment-sync--process-joined-room
       "!r:s" `((state . ((events . ,(vector (neoment-events-test-call-member
                                              "_@alice:s_DEV" 1000
                                              neoment-events-test-session
                                              "m.rtc.member")))))))
      (should (neoment-room-call-active-p room)))))

(ert-deftest neoment-events-call-member-refresh-unchanged ()
  (neoment-events-test
    (neoment-events-test-at 2000
      (should (neoment-events-handle
               room (neoment-events-test-call-member
                     "_@alice:s_DEV" 1000 neoment-events-test-session)))
      (should-not (neoment-events-handle
                   room (neoment-events-test-call-member
                         "_@alice:s_DEV" 1500 neoment-events-test-session)))
      (should (neoment-room-call-active-p room))
      ;; The room state refresh (a state block) reports no change either.
      (should-not (let ((neoment-events--state-block t))
                    (neoment-events-handle-multiple
                     room (list (neoment-events-test-call-member
                                 "_@alice:s_DEV" 1500
                                 neoment-events-test-session))))))))

(ert-deftest neoment-events-call-member-content-formats ()
  (neoment-events-test
    (let ((expiry (lambda (ts content)
                    (neoment-events--call-member-expiry
                     (neoment-events-test-call-member "k" ts content)))))
      ;; Session with expires.
      (should (= (funcall expiry 1000 (append '((expires . 60000))
                                              neoment-events-test-session))
                 61000))
      ;; created_ts wins over origin_server_ts.
      (should (= (funcall expiry 1000 (append '((created_ts . 5000) (expires . 10))
                                              neoment-events-test-session))
                 5010))
      ;; Default expiry of 4 hours.
      (should (= (funcall expiry 0 neoment-events-test-session)
                 (* 4 60 60 1000)))
      ;; Other application.
      (should-not (funcall expiry 0 '((application . "m.other"))))
      ;; Empty content.
      (should-not (funcall expiry 0 nil))
      ;; Legacy formats: latest membership wins.
      (should (= (funcall expiry 0 '((memberships . [((expires_ts . 100))
                                                     ((expires_ts . 300))
                                                     ((created_ts . 50)
                                                      (expires . 100))])))
                 300))
      (should (= (funcall expiry 1000 '((memberships . [((expires . 100))])))
                 1100))
      (should-not (funcall expiry 0 '((memberships . [])))))
    ;; Scenarios against the clock.
    (neoment-events-test-at 30000
      (neoment-events-handle
       room (neoment-events-test-call-member
             "a" 1000 (append '((expires . 60000)) neoment-events-test-session)))
      (should (neoment-room-call-active-p room)))
    (clrhash (neoment-room-call-members room))
    (neoment-events-test-at (* 3 60 60 1000)
      (neoment-events-handle
       room (neoment-events-test-call-member "b" 0 neoment-events-test-session))
      (should (neoment-room-call-active-p room)))
    (clrhash (neoment-room-call-members room))
    (neoment-events-test-at 1000
      (neoment-events-handle
       room (neoment-events-test-call-member
             "c" 500 '((memberships . [((application . "m.call")
                                       (expires_ts . 999999))]))))
      (should (neoment-room-call-active-p room)))
    (clrhash (neoment-room-call-members room))
    (neoment-events-test-at 1000
      (neoment-events-handle
       room (neoment-events-test-call-member "d" 500 '((application . "m.other"))))
      (should-not (neoment-room-call-active-p room)))))

(ert-deftest neoment-events-call-member-leaves ()
  (neoment-events-test
    (neoment-events-test-at 2000
      (neoment-events-handle
       room (neoment-events-test-call-member "a" 1000 neoment-events-test-session))
      (should (neoment-events-handle
               room (neoment-events-test-call-member "a" 1500 nil)))
      (should-not (neoment-room-call-active-p room))
      (neoment-events-handle
       room (neoment-events-test-call-member "b" 1000 neoment-events-test-session))
      (should (neoment-events-handle
               room (neoment-events-test-call-member "b" 1600 '((memberships . [])))))
      (should-not (neoment-room-call-active-p room)))))

(ert-deftest neoment-events-call-member-expired ()
  (neoment-events-test
    (neoment-events-test-at 1000
      (neoment-events-handle
       room (neoment-events-test-call-member
             "a" 1000 (append '((expires . 60000)) neoment-events-test-session)))
      (should (neoment-room-call-active-p room)))
    (neoment-events-test-at 121000
      (should-not (neoment-room-call-active-p room)))))

(ert-deftest neoment-events-call-member-history ()
  (neoment-events-test
    (neoment-events-test-at 2000
      (should-not
       (neoment-events-handle-history-page
        room `((chunk . ,(list (neoment-events-test-call-member
                                "a" 1000 neoment-events-test-session)))
               (state . ,(list (neoment-events-test-call-member
                                "b" 1000 neoment-events-test-session))))))
      (should-not (neoment-room-call-active-p room))
      ;; A state key that is not a string is ignored.
      (should-not (neoment-events-handle
                   room (neoment-events-test-call-member 5 1000
                                                    neoment-events-test-session)))
      (should-not (neoment-room-call-active-p room)))))

(ert-deftest neoment-storage-call-members-round-trip ()
  (neoment-events-test
    (let ((now (neoment--now-ms)))
      (puthash "_@alice:s_DEV" (+ now 3600000) (neoment-room-call-members room))
      (let ((restored (neoment-events-test-round-trip room)))
        (should (neoment-room-call-active-p restored))
        (should (equal (gethash "_@alice:s_DEV" (neoment-room-call-members restored))
                       (+ now 3600000))))
      (clrhash (neoment-room-call-members room))
      (should (equal (alist-get 'call_members
                                (neoment-json-decode
                                 (neoment-json-encode
                                  (neoment-storage--room-to-json room))))
                     nil))
      (should (string-match-p "\"call_members\":{}"
                              (neoment-json-encode
                               (neoment-storage--room-to-json room)))))))

(ert-deftest neoment-storage-call-members-expired-on-save ()
  (neoment-events-test
    (puthash "a" (- (neoment--now-ms) 1000) (neoment-room-call-members room))
    (puthash "b" (+ (neoment--now-ms) 100000) (neoment-room-call-members room))
    (should (equal (mapcar #'car (neoment-storage--call-members-to-json room))
                   '("b")))))

(ert-deftest neoment-storage-call-members-expired-on-restore ()
  (neoment-events-test
    (puthash "a" (- (neoment--now-ms) 1000) (neoment-room-call-members room))
    (let ((restored (neoment-events-test-round-trip room)))
      (should-not (neoment-room-call-active-p restored))
      (should (zerop (hash-table-count (neoment-room-call-members restored)))))))

(ert-deftest neoment-storage-call-members-older-cache ()
  (neoment-events-test
    (let ((data (neoment-json-decode
                 (neoment-json-encode (neoment-storage--room-to-json room)))))
      (should-not (neoment-room-call-active-p
                   (neoment-storage--room-from-json
                    (assq-delete-all 'call_members (copy-alist data)))))
      (should-not (neoment-room-call-active-p
                   (neoment-storage--room-from-json
                    (cons '(call_members . [1 2]) (assq-delete-all 'call_members
                                                                   (copy-alist data))))))
      (let ((restored (neoment-storage--room-from-json
                       (cons `(call_members . ((a . "x")
                                               (b . ,(+ (neoment--now-ms) 100000))))
                             (assq-delete-all 'call_members (copy-alist data))))))
        (should (equal (hash-table-keys (neoment-room-call-members restored))
                       '("b")))))))

;;;; Events from thread requests (issue #319)

(defun neoment-events-test-thread-page (room events)
  "Apply EVENTS to ROOM as a thread relations page."
  (let ((neoment-events--thread-page t))
    (neoment-events-handle-multiple room events t)))

(defun neoment-events-test-thread-only-p (room id)
  "Return non-nil when the message ID of ROOM is thread-only."
  (neoment-message-thread-only (neoment-room-get-message room id)))

(ert-deftest neoment-events-thread-page-keeps-root-count ()
  ;; Root count 5, then a thread page with its 5 replies (#14).
  (neoment-events-test
    (neoment-events-handle-multiple
     room (list (neoment-events-test-thread-root "$r" 5 1)))
    (neoment-events-test-thread-page
     room (mapcar (lambda (n) (neoment-events-test-thread-reply (format "$t%d" n) "$r" (1+ n)))
                  '(1 2 3 4 5)))
    (should (= (neoment-events-test-thread-count room "$r") 5))
    (should (neoment-events-test-thread-only-p room "$t1"))
    (should-not (neoment-events-test-thread-only-p room "$r"))
    (should (string-search (concat (neoment-icon 'reply) " 5 replies")
                           (substring-no-properties (neoment-room-render "!r:s"))))))

(ert-deftest neoment-events-history-replies-of-thread-only-root ()
  ;; A /messages page with replies of a thread-only root keeps its count.
  (neoment-events-test
    (neoment-events-test-thread-page room (list (neoment-events-test-thread-root "$r" 5 1)))
    (should (neoment-events-test-thread-only-p room "$r"))
    (neoment-events-handle-multiple
     room (list (neoment-events-test-thread-reply "$t1" "$r" 2)
                (neoment-events-test-thread-reply "$t2" "$r" 3))
     t)
    (should (= (neoment-events-test-thread-count room "$r") 5))
    (should-not (neoment-events-test-thread-only-p room "$t1"))
    ;; A live reply adds one.
    (neoment-events-handle-multiple room (list (neoment-events-test-thread-reply "$t3" "$r" 4)))
    (should (= (neoment-events-test-thread-count room "$r") 6))))

(ert-deftest neoment-events-thread-page-is-quiet-history ()
  (neoment-events-test
    (let ((neoment-notify--candidates (make-hash-table :test 'equal)))
      (neoment-room-set-last-activity room 5000 "$old" 0)
      (let ((activity (neoment-room-last-activity room))
            (unread (neoment-room-unread-activity room)))
        (neoment-events-test-thread-page
         room (list (neoment-events-test-text
                     "hi @me:s" :id "$t1" :ts 6000 :sender "@bob:s"
                     :extra '((m.mentions . ((user_ids . ("@me:s"))))
                              (m.relates_to . ((rel_type . "m.thread")
                                               (event_id . "$r")))))))
        (should (neoment-events-test-thread-only-p room "$t1"))
        (should-not (gethash "!r:s" neoment-notify--candidates))
        (should (equal (neoment-room-last-activity room) activity))
        (should (equal (neoment-room-unread-activity room) unread))))))

(ert-deftest neoment-events-thread-page-reply-already-loaded ()
  ;; Sync first, then a thread page: stored once, not thread-only.
  (neoment-events-test
    (neoment-events-handle-multiple room (list (neoment-events-test-thread-reply "$t1" "$r" 2)))
    (should-not (neoment-events-test-thread-page
                 room (list (neoment-events-test-thread-reply "$t1" "$r" 2))))
    (should (= (hash-table-count (neoment-room-messages room)) 1))
    (should-not (neoment-events-test-thread-only-p room "$t1"))))

(ert-deftest neoment-events-timeline-clears-thread-only ()
  ;; History reaches a thread-only root.
  (neoment-events-test
    (neoment-events-test-thread-page room (list (neoment-events-test-thread-root "$root" 5 1)))
    (should (neoment-events-test-thread-only-p room "$root"))
    (should (neoment-events-handle-multiple
             room (list (neoment-events-test-thread-root "$root" 5 1)) t))
    (should-not (neoment-events-test-thread-only-p room "$root"))
    (should (= (neoment-events-test-thread-count room "$root") 5)))
  ;; Sync delivers a thread-only reply.
  (neoment-events-test
    (neoment-events-test-thread-page room (list (neoment-events-test-thread-reply "$r1" "$r" 2)))
    (should (neoment-events-handle room (neoment-events-test-thread-reply "$r1" "$r" 2)))
    (should-not (neoment-events-test-thread-only-p room "$r1")))
  ;; A later thread page does not clear the flag.
  (neoment-events-test
    (neoment-events-test-thread-page room (list (neoment-events-test-thread-reply "$r1" "$r" 2)))
    (should-not (neoment-events-test-thread-page
                 room (list (neoment-events-test-thread-reply "$r1" "$r" 2))))
    (should (neoment-events-test-thread-only-p room "$r1"))))

(ert-deftest neoment-events-thread-only-not-last-message ()
  (neoment-events-test
    (neoment-events-handle room (neoment-events-test-text "main" :id "$m" :ts 1))
    (neoment-events-test-thread-page room (list (neoment-events-test-thread-reply "$t1" "$r" 9)))
    (should (equal (neoment-message-id (neoment-room-last-message room)) "$m"))))

(ert-deftest neoment-room-set-tracked-resets-thread-batches ()
  (neoment-events-test
    ;; Untracking, then tracking the untracked room; tracking a room
    ;; already tracked keeps the table (issue #329).
    (dolist (tracked '(nil t))
      (let ((old (neoment-room-thread-batches room)))
        (puthash "$root" '(:next "t1") old)
        (neoment-room-set-tracked room tracked)
        (should-not (eq (neoment-room-thread-batches room) old))
        (should (hash-table-empty-p (neoment-room-thread-batches room)))))))

(ert-deftest neoment-storage-thread-only-not-saved ()
  (let* ((m (neoment-message--create :id "$i" :sender "@a:s" :content "i" :timestamp 1
                                     :thread-only t))
         (json (neoment-storage--message-to-json m)))
    (should-not (assq 'thread_only json))
    (let ((restored (neoment-storage--message-from-json
                     (neoment-json-decode (neoment-json-encode json)))))
      (should (equal (neoment-message-id restored) "$i"))
      (should-not (neoment-message-thread-only restored)))))

(provide 'neoment-events-test)
;;; neoment-events-test.el ends here

;;; neoment-moderation-test.el --- Tests for room moderation  -*- lexical-binding: t; -*-

;;; Commentary:

;; Power level rules for moderation, membership tracking, the
;; moderation commands and their requests.

;;; Code:

(require 'test-helper)
(require 'neoment-client)
(require 'neoment-events)
(require 'neoment-storage)
(require 'neoment-http)
(require 'neoment-room)
(require 'neoment-moderation)
(require 'neoment-room-info)
(require 'neoment)

(defmacro neoment-moderation-test (&rest body)
  "Run BODY with a fresh client and a joined room `room' named Dev.
The user @me:s is a member of the room, and requests stay pending
unless BODY installs its own handler.  Functions deferred with
`neoment--defer' run at once."
  (declare (indent 0))
  `(let ((neoment--client nil)
         (neoment-client-room-changed-functions nil)
         (neoment-client-fetch-display-name-function nil))
     (neoment-test-new-client)
     (let ((room (neoment-get-room "!r:s")))
       (setf (neoment-room-name room) "Dev")
       (puthash "@me:s" t (neoment-room-members room))
       (neoment-test-with-messages
         (neoment-test-with-http (lambda (_) 'pending)
           (cl-letf (((symbol-function 'neoment--defer)
                      (lambda (fn &rest args) (apply fn args))))
             ,@body))))))

(defun neoment-moderation-test-levels (room json)
  "Set the power levels of ROOM from the JSON string."
  (setf (neoment-room-power-levels room)
        (neoment-power-levels-from-content (neoment-json-decode json))))

;;;; Member levels

(ert-deftest neoment-moderation-member-level-users-entry ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@b:s\": 50}, \"users_default\": 10}")
    (should (equal (neoment-room-member-level room "@b:s") 50))))

(ert-deftest neoment-moderation-member-level-users-default ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users_default\": 10}")
    (should (equal (neoment-room-member-level room "@b:s") 10))))

(ert-deftest neoment-moderation-member-level-zero ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (should (equal (neoment-room-member-level room "@b:s") 0))
    (should (equal (neoment-room-user-level room) 0))))

(ert-deftest neoment-moderation-member-level-creator ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@a:s\": 0}}")
    (setf (neoment-room-creators room) '("@a:s"))
    (should (eq (neoment-room-member-level room "@a:s") 'creator))
    (should (neoment--level< 100 (neoment-room-member-level room "@a:s")))
    (should (zerop (neoment--level-compare 'creator 'creator)))
    (should (neoment--level< 0 50))
    (should-not (neoment--level< 50 50))))

;;;; Moderation permission rule

(ert-deftest neoment-moderation-moderator-kicks-regular-member ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 50}, \"kick\": 50}")
    (should (eq (neoment-room-can-kick-p room "@b:s") t))))

(ert-deftest neoment-moderation-moderator-cannot-kick-moderator ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 50, \"@b:s\": 50}}")
    (should (equal (neoment-room-can-kick-p room "@b:s")
                   "You cannot kick @b:s: their power level is not lower than yours"))
    (should (equal (neoment-room-can-ban-p room "@b:s")
                   "You cannot ban @b:s: their power level is not lower than yours"))))

(ert-deftest neoment-moderation-creator-bans-admin ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@b:s\": 100}}")
    (setf (neoment-room-creators room) '("@me:s"))
    (should (eq (neoment-room-can-ban-p room "@b:s") t))))

(ert-deftest neoment-moderation-invite-at-default-level ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (should (eq (neoment-room-can-invite-p room) t))
    (should (equal (neoment-room-can-kick-p room nil)
                   "You need power level 50 to kick in Dev"))))

(ert-deftest neoment-moderation-creator-target ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (setf (neoment-room-creators room) '("@a:s"))
    (should (equal (neoment-room-can-kick-p room "@a:s")
                   "You cannot kick @a:s: room creators have unlimited power"))))

(ert-deftest neoment-moderation-unban-needs-kick-and-ban ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 50}, \"ban\": 50, \"kick\": 75}")
    (should (equal (neoment-room-can-unban-p room "@b:s")
                   "You need power level 75 to unban in Dev"))
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 75}, \"ban\": 50, \"kick\": 75}")
    (should (eq (neoment-room-can-unban-p room "@b:s") t))))

(ert-deftest neoment-moderation-unknown-levels-allow ()
  (neoment-moderation-test
    (should-not (neoment-room-power-levels room))
    (should (eq (neoment-room-can-invite-p room) t))
    (should (eq (neoment-room-can-kick-p room "@b:s") t))
    (should (eq (neoment-room-can-ban-p room "@b:s") t))
    (should (eq (neoment-room-can-unban-p room "@b:s") t))
    (should (eq (neoment-room-can-redact-p room "@b:s") t))
    (should (eq (neoment-room-can-set-level-p room "@b:s" 100) t))))

(ert-deftest neoment-moderation-self-is-not-a-target ()
  (neoment-moderation-test
    (should (equal (neoment-room-can-kick-p room "@me:s")
                   "You cannot kick yourself; leave the room instead"))
    (should (equal (neoment-room-can-ban-p room "@me:s")
                   "You cannot ban yourself"))))

(ert-deftest neoment-moderation-banned-is-not-a-target ()
  (neoment-moderation-test
    (neoment-room-set-membership room "@b:s" "ban")
    (should (equal (neoment-room-can-kick-p room "@b:s")
                   "@b:s is already banned from Dev; use unban"))
    (should (equal (neoment-room-can-ban-p room "@b:s")
                   "@b:s is already banned from Dev; use unban"))
    ;; Unbanning and the level-only checks are unaffected.
    (should (eq (neoment-room-can-unban-p room "@b:s") t))
    (should (eq (neoment-room-can-kick-p room nil) t))))

(ert-deftest neoment-moderation-member-label ()
  (neoment-moderation-test
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (should (equal (neoment-member-label "@b:s" "!r:s") "Bob (@b:s)"))
    (should (equal (neoment-member-label "@c:s" "!r:s") "@c:s"))
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 50, \"@b:s\": 50}}")
    (should (equal (neoment-room-can-kick-p room "@b:s")
                   "You cannot kick Bob (@b:s): their power level is not lower than yours"))))

;;;; Redaction permission rule

(ert-deftest neoment-moderation-redact-other-without-level ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"redact\": 50}")
    (should (equal (neoment-room-can-redact-p room "@b:s")
                   "You need power level 50 to redact other people's messages"))))

(ert-deftest neoment-moderation-redact-own-message ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"redact\": 50}")
    (should (eq (neoment-room-can-redact-p room "@me:s") t))))

(ert-deftest neoment-moderation-redact-needs-send-level ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"events\": {\"m.room.redaction\": 20}}")
    (should (equal (neoment-room-can-redact-p room "@me:s")
                   "You need power level 20 to redact messages"))))

;;;; Power level change rule

(ert-deftest neoment-moderation-demote-lower-member ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100, \"@b:s\": 50}}")
    (should (eq (neoment-room-can-set-level-p room "@b:s" 0) t))))

(ert-deftest neoment-moderation-promote-above-own-level ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 50}, \"events\": {\"m.room.power_levels\": 50}}")
    (should (equal (neoment-room-can-set-level-p room "@b:s" 100)
                   "You cannot give a power level above your own (50)"))))

(ert-deftest neoment-moderation-lower-own-level ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (should (eq (neoment-room-can-set-level-p room "@me:s" 50) t))))

(ert-deftest neoment-moderation-set-level-needs-state-level ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (should (equal (neoment-room-can-set-level-p room nil nil)
                   "You need power level 50 to change power levels in Dev"))))

(ert-deftest neoment-moderation-set-level-creator-target ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (setf (neoment-room-creators room) '("@me:s" "@a:s"))
    (should (equal (neoment-room-can-set-level-p room "@a:s" 0)
                   "You cannot change the power level of @a:s: room creators have unlimited power"))
    (should (eq (neoment-room-can-set-level-p room "@b:s" 1000) t))))

(ert-deftest neoment-moderation-set-level-equal-target ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100, \"@b:s\": 100}}")
    (should (equal (neoment-room-can-set-level-p room "@b:s" 0)
                   "You cannot change the power level of @b:s: their power level is not lower than yours"))))

;;;; Required level change rule

(ert-deftest neoment-moderation-required-level-new-above-own ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 50}, \"events\": {\"m.room.power_levels\": 50}}")
    (should (equal (neoment-room-can-set-required-level-p room 50 100)
                   "You cannot set a level above your own (50)"))))

(ert-deftest neoment-moderation-required-level-current-above-own ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 50}, \"ban\": 100,
            \"events\": {\"m.room.power_levels\": 50}}")
    (should (equal (neoment-room-can-set-required-level-p room 100 nil)
                   "You cannot change a level above your own (50)"))
    (should (equal (neoment-room-can-set-required-level-p room 100 0)
                   "You cannot change a level above your own (50)"))))

(ert-deftest neoment-moderation-required-level-needs-state-level ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 50}, \"events\": {\"m.room.power_levels\": 100}}")
    (should (equal (neoment-room-can-set-required-level-p room nil nil)
                   "You need power level 100 to change permissions in Dev"))))

(ert-deftest neoment-moderation-required-level-creator ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"ban\": 100}")
    (setf (neoment-room-creators room) '("@me:s"))
    (should (eq (neoment-room-can-set-required-level-p room 100 150) t))))

(ert-deftest neoment-moderation-required-level-unknown-levels ()
  (neoment-moderation-test
    (should-not (neoment-room-power-levels room))
    (should (eq (neoment-room-can-set-required-level-p room 100 150) t))))

(ert-deftest neoment-moderation-required-level-given-levels ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (should (eq (neoment-room-can-set-required-level-p
                 room 50 50
                 (neoment-power-levels-from-content
                  (neoment-json-decode "{\"users\": {\"@me:s\": 100}}")))
                t))))

;;;; Cached moderation levels

(defun neoment-moderation-test-round-trip (room)
  "Return ROOM after saving it to JSON and loading it back."
  (neoment-storage--room-from-json
   (neoment-json-decode
    (neoment-json-encode (neoment-storage--room-to-json room)))))

(ert-deftest neoment-moderation-cached-levels-survive-restart ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"kick\": 75, \"ban\": 100}")
    (let ((restored (neoment-moderation-test-round-trip room)))
      (should (equal (plist-get (neoment-room-power-levels restored) :kick) 75))
      (should (equal (plist-get (neoment-room-power-levels restored) :ban) 100))
      (should (equal (neoment-room-power-levels restored)
                     (neoment-room-power-levels room))))))

(ert-deftest neoment-moderation-cache-writes-moderation-keys ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"invite\": 10}")
    (let ((json (neoment-storage--power-levels-to-json
                 (neoment-room-power-levels room))))
      (should (equal (alist-get 'invite json) 10))
      (should (equal (alist-get 'kick json) 50))
      (should (equal (alist-get 'ban json) 50))
      (should (equal (alist-get 'redact json) 50)))))

(ert-deftest neoment-moderation-cache-without-redact-is-unknown ()
  (neoment-moderation-test
    (let ((restored (neoment-storage--room-from-json
                     (neoment-json-decode
                      "{\"id\": \"!r:s\", \"power_levels\":
                         {\"users\": {}, \"events\": {}, \"state_default\": 50,
                          \"kick\": 75}}"))))
      (should-not (neoment-room-power-levels restored))
      (setf (neoment-room-creators-known restored) t)
      (puthash "!r:s" restored (neoment-client-rooms neoment--client))
      (neoment-room--fetch-power-levels "!r:s")
      (should (seq-some (lambda (url) (string-search "m.room.power_levels" url))
                        (neoment-test-request-urls))))))

;;;; Membership requests

(defun neoment-moderation-test-last-request ()
  "Return the last captured request."
  (car (last neoment-test--requests)))

(defun neoment-moderation-test-url (&rest segments)
  "Return the homeserver URL of room !r:s followed by SEGMENTS."
  (concat "https://hs.example" (apply #'neoment-api-room-path "!r:s" segments)))

(ert-deftest neoment-moderation-api-kick-with-reason ()
  (neoment-moderation-test
    (neoment-api-kick "!r:s" "@b:s" "spam" #'ignore)
    (let ((req (neoment-moderation-test-last-request)))
      (should (eq (plist-get req :method) 'post))
      (should (equal (plist-get req :url) (neoment-moderation-test-url "kick")))
      (should (equal (neoment-json-encode (plist-get req :json))
                     "{\"user_id\":\"@b:s\",\"reason\":\"spam\"}")))))

(ert-deftest neoment-moderation-api-ban-without-reason ()
  (neoment-moderation-test
    (neoment-api-ban "!r:s" "@b:s" "" #'ignore)
    (let ((req (neoment-moderation-test-last-request)))
      (should (eq (plist-get req :method) 'post))
      (should (equal (plist-get req :url) (neoment-moderation-test-url "ban")))
      (should (equal (plist-get req :json) '((user_id . "@b:s")))))))

(ert-deftest neoment-moderation-api-invite-and-unban ()
  (neoment-moderation-test
    (neoment-api-invite "!r:s" "@c:s" #'ignore)
    (let ((req (neoment-moderation-test-last-request)))
      (should (equal (plist-get req :url) (neoment-moderation-test-url "invite")))
      (should (equal (plist-get req :json) '((user_id . "@c:s")))))
    (neoment-api-unban "!r:s" "@b:s" #'ignore)
    (let ((req (neoment-moderation-test-last-request)))
      (should (equal (plist-get req :url) (neoment-moderation-test-url "unban")))
      (should (equal (plist-get req :json) '((user_id . "@b:s")))))))

(ert-deftest neoment-moderation-api-set-room-visibility ()
  (neoment-moderation-test
    (neoment-api-set-room-visibility "!r:s" "public" #'ignore)
    (let ((req (neoment-moderation-test-last-request)))
      (should (eq (plist-get req :method) 'put))
      (should (equal (plist-get req :url)
                     "https://hs.example/_matrix/client/v3/directory/list/room/%21r%3As"))
      (should (equal (neoment-json-encode (plist-get req :json))
                     "{\"visibility\":\"public\"}")))))

(ert-deftest neoment-moderation-api-room-members ()
  (neoment-moderation-test
    (let ((calls 0) got)
      (neoment-test-with-http
          (lambda (req)
            (let ((m (alist-get 'membership (plist-get req :query))))
              (list :ok `((chunk . (((state_key . ,m))))))))
        (neoment-api-room-members "!r:s" '("invite" "ban")
                                  (lambda (r) (cl-incf calls) (setq got r)))
        (should (equal (mapcar (lambda (r) (plist-get r :query)) neoment-test--requests)
                       '(((membership . "invite")) ((membership . "ban")))))
        (dolist (req neoment-test--requests)
          (should (eq (plist-get req :method) 'get))
          ;; Else a dead connection never answers with the url backend.
          (should (eql (plist-get req :timeout) 60))
          (should (equal (plist-get req :url) (neoment-moderation-test-url "members")))))
      (should (= calls 1))
      (should (equal got '(:ok (((state_key . "invite")) ((state_key . "ban")))))))))

(ert-deftest neoment-moderation-api-room-members-waits-for-all ()
  ;; The callback fires once, after the last answer, in request order.
  (neoment-moderation-test
    (let (callbacks got)
      (neoment-test-with-http
          (lambda (req) (push (plist-get req :callback) callbacks) 'pending)
        (neoment-api-room-members "!r:s" '("invite" "ban") (lambda (r) (push r got))))
      (funcall (car callbacks) '(:ok ((chunk . (((state_key . "@b:s")))))))
      (should-not got)
      (funcall (cadr callbacks) '(:ok ((chunk . (((state_key . "@c:s")))))))
      (should (equal got '((:ok (((state_key . "@c:s")) ((state_key . "@b:s"))))))))))

(ert-deftest neoment-moderation-api-room-members-error-once ()
  (neoment-moderation-test
    (let (got)
      (neoment-test-with-http (lambda (_) '(:error (:status 500)))
        (neoment-api-room-members "!r:s" '("invite" "ban") (lambda (r) (push r got))))
      (should (equal got '((:error (:status 500))))))))

;;;; Membership tracking

(defun neoment-moderation-test-member (target membership &optional ts)
  "Return an `m.room.member' event for TARGET with MEMBERSHIP at TS."
  (neoment-test-event "m.room.member" :sender "@me:s" :state-key target
                      :ts (or ts 1000)
                      :content `((membership . ,membership))))

(ert-deftest neoment-moderation-live-ban ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-events-handle room (neoment-moderation-test-member "@b:s" "ban"))
    (should (member "@b:s" (neoment-room-banned-list room)))
    (should-not (neoment-room-is-member-p "!r:s" "@b:s"))
    (should (equal (neoment-room-membership room "@b:s") "ban"))))

(ert-deftest neoment-moderation-invite-accepted ()
  (neoment-moderation-test
    (neoment-events-handle room (neoment-moderation-test-member "@c:s" "invite"))
    (should (equal (neoment-room-invited-list room) '("@c:s")))
    (neoment-events-handle room (neoment-moderation-test-member "@c:s" "join" 2000))
    (should (neoment-room-is-member-p "!r:s" "@c:s"))
    (should-not (neoment-room-invited-list room))))

(ert-deftest neoment-moderation-history-ban-changes-nothing ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-events-handle room (neoment-moderation-test-member "@b:s" "ban") t)
    (should-not (neoment-room-banned-list room))
    (should (neoment-room-is-member-p "!r:s" "@b:s"))))

(ert-deftest neoment-moderation-leave-from-invited ()
  (neoment-moderation-test
    (neoment-events-handle room (neoment-moderation-test-member "@c:s" "invite"))
    (neoment-events-handle room (neoment-moderation-test-member "@c:s" "leave" 2000))
    (should-not (neoment-room-invited-list room))
    (should-not (neoment-room-membership room "@c:s"))))

(ert-deftest neoment-moderation-storage-skips-invited-and-banned ()
  (neoment-moderation-test
    (neoment-room-set-membership room "@c:s" "invite")
    (neoment-room-set-membership room "@b:s" "ban")
    (let ((json (neoment-storage--room-to-json room)))
      (should-not (string-search "@c:s" (neoment-json-encode json)))
      (should-not (string-search "@b:s" (neoment-json-encode json))))
    (let ((restored (neoment-moderation-test-round-trip room)))
      (should-not (neoment-room-invited-list restored))
      (should-not (neoment-room-banned-list restored)))))

;;;; Moderation module helpers

(defvar neoment-moderation-test--prompts nil
  "Prompts shown during `neoment-moderation-test-answering', as (FN PROMPT).")

(defmacro neoment-moderation-test-answering (answers &rest body)
  "Run BODY answering prompts from the plist ANSWERS.
Keys: :yn for `y-or-n-p', :yes for `yes-or-no-p', :string for
`read-string' (a value or a function of the prompt and initial input),
:choice for `completing-read' (a value or a function of the prompt and
collection), :number for `read-number'.  Prompts are recorded in
`neoment-moderation-test--prompts'."
  (declare (indent 1))
  `(let ((neoment-moderation-test--prompts nil)
         (answers ,answers))
     (cl-letf (((symbol-function 'y-or-n-p)
                (lambda (prompt)
                  (push (list 'y-or-n-p prompt) neoment-moderation-test--prompts)
                  (plist-get answers :yn)))
               ((symbol-function 'yes-or-no-p)
                (lambda (prompt)
                  (push (list 'yes-or-no-p prompt) neoment-moderation-test--prompts)
                  (plist-get answers :yes)))
               ((symbol-function 'read-string)
                (lambda (prompt &optional initial &rest _)
                  (push (list 'read-string prompt initial) neoment-moderation-test--prompts)
                  (let ((a (plist-get answers :string)))
                    (if (functionp a) (funcall a prompt initial) (or a "")))))
               ((symbol-function 'completing-read)
                (lambda (prompt collection &rest _)
                  (push (list 'completing-read prompt collection)
                        neoment-moderation-test--prompts)
                  (let ((a (plist-get answers :choice)))
                    (if (functionp a) (funcall a prompt collection) a))))
               ((symbol-function 'read-number)
                (lambda (prompt &rest _)
                  (push (list 'read-number prompt) neoment-moderation-test--prompts)
                  (plist-get answers :number))))
       ,@body)))

(defun neoment-moderation-test-prompted (fn)
  "Return the prompts shown with FN, oldest first."
  (mapcar #'cadr (seq-filter (lambda (p) (eq (car p) fn))
                             (reverse neoment-moderation-test--prompts))))

(defun neoment-moderation-test-candidates (collection)
  "Return all candidates of the completion COLLECTION."
  (all-completions "" collection))

(defun neoment-moderation-test-posts ()
  "Return the captured requests other than GETs."
  (seq-remove (lambda (r) (eq (plist-get r :method) 'get)) neoment-test--requests))

(defun neoment-moderation-test-ok (_)
  "Answer every request with success."
  '(:ok ((event_id . "$e"))))

(ert-deftest neoment-moderation-report-error-texts ()
  (neoment-moderation-test
    (neoment-moderation--report-error
     '(:status 403 :errcode "M_FORBIDDEN" :error "You don't have permission to kick")
     "kick" "@b:s" "!r:s")
    (should (neoment-test-message-p
             "Not allowed to kick @b:s in Dev: You don't have permission to kick"))
    (should (eq (neoment-test-message-level
                 "[Neoment] Not allowed to kick @b:s in Dev: You don't have permission to kick")
                'error))
    (neoment-moderation--report-error '(:error "timeout") "ban" "@b:s" "!r:s")
    (should (neoment-test-message-p "Failed to ban @b:s: timeout"))
    (neoment-moderation--report-error '(:status 403 :errcode "M_FORBIDDEN" :error "no")
                                      "change the topic" nil "!r:s")
    (should (neoment-test-message-p "Not allowed to change the topic in Dev: no"))))

;;;; Reports

(ert-deftest neoment-moderation-api-report-event ()
  (neoment-moderation-test
    (neoment-api-report-event "!r:s" "$e:s" "spam" #'ignore)
    (let ((req (neoment-moderation-test-last-request)))
      (should (eq (plist-get req :method) 'post))
      (should (equal (plist-get req :url)
                     "https://hs.example/_matrix/client/v3/rooms/%21r%3As/report/%24e%3As"))
      (should (equal (plist-get req :json) '((reason . "spam"))))
      (should-not (assq 'score (plist-get req :json))))))

(ert-deftest neoment-moderation-api-report-event-without-reason ()
  ;; A nil body is sent as `{}' by `neoment-http-request'.
  (neoment-moderation-test
    (neoment-api-report-event "!r:s" "$e:s" "" #'ignore)
    (should-not (plist-get (neoment-moderation-test-last-request) :json))
    (neoment-api-report-event "!r:s" "$e:s" nil #'ignore)
    (should-not (plist-get (neoment-moderation-test-last-request) :json))
    (neoment-api-report-event "!r:s" "$e:s" "  \n " #'ignore)
    (should-not (plist-get (neoment-moderation-test-last-request) :json))))

(ert-deftest neoment-moderation-api-report-room ()
  (neoment-moderation-test
    (neoment-api-report-room "!r:s" "**spam** links" #'ignore)
    (let ((req (neoment-moderation-test-last-request)))
      (should (eq (plist-get req :method) 'post))
      (should (equal (plist-get req :url)
                     "https://hs.example/_matrix/client/v3/rooms/%21r%3As/report"))
      (should (equal (plist-get req :json) '((reason . "**spam** links")))))))

(ert-deftest neoment-moderation-api-report-user ()
  (neoment-moderation-test
    (neoment-api-report-user "@b:s" "harassment" #'ignore)
    (let ((req (neoment-moderation-test-last-request)))
      (should (eq (plist-get req :method) 'post))
      (should (equal (plist-get req :url)
                     "https://hs.example/_matrix/client/v3/users/%40b%3As/report"))
      (should (equal (neoment-json-encode (plist-get req :json))
                     "{\"reason\":\"harassment\"}")))))

(ert-deftest neoment-moderation-read-report-reason-required ()
  (neoment-moderation-test
    (let ((answers '("  " "spam")))
      (neoment-moderation-test-answering
          (list :string (lambda (_prompt _initial) (pop answers)))
        (should (equal (neoment-moderation--read-report-reason "Dev" t) "spam"))
        (should (equal (neoment-moderation-test-prompted 'read-string)
                       '("Reason for reporting Dev: "
                         "A reason is required. Reason for reporting Dev: ")))))))

(ert-deftest neoment-moderation-read-report-reason-optional ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '(:string "")
      (should (equal (neoment-moderation--read-report-reason
                      "this message (optional)")
                     ""))
      (should (equal (neoment-moderation-test-prompted 'read-string)
                     '("Reason for reporting this message (optional): "))))))

(ert-deftest neoment-moderation-read-report-reason-quit ()
  (neoment-moderation-test
    (let ((answers (list "" (lambda () (signal 'quit nil)))))
      (neoment-moderation-test-answering
          (list :yn t
                :string (lambda (_prompt _initial)
                          (let ((a (pop answers)))
                            (if (functionp a) (funcall a) a))))
        (neoment-test-with-http #'neoment-moderation-test-ok
          (should (eq (condition-case nil
                          (progn (neoment-moderation-report-user "!r:s" "@b:s") 'done)
                        (quit 'quit))
                      'quit))
          (should-not neoment-test--requests))))))

(defun neoment-moderation-test-report-result (result kind what)
  "Show RESULT of a report of KIND about WHAT; return the last message."
  (neoment-moderation--report-result result kind what)
  (car (last neoment-test--messages)))

(ert-deftest neoment-moderation-report-result-texts ()
  (neoment-moderation-test
    (should (equal (neoment-moderation-test-report-result '(:ok nil) 'event "the message")
                   "[Neoment] Reported the message to your homeserver admins"))
    (should (equal (neoment-moderation-test-report-result '(:ok nil) 'user "Bob (@b:s)")
                   "[Neoment] Reported Bob (@b:s) to your homeserver admins"))
    ;; Unsupported room and user endpoints.
    (should (equal (neoment-moderation-test-report-result
                    '(:error (:status 404 :errcode "M_UNRECOGNIZED" :error "Unrecognized"))
                    'room "Dev")
                   "[Neoment] Your homeserver does not support reporting rooms"))
    (should (eq (neoment-test-message-level
                 "[Neoment] Your homeserver does not support reporting rooms")
                'error))
    (should (equal (neoment-moderation-test-report-result
                    '(:error (:status 405)) 'user "@b:s")
                   "[Neoment] Your homeserver does not support reporting users"))
    (should (equal (neoment-moderation-test-report-result
                    '(:error (:status 404)) 'room "Dev")
                   "[Neoment] Your homeserver does not support reporting rooms"))
    ;; `M_NOT_FOUND' on a user report is not "unsupported".
    (should (equal (neoment-moderation-test-report-result
                    '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Unknown user"))
                    'user "@b:s")
                   "[Neoment] Failed to report @b:s: Unknown user"))
    ;; Event reports.
    (should (equal (neoment-moderation-test-report-result
                    '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Not found"))
                    'event "the message")
                   "[Neoment] The server could not find this message"))
    (should (equal (neoment-moderation-test-report-result
                    '(:error (:status 404)) 'event "the message")
                   "[Neoment] Failed to report the message: HTTP 404"))
    (should (equal (neoment-moderation-test-report-result
                    '(:error (:status 400 :errcode "M_UNRECOGNIZED" :error "Bad"))
                    'event "the message")
                   "[Neoment] Failed to report the message: Bad"))
    (should (equal (neoment-moderation-test-report-result
                    '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED"
                                      :error "Too many requests"))
                    'room "Dev")
                   "[Neoment] Failed to report Dev: Too many requests"))
    (should (eq (neoment-test-message-level
                 "[Neoment] Failed to report Dev: Too many requests")
                'error))))

(ert-deftest neoment-moderation-report-room-confirmed ()
  (neoment-moderation-test
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (let ((answers '("  " "spam room")))
        (neoment-moderation-test-answering
            (list :yn t :string (lambda (_prompt _initial) (pop answers)))
          (neoment-moderation-report-room "!r:s")
          (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                         '("Report Dev to your homeserver admins? ")))
          (should (equal (neoment-moderation-test-prompted 'read-string)
                         '("Reason for reporting Dev: "
                           "A reason is required. Reason for reporting Dev: ")))))
      (should (= (length neoment-test--requests) 1))
      (should (equal (plist-get (car neoment-test--requests) :url)
                     (neoment-moderation-test-url "report")))
      (should (equal (plist-get (car neoment-test--requests) :json)
                     '((reason . "spam room")))))
    (should (neoment-test-message-p "Reported Dev to your homeserver admins"))))

(ert-deftest neoment-moderation-report-room-declined ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '(:yn nil)
      (neoment-moderation-report-room "!r:s")
      (should-not (neoment-moderation-test-prompted 'read-string)))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-report-user-confirmed ()
  (neoment-moderation-test
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-moderation-test-answering '(:yn t :string "abuse")
        (neoment-moderation-report-user "!r:s" "@b:s")
        (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                       '("Report Bob (@b:s) to your homeserver admins? ")))
        (should (equal (neoment-moderation-test-prompted 'read-string)
                       '("Reason for reporting Bob (@b:s): "))))
      (should (equal (plist-get (car neoment-test--requests) :url)
                     "https://hs.example/_matrix/client/v3/users/%40b%3As/report"))
      (should (equal (plist-get (car neoment-test--requests) :json)
                     '((reason . "abuse")))))
    (should (neoment-test-message-p "Reported Bob (@b:s) to your homeserver admins"))))

(ert-deftest neoment-moderation-report-user-declined ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '(:yn nil)
      (neoment-moderation-report-user "!r:s" "@b:s")
      (should-not (neoment-moderation-test-prompted 'read-string)))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-report-user-self-refused ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '(:yn t :string "x")
      (neoment-moderation-report-user "!r:s" "@me:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "You cannot report yourself"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-report-user-reads-member ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-moderation-test-answering
        (list :choice (lambda (_prompt collection)
                        (should (equal (neoment-moderation-test-candidates collection)
                                       '("@b:s")))
                        "@b:s")
              :yn nil)
      (neoment-moderation-report-user "!r:s")
      (should (equal (neoment-moderation-test-prompted 'completing-read)
                     '("Report member: ")))
      (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                     '("Report @b:s to your homeserver admins? "))))))

(ert-deftest neoment-moderation-report-not-joined-refused ()
  (neoment-moderation-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (neoment-moderation-test-answering '(:yn t :string "x")
      (neoment-moderation-report-user "!i:s" "@b:s")
      (neoment-moderation-report-room "!i:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "Only available in joined rooms"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-report-needs-no-power-level ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 0}, \"kick\": 50, \"ban\": 50, \"redact\": 50}")
    (neoment-moderation-test-answering '(:yn nil)
      (neoment-moderation-report-user "!r:s" "@b:s")
      (neoment-moderation-report-room "!r:s")
      (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                     '("Report @b:s to your homeserver admins? "
                       "Report Dev to your homeserver admins? "))))))

(ert-deftest neoment-moderation-member-label-helper ()
  (neoment-moderation-test
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (should (equal (neoment-moderation--member-label "!r:s" "@b:s") "Bob (@b:s)"))))

(ert-deftest neoment-moderation-read-member-candidates ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (neoment-moderation-test-answering '(:choice "@b:s")
      (should (equal (neoment-moderation--read-member "!r:s" "Kick member: ") "@b:s"))
      (let ((collection (nth 2 (car neoment-moderation-test--prompts))))
        (should (equal (neoment-moderation-test-candidates collection) '("@b:s")))
        (let ((annotate (alist-get 'annotation-function
                                   (cdr (funcall collection "" nil 'metadata)))))
          (should (string-search "Bob" (funcall annotate "@b:s"))))))
    (neoment-moderation-test-answering '(:choice "@me:s")
      (neoment-moderation--read-member "!r:s" "Set: " t)
      (should (member "@me:s" (neoment-moderation-test-candidates
                               (nth 2 (car neoment-moderation-test--prompts))))))))

(ert-deftest neoment-moderation-read-user-candidates ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (let ((other (neoment-get-room "!o:s")))
      (puthash "@c:s" t (neoment-room-members other))
      (puthash "@b:s" t (neoment-room-members other)))
    ;; Known only from the global profile cache: not offered.
    (puthash "@d:s" '("Dan" . 1) (neoment-client-display-names neoment--client))
    (neoment-moderation-test-answering '(:choice " @c:s ")
      (should (equal (neoment-moderation--read-user "!r:s") "@c:s"))
      (should (equal (sort (neoment-moderation-test-candidates
                            (nth 2 (car neoment-moderation-test--prompts)))
                           #'string<)
                     '("@c:s"))))))

;;;; Candidates never fetch profiles

(defvar neoment-moderation-test--fetched nil
  "User ids passed to the recording profile fetch function.")

(defmacro neoment-moderation-test-recording-fetch (&rest body)
  "Run BODY recording profile fetches in `neoment-moderation-test--fetched'."
  (declare (indent 0))
  `(let* ((neoment-moderation-test--fetched nil)
          (neoment-client-fetch-display-name-function
           (lambda (id) (push id neoment-moderation-test--fetched))))
     ,@body))

(defun neoment-moderation-test-annotate-all (collection)
  "Call the annotation function of COLLECTION on all its candidates.
Return the alist of (CANDIDATE . ANNOTATION)."
  (let ((annotate (alist-get 'annotation-function
                             (cdr (funcall collection "" nil 'metadata)))))
    (mapcar (lambda (id) (cons id (funcall annotate id)))
            (neoment-moderation-test-candidates collection))))

(ert-deftest neoment-moderation-known-display-name-fallbacks ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
      (puthash "@b:s" '("Global Bob" . 1) (neoment-client-display-names neoment--client))
      (puthash "@d:s" '("Dan" . 1) (neoment-client-display-names neoment--client))
      (should (equal (neoment-known-display-name "@b:s" "!r:s") "Bob"))
      (should (equal (neoment-known-display-name "@b:s") "Global Bob"))
      (should (equal (neoment-known-display-name "@d:s" "!r:s") "Dan"))
      (should (equal (neoment-known-display-name "@x:s" "!r:s") "@x:s"))
      (let ((neoment--client nil))
        (should (equal (neoment-known-display-name "@x:s" "!r:s") "@x:s")))
      (should-not neoment-moderation-test--fetched))))

(ert-deftest neoment-moderation-known-display-name-empty ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      ;; An empty room name falls back to the global name, and an empty
      ;; global name to the id.
      (neoment-test-set-member-name "!r:s" "@b:s" "")
      (puthash "@b:s" '("Global Bob" . 1) (neoment-client-display-names neoment--client))
      (puthash "@e:s" '("" . 1) (neoment-client-display-names neoment--client))
      (should (equal (neoment-known-display-name "@b:s" "!r:s") "Global Bob"))
      (should (equal (neoment-known-display-name "@e:s" "!r:s") "@e:s"))
      ;; An empty name neither sorts first nor gives a blank annotation.
      (let ((other (neoment-get-room "!o:s")))
        (dolist (id '("@a:s" "@e:s"))
          (puthash id t (neoment-room-members other))))
      (neoment-moderation-test-answering '(:choice "@a:s")
        (neoment-moderation--read-user "!r:s")
        (let ((collection (nth 2 (car neoment-moderation-test--prompts))))
          (should (equal (neoment-moderation-test-candidates collection)
                         '("@a:s" "@e:s")))
          (should (equal (neoment-moderation-test-annotate-all collection)
                         '(("@a:s" . "") ("@e:s" . ""))))))
      (should-not neoment-moderation-test--fetched))))

(ert-deftest neoment-moderation-named-sorts-without-fetching ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      (neoment-test-set-member-name "!r:s" "@z:s" "alice")
      (neoment-test-set-member-name "!r:s" "@y:s" "Alice")
      (should (equal (neoment-moderation--named
                      (neoment-moderation--in-room
                       "!r:s" '("@c:s" "@z:s" "@b:s" "@y:s")))
                     '(("@b:s" . "@b:s") ("@c:s" . "@c:s")
                       ("@y:s" . "Alice") ("@z:s" . "alice"))))
      (should-not neoment-moderation-test--fetched))))

(ert-deftest neoment-moderation-read-member-does-not-fetch ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      (dolist (id '("@c:s" "@a:s" "@b:s"))
        (puthash id t (neoment-room-members room)))
      (neoment-moderation-test-answering '(:choice "@a:s")
        (should (equal (neoment-moderation--read-member "!r:s" "Kick member: ") "@a:s"))
        (let ((collection (nth 2 (car neoment-moderation-test--prompts))))
          (should (equal (neoment-moderation-test-candidates collection)
                         '("@a:s" "@b:s" "@c:s")))
          (should (equal (neoment-moderation-test-annotate-all collection)
                         '(("@a:s" . "") ("@b:s" . "") ("@c:s" . ""))))))
      (should-not neoment-moderation-test--fetched))))

(ert-deftest neoment-moderation-read-banned-does-not-fetch ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      (puthash "@e:s" t (neoment-room-banned room))
      (puthash "@b:s" t (neoment-room-banned room))
      (neoment-moderation-test-answering
          (list :choice (lambda (_prompt collection)
                          (should (equal (neoment-moderation-test-candidates collection)
                                         '("@b:s" "@e:s")))
                          (neoment-moderation-test-annotate-all collection)
                          ""))
        (neoment-moderation--read-banned room "!r:s")
        (should (equal (neoment-moderation-test-prompted 'completing-read)
                       '("Unban user: "))))
      (should-not neoment-moderation-test--fetched))))

(ert-deftest neoment-moderation-invite-candidates-room-size ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      (let ((big (neoment-get-room "!big:s"))
            (dm (neoment-get-room "!dm:s"))
            (small (neoment-get-room "!small:s")))
        ;; A lazily loaded room of 51 members: only @x:s is loaded.
        (setf (neoment-room-joined-member-count big) 51)
        (puthash "@x:s" t (neoment-room-members big))
        (puthash "@me:s" t (neoment-room-members big))
        ;; Also a member of the small room, through which it is offered.
        (puthash "@s:s" t (neoment-room-members big))
        ;; A direct chat counted as large still contributes its members.
        (setf (neoment-room-is-direct dm) t)
        (setf (neoment-room-joined-member-count dm) 100)
        (puthash "@d:s" t (neoment-room-members dm))
        (setf (neoment-room-joined-member-count small) 3)
        (puthash "@s:s" t (neoment-room-members small))
        (puthash "@me:s" t (neoment-room-members small)))
      (puthash "@p:s" '("Pat" . 1) (neoment-client-display-names neoment--client))
      (should (equal (mapcar #'car (neoment-moderation--invite-candidates "!r:s"))
                     '("@d:s" "@s:s")))
      ;; A candidate named only by its global profile name is annotated
      ;; with it.
      (puthash "@s:s" '("Sam" . 1) (neoment-client-display-names neoment--client))
      (neoment-moderation-test-answering '(:choice "@s:s")
        (neoment-moderation--read-user "!r:s")
        (let ((collection (nth 2 (car neoment-moderation-test--prompts))))
          (should (equal (neoment-moderation-test-annotate-all collection)
                         '(("@d:s" . "") ("@s:s" . "  Sam"))))))
      (should-not neoment-moderation-test--fetched))))

(ert-deftest neoment-moderation-invite-candidates-limit-counts-loaded ()
  (neoment-moderation-test
    (let ((r (neoment-get-room "!o:s")))
      (dotimes (i 51)
        (puthash (format "@u%d:s" i) t (neoment-room-members r))))
    (should-not (neoment-moderation--invite-candidates "!r:s"))))

(ert-deftest neoment-moderation-invite-candidates-named-from-source-room ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      (let ((dev2 (neoment-get-room "!dev2:s"))
            (team (neoment-get-room "!team:s")))
        (setf (neoment-room-name dev2) "Dev2")
        (setf (neoment-room-name team) "Team")
        (puthash "@c:s" t (neoment-room-members dev2))
        (puthash "@b:s" t (neoment-room-members dev2))
        (puthash "@c:s" t (neoment-room-members team)))
      (neoment-test-set-member-name "!team:s" "@c:s" "Carol")
      (neoment-test-set-member-name "!r:s" "@b:s" "Zed")
      ;; @b:s is named only in the target room, where it is not joined,
      ;; so it is not named from there.
      (should (equal (neoment-moderation--invite-candidates "!r:s")
                     '(("@b:s" . "@b:s") ("@c:s" . "Carol"))))
      (neoment-test-set-member-name "!dev2:s" "@b:s" "Ann")
      (neoment-moderation-test-answering '(:choice "@c:s")
        (should (equal (neoment-moderation--read-user "!r:s") "@c:s"))
        (let ((collection (nth 2 (car neoment-moderation-test--prompts))))
          (should (equal (neoment-moderation-test-candidates collection)
                         '("@b:s" "@c:s")))
          (should (equal (neoment-moderation-test-annotate-all collection)
                         '(("@b:s" . "  Ann") ("@c:s" . "  Carol"))))))
      (should-not neoment-moderation-test--fetched))))

(ert-deftest neoment-moderation-read-user-does-not-fetch ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      (let ((other (neoment-get-room "!o:s")))
        (dolist (id '("@c:s" "@a:s" "@b:s"))
          (puthash id t (neoment-room-members other))))
      (neoment-moderation-test-answering '(:choice "@a:s")
        (should (equal (neoment-moderation--read-user "!r:s") "@a:s"))
        (let ((collection (nth 2 (car neoment-moderation-test--prompts))))
          (should (equal (neoment-moderation-test-candidates collection)
                         '("@a:s" "@b:s" "@c:s")))
          (neoment-moderation-test-annotate-all collection)))
      (should-not neoment-moderation-test--fetched))))

(ert-deftest neoment-moderation-ensure-joined ()
  (neoment-moderation-test
    (should (eq (neoment-moderation--ensure-joined "!r:s") room))
    (should-not (neoment-moderation--ensure-joined "!invite:s"))
    (should (neoment-test-message-p "Only available in joined rooms"))))

;;;; Members fetch

(defun neoment-moderation-test-members-answer (req)
  "Answer the `/members' request REQ for its `membership' query.
The room has the banned user @b:s and the invited user @c:s, Carol,
whose name a newer live event may have changed."
  (pcase (alist-get 'membership (plist-get req :query))
    ("ban" '(:ok ((chunk . (((type . "m.room.member") (state_key . "@b:s")
                             (content . ((membership . "ban")))))))))
    ("invite" '(:ok ((chunk . (((type . "m.room.member") (state_key . "@c:s")
                                (content . ((membership . "invite")
                                            (displayname . "Carol")))))))))
    (_ '(:ok ((chunk))))))

(ert-deftest neoment-moderation-fetch-members-fills-sets ()
  (neoment-moderation-test
    (neoment-room-set-membership room "@old:s" "ban")
    (neoment-room-set-membership room "@gone:s" "invite")
    (let ((calls 0))
      (neoment-test-with-http #'neoment-moderation-test-members-answer
        (neoment-moderation-fetch-members "!r:s" (lambda (_) (cl-incf calls)))
        ;; Only the invited and banned users are asked for.
        (should (equal (mapcar (lambda (r) (plist-get r :query)) neoment-test--requests)
                       '(((membership . "invite")) ((membership . "ban"))))))
      (should (= calls 1)))
    (should (equal (neoment-room-banned-list room) '("@b:s")))
    (should (equal (neoment-room-invited-list room) '("@c:s")))
    (should (equal (neoment-display-name "@c:s" "!r:s") "Carol"))))

(ert-deftest neoment-moderation-fetch-members-keeps-newer-name ()
  (neoment-moderation-test
    (neoment-room-set-member-name room "@c:s" "Live Carol" (+ (neoment--now-ms) 100000))
    (neoment-test-with-http #'neoment-moderation-test-members-answer
      (neoment-moderation-fetch-members "!r:s"))
    (should (equal (neoment-display-name "@c:s" "!r:s") "Live Carol"))))

(ert-deftest neoment-moderation-fetch-members-adds-no-joined-member ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (_) '(:ok ((chunk . (((state_key . "@j:s")
                                      (content . ((membership . "join")))))))))
      (neoment-moderation-fetch-members "!r:s"))
    (should-not (neoment-room-is-member-p "!r:s" "@j:s"))))

(ert-deftest neoment-moderation-fetch-members-keeps-live-changes ()
  ;; Live events applied while the request was in flight win over the
  ;; older snapshot: @b:s, banned in the snapshot, was unbanned, and
  ;; @c:s, invited in the snapshot, banned.
  (neoment-moderation-test
    (let (callbacks)
      (neoment-test-with-http
          (lambda (req) (push (cons req (plist-get req :callback)) callbacks) 'pending)
        (neoment-moderation-fetch-members "!r:s"))
      (neoment-events-handle room (neoment-moderation-test-member "@b:s" "leave"))
      (neoment-events-handle room (neoment-moderation-test-member "@c:s" "ban"))
      (dolist (entry callbacks)
        (funcall (cdr entry)
                 (neoment-moderation-test-members-answer (car entry)))))
    (should-not (neoment-room-membership room "@b:s"))
    (should (equal (neoment-room-membership room "@c:s") "ban"))
    ;; A live change before the request started does not shield a user.
    (neoment-events-handle room (neoment-moderation-test-member "@c:s" "leave"))
    (puthash "@c:s" 0 (neoment-room-membership-times room))
    (neoment-test-with-http #'neoment-moderation-test-members-answer
      (neoment-moderation-fetch-members "!r:s"))
    (should (equal (neoment-room-membership room "@c:s") "invite"))))

(ert-deftest neoment-moderation-fetch-members-failure-calls-back ()
  (neoment-moderation-test
    (neoment-room-set-membership room "@b:s" "ban")
    (let (called)
      (neoment-test-with-http (lambda (_) '(:error (:status 500)))
        (neoment-moderation-fetch-members "!r:s" (lambda (r) (setq called r))))
      (should (plist-get called :error)))
    (should (equal (neoment-room-banned-list room) '("@b:s")))))

;;;; Membership commands

(ert-deftest neoment-moderation-invite-known-user ()
  (neoment-moderation-test
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-answering '(:choice "@c:s")
        (neoment-moderation-invite "!r:s"))
      (should (equal (plist-get (car neoment-test--requests) :url)
                     (neoment-moderation-test-url "invite")))
      (should (equal (plist-get (car neoment-test--requests) :json)
                     '((user_id . "@c:s")))))
    (should (neoment-test-message-p "Invited @c:s to Dev"))))

(defun neoment-moderation-test-directory (results &optional limited)
  "Return a handler answering user directory searches with RESULTS.
RESULTS is a list of (ID . NAME) or an error plist (:error ...);
LIMITED non-nil answers `limited' true.  Other requests succeed."
  (lambda (args)
    (if (string-search "/user_directory/search" (plist-get args :url))
        (if (eq (car-safe results) :error)
            results
          (list :ok `((limited . ,(if limited t :false))
                      (results . ,(mapcar (lambda (r)
                                            `((user_id . ,(car r))
                                              (display_name . ,(cdr r))))
                                          results)))))
      '(:ok ((event_id . "$e"))))))

(defun neoment-moderation-test-answers-in-turn (&rest answers)
  "Return a `completing-read' answer function giving ANSWERS in turn."
  (lambda (&rest _) (pop answers)))

(defun neoment-moderation-test-searches ()
  "Return the search terms of the captured user directory searches."
  (mapcar (lambda (r) (alist-get 'search_term (plist-get r :json)))
          (neoment-test-requests-to "/user_directory/search")))

(ert-deftest neoment-moderation-invite-invalid-id ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-directory '(("@carol:s" . "Carol")))
      (neoment-moderation-test-answering
          `(:choice ,(neoment-moderation-test-answers-in-turn "carol" "dave"))
        (neoment-moderation-invite "!r:s"))
      (should (neoment-test-message-p "Not a user id: dave"))
      (should-not (neoment-test-requests-to "/invite")))))

(ert-deftest neoment-moderation-invite-by-name ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      (neoment-test-with-http (neoment-moderation-test-directory '(("@carol:s" . "Carol")))
        (neoment-moderation-test-answering
            `(:choice ,(neoment-moderation-test-answers-in-turn "carol" "@carol:s"))
          (neoment-moderation-invite "!r:s")
          (should (equal (neoment-moderation-test-prompted 'completing-read)
                         '("Invite user: " "Invite user: ")))
          (let ((collection (nth 2 (car neoment-moderation-test--prompts))))
            (should (equal (neoment-moderation-test-annotate-all collection)
                           '(("@carol:s" . "  Carol"))))))
        (should (equal (neoment-moderation-test-searches) '("carol")))
        (should (equal (mapcar (lambda (r) (plist-get r :url)) neoment-test--requests)
                       (list "https://hs.example/_matrix/client/v3/user_directory/search"
                             (neoment-moderation-test-url "invite"))))
        (should (equal (plist-get (car (last neoment-test--requests)) :json)
                       '((user_id . "@carol:s")))))
      (should (neoment-test-message-p "Searching users for \"carol\"..."))
      (should-not (seq-some (lambda (m) (string-search "Not a user id" m))
                            neoment-test--messages))
      (should-not neoment-moderation-test--fetched))))

;; Spec scenario "Typed id at the results prompt".
(ert-deftest neoment-moderation-invite-typed-id-at-results-prompt ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-directory '(("@carol:s" . "Carol")))
      (neoment-moderation-test-answering
          `(:choice ,(neoment-moderation-test-answers-in-turn "carol" "@other:t"))
        (neoment-moderation-invite "!r:s"))
      (should (equal (neoment-moderation-test-searches) '("carol")))
      (let ((invites (neoment-test-requests-to "/invite")))
        (should (= (length invites) 1))
        (should (equal (plist-get (car invites) :url)
                       (neoment-moderation-test-url "invite")))
        (should (eq (plist-get (car invites) :method) 'post))
        (should (equal (plist-get (car invites) :json)
                       '((user_id . "@other:t"))))))))

(ert-deftest neoment-moderation-invite-partial-id-searched ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-directory nil)
      (neoment-moderation-test-answering '(:choice " @carol ")
        (neoment-moderation-invite "!r:s"))
      (should (equal (neoment-moderation-test-searches) '("carol")))
      (should (neoment-test-message-p "No users found for \"carol\""))
      (should-not (neoment-test-requests-to "/invite")))))

(ert-deftest neoment-moderation-invite-full-id-not-searched ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-directory nil)
      (neoment-moderation-test-answering '(:choice "@x:s")
        (neoment-moderation-invite "!r:s"))
      (should-not (neoment-moderation-test-searches))
      (should (neoment-test-requests-to "/invite")))))

(ert-deftest neoment-moderation-invite-search-excludes-members ()
  (neoment-moderation-test
    (puthash "@bob:s" t (neoment-room-members room))
    (neoment-test-with-http (neoment-moderation-test-directory
                             '(("@bob:s" . "Bob") ("@bobby:s" . "Bobby")))
      (neoment-moderation-test-answering
          `(:choice ,(neoment-moderation-test-answers-in-turn "bob" ""))
        (neoment-moderation-invite "!r:s")
        (should (equal (neoment-moderation-test-candidates
                        (nth 2 (car neoment-moderation-test--prompts)))
                       '("@bobby:s"))))
      ;; The blank answer at the results prompt sends nothing.
      (should-not (neoment-test-requests-to "/invite")))))

(ert-deftest neoment-moderation-invite-blank-answer ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '(:choice "   ")
      (neoment-moderation-invite "!r:s"))
    (should-not neoment-test--requests)
    (should-not neoment-test--messages)))

(ert-deftest neoment-moderation-invite-lone-at ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '(:choice "@")
      (neoment-moderation-invite "!r:s"))
    (should (neoment-test-message-p "Not a user id: @"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-invite-passed-name-not-searched ()
  (neoment-moderation-test
    (neoment-moderation-invite "!r:s" "carol")
    (should (neoment-test-message-p "Not a user id: carol"))
    (should-not neoment-test--requests)))

;;;; User directory

(ert-deftest neoment-moderation-api-search-users ()
  (neoment-moderation-test
    (let (got)
      (neoment-test-with-http (lambda (_) '(:ok ((results))))
        (neoment-api-search-users :term "carol" :callback (lambda (r) (push r got)))
        (let ((req (car neoment-test--requests)))
          (should (eq (plist-get req :method) 'post))
          (should (equal (plist-get req :url)
                         "https://hs.example/_matrix/client/v3/user_directory/search"))
          (should (equal (neoment-json-encode (plist-get req :json))
                         "{\"search_term\":\"carol\",\"limit\":20}"))))
      (neoment-test-with-http (lambda (_) '(:error (:status 500)))
        (neoment-api-search-users :term "carol" :callback (lambda (r) (push r got))))
      (should (equal got '((:error (:status 500)) (:ok ((results)))))))))

(ert-deftest neoment-moderation-remember-display-name ()
  (neoment-moderation-test
    (let ((names (neoment-client-display-names neoment--client)))
      (should (neoment-remember-display-name "@z:s" "Zed"))
      (should (equal (gethash "@z:s" names) '("Zed" . 0)))
      ;; A known name, even fetched at timestamp 0, is kept.
      (puthash "@k:s" '("Zack" . 0) names)
      (should-not (neoment-remember-display-name "@k:s" "Zed"))
      (should (equal (gethash "@k:s" names) '("Zack" . 0)))
      ;; So is a cached "no name".
      (puthash "@n:s" '(nil . 0) names)
      (should-not (neoment-remember-display-name "@n:s" "Zed"))
      (should (equal (gethash "@n:s" names) '(nil . 0)))
      (should-not (neoment-remember-display-name "@e:s" ""))
      (should-not (neoment-remember-display-name "@e:s" 42))
      (should-not (gethash "@e:s" names)))
    (let ((neoment--client nil))
      (should-not (neoment-remember-display-name "@z:s" "Zed")))))

(ert-deftest neoment-moderation-directory-candidates ()
  (neoment-moderation-test
    (let ((response (neoment-json-decode
                     (concat "{\"limited\": false, \"results\": ["
                             "{\"user_id\": \"@z:s\", \"display_name\": \"Zed\"},"
                             "{\"user_id\": \"@me:s\", \"display_name\": \"Me\"},"
                             "{\"user_id\": 42},"
                             "{\"user_id\": \"carol\"},"
                             "{\"user_id\": \"@a:s\", \"display_name\": \"\"},"
                             "{\"user_id\": \"@z:s\", \"display_name\": \"Zed2\"},"
                             "{\"user_id\": \"@b:s\", \"display_name\": 7},"
                             "{\"user_id\": \"@x:s\", \"display_name\": \"X\"}]}"))))
      (should (equal (neoment-moderation--directory-candidates response)
                     '(("@z:s" . "Zed") ("@a:s") ("@b:s") ("@x:s" . "X"))))
      (should (equal (neoment-moderation--directory-candidates
                      response (lambda (id) (equal id "@x:s")))
                     '(("@z:s" . "Zed") ("@a:s") ("@b:s"))))
      (should-not (neoment-moderation--directory-candidates '((results . "nope"))))
      (should-not (neoment-moderation--directory-candidates nil)))))

(ert-deftest neoment-moderation-directory-candidates-results-object ()
  ;; A `results' that is a JSON object, not an array, yields no user.
  (neoment-moderation-test
    (should-not (neoment-moderation--directory-candidates
                 (neoment-json-decode
                  (concat "{\"results\": {\"user_id\": \"@a:s\","
                          " \"display_name\": \"A\"}}"))))))

(ert-deftest neoment-moderation-directory-candidates-skips-non-objects ()
  ;; A result that is not a JSON object is skipped, not an error.
  (neoment-moderation-test
    (should (equal (neoment-moderation--directory-candidates
                    (neoment-json-decode
                     (concat "{\"results\": [\"@s:s\","
                             " {\"user_id\": \"@a:s\", \"display_name\": \"A\"}]}")))
                   '(("@a:s" . "A"))))))

(ert-deftest neoment-moderation-search-term ()
  (should (equal (neoment-moderation--search-term "carol") "carol"))
  (should (equal (neoment-moderation--search-term " @carol ") "carol"))
  (should-not (neoment-moderation--search-term "@"))
  (should-not (neoment-moderation--search-term ""))
  (should-not (neoment-moderation--search-term nil)))

(defvar neoment-moderation-test--picked nil
  "What the callbacks of `neoment-moderation-search-user' received.")

(defun neoment-moderation-test-search (term &rest args)
  "Run `neoment-moderation-search-user' for TERM recording its callbacks.
ARGS are :exclude, :miss (non-nil passes ON-MISS) and :blank (non-nil
passes ON-BLANK).  The callbacks push (pick ID), (miss MESSAGE) and
\(blank) to `neoment-moderation-test--picked'."
  (neoment-moderation-search-user
   term "Invite user" (plist-get args :exclude)
   (lambda (id) (push (list 'pick id) neoment-moderation-test--picked))
   (and (plist-get args :miss)
        (lambda (msg) (push (list 'miss msg) neoment-moderation-test--picked)))
   (and (plist-get args :blank)
        (lambda () (push (list 'blank) neoment-moderation-test--picked)))))

(ert-deftest neoment-moderation-search-user-prompt ()
  (neoment-moderation-test
    (neoment-moderation-test-recording-fetch
      (let ((neoment-moderation-test--picked nil)
            (changed nil))
        (add-hook 'neoment-client-room-changed-functions (lambda (id) (push (list id) changed)))
        (puthash "@k:s" '("Zack" . 0) (neoment-client-display-names neoment--client))
        (neoment-test-with-http (neoment-moderation-test-directory
                                 '(("@z:s" . "Zed") ("@k:s" . "Kay") ("@a:s" . "")))
          (neoment-moderation-test-answering '(:choice "@z:s")
            (neoment-moderation-test-search "z")
            (should (equal (neoment-moderation-test-prompted 'completing-read)
                           '("Invite user: ")))
            (let ((collection (nth 2 (car neoment-moderation-test--prompts))))
              (should (equal (neoment-moderation-test-candidates collection)
                             '("@z:s" "@k:s" "@a:s")))
              (should (equal (neoment-moderation-test-annotate-all collection)
                             '(("@z:s" . "  Zed") ("@k:s" . "  Kay") ("@a:s" . "")))))))
        (should (neoment-test-message-p "Searching users for \"z\"..."))
        (should (equal neoment-moderation-test--picked '((pick "@z:s"))))
        ;; The unknown name is remembered, the known one kept.
        (should (equal (neoment-known-display-name "@z:s") "Zed"))
        (should (equal (neoment-known-display-name "@k:s") "Zack"))
        (should-not (gethash "@a:s" (neoment-client-display-names neoment--client)))
        (should (equal changed '((nil)))))
      (should-not neoment-moderation-test--fetched))))

(ert-deftest neoment-moderation-search-user-limited ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-directory '(("@z:s" . "Zed")) t)
      (neoment-moderation-test-answering '(:choice "@z:s")
        (neoment-moderation-test-search "z")
        (should (equal (neoment-moderation-test-prompted 'completing-read)
                       '("Invite user (more matches, refine the search): ")))))))

(ert-deftest neoment-moderation-search-user-misses ()
  (dolist (case `((nil "No users found for \"zzz\"")
                  ((("@me:s" . "Me") ("@x:s" . "X")) "No users found for \"zzz\"")
                  ((:error (:status 500)) "Failed to search users: HTTP 500")
                  ((:error (:status 429 :errcode "M_LIMIT_EXCEEDED"
                                    :error "Too many requests"))
                   "Failed to search users: Too many requests")))
    (neoment-moderation-test
      (let ((neoment-moderation-test--picked nil))
        (neoment-test-with-http (neoment-moderation-test-directory (car case))
          (neoment-moderation-test-answering '(:choice "@x:s")
            (neoment-moderation-test-search "zzz" :exclude (lambda (id) (equal id "@x:s")))
            (should-not (neoment-moderation-test-prompted 'completing-read))
            (should (neoment-test-message-p (cadr case)))
            (setq neoment-test--messages nil)
            ;; With ON-MISS, the message goes to it instead.
            (neoment-moderation-test-search "zzz" :miss t
                                            :exclude (lambda (id) (equal id "@x:s")))
            (should-not (neoment-moderation-test-prompted 'completing-read))
            (should-not (neoment-test-message-p (cadr case))))
          (should (= (length neoment-test--requests) 2)))
        (should (equal neoment-moderation-test--picked `((miss ,(cadr case)))))))))

(ert-deftest neoment-moderation-search-user-blank-and-quit ()
  (neoment-moderation-test
    (let ((neoment-moderation-test--picked nil))
      (neoment-test-with-http (neoment-moderation-test-directory '(("@z:s" . "Zed")))
        (neoment-moderation-test-answering '(:choice "  ")
          ;; Without ON-BLANK, a blank answer does nothing.
          (neoment-moderation-test-search "z")
          (should-not neoment-moderation-test--picked)
          (neoment-moderation-test-search "z" :blank t)
          (should (equal neoment-moderation-test--picked '((blank)))))
        (setq neoment-moderation-test--picked nil
              neoment-test--messages nil)
        (neoment-moderation-test-answering
            `(:choice ,(lambda (&rest _) (signal 'quit nil)))
          (neoment-moderation-test-search "z" :blank t :miss t)))
      (should-not neoment-moderation-test--picked)
      (should (equal neoment-test--messages '("[Neoment] Searching users for \"z\"..."))))))

(ert-deftest neoment-moderation-invite-already-member ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-moderation-test-answering '(:choice "@b:s")
      (neoment-moderation-invite "!r:s"))
    (should (neoment-test-message-p "@b:s is already in Dev"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-kick-confirmed ()
  (neoment-moderation-test
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-answering '(:yn t :string "")
        (neoment-moderation-kick "!r:s" "@b:s")
        (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                       '("Kick Bob (@b:s) from Dev? ")))
        (should (equal (neoment-moderation-test-prompted 'read-string)
                       '("Reason (optional): "))))
      (should (equal (plist-get (car neoment-test--requests) :url)
                     (neoment-moderation-test-url "kick")))
      (should (equal (plist-get (car neoment-test--requests) :json)
                     '((user_id . "@b:s")))))
    (should (neoment-test-message-p "Kicked Bob (@b:s) from Dev"))))

(ert-deftest neoment-moderation-kick-declined ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '(:yn nil)
      (neoment-moderation-kick "!r:s" "@b:s")
      (should-not (neoment-moderation-test-prompted 'read-string)))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-kick-revokes-invitation ()
  (neoment-moderation-test
    (neoment-room-set-membership room "@c:s" "invite")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-answering '(:yn t)
        (neoment-moderation-kick "!r:s" "@c:s")
        (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                       '("Revoke the invitation of @c:s to Dev? "))))
      (should (equal (plist-get (car neoment-test--requests) :url)
                     (neoment-moderation-test-url "kick"))))
    (should (neoment-test-message-p "Revoked the invitation of @c:s"))))

(ert-deftest neoment-moderation-kick-reads-member ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-moderation-test-answering '(:choice "@b:s" :yn nil)
      (neoment-moderation-kick "!r:s")
      (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                     '("Kick @b:s from Dev? "))))))

(ert-deftest neoment-moderation-ban-confirmed ()
  (neoment-moderation-test
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-answering '(:yn t :string "spam")
        (neoment-moderation-ban "!r:s" "@b:s")
        (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                       '("Ban @b:s from Dev? "))))
      (should (equal (plist-get (car neoment-test--requests) :url)
                     (neoment-moderation-test-url "ban")))
      (should (equal (plist-get (car neoment-test--requests) :json)
                     '((user_id . "@b:s") (reason . "spam")))))
    (should (neoment-test-message-p "Banned @b:s from Dev"))))

(ert-deftest neoment-moderation-unban-picks-banned-user ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (req)
          (if (eq (plist-get req :method) 'get)
              (neoment-moderation-test-members-answer req)
            '(:ok nil)))
      (neoment-moderation-test-answering
          (list :choice (lambda (_prompt collection)
                          (should (equal (neoment-moderation-test-candidates collection)
                                         '("@b:s")))
                          "@b:s"))
        (neoment-moderation-unban "!r:s")
        (should (equal (neoment-moderation-test-prompted 'completing-read)
                       '("Unban user: "))))
      (let ((post (car (neoment-moderation-test-posts))))
        (should (equal (plist-get post :url) (neoment-moderation-test-url "unban")))
        (should (equal (plist-get post :json) '((user_id . "@b:s"))))))
    (should (neoment-test-message-p "Unbanned @b:s in Dev"))))

(ert-deftest neoment-moderation-unban-nobody-banned ()
  (neoment-moderation-test
    (neoment-test-with-http (lambda (_) '(:ok ((chunk))))
      (neoment-moderation-test-answering '()
        (neoment-moderation-unban "!r:s")
        (should-not (neoment-moderation-test-prompted 'completing-read)))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "No banned users in Dev"))))

(ert-deftest neoment-moderation-unban-fetch-failure-uses-known ()
  (neoment-moderation-test
    (neoment-room-set-membership room "@b:s" "ban")
    (neoment-test-with-http
        (lambda (req) (if (eq (plist-get req :method) 'get) '(:error (:status 500)) '(:ok nil)))
      (neoment-moderation-test-answering '(:choice "@b:s")
        (neoment-moderation-unban "!r:s"))
      (should (equal (plist-get (car (neoment-moderation-test-posts)) :url)
                     (neoment-moderation-test-url "unban"))))))

(ert-deftest neoment-moderation-kick-self-refused ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '(:yn t)
      (neoment-moderation-kick "!r:s" "@me:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "You cannot kick yourself; leave the room instead"))
    (neoment-moderation-test-answering '(:yn t)
      (neoment-moderation-ban "!r:s" "@me:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "You cannot ban yourself"))))

(ert-deftest neoment-moderation-kick-and-ban-banned-user-refused ()
  ;; Kicking a banned user would unban them; banning again does nothing.
  (neoment-moderation-test
    (neoment-room-set-membership room "@b:s" "ban")
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (dolist (fn '(neoment-moderation-kick neoment-moderation-ban))
      (setq neoment-test--messages nil)
      (neoment-moderation-test-answering '(:yn t)
        (funcall fn "!r:s" "@b:s")
        (should-not neoment-moderation-test--prompts))
      (should (neoment-test-message-p
               "Bob (@b:s) is already banned from Dev; use unban")))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-refused-before-prompting ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (neoment-moderation-test-answering '(:yn t :choice "@b:s")
      (neoment-moderation-kick "!r:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "You need power level 50 to kick in Dev"))
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 50, \"@b:s\": 50}}")
    (neoment-moderation-test-answering '(:yn t)
      (neoment-moderation-ban "!r:s" "@b:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p
             "You cannot ban @b:s: their power level is not lower than yours"))
    (setf (neoment-room-creators room) '("@a:s"))
    (neoment-moderation-test-answering '(:yn t)
      (neoment-moderation-kick "!r:s" "@a:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p
             "You cannot kick @a:s: room creators have unlimited power"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-forbidden-kick-response ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN"
                              :error "You don't have permission to kick")))
      (neoment-moderation-test-answering '(:yn t)
        (neoment-moderation-kick "!r:s" "@b:s")))
    (should (neoment-test-message-p
             "Not allowed to kick @b:s in Dev: You don't have permission to kick"))))

(ert-deftest neoment-moderation-ban-network-error ()
  (neoment-moderation-test
    (neoment-test-with-http (lambda (_) '(:error (:error "Connection refused")))
      (neoment-moderation-test-answering '(:yn t)
        (neoment-moderation-ban "!r:s" "@b:s")))
    (should (neoment-test-message-p "Failed to ban @b:s: Connection refused"))))

;;;; Set power level

(defun neoment-moderation-test-levels-handler (json &optional put-result)
  "Return an HTTP handler answering GETs with the content JSON.
Other requests get PUT-RESULT, or success."
  (lambda (req)
    (if (eq (plist-get req :method) 'get)
        (if (stringp json) (list :ok (neoment-json-decode json)) json)
      (or put-result '(:ok ((event_id . "$e")))))))

(defun neoment-moderation-test-sent-content ()
  "Return the JSON string of the power levels content sent."
  (neoment-json-encode (plist-get (car (neoment-moderation-test-posts)) :json)))

(ert-deftest neoment-moderation-set-level-moderator ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering
          (list :choice (lambda (prompt collection)
                          (should (equal prompt "Power level for @b:s (now 0): "))
                          (should (equal collection '("Admin (100)" "Moderator (50)"
                                                      "Default (0)" "Custom...")))
                          "Moderator (50)"))
        (neoment-moderation-set-power-level "!r:s" "@b:s"))
      (let ((put (car (neoment-moderation-test-posts))))
        (should (eq (plist-get put :method) 'put))
        (should (equal (plist-get put :url)
                       (neoment-moderation-test-url "state" "m.room.power_levels" ""))))
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"users\":{\"@me:s\":100,\"@b:s\":50}}")))
    (should (neoment-test-message-p "Set the power level of @b:s to 50 in Dev"))
    (should (equal (neoment-room-member-level room "@b:s") 50))))

(ert-deftest neoment-moderation-set-level-custom ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering '(:choice "Custom..." :number 25)
        (neoment-moderation-set-power-level "!r:s" "@b:s")
        (should (equal (neoment-moderation-test-prompted 'read-number) '("Power level: "))))
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"users\":{\"@me:s\":100,\"@b:s\":25}}")))))

(ert-deftest neoment-moderation-set-level-unchanged ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering '(:choice "Default (0)")
        (neoment-moderation-set-power-level "!r:s" "@b:s"))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "@b:s already has power level 0"))))

(ert-deftest neoment-moderation-set-level-keeps-other-content ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"ban\": 75, \"users\": {\"@me:s\": 100}, \"notifications\": {\"room\": 50}}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)")
        (neoment-moderation-set-power-level "!r:s" "@b:s"))
      (should (equal (neoment-moderation-test-sent-content)
                     (neoment-json-encode
                      (neoment-json-decode
                       "{\"ban\": 75, \"users\": {\"@me:s\": 100, \"@b:s\": 50},
                         \"notifications\": {\"room\": 50}}")))))))

(ert-deftest neoment-moderation-set-level-back-to-default ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users_default\": 0, \"users\": {\"@me:s\": 100, \"@b:s\": 50}}")
      (neoment-moderation-test-answering '(:choice "Default (0)")
        (neoment-moderation-set-power-level "!r:s" "@b:s"))
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"users_default\":0,\"users\":{\"@me:s\":100}}")))))

(ert-deftest neoment-moderation-set-level-404 ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-levels-handler '(:error (:status 404)))
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-power-level "!r:s" "@b:s")
        (should-not (neoment-moderation-test-prompted 'completing-read)))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "Dev has no power levels to change"))))

(ert-deftest neoment-moderation-set-level-above-own ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 50}, \"events\": {\"m.room.power_levels\": 50}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-power-level "!r:s" "@b:s"))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "You cannot give a power level above your own (50)"))))

(ert-deftest neoment-moderation-set-level-uses-fetched-levels ()
  ;; The cache says admin; the server says the user is now 0.
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (neoment-test-with-http (neoment-moderation-test-levels-handler "{}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)")
        (neoment-moderation-set-power-level "!r:s" "@b:s")
        (should-not (neoment-moderation-test-prompted 'completing-read)))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p
             "You need power level 50 to change power levels in Dev"))))

(ert-deftest neoment-moderation-set-level-creator-target-refused ()
  (neoment-moderation-test
    (setf (neoment-room-creators room) '("@a:s"))
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-power-level "!r:s" "@a:s"))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p
             "You cannot change the power level of @a:s: room creators have unlimited power"))))

(ert-deftest neoment-moderation-set-level-lower-own-declined ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)" :yes nil)
        (neoment-moderation-set-power-level "!r:s" "@me:s")
        (should (equal (neoment-moderation-test-prompted 'yes-or-no-p)
                       '("Lower your own power level from 100 to 50? You will not be able to undo this. "))))
      (should-not (neoment-moderation-test-posts)))))

(ert-deftest neoment-moderation-set-level-equal-confirmed ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)" :yes t)
        (neoment-moderation-set-power-level "!r:s" "@b:s")
        (should (equal (neoment-moderation-test-prompted 'yes-or-no-p)
                       '("Give @b:s your own power level (100)? You will not be able to undo this. "))))
      (should (neoment-moderation-test-posts)))))

(ert-deftest neoment-moderation-set-level-creator-not-asked ()
  (neoment-moderation-test
    (setf (neoment-room-creators room) '("@me:s"))
    (neoment-test-with-http (neoment-moderation-test-levels-handler "{}")
      (neoment-moderation-test-answering '(:choice "Admin (100)" :yes nil)
        (neoment-moderation-set-power-level "!r:s" "@b:s")
        (should-not (neoment-moderation-test-prompted 'yes-or-no-p)))
      (should (neoment-moderation-test-posts)))))

(defmacro neoment-moderation-test-accepting-defaults (&rest body)
  "Run BODY answering `completing-read' and `read-number' with their defaults.
The arguments of the reads are in `reads', newest first, each
\(FN PROMPT DEFAULT); `yes-or-no-p' answers no."
  (declare (indent 0))
  `(let (reads)
     (cl-letf (((symbol-function 'completing-read)
                (lambda (prompt _collection &optional _pred _require _initial _hist def
                                &rest _)
                  (push (list 'completing-read prompt def) reads)
                  def))
               ((symbol-function 'read-number)
                (lambda (prompt &optional def &rest _)
                  (push (list 'read-number prompt def) reads)
                  def))
               ((symbol-function 'yes-or-no-p) #'ignore))
       ,@body)))

(ert-deftest neoment-moderation-set-level-current-as-default ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100, \"@b:s\": 50}}")
      (neoment-moderation-test-accepting-defaults
        (neoment-moderation-set-power-level "!r:s" "@b:s")
        (should (equal reads '((completing-read "Power level for @b:s (now 50): "
                                                "Moderator (50)")))))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "@b:s already has power level 50"))))

(ert-deftest neoment-moderation-set-level-custom-default ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100, \"@b:s\": 25}}")
      (neoment-moderation-test-accepting-defaults
        (neoment-moderation-set-power-level "!r:s" "@b:s")
        (should (equal (reverse reads)
                       '((completing-read "Power level for @b:s (now 25): " "Custom...")
                         (read-number "Power level: " 25)))))
      (should-not (neoment-moderation-test-posts)))))

(defmacro neoment-moderation-test-deferring (&rest body)
  "Run BODY collecting functions passed to `neoment--defer'.
They are in `deferred', oldest first, and do not run on their own."
  (declare (indent 0))
  `(let (deferred)
     (cl-letf (((symbol-function 'neoment--defer)
                (lambda (fn &rest args)
                  (setq deferred (append deferred
                                         (list (lambda () (apply fn args))))))))
       ,@body)))

(ert-deftest neoment-moderation-unban-prompt-deferred ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (req)
          (if (eq (plist-get req :method) 'get)
              (neoment-moderation-test-members-answer req)
            '(:ok nil)))
      (neoment-moderation-test-answering '(:choice "@b:s")
        (neoment-moderation-test-deferring
          (neoment-moderation-unban "!r:s")
          ;; Nothing is asked from the HTTP callback.
          (should-not neoment-moderation-test--prompts)
          (should (= (length deferred) 1))
          (funcall (car deferred)))
        (should (equal (neoment-moderation-test-prompted 'completing-read)
                       '("Unban user: "))))
      (should (equal (plist-get (car (neoment-moderation-test-posts)) :url)
                     (neoment-moderation-test-url "unban"))))))

(ert-deftest neoment-moderation-unban-prompt-quit-cancels ()
  (neoment-moderation-test
    (neoment-test-with-http #'neoment-moderation-test-members-answer
      (neoment-moderation-test-deferring
        (neoment-moderation-unban "!r:s")
        (cl-letf (((symbol-function 'completing-read)
                   (lambda (&rest _) (signal 'quit nil))))
          (funcall (car deferred))))
      (should-not (neoment-moderation-test-posts)))
    (should-not neoment-test--messages)))

(ert-deftest neoment-moderation-unban-prompt-error-shown ()
  (neoment-moderation-test
    (neoment-test-with-http #'neoment-moderation-test-members-answer
      (neoment-moderation-test-deferring
        (neoment-moderation-unban "!r:s")
        (cl-letf (((symbol-function 'completing-read)
                   (lambda (&rest _) (error "Minibuffer busy"))))
          (funcall (car deferred))))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "Minibuffer busy"))))

(ert-deftest neoment-moderation-set-level-prompt-deferred ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)")
        (neoment-moderation-test-deferring
          (neoment-moderation-set-power-level "!r:s" "@b:s")
          (should-not neoment-moderation-test--prompts)
          (should (= (length deferred) 1))
          (funcall (car deferred)))
        (should (neoment-moderation-test-prompted 'completing-read)))
      (should (neoment-moderation-test-posts)))))

(ert-deftest neoment-moderation-set-level-prompt-quit-cancels ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-deferring
        (neoment-moderation-set-power-level "!r:s" "@b:s")
        (dolist (quit-in '(completing-read read-number yes-or-no-p))
          (cl-letf (((symbol-function 'completing-read)
                     (lambda (prompt &rest _)
                       (if (eq quit-in 'completing-read)
                           (signal 'quit nil)
                         (if (string-prefix-p "Power level for" prompt)
                             (if (eq quit-in 'read-number) "Custom..." "Admin (100)")
                           nil))))
                    ((symbol-function 'read-number)
                     (lambda (&rest _) (signal 'quit nil)))
                    ((symbol-function 'yes-or-no-p)
                     (lambda (&rest _) (signal 'quit nil))))
            (funcall (car deferred)))))
      (should-not (neoment-moderation-test-posts)))
    (should-not neoment-test--messages)))

;;;; Room name and topic

(ert-deftest neoment-moderation-rename-room ()
  (neoment-moderation-test
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-answering '(:string "Ops")
        (neoment-moderation-set-name "!r:s")
        (should (equal (car neoment-moderation-test--prompts)
                       '(read-string "Room name: " "Dev"))))
      (let ((req (car neoment-test--requests)))
        (should (eq (plist-get req :method) 'put))
        (should (equal (plist-get req :url)
                       (neoment-moderation-test-url "state" "m.room.name" "")))
        (should (equal (plist-get req :json) '((name . "Ops"))))))
    (should (neoment-test-message-p "Room name changed"))))

(ert-deftest neoment-moderation-rename-without-explicit-name ()
  (neoment-moderation-test
    (setf (neoment-room-name room) "!r:s")
    (neoment-moderation-test-answering '(:string "")
      (neoment-moderation-set-name "!r:s")
      (should (equal (car neoment-moderation-test--prompts)
                     '(read-string "Room name: " ""))))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-topic-unchanged-sends-nothing ()
  (neoment-moderation-test
    (setf (neoment-room-topic room) "Talk")
    (neoment-moderation-test-answering '(:string "Talk")
      (neoment-moderation-set-topic "!r:s"))
    (should-not neoment-test--requests)
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-answering '(:string "New")
        (neoment-moderation-set-topic "!r:s"))
      (should (equal (plist-get (car neoment-test--requests) :json) '((topic . "New")))))
    (should (neoment-test-message-p "Room topic changed"))))

(ert-deftest neoment-moderation-topic-not-allowed ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"events\": {\"m.room.topic\": 50}}")
    (neoment-moderation-test-answering '(:string "x")
      (neoment-moderation-set-topic "!r:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "You need power level 50 to change the topic in Dev"))))

;;;; Room avatar

(defun neoment-moderation-test-png (file size)
  "Write a SIZE-byte file starting with the PNG signature to FILE."
  (let ((coding-system-for-write 'binary))
    (with-temp-file file
      (set-buffer-multibyte nil)
      (insert "\x89PNG\r\n\x1a\n")
      (insert (make-string (- size 8) ?a))))
  file)

(defun neoment-moderation-test-avatar-handler (&optional upload-result)
  "Return an HTTP handler answering the upload with UPLOAD-RESULT.
By default the upload answers mxc://s/new; other requests succeed."
  (lambda (req)
    (if (string-search "/upload" (plist-get req :url))
        (or upload-result '(:ok ((content_uri . "mxc://s/new"))))
      '(:ok ((event_id . "$e"))))))

(defun neoment-moderation-test-avatar-put ()
  "Return the captured `m.room.avatar' request, or nil."
  (seq-find (lambda (r) (equal (plist-get r :url)
                               (neoment-moderation-test-url "state" "m.room.avatar" "")))
            neoment-test--requests))

(defmacro neoment-moderation-test-with-file (var name &rest body)
  "Run BODY with VAR bound to the file NAME in a temporary directory."
  (declare (indent 2))
  `(let* ((dir (make-temp-file "neoment-avatar-test" t))
          (,var (expand-file-name ,name dir)))
     (unwind-protect (progn ,@body)
       (delete-directory dir t))))

(ert-deftest neoment-moderation-set-png-avatar ()
  (neoment-moderation-test
    (neoment-moderation-test-with-file file "cat.png"
      (neoment-moderation-test-png file 2048)
      (neoment-test-with-http (neoment-moderation-test-avatar-handler)
        (let (prompt)
          (cl-letf (((symbol-function 'read-file-name)
                     (lambda (p &optional _dir _default mustmatch &rest _)
                       (setq prompt (list p mustmatch))
                       file))
                    ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                    ((symbol-function 'create-image) (lambda (&rest _) 'image))
                    ((symbol-function 'image-size) (lambda (&rest _) '(64 . 48))))
            (neoment-moderation-set-avatar "!r:s"))
          (should (equal prompt '("Avatar image: " t))))
        (let ((upload (car neoment-test--requests)))
          (should (string-search "/_matrix/media/v3/upload" (plist-get upload :url)))
          (should (equal (plist-get upload :content-type) "image/png")))
        (let ((put (neoment-moderation-test-avatar-put)))
          (should (eq (plist-get put :method) 'put))
          (should (equal (plist-get put :json)
                         '((url . "mxc://s/new")
                           (info . ((mimetype . "image/png") (size . 2048)
                                    (w . 64) (h . 48))))))
          (should (equal (neoment-json-encode (plist-get put :json))
                         (concat "{\"url\":\"mxc://s/new\",\"info\":{\"mimetype\":"
                                 "\"image/png\",\"size\":2048,\"w\":64,\"h\":48}}")))))
      (should (neoment-test-message-p "Room avatar changed"))
      (should (equal (neoment-room-avatar-url room) "mxc://s/new")))))

(ert-deftest neoment-moderation-set-avatar-size-unknown ()
  (neoment-moderation-test
    (neoment-moderation-test-with-file file "cat.png"
      (neoment-moderation-test-png file 100)
      (neoment-test-with-http (neoment-moderation-test-avatar-handler)
        (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file))
                  ((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
          (neoment-moderation-set-avatar "!r:s"))
        (should (equal (alist-get 'info (plist-get (neoment-moderation-test-avatar-put) :json))
                       '((mimetype . "image/png") (size . 100))))))))

(ert-deftest neoment-moderation-set-avatar-not-an-image ()
  (neoment-moderation-test
    (neoment-moderation-test-with-file file "notes.txt"
      (write-region "just some notes\n" nil file)
      (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file))
                ((symbol-function 'neoment-media--file-tool-mimetype)
                 (lambda (_) "text/plain")))
        (neoment-moderation-set-avatar "!r:s"))
      (should (neoment-test-message-p "Not an image: notes.txt"))
      (should-not neoment-test--requests))))

(ert-deftest neoment-moderation-set-avatar-missing-file ()
  (neoment-moderation-test
    (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) "/nonexistent/x.png")))
      (neoment-moderation-set-avatar "!r:s"))
    (should (neoment-test-message-p "File does not exist: /nonexistent/x.png"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-set-avatar-too-large ()
  (neoment-moderation-test
    (neoment-moderation-test-with-file file "big.png"
      (neoment-moderation-test-png file 100)
      (neoment-test-with-http
          (neoment-moderation-test-avatar-handler
           '(:error (:status 413 :errcode "M_TOO_LARGE" :error "File too large")))
        (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file)))
          (neoment-moderation-set-avatar "!r:s"))
        (should-not (neoment-moderation-test-avatar-put)))
      (should (neoment-test-message-p "Failed to upload the avatar: File too large"))
      (should (eq (neoment-test-message-level
                   "[Neoment] Failed to upload the avatar: File too large")
                  'error))
      (should-not (neoment-room-avatar-url room)))))

(ert-deftest neoment-moderation-set-avatar-forbidden-state ()
  (neoment-moderation-test
    (neoment-moderation-test-with-file file "cat.png"
      (neoment-moderation-test-png file 100)
      (neoment-test-with-http
          (lambda (req)
            (if (string-search "/upload" (plist-get req :url))
                '(:ok ((content_uri . "mxc://s/new")))
              '(:error (:status 403 :errcode "M_FORBIDDEN" :error "no"))))
        (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file)))
          (neoment-moderation-set-avatar "!r:s")))
      (should (neoment-test-message-p "Not allowed to change the avatar in Dev: no"))
      (should-not (neoment-room-avatar-url room)))))

(ert-deftest neoment-moderation-avatar-level-too-low ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"events\": {\"m.room.avatar\": 50}}")
    (setf (neoment-room-avatar-url room) "mxc://s/old")
    (let ((asked nil))
      (cl-letf (((symbol-function 'read-file-name)
                 (lambda (&rest _) (setq asked t) "/tmp/x"))
                ((symbol-function 'neoment-media-clipboard-png)
                 (lambda (&rest _) (setq asked t) nil)))
        (neoment-moderation-test-answering '(:yn t)
          (neoment-moderation-set-avatar "!r:s")
          (neoment-moderation-set-avatar-from-clipboard "!r:s")
          (neoment-moderation-remove-avatar "!r:s")
          (should-not neoment-moderation-test--prompts)))
      (should-not asked))
    (should (equal (length (seq-filter
                            (lambda (m)
                              (equal m "[Neoment] You need power level 50 to change the avatar in Dev"))
                            neoment-test--messages))
                   3))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-set-avatar-from-clipboard ()
  (neoment-moderation-test
    (let (clip-file)
      (neoment-test-with-http
          (lambda (req)
            (if (string-search "/upload" (plist-get req :url))
                (progn
                  ;; The file still exists while uploading.
                  (should (file-exists-p clip-file))
                  '(:ok ((content_uri . "mxc://s/clip"))))
              '(:ok ((event_id . "$e")))))
        (cl-letf (((symbol-function 'neoment-media-clipboard-png)
                   (lambda (file)
                     (setq clip-file file)
                     (neoment-moderation-test-png file 50)
                     nil)))
          (neoment-moderation-set-avatar-from-clipboard "!r:s"))
        (should (string-suffix-p ".png" clip-file))
        (should (equal (alist-get 'url (plist-get (neoment-moderation-test-avatar-put) :json))
                       "mxc://s/clip")))
      (should-not (file-exists-p clip-file))
      (should (equal (neoment-room-avatar-url room) "mxc://s/clip"))
      (should (neoment-test-message-p "Room avatar changed")))))

(ert-deftest neoment-moderation-set-avatar-from-clipboard-without-image ()
  (neoment-moderation-test
    (let (clip-file)
      (cl-letf (((symbol-function 'neoment-media-clipboard-png)
                 (lambda (file) (setq clip-file file) "No image found in clipboard")))
        (neoment-moderation-set-avatar-from-clipboard "!r:s"))
      (should (neoment-test-message-p "No image found in clipboard"))
      (should-not (file-exists-p clip-file))
      (should-not neoment-test--requests))))

(ert-deftest neoment-moderation-remove-avatar-confirmed ()
  (neoment-moderation-test
    (setf (neoment-room-avatar-url room) "mxc://s/old")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-answering '(:yn t)
        (neoment-moderation-remove-avatar "!r:s")
        (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                       '("Remove the avatar of Dev? "))))
      (let ((put (neoment-moderation-test-avatar-put)))
        (should (eq (plist-get put :method) 'put))
        (should (null (plist-get put :json)))
        (should (equal (neoment-json-encode (plist-get put :json)) "{}"))))
    (should (neoment-test-message-p "Room avatar removed"))
    (should-not (neoment-room-avatar-url room))))

(ert-deftest neoment-moderation-remove-avatar-declined ()
  (neoment-moderation-test
    (setf (neoment-room-avatar-url room) "mxc://s/old")
    (neoment-moderation-test-answering '(:yn nil)
      (neoment-moderation-remove-avatar "!r:s"))
    (should-not neoment-test--requests)
    (should (equal (neoment-room-avatar-url room) "mxc://s/old"))))

(ert-deftest neoment-moderation-remove-avatar-without-avatar ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '(:yn t)
      (neoment-moderation-remove-avatar "!r:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "Dev has no avatar"))
    (should-not neoment-test--requests)))

;;;; Room avatar: review fixes

(ert-deftest neoment-moderation-image-dimensions-unscaled ()
  ;; `create-image' scales by `image-scaling-factor' unless :scale is given.
  (let (args)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'create-image)
               (lambda (&rest a) (setq args a) 'image))
              ((symbol-function 'image-size) (lambda (&rest _) '(64 . 48))))
      (should (equal (neoment-moderation--image-dimensions "/tmp/cat.png") '(64 . 48))))
    (should (equal (car args) "/tmp/cat.png"))
    (should (equal (plist-get (nthcdr 3 args) :scale) 1))))

(defun neoment-moderation-test-upload-cleanups (handler file &optional mimetype)
  "Upload FILE as the avatar of !r:s with HANDLER answering.
MIMETYPE, when non-nil, is the mimetype the `file' tool reports.
Return how many times the cleanup ran."
  (let ((count 0))
    (neoment-test-with-http handler
      (cl-letf (((symbol-function 'neoment-media--file-tool-mimetype)
                 (lambda (_) mimetype)))
        (neoment-moderation--upload-avatar "!r:s" file (lambda () (cl-incf count)))))
    count))

(ert-deftest neoment-moderation-avatar-cleanup-runs-once ()
  (neoment-moderation-test
    (neoment-moderation-test-with-file file "cat.png"
      (neoment-moderation-test-png file 100)
      (should (= (neoment-moderation-test-upload-cleanups
                  (neoment-moderation-test-avatar-handler) file)
                 1))
      (should (neoment-test-message-p "Room avatar changed"))
      (should (= (neoment-moderation-test-upload-cleanups
                  (neoment-moderation-test-avatar-handler
                   '(:error (:status 413 :errcode "M_TOO_LARGE" :error "File too large")))
                  file)
                 1))
      (should (= (neoment-moderation-test-upload-cleanups
                  (neoment-moderation-test-avatar-handler) file)
                 1)))
    (neoment-moderation-test-with-file file "notes.txt"
      (write-region "just some notes\n" nil file)
      (should (= (neoment-moderation-test-upload-cleanups
                  (neoment-moderation-test-avatar-handler) file "text/plain")
                 1))
      (should (neoment-test-message-p "Not an image: notes.txt")))))

(ert-deftest neoment-moderation-avatar-cleanup-on-signal ()
  (neoment-moderation-test
    (neoment-moderation-test-with-file file "cat.png"
      (neoment-moderation-test-png file 100)
      (dolist (fn '(neoment-media-upload neoment-media--image-mimetype))
        (let ((count 0))
          (require 'neoment-media)
          (cl-letf (((symbol-function fn)
                     (lambda (&rest _) (error "Boom"))))
            (should-error (neoment-moderation--upload-avatar
                           "!r:s" file (lambda () (cl-incf count)))))
          (should (= count 1))))
      (should-not (neoment-moderation-test-avatar-put)))))

(ert-deftest neoment-moderation-avatar-upload-without-content-uri ()
  (neoment-moderation-test
    (neoment-moderation-test-with-file file "cat.png"
      (neoment-moderation-test-png file 100)
      (let ((count 0))
        (neoment-test-with-http (neoment-moderation-test-avatar-handler '(:ok ((foo . 1))))
          (neoment-moderation--upload-avatar "!r:s" file (lambda () (cl-incf count)))
          (should-not (neoment-moderation-test-avatar-put)))
        (should (= count 1)))
      (should (neoment-test-message-p "Failed to upload the avatar: no content URI"))
      (should (eq (neoment-test-message-level
                   "[Neoment] Failed to upload the avatar: no content URI")
                  'error))
      (should-not (neoment-room-avatar-url room)))))

(ert-deftest neoment-moderation-set-avatar-directory ()
  (neoment-moderation-test
    (let ((dir (file-name-as-directory (make-temp-file "neoment-avatar-dir" t))))
      (unwind-protect
          (progn
            (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) dir)))
              (neoment-moderation-set-avatar "!r:s"))
            (should (neoment-test-message-p (concat "Not a file: " dir)))
            (should-not neoment-test--requests))
        (delete-directory dir t)))))

(ert-deftest neoment-moderation-set-avatar-from-clipboard-not-an-image ()
  (neoment-moderation-test
    (let (clip-file)
      (cl-letf (((symbol-function 'neoment-media-clipboard-png)
                 (lambda (file)
                   (setq clip-file file)
                   (write-region "not an image\n" nil file)
                   nil))
                ((symbol-function 'neoment-media--file-tool-mimetype)
                 (lambda (_) "text/plain")))
        (neoment-moderation-set-avatar-from-clipboard "!r:s"))
      (should (neoment-test-message-p
               (concat "Not an image: " (file-name-nondirectory clip-file))))
      (should-not (file-exists-p clip-file))
      (should-not neoment-test--requests))))

(ert-deftest neoment-moderation-set-avatar-from-clipboard-too-large ()
  (neoment-moderation-test
    (let (clip-file)
      (neoment-test-with-http
          (neoment-moderation-test-avatar-handler
           '(:error (:status 413 :errcode "M_TOO_LARGE" :error "File too large")))
        (cl-letf (((symbol-function 'neoment-media-clipboard-png)
                   (lambda (file)
                     (setq clip-file file)
                     (neoment-moderation-test-png file 50)
                     nil)))
          (neoment-moderation-set-avatar-from-clipboard "!r:s"))
        (should (seq-find (lambda (r) (string-search "/upload" (plist-get r :url)))
                          neoment-test--requests))
        (should-not (neoment-moderation-test-avatar-put)))
      (should-not (file-exists-p clip-file))
      (should (neoment-test-message-p "Failed to upload the avatar: File too large"))
      (should-not (neoment-room-avatar-url room)))))

(ert-deftest neoment-moderation-remove-avatar-not-mxc ()
  (neoment-moderation-test
    (setf (neoment-room-avatar-url room) "https://example.org/a.png")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-answering '(:yn t)
        (neoment-moderation-remove-avatar "!r:s")
        (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                       '("Remove the avatar of Dev? "))))
      (should (neoment-moderation-test-avatar-put)))
    (should (neoment-test-message-p "Room avatar removed"))
    (should-not (neoment-room-avatar-url room))))

(ert-deftest neoment-moderation-needs-joined-room ()
  (neoment-moderation-test
    (dolist (fn (list #'neoment-moderation-invite #'neoment-moderation-kick
                      #'neoment-moderation-ban #'neoment-moderation-unban
                      #'neoment-moderation-set-power-level
                      #'neoment-moderation-set-name #'neoment-moderation-set-topic
                      #'neoment-moderation-set-avatar
                      #'neoment-moderation-set-avatar-from-clipboard
                      #'neoment-moderation-remove-avatar
                      #'neoment-moderation-set-join-rule
                      #'neoment-moderation-set-history-visibility
                      #'neoment-moderation-set-guest-access
                      #'neoment-moderation-set-required-level
                      #'neoment-moderation-toggle-read-only
                      #'neoment-moderation-add-address))
      (setq neoment-test--messages nil)
      (neoment-moderation-test-answering '()
        (funcall fn "!invite:s")
        (should-not neoment-moderation-test--prompts))
      (should (neoment-test-message-p "Only available in joined rooms")))))

;;;; History visibility

(defconst neoment-moderation-test-history-prompt
  "Earlier messages keep their visibility. Who can read messages sent from now on?"
  "Prompt of set history visibility, without its default and colon.")

(defvar neoment-moderation-test--history-reads nil
  "Arguments of the `completing-read' calls, newest first.
Each is (PROMPT COLLECTION REQUIRE-MATCH DEFAULT).")

(defmacro neoment-moderation-test-history-answer (answer &rest body)
  "Run BODY answering the history visibility prompt with ANSWER.
ANSWER is a label, or `default' to accept the default with RET.  The
reads stay in `neoment-moderation-test--history-reads' after BODY."
  (declare (indent 1))
  `(progn
     (setq neoment-moderation-test--history-reads nil)
     (cl-letf (((symbol-function 'completing-read)
                (lambda (prompt collection &optional _pred require-match
                                _initial _hist default &rest _)
                  (push (list prompt collection require-match default)
                        neoment-moderation-test--history-reads)
                  (if (eq ,answer 'default) (or default "") ,answer))))
       ,@body)))

(defun neoment-moderation-test-history-put ()
  "Return the captured `m.room.history_visibility' PUT, or nil."
  (seq-find (lambda (r) (and (eq (plist-get r :method) 'put)
                             (string-search "m.room.history_visibility"
                                            (plist-get r :url))))
            neoment-test--requests))

(defun neoment-moderation-test-history-gets ()
  "Return the captured `m.room.history_visibility' GETs."
  (seq-filter (lambda (r) (and (eq (plist-get r :method) 'get)
                               (string-search "m.room.history_visibility"
                                              (plist-get r :url))))
              neoment-test--requests))

(ert-deftest neoment-moderation-history-visibility-labels ()
  (should (equal (mapcar #'car neoment-moderation-history-visibility-choices)
                 '("world_readable" "shared" "invited" "joined")))
  (should (equal (neoment-moderation-history-visibility-label "joined")
                 "Members, since they joined"))
  (should (equal (neoment-moderation-history-visibility-label "world_readable")
                 "Anyone, even without joining"))
  (should (equal (neoment-moderation-history-visibility-label "shared")
                 "Members, all history"))
  (should (equal (neoment-moderation-history-visibility-label "invited")
                 "Members, since they were invited"))
  (should (equal (neoment-moderation-history-visibility-label "org.example.custom")
                 "org.example.custom"))
  (should (equal (neoment-moderation-history-visibility-label nil) "Unknown")))

(ert-deftest neoment-moderation-history-visibility-restrict-to-joined ()
  (neoment-moderation-test
    (setf (neoment-room-history-visibility room) "shared")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-history-answer "Members, since they joined"
        (neoment-moderation-set-history-visibility "!r:s"))
      (should-not (neoment-moderation-test-history-gets))
      (let ((req (neoment-moderation-test-history-put)))
        (should (equal (plist-get req :url)
                       "https://hs.example/_matrix/client/v3/rooms/%21r%3As/state/m.room.history_visibility/"))
        (should (equal (neoment-json-encode (plist-get req :json))
                       "{\"history_visibility\":\"joined\"}"))))
    (should (equal (neoment-room-history-visibility room) "joined"))
    (should (neoment-test-message-p
             "History visibility changed: Members, since they joined"))))

(ert-deftest neoment-moderation-history-visibility-prompt ()
  (neoment-moderation-test
    (setf (neoment-room-history-visibility room) "shared")
    (neoment-moderation-test-history-answer 'default
      (neoment-moderation-set-history-visibility "!r:s")
      (let ((read (car neoment-moderation-test--history-reads)))
        (should (equal (car read)
                       (concat neoment-moderation-test-history-prompt
                               " (default Members, all history): ")))
        (should (equal (all-completions "" (nth 1 read))
                       '("Anyone, even without joining" "Members, all history"
                         "Members, since they were invited"
                         "Members, since they joined")))
        (should (equal (cddr read) '(t "Members, all history")))))))

(ert-deftest neoment-moderation-history-visibility-choices-keep-order ()
  (let* ((table (neoment-moderation--history-visibility-table))
         (metadata (completion-metadata "" table nil)))
    (should (eq (completion-metadata-get metadata 'display-sort-function)
                #'identity))
    (should (eq (completion-metadata-get metadata 'cycle-sort-function)
                #'identity))
    (should (equal (all-completions "Members" table)
                   '("Members, all history" "Members, since they were invited"
                     "Members, since they joined")))))

(ert-deftest neoment-moderation-history-visibility-default-sends-nothing ()
  (neoment-moderation-test
    (setf (neoment-room-history-visibility room) "invited")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-history-answer 'default
        (neoment-moderation-set-history-visibility "!r:s"))
      (should (equal (nth 3 (car neoment-moderation-test--history-reads))
                     "Members, since they were invited"))
      (should-not neoment-test--requests))
    (should (equal (neoment-room-history-visibility room) "invited"))
    (should (neoment-test-message-p
             "History visibility unchanged: Members, since they were invited"))))

(ert-deftest neoment-moderation-history-visibility-current-pick-sends-nothing ()
  (neoment-moderation-test
    (setf (neoment-room-history-visibility room) "joined")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-history-answer "Members, since they joined"
        (neoment-moderation-set-history-visibility "!r:s"))
      (should-not neoment-test--requests))
    (should (equal (neoment-room-history-visibility room) "joined"))
    (should (neoment-test-message-p
             "History visibility unchanged: Members, since they joined"))))

(ert-deftest neoment-moderation-history-visibility-custom-value ()
  (neoment-moderation-test
    (setf (neoment-room-history-visibility room) "org.example.custom")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-history-answer 'default
        (neoment-moderation-set-history-visibility "!r:s"))
      (let ((read (car neoment-moderation-test--history-reads)))
        (should (equal (car read) (concat neoment-moderation-test-history-prompt ": ")))
        (should (equal (length (all-completions "" (nth 1 read))) 4))
        (should-not (nth 3 read)))
      ;; An empty answer sends nothing.
      (should-not neoment-test--requests))
    (should (neoment-test-message-p
             "History visibility unchanged: org.example.custom"))))

(ert-deftest neoment-moderation-history-visibility-level-too-low ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 50}, \"events\": {\"m.room.history_visibility\": 100}}")
    (neoment-moderation-test-history-answer "Members, since they joined"
      (neoment-moderation-set-history-visibility "!r:s")
      (should-not neoment-moderation-test--history-reads))
    (should-not neoment-test--requests)
    (should (neoment-test-message-p
             "You need power level 100 to change the history visibility in Dev"))))

(ert-deftest neoment-moderation-history-visibility-forbidden ()
  (neoment-moderation-test
    (setf (neoment-room-history-visibility room) "shared")
    (neoment-test-with-http
        (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN"
                                      :error "Insufficient power level")))
      (neoment-moderation-test-history-answer "Members, since they joined"
        (neoment-moderation-set-history-visibility "!r:s")))
    (should (eq (neoment-test-message-level
                 "[Neoment] Not allowed to change the history visibility in Dev: Insufficient power level")
                'error))
    (should (equal (neoment-room-history-visibility room) "shared"))))

(ert-deftest neoment-moderation-history-visibility-fetched-before-prompt ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (req)
          (if (eq (plist-get req :method) 'get)
              '(:ok ((history_visibility . "invited")))
            '(:ok ((event_id . "$e")))))
      (neoment-moderation-test-history-answer 'default
        (neoment-moderation-set-history-visibility "!r:s"))
      (should (equal (plist-get (car (neoment-moderation-test-history-gets)) :url)
                     (neoment-moderation-test-url
                      "state" "m.room.history_visibility" "")))
      (should (equal (nth 3 (car neoment-moderation-test--history-reads))
                     "Members, since they were invited"))
      (should-not (neoment-moderation-test-history-put)))
    (should (equal (neoment-room-history-visibility room) "invited"))))

(ert-deftest neoment-moderation-history-visibility-fetch-404 ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND" :error "none")))
      (neoment-moderation-test-history-answer 'default
        (neoment-moderation-set-history-visibility "!r:s"))
      (should (equal (nth 3 (car neoment-moderation-test--history-reads))
                     "Members, all history")))
    (should (equal (neoment-room-history-visibility room) "shared"))
    ;; No error; accepting the default only says nothing changed.
    (should (equal neoment-test--messages
                   '("[Neoment] History visibility unchanged: Members, all history")))))

(ert-deftest neoment-moderation-history-visibility-fetch-fails ()
  (neoment-moderation-test
    (neoment-test-with-http (lambda (_) '(:error (:error "timeout")))
      (neoment-moderation-test-history-answer "Members, since they joined"
        (neoment-moderation-set-history-visibility "!r:s")
        (should-not neoment-moderation-test--history-reads))
      (should-not (neoment-moderation-test-history-put)))
    (should-not (neoment-room-history-visibility room))
    (should (neoment-test-message-p "Failed to read the history visibility: timeout"))))

(ert-deftest neoment-moderation-history-visibility-fetch-keeps-sync-value ()
  (neoment-moderation-test
    (let ((callback nil))
      (cl-letf (((symbol-function 'neoment-api-request)
                 (lambda (_method _path &rest args)
                   (setq callback (plist-get args :callback)))))
        (neoment-moderation--fetch-history-visibility "!r:s" #'ignore))
      (setf (neoment-room-history-visibility room) "joined")
      (funcall callback '(:ok ((history_visibility . "shared")))))
    (should (equal (neoment-room-history-visibility room) "joined"))))

(ert-deftest neoment-moderation-history-visibility-fetch-refreshes-room-info ()
  (neoment-moderation-test
    (let (refreshed)
      (cl-letf (((symbol-function 'neoment-room-info-refresh)
                 (lambda (room-id) (push room-id refreshed))))
        (neoment-test-with-http (lambda (_) '(:ok ((history_visibility . "joined"))))
          (neoment-moderation--fetch-history-visibility "!r:s" #'ignore))
        (should (equal refreshed '("!r:s")))
        ;; A failed fetch records nothing and re-renders nothing.
        (setq refreshed nil)
        (setf (neoment-room-history-visibility room) nil)
        (neoment-test-with-http (lambda (_) '(:error (:error "timeout")))
          (neoment-moderation--fetch-history-visibility "!r:s" #'ignore))
        (should-not refreshed)))))

(ert-deftest neoment-moderation-info-shows-fetched-value-after-cancel ()
  (neoment-moderation-test
    ;; Known power levels: opening the buffer does not fetch them.
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (neoment-test-with-http (neoment-moderation-test-history-answer-get
                             '(:ok ((history_visibility . "invited"))))
      (neoment-moderation-test-info-buffer
        ;; Unknown again, as when opening the buffer failed to fetch it.
        (setf (neoment-room-history-visibility room) nil)
        (neoment-room-info-render-buffer)
        (should (string-search "History: Unknown [H] change" (buffer-string)))
        ;; The command fetches the value and the user cancels the prompt.
        (neoment-moderation-test-history-answer 'default
          (cl-letf (((symbol-function 'completing-read)
                     (lambda (&rest _) (signal 'quit nil))))
            (call-interactively (keymap-lookup neoment-room-info-mode-map "H"))))
        (should-not (neoment-moderation-test-history-put))
        (should (string-search "History: Members, since they were invited [H] change"
                               (buffer-string)))))))

;;;; Guest access (issue #260)

(defun neoment-moderation-test-guest-put ()
  "Return the captured `m.room.guest_access' PUT, or nil."
  (seq-find (lambda (r) (and (eq (plist-get r :method) 'put)
                             (string-search "m.room.guest_access"
                                            (plist-get r :url))))
            neoment-test--requests))

(defun neoment-moderation-test-guest-gets ()
  "Return the captured `m.room.guest_access' GETs."
  (seq-filter (lambda (r) (and (eq (plist-get r :method) 'get)
                               (string-search "m.room.guest_access"
                                              (plist-get r :url))))
              neoment-test--requests))

(ert-deftest neoment-moderation-guest-access-labels ()
  (should (equal neoment-moderation-guest-access-choices
                 '(("can_join" . "Allowed") ("forbidden" . "Forbidden"))))
  ;; Label of can_join.
  (should (equal (neoment-moderation-guest-access-label "can_join") "Allowed"))
  (should (equal (neoment-moderation-guest-access-label "forbidden") "Forbidden"))
  ;; Label of another guest access value.
  (should (equal (neoment-moderation-guest-access-label "org.example.custom")
                 "org.example.custom"))
  (should (equal (neoment-moderation-guest-access-label nil) "Unknown")))

(ert-deftest neoment-moderation-guest-access-allow ()
  (neoment-moderation-test
    (setf (neoment-room-guest-access room) "forbidden")
    (let (changed)
      (add-hook 'neoment-client-room-changed-functions
                (lambda (room-id) (push room-id changed)))
      (neoment-test-with-http #'neoment-moderation-test-ok
        (neoment-moderation-test-history-answer "Allowed"
          (neoment-moderation-set-guest-access "!r:s"))
        (should-not (neoment-moderation-test-guest-gets))
        (let ((req (neoment-moderation-test-guest-put)))
          (should (equal (plist-get req :url)
                         "https://hs.example/_matrix/client/v3/rooms/%21r%3As/state/m.room.guest_access/"))
          (should (equal (neoment-json-encode (plist-get req :json))
                         "{\"guest_access\":\"can_join\"}"))))
      (should (equal changed '("!r:s"))))
    (should (equal (neoment-room-guest-access room) "can_join"))
    (should (neoment-test-message-p "Guest access changed: Allowed"))))

(ert-deftest neoment-moderation-guest-access-forbid ()
  (neoment-moderation-test
    (setf (neoment-room-guest-access room) "can_join")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-history-answer "Forbidden"
        (neoment-moderation-set-guest-access "!r:s"))
      (should (equal (neoment-json-encode
                      (plist-get (neoment-moderation-test-guest-put) :json))
                     "{\"guest_access\":\"forbidden\"}")))
    (should (equal (neoment-room-guest-access room) "forbidden"))
    (should (neoment-test-message-p "Guest access changed: Forbidden"))))

(ert-deftest neoment-moderation-guest-access-choices-keep-order ()
  (neoment-moderation-test
    (setf (neoment-room-guest-access room) "forbidden")
    (neoment-moderation-test-history-answer 'default
      (neoment-moderation-set-guest-access "!r:s")
      (let* ((read (car neoment-moderation-test--history-reads))
             (table (nth 1 read))
             (metadata (completion-metadata "" table nil)))
        (should (eq (completion-metadata-get metadata 'display-sort-function)
                    #'identity))
        (should (eq (completion-metadata-get metadata 'cycle-sort-function)
                    #'identity))
        (should (equal (all-completions "" table) '("Allowed" "Forbidden")))
        (should (equal (cddr read) '(t "Forbidden")))))))

;; The prompt names the join rule briefly: no parentheses, no spaces.
(ert-deftest neoment-moderation-join-rule-short-labels ()
  (dolist (case '(("public" . "Public")
                  ("invite" . "Invite only")
                  ("knock" . "Ask to join")
                  ("restricted" . "Space members")
                  ("knock_restricted" . "Space members or ask to join")
                  ("private" . "private")))
    (should (equal (neoment-moderation--join-rule-short-label
                    (list :rule (car case) :allow '("!space:s")))
                   (cdr case)))))

(ert-deftest neoment-moderation-guest-access-prompt-invite-only ()
  (neoment-moderation-test
    (setf (neoment-room-join-rules room) '(:rule "invite" :allow nil))
    (setf (neoment-room-guest-access room) "forbidden")
    (neoment-moderation-test-history-answer 'default
      (neoment-moderation-set-guest-access "!r:s")
      (should (equal (car (car neoment-moderation-test--history-reads))
                     "Guests can join without an invite only while the room is public (now: Invite only). Guest access (default Forbidden): ")))))

(ert-deftest neoment-moderation-guest-access-prompt-restricted ()
  (neoment-moderation-test
    (setf (neoment-room-join-rules room) '(:rule "restricted" :allow ("!space:s")))
    (setf (neoment-room-guest-access room) "forbidden")
    (neoment-moderation-test-history-answer 'default
      (neoment-moderation-set-guest-access "!r:s")
      (should (equal (car (car neoment-moderation-test--history-reads))
                     "Guests can join without an invite only while the room is public (now: Space members). Guest access (default Forbidden): ")))))

(ert-deftest neoment-moderation-guest-access-prompt-unknown-join-rules ()
  (neoment-moderation-test
    (setf (neoment-room-guest-access room) "can_join")
    (neoment-moderation-test-history-answer 'default
      (neoment-moderation-set-guest-access "!r:s")
      (should (equal (car (car neoment-moderation-test--history-reads))
                     "Guests can join without an invite only while the room is public. Guest access (default Allowed): ")))))

(ert-deftest neoment-moderation-guest-access-custom-value ()
  (neoment-moderation-test
    (setf (neoment-room-join-rules room) '(:rule "public" :allow nil))
    (setf (neoment-room-guest-access room) "org.example.custom")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-history-answer 'default
        (neoment-moderation-set-guest-access "!r:s"))
      (let ((read (car neoment-moderation-test--history-reads)))
        (should (equal (car read)
                       "Guests can join without an invite only while the room is public (now: Public). Guest access: "))
        (should (equal (all-completions "" (nth 1 read)) '("Allowed" "Forbidden")))
        (should-not (nth 3 read)))
      ;; Empty guest access answer without a default: nothing is sent.
      (should-not neoment-test--requests))
    (should (neoment-test-message-p "Guest access unchanged: org.example.custom"))))

(ert-deftest neoment-moderation-guest-access-default-sends-nothing ()
  (neoment-moderation-test
    (setf (neoment-room-guest-access room) "forbidden")
    (neoment-test-with-http #'neoment-moderation-test-ok
      (neoment-moderation-test-history-answer 'default
        (neoment-moderation-set-guest-access "!r:s"))
      (should-not neoment-test--requests))
    (should (equal (neoment-room-guest-access room) "forbidden"))
    (should (neoment-test-message-p "Guest access unchanged: Forbidden"))))

(ert-deftest neoment-moderation-guest-access-level-too-low ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"state_default\": 50}")
    (neoment-moderation-test-history-answer "Allowed"
      (neoment-moderation-set-guest-access "!r:s")
      (should-not neoment-moderation-test--history-reads))
    (should-not neoment-test--requests)
    (should (neoment-test-message-p
             "You need power level 50 to change guest access in Dev"))))

(ert-deftest neoment-moderation-guest-access-forbidden ()
  (neoment-moderation-test
    (setf (neoment-room-guest-access room) "forbidden")
    (neoment-test-with-http
        (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN"
                                      :error "Insufficient power level")))
      (neoment-moderation-test-history-answer "Allowed"
        (neoment-moderation-set-guest-access "!r:s")))
    (should (eq (neoment-test-message-level
                 "[Neoment] Not allowed to change guest access in Dev: Insufficient power level")
                'error))
    (should (equal (neoment-room-guest-access room) "forbidden"))))

(ert-deftest neoment-moderation-guest-access-fetched-before-prompt ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (req)
          (if (eq (plist-get req :method) 'get)
              '(:ok ((guest_access . "can_join")))
            '(:ok ((event_id . "$e")))))
      (neoment-moderation-test-history-answer 'default
        (neoment-moderation-set-guest-access "!r:s"))
      (should (equal (plist-get (car (neoment-moderation-test-guest-gets)) :url)
                     (neoment-moderation-test-url "state" "m.room.guest_access" "")))
      (should (equal (nth 3 (car neoment-moderation-test--history-reads)) "Allowed"))
      (should-not (neoment-moderation-test-guest-put)))
    (should (equal (neoment-room-guest-access room) "can_join"))))

(ert-deftest neoment-moderation-guest-access-fetch-404 ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND" :error "none")))
      (neoment-moderation-test-history-answer 'default
        (neoment-moderation-set-guest-access "!r:s"))
      (should (equal (nth 3 (car neoment-moderation-test--history-reads))
                     "Forbidden")))
    (should (equal (neoment-room-guest-access room) "forbidden"))
    (should (equal neoment-test--messages
                   '("[Neoment] Guest access unchanged: Forbidden")))))

(ert-deftest neoment-moderation-guest-access-fetch-fails ()
  (neoment-moderation-test
    (neoment-test-with-http (lambda (_) '(:error (:error "timeout")))
      (neoment-moderation-test-history-answer "Allowed"
        (neoment-moderation-set-guest-access "!r:s")
        (should-not neoment-moderation-test--history-reads))
      (should-not (neoment-moderation-test-guest-put)))
    (should-not (neoment-room-guest-access room))
    (should (neoment-test-message-p "Failed to read guest access: timeout"))))

(ert-deftest neoment-moderation-guest-access-fetch-keeps-sync-value ()
  (neoment-moderation-test
    (let ((callback nil))
      (cl-letf (((symbol-function 'neoment-api-request)
                 (lambda (_method _path &rest args)
                   (setq callback (plist-get args :callback)))))
        (neoment-moderation--fetch-guest-access "!r:s" #'ignore))
      (setf (neoment-room-guest-access room) "can_join")
      (funcall callback '(:ok ((guest_access . "forbidden")))))
    (should (equal (neoment-room-guest-access room) "can_join"))))

;;;; Room info buffer

(defun neoment-moderation-test-info-lines (&optional room-id)
  "Return the expanded room info of ROOM-ID (default !r:s) as plain lines."
  (split-string (substring-no-properties
                 (neoment-room-info-render (or room-id "!r:s") :expanded t))
                "\n"))

(defun neoment-moderation-test-info-line (text)
  "Return the expanded room info line containing TEXT, with properties."
  (seq-find (lambda (line) (string-search text line))
            (split-string (neoment-room-info-render "!r:s" :expanded t) "\n")))

(ert-deftest neoment-moderation-info-admin-label ()
  (neoment-moderation-test
    (puthash "@a:s" t (neoment-room-members room))
    (neoment-test-set-member-name "!r:s" "@a:s" "Alice")
    (neoment-moderation-test-levels room "{\"users\": {\"@a:s\": 100}}")
    (should (member "  - Alice (@a:s) [Admin]" (neoment-moderation-test-info-lines)))
    (let ((line (neoment-moderation-test-info-line "Alice")))
      (should (equal (get-text-property 0 'neoment-member line) "@a:s"))
      (should (equal (get-text-property 0 'neoment-membership line) "join"))
      (should (eq (get-text-property (string-search "[Admin]" line) 'face line)
                  'neoment-room-info-role)))))

(ert-deftest neoment-moderation-info-role-labels ()
  (neoment-moderation-test
    (dolist (id '("@a:s" "@m:s" "@b:s" "@c:s"))
      (puthash id t (neoment-room-members room)))
    (neoment-moderation-test-levels
     room "{\"users_default\": 0, \"users\": {\"@a:s\": 0, \"@m:s\": 60, \"@b:s\": 10}}")
    (setf (neoment-room-creators room) '("@a:s"))
    (let ((lines (neoment-moderation-test-info-lines)))
      (should (member "  - @a:s [Creator]" lines))
      (should (member "  - @m:s [Mod]" lines))
      (should (member "  - @b:s [Level 10]" lines))
      (should (member "  - @c:s" lines)))
    ;; Unknown power levels give no labels.
    (setf (neoment-room-power-levels room) nil)
    (should (member "  - @m:s" (neoment-moderation-test-info-lines)))))

(ert-deftest neoment-moderation-info-invited-and-banned-sections ()
  (neoment-moderation-test
    (should-not (seq-some (lambda (l) (string-prefix-p "── Invited" l))
                          (neoment-moderation-test-info-lines)))
    (should-not (seq-some (lambda (l) (string-prefix-p "── Banned" l))
                          (neoment-moderation-test-info-lines)))
    (neoment-room-set-membership room "@b:s" "ban")
    (neoment-room-set-membership room "@c:s" "invite")
    (let ((lines (neoment-moderation-test-info-lines)))
      (should (equal (last lines 4)
                     '("── Invited (1) ──" "  - @c:s" "── Banned (1) ──" "  - @b:s")))
      (should (equal (nth 1 (member "── Members (1) ──" lines))
                     "[RET] actions [k] kick [b] ban [u] unban [P] power level [h] ignore [I] invite")))
    (should (equal (get-text-property
                    0 'neoment-membership (neoment-moderation-test-info-line "@b:s"))
                   "ban"))
    ;; Collapsed: no sections.
    (should-not (string-search "Banned" (neoment-room-info-render "!r:s")))))

(defmacro neoment-moderation-test-info-buffer (&rest body)
  "Run BODY in the expanded room info buffer of !r:s."
  (declare (indent 0))
  `(save-window-excursion
     (let ((buffer (neoment-room-info-open "!r:s")))
       (unwind-protect
           (with-current-buffer buffer
             (setq neoment-room-info--members-expanded t)
             (neoment-room-info-render-buffer)
             ,@body)
         (kill-buffer buffer)))))

(defun neoment-moderation-test-goto (text)
  "Move to the start of the line containing TEXT."
  (goto-char (point-min))
  (search-forward text)
  (forward-line 0))

(ert-deftest neoment-moderation-set-level-refreshes-room-info ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (neoment-moderation-test-info-buffer
      (should (member "  - Bob (@b:s)"
                      (split-string (buffer-substring-no-properties
                                     (point-min) (point-max))
                                    "\n")))
      (neoment-test-with-http
          (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
        (neoment-moderation-test-answering '(:choice "Moderator (50)")
          (neoment-moderation-set-power-level "!r:s" "@b:s")))
      (should (member "  - Bob (@b:s) [Mod]"
                      (split-string (buffer-substring-no-properties
                                     (point-min) (point-max))
                                    "\n"))))))

(ert-deftest neoment-moderation-info-kick-from-line ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (neoment-moderation-test-answering '(:yn nil)
        (call-interactively (keymap-lookup neoment-room-info-mode-map "k"))
        (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                       '("Kick @b:s from Dev? ")))
        (should-not (neoment-moderation-test-prompted 'completing-read))))))

(ert-deftest neoment-moderation-info-ban-off-line-reads-member ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Room ID:")
      (neoment-moderation-test-answering '(:choice "@b:s" :yn nil)
        (call-interactively (keymap-lookup neoment-room-info-mode-map "b"))
        (should (equal (neoment-moderation-test-prompted 'completing-read)
                       '("Ban member: ")))))))

(ert-deftest neoment-moderation-info-unban-from-banned-section ()
  (neoment-moderation-test
    (neoment-room-set-membership room "@b:s" "ban")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (neoment-test-with-http #'neoment-moderation-test-ok
        (neoment-moderation-test-answering '()
          (call-interactively (keymap-lookup neoment-room-info-mode-map "u"))
          (should-not neoment-moderation-test--prompts))
        (should (equal (plist-get (car neoment-test--requests) :url)
                       (neoment-moderation-test-url "unban")))))))

(ert-deftest neoment-moderation-info-kick-banned-line-refused ()
  (neoment-moderation-test
    (neoment-room-set-membership room "@b:s" "ban")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (neoment-moderation-test-answering '(:yn t)
        (call-interactively (keymap-lookup neoment-room-info-mode-map "k"))
        (call-interactively (keymap-lookup neoment-room-info-mode-map "b"))
        (should-not neoment-moderation-test--prompts))
      (should (neoment-test-message-p "@b:s is already banned from Dev; use unban"))
      (should-not (neoment-moderation-test-posts)))))

(ert-deftest neoment-moderation-info-refresh-keeps-point-with-avatar ()
  ;; The avatar line is inserted after each render; refreshing must not
  ;; move point down by it.
  (neoment-moderation-test
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Room ID:")
      (let ((text (buffer-substring-no-properties (line-beginning-position)
                                                  (line-end-position))))
        (dotimes (_ 3)
          (neoment-room-info--insert-avatar-line "AVATAR")
          (should (equal (buffer-substring-no-properties (line-beginning-position)
                                                         (line-end-position))
                         text))
          (neoment-room-info-render-buffer)
          (should (equal (buffer-substring-no-properties (line-beginning-position)
                                                         (line-end-position))
                         text)))))))

(ert-deftest neoment-moderation-info-other-keys ()
  (should (eq (keymap-lookup neoment-room-info-mode-map "P")
              'neoment-room-info-set-power-level))
  (should (eq (keymap-lookup neoment-room-info-mode-map "I") 'neoment-room-info-invite))
  (should (eq (keymap-lookup neoment-room-info-mode-map "E") 'neoment-room-info-set-name))
  (should (eq (keymap-lookup neoment-room-info-mode-map "T") 'neoment-room-info-set-topic))
  (should (eq (keymap-lookup neoment-room-info-mode-map "O") 'neoment-room-info-set-avatar))
  (should (eq (keymap-lookup neoment-room-info-mode-map "C")
              'neoment-room-info-set-avatar-from-clipboard))
  (should (eq (keymap-lookup neoment-room-info-mode-map "D")
              'neoment-room-info-remove-avatar))
  (should (eq (keymap-lookup neoment-room-info-mode-map "RET")
              'neoment-room-info-member-actions)))

(ert-deftest neoment-moderation-info-set-avatar-from-any-line ()
  (neoment-moderation-test
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Room ID:")
      (let (prompt)
        (cl-letf (((symbol-function 'read-file-name)
                   (lambda (p &optional _dir _default mustmatch &rest _)
                     (setq prompt (list p mustmatch))
                     "/nonexistent/x.png")))
          (call-interactively (keymap-lookup neoment-room-info-mode-map "O")))
        (should (equal prompt '("Avatar image: " t)))))))

(ert-deftest neoment-moderation-info-remove-avatar-on-invite ()
  (neoment-moderation-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (save-window-excursion
      (let ((buffer (neoment-room-info-open "!i:s")))
        (unwind-protect
            (with-current-buffer buffer
              (neoment-moderation-test-answering '(:yn t)
                (call-interactively (keymap-lookup neoment-room-info-mode-map "D"))
                (should-not neoment-moderation-test--prompts)))
          (kill-buffer buffer))))
    (should (neoment-test-message-p "Only available in joined rooms"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-info-shows-new-avatar ()
  (neoment-moderation-test
    (neoment-moderation-test-with-file file "cat.png"
      (neoment-moderation-test-png file 100)
      (neoment-moderation-test-info-buffer
        (should (string-search "No image [O] set [C] paste" (buffer-string)))
        (let ((downloads nil))
          (neoment-test-with-http (neoment-moderation-test-avatar-handler)
            (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file))
                      ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                      ((symbol-function 'create-image) (lambda (&rest _) 'image))
                      ((symbol-function 'image-size) (lambda (&rest _) '(1 . 1)))
                      ((symbol-function 'neoment-media-image-file)
                       (lambda (url _callback) (push url downloads))))
              (call-interactively (keymap-lookup neoment-room-info-mode-map "O"))))
          (should (equal downloads '("mxc://s/new")))
          (should (string-search "Room avatar [o] open [O] set [C] paste [D] remove"
                                 (buffer-string))))))))

(ert-deftest neoment-moderation-info-after-avatar-removal ()
  (neoment-moderation-test
    (setf (neoment-room-avatar-url room) "mxc://s/old")
    (neoment-moderation-test-info-buffer
      (should (string-search "Room avatar [o] open" (buffer-string)))
      (neoment-test-with-http #'neoment-moderation-test-ok
        (neoment-moderation-test-answering '(:yn t)
          (call-interactively (keymap-lookup neoment-room-info-mode-map "D"))))
      (should (string-search "No image [O] set [C] paste" (buffer-string))))))

(ert-deftest neoment-moderation-info-avatar-not-mxc ()
  (neoment-moderation-test
    (setf (neoment-room-avatar-url room) "https://example.org/a.png")
    (neoment-moderation-test-info-buffer
      (should (string-search "Unsupported avatar [O] set [C] paste [D] remove"
                             (buffer-string))))))

(ert-deftest neoment-moderation-info-stale-avatar-download ()
  (neoment-moderation-test
    (setf (neoment-room-avatar-url room) "mxc://s/old")
    (neoment-moderation-test-info-buffer
      (let ((callbacks nil) (shown nil))
        (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                  ((symbol-function 'get-buffer-window)
                   (lambda (&rest _) (selected-window)))
                  ((symbol-function 'neoment-media-image-file)
                   (lambda (url callback) (push (cons url callback) callbacks)))
                  ((symbol-function 'neoment-room-info--show-avatar)
                   (lambda (file) (push file shown))))
          (neoment-room-info-render-buffer)
          (should (equal (mapcar #'car callbacks) '("mxc://s/old")))
          ;; The avatar changes before the old download answers.
          (setf (neoment-room-avatar-url room) "mxc://s/new")
          (funcall (cdar callbacks) '(:ok "/tmp/old.png"))
          (should-not shown)
          ;; Removed: still not shown.
          (setf (neoment-room-avatar-url room) nil)
          (funcall (cdar callbacks) '(:ok "/tmp/old.png"))
          (should-not shown)
          ;; Back to the downloaded URL: shown.
          (setf (neoment-room-avatar-url room) "mxc://s/old")
          (funcall (cdar callbacks) '(:ok "/tmp/old.png"))
          (should (equal shown '("/tmp/old.png"))))))))

(defun neoment-moderation-test-actions-at (text)
  "Press RET on the line containing TEXT and return the actions offered."
  (neoment-moderation-test-goto text)
  (let (offered)
    (neoment-moderation-test-answering
        (list :choice (lambda (_prompt collection) (setq offered collection) nil))
      (neoment-room-info-member-actions))
    offered))

(ert-deftest neoment-moderation-info-member-actions ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-room-set-membership room "@c:s" "invite")
    (neoment-room-set-membership room "@x:s" "ban")
    (neoment-moderation-test-info-buffer
      (should (equal (neoment-moderation-test-actions-at "- @b:s")
                     '("Open direct message" "Kick" "Ban" "Set power level" "Ignore"
                       "Report" "Copy user id")))
      (should (equal (neoment-moderation-test-actions-at "- @c:s")
                     '("Open direct message" "Revoke invitation" "Ban" "Set power level"
                       "Ignore" "Report" "Copy user id")))
      (should (equal (neoment-moderation-test-actions-at "- @x:s")
                     '("Unban" "Ignore" "Report" "Copy user id")))
      (should (equal (neoment-moderation-test-actions-at "- @me:s")
                     '("Set power level" "Copy user id")))
      (neoment-moderation-test-goto "Room ID:")
      (neoment-room-info-member-actions)
      (should (neoment-test-message-p "No member on this line")))))

(ert-deftest neoment-moderation-info-actions-prompt-and-run ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (let (joined)
        (cl-letf (((symbol-function 'neoment-join) (lambda (target) (setq joined target))))
          (neoment-moderation-test-answering '(:choice "Open direct message")
            (neoment-room-info-member-actions)
            (should (equal (neoment-moderation-test-prompted 'completing-read)
                           '("Action for @b:s: ")))))
        (should (equal joined "@b:s")))
      (let ((kill-ring nil))
        (neoment-moderation-test-answering '(:choice "Copy user id")
          (neoment-room-info-member-actions))
        (should (equal (car kill-ring) "@b:s"))
        (should (neoment-test-message-p "Copied @b:s"))))))

(ert-deftest neoment-moderation-info-direct-message-encryption ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (puthash "@c:s" t (neoment-room-members room))
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (pcase-dolist (`(,neoment-crypto-program ,status ,state)
                     '(("sh" ready t) ("sh" starting t) ("sh" off t)
                       ("neoment-crypto-not-installed" off nil) (nil off nil)))
        (setq neoment-test--requests nil)
        (cl-letf (((symbol-function 'neoment-crypto-status) (lambda () status)))
          (neoment-moderation-test-answering '(:choice "Open direct message")
            (neoment-room-info-member-actions)
            (should (equal (neoment-moderation-test-prompted 'completing-read)
                           '("Action for @b:s: ")))))
        (should (equal (mapcar (lambda (r) (neoment-json-encode (plist-get r :json)))
                               (neoment-moderation-test-posts))
                       (list (concat "{\"invite\":[\"@b:s\"],\"is_direct\":true,"
                                     "\"preset\":\"trusted_private_chat\""
                                     (and state
                                          (concat ",\"initial_state\":[{\"type\":\"m.room.encryption\","
                                                  "\"state_key\":\"\",\"content\":"
                                                  "{\"algorithm\":\"m.megolm.v1.aes-sha2\"}}]"))
                                     "}"))))))))

(ert-deftest neoment-moderation-info-actions-report ()
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (neoment-moderation-test-answering '(:choice "Report" :yn nil)
        (neoment-room-info-member-actions)
        (should (equal (neoment-moderation-test-prompted 'y-or-n-p)
                       '("Report @b:s to your homeserver admins? ")))))
    (should-not (neoment-moderation-test-posts))))

(ert-deftest neoment-moderation-info-invited-room-refused ()
  (neoment-moderation-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (save-window-excursion
      (let ((buffer (neoment-room-info-open "!i:s")))
        (unwind-protect
            (with-current-buffer buffer
              (neoment-moderation-test-answering '()
                (call-interactively (keymap-lookup neoment-room-info-mode-map "k"))
                (should-not neoment-moderation-test--prompts))
              (should (neoment-test-message-p "Only available in joined rooms")))
          (kill-buffer buffer))))))

(ert-deftest neoment-moderation-info-open-fetches-members ()
  (neoment-moderation-test
    (neoment-test-with-http #'neoment-moderation-test-members-answer
      (neoment-moderation-test-info-buffer
        (should (seq-find (lambda (url) (string-search "/members" url))
                          (neoment-test-request-urls)))
        (should (string-search "── Banned (1) ──" (buffer-string)))))))

(defun neoment-moderation-test-history-answer-get (visibility-result)
  "Return a handler answering the history visibility GET with VISIBILITY-RESULT.
The members fetch finds nobody and other requests succeed."
  (lambda (req)
    (let ((url (plist-get req :url)))
      (cond ((string-search "m.room.history_visibility" url)
             (if (eq (plist-get req :method) 'get)
                 visibility-result
               '(:ok ((event_id . "$e")))))
            ((string-search "/members" url) '(:ok ((chunk))))
            (t '(:ok ((event_id . "$e"))))))))

(ert-deftest neoment-moderation-info-fetches-unknown-history-visibility ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-history-answer-get
                             '(:ok ((history_visibility . "world_readable"))))
      (neoment-moderation-test-info-buffer
        (should (equal (length (neoment-moderation-test-history-gets)) 1))
        (should (string-search "History: Anyone, even without joining [H] change"
                               (buffer-string)))))
    (should (equal (neoment-room-history-visibility room) "world_readable"))))

(ert-deftest neoment-moderation-info-history-visibility-404 ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-history-answer-get
                             '(:error (:status 404 :errcode "M_NOT_FOUND" :error "x")))
      (neoment-moderation-test-info-buffer
        (should (string-search "History: Members, all history [H] change"
                               (buffer-string)))))
    (should-not neoment-test--messages)))

(ert-deftest neoment-moderation-info-history-visibility-error-silent ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-history-answer-get
                             '(:error (:error "timeout")))
      (neoment-moderation-test-info-buffer
        (should (string-search "History: Unknown [H] change" (buffer-string)))))
    (should-not (neoment-room-history-visibility room))
    (should-not neoment-test--messages)))

(ert-deftest neoment-moderation-info-known-history-visibility-not-fetched ()
  (neoment-moderation-test
    (setf (neoment-room-history-visibility room) "shared")
    (neoment-test-with-http (neoment-moderation-test-history-answer-get
                             '(:ok ((history_visibility . "joined"))))
      (neoment-moderation-test-info-buffer
        (should-not (neoment-moderation-test-history-gets))
        (should (string-search "History: Members, all history [H] change"
                               (buffer-string)))))))

(ert-deftest neoment-moderation-info-history-visibility-key ()
  (should (eq (keymap-lookup neoment-room-info-mode-map "H")
              'neoment-room-info-set-history-visibility))
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (setf (neoment-room-history-visibility room) "shared")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (neoment-moderation-test-history-answer 'default
        (call-interactively (keymap-lookup neoment-room-info-mode-map "H")))
      (should (equal (car (car neoment-moderation-test--history-reads))
                     (concat neoment-moderation-test-history-prompt
                             " (default Members, all history): "))))))

(ert-deftest neoment-moderation-info-history-visibility-on-invite ()
  (neoment-moderation-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (save-window-excursion
      (let ((buffer (neoment-room-info-open "!i:s")))
        (unwind-protect
            (with-current-buffer buffer
              (neoment-moderation-test-history-answer "Members, since they joined"
                (call-interactively (keymap-lookup neoment-room-info-mode-map "H"))
                (should-not neoment-moderation-test--history-reads)))
          (kill-buffer buffer))))
    (should (neoment-test-message-p "Only available in joined rooms"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-info-after-history-visibility-change ()
  (neoment-moderation-test
    (setf (neoment-room-history-visibility room) "shared")
    (neoment-moderation-test-info-buffer
      (neoment-test-with-http #'neoment-moderation-test-ok
        (neoment-moderation-test-history-answer "Members, since they joined"
          (call-interactively (keymap-lookup neoment-room-info-mode-map "H"))))
      (should (string-search "History: Members, since they joined [H] change"
                             (buffer-string))))))

(defun neoment-moderation-test-guest-answer-get (guest-result)
  "Return a handler answering the guest access GET with GUEST-RESULT.
The members fetch finds nobody and other requests succeed."
  (lambda (req)
    (let ((url (plist-get req :url)))
      (cond ((string-search "m.room.guest_access" url)
             (if (eq (plist-get req :method) 'get)
                 guest-result
               '(:ok ((event_id . "$e")))))
            ((string-search "/members" url) '(:ok ((chunk))))
            (t '(:ok ((event_id . "$e"))))))))

(ert-deftest neoment-moderation-info-fetches-unknown-guest-access ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-guest-answer-get
                             '(:ok ((guest_access . "can_join"))))
      (neoment-moderation-test-info-buffer
        (should (equal (length (neoment-moderation-test-guest-gets)) 1))
        (should (equal (plist-get (car (neoment-moderation-test-guest-gets)) :url)
                       (neoment-moderation-test-url "state" "m.room.guest_access" "")))
        (should (string-search "Guests: Allowed [G] change" (buffer-string)))))
    (should (equal (neoment-room-guest-access room) "can_join"))))

(ert-deftest neoment-moderation-info-guest-access-404 ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-guest-answer-get
                             '(:error (:status 404 :errcode "M_NOT_FOUND" :error "x")))
      (neoment-moderation-test-info-buffer
        (should (string-search "Guests: Forbidden [G] change" (buffer-string)))))
    (should-not neoment-test--messages)))

(ert-deftest neoment-moderation-info-guest-access-error-silent ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-guest-answer-get
                             '(:error (:error "timeout")))
      (neoment-moderation-test-info-buffer
        (should (string-search "Guests: Unknown [G] change" (buffer-string)))))
    (should-not (neoment-room-guest-access room))
    (should-not neoment-test--messages)))

(ert-deftest neoment-moderation-info-known-guest-access-not-fetched ()
  (neoment-moderation-test
    (setf (neoment-room-guest-access room) "forbidden")
    (neoment-test-with-http (neoment-moderation-test-guest-answer-get
                             '(:ok ((guest_access . "can_join"))))
      (neoment-moderation-test-info-buffer
        (should-not (neoment-moderation-test-guest-gets))
        (should (string-search "Guests: Forbidden [G] change" (buffer-string)))))))

(ert-deftest neoment-moderation-info-guest-access-key ()
  (should (eq (keymap-lookup neoment-room-info-mode-map "G")
              'neoment-room-info-toggle-guest-access))
  (neoment-moderation-test
    (puthash "@b:s" t (neoment-room-members room))
    (setf (neoment-room-guest-access room) "forbidden")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (neoment-moderation-test-history-answer 'default
        (call-interactively (keymap-lookup neoment-room-info-mode-map "G")))
      (should (equal (car (car neoment-moderation-test--history-reads))
                     "Guests can join without an invite only while the room is public. Guest access (default Forbidden): ")))))

(ert-deftest neoment-moderation-info-guest-access-on-invite ()
  (neoment-moderation-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (save-window-excursion
      (let ((buffer (neoment-room-info-open "!i:s")))
        (unwind-protect
            (with-current-buffer buffer
              (neoment-moderation-test-history-answer "Allowed"
                (call-interactively (keymap-lookup neoment-room-info-mode-map "G"))
                (should-not neoment-moderation-test--history-reads)))
          (kill-buffer buffer))))
    (should (neoment-test-message-p "Only available in joined rooms"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-info-after-guest-access-change ()
  (neoment-moderation-test
    (setf (neoment-room-guest-access room) "forbidden")
    (neoment-moderation-test-info-buffer
      (neoment-test-with-http #'neoment-moderation-test-ok
        (neoment-moderation-test-history-answer "Allowed"
          (call-interactively (keymap-lookup neoment-room-info-mode-map "G"))))
      (should (string-search "Guests: Allowed [G] change" (buffer-string))))))

(ert-deftest neoment-moderation-info-shows-fetched-guest-access-after-cancel ()
  (neoment-moderation-test
    ;; Known power levels: opening the buffer does not fetch them.
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (neoment-test-with-http (neoment-moderation-test-guest-answer-get
                             '(:ok ((guest_access . "can_join"))))
      (neoment-moderation-test-info-buffer
        ;; Unknown again, as when opening the buffer failed to fetch it.
        (setf (neoment-room-guest-access room) nil)
        (neoment-room-info-render-buffer)
        (should (string-search "Guests: Unknown [G] change" (buffer-string)))
        ;; The command fetches the value and the user cancels the prompt.
        (cl-letf (((symbol-function 'completing-read)
                   (lambda (&rest _) (signal 'quit nil))))
          (condition-case nil
              (call-interactively (keymap-lookup neoment-room-info-mode-map "G"))
            (quit nil)))
        (should-not (neoment-moderation-test-guest-put))
        (should (string-search "Guests: Allowed [G] change" (buffer-string)))))))

(ert-deftest neoment-moderation-info-sync-kick-re-renders ()
  (neoment-moderation-test
    (dolist (id '("@a:s" "@b:s" "@c:s"))
      (puthash id t (neoment-room-members room)))
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @c:s")
      (neoment-events-handle room (neoment-moderation-test-member "@b:s" "leave"))
      (neoment--after-sync '("!r:s"))
      (should-not (string-search "@b:s" (buffer-string)))
      (should (string-search "- @c:s" (buffer-substring (line-beginning-position)
                                                       (line-end-position)))))))

;;;; Join rules

(defconst neoment-moderation-test-join-path
  (neoment-moderation-test-url "state" "m.room.join_rules" ""))

(defun neoment-moderation-test-join-handler (join &rest props)
  "Return a request handler answering the join rules GET with JOIN.
PROPS: :create answers the `m.room.create' GET (default pending), :put
answers the join rules PUT and :directory the directory PUT (default
success)."
  (lambda (req)
    (let ((url (plist-get req :url))
          (get (eq (plist-get req :method) 'get)))
      (cond
       ((and get (string-search "m.room.join_rules" url)) join)
       ((string-search "m.room.join_rules" url)
        (or (plist-get props :put) '(:ok ((event_id . "$e")))))
       ((string-search "m.room.create" url) (or (plist-get props :create) 'pending))
       ((string-search "/directory/list/room/" url)
        (or (plist-get props :directory) '(:ok nil)))
       (t 'pending)))))

(defvar neoment-moderation-test--reads nil
  "Reads during `neoment-moderation-test-join', as plists, oldest first.")

(defmacro neoment-moderation-test-join (answers &rest body)
  "Run BODY answering the join rule prompts from the plist ANSWERS.
:rule answers `completing-read', :spaces (a list of labels)
`completing-read-multiple', :yn `y-or-n-p'.  Each read is recorded in
`neoment-moderation-test--reads' as (:fn FN :prompt P :candidates C
:default D)."
  (declare (indent 1))
  `(let ((neoment-moderation-test--reads nil)
         (answers ,answers))
     (cl-letf (((symbol-function 'completing-read)
                (lambda (prompt collection _pred _req &optional _initial _hist default
                                &rest _)
                  (setq neoment-moderation-test--reads
                        (append neoment-moderation-test--reads
                                (list (list :fn 'completing-read :prompt prompt
                                            :candidates (all-completions "" collection)
                                            :default default))))
                  (plist-get answers :rule)))
               ((symbol-function 'completing-read-multiple)
                (lambda (prompt collection _pred _req &optional initial &rest _)
                  (setq neoment-moderation-test--reads
                        (append neoment-moderation-test--reads
                                (list (list :fn 'completing-read-multiple :prompt prompt
                                            :candidates (all-completions "" collection)
                                            :default initial))))
                  (plist-get answers :spaces)))
               ((symbol-function 'y-or-n-p)
                (lambda (prompt)
                  (setq neoment-moderation-test--reads
                        (append neoment-moderation-test--reads
                                (list (list :fn 'y-or-n-p :prompt prompt))))
                  (plist-get answers :yn))))
       ,@body)))

(defun neoment-moderation-test-read (fn)
  "Return the first read recorded with FN."
  (seq-find (lambda (r) (eq (plist-get r :fn) fn)) neoment-moderation-test--reads))

(defun neoment-moderation-test-join-puts ()
  "Return the JSON bodies of the join rules PUT requests."
  (mapcar (lambda (r) (neoment-json-encode (plist-get r :json)))
          (seq-filter (lambda (r) (and (eq (plist-get r :method) 'put)
                                       (string-search "m.room.join_rules"
                                                      (plist-get r :url))))
                      neoment-test--requests)))

(defun neoment-moderation-test-space (id name &optional child)
  "Make the joined space ID named NAME, with CHILD as child."
  (let ((space (neoment-get-room id)))
    (setf (neoment-room-name space) name
          (neoment-room-room-type space) "m.space")
    (when child (neoment-room-add-space-child space child))
    space))

(ert-deftest neoment-moderation-fetch-join-rules-success ()
  (neoment-moderation-test
    (let (got)
      (neoment-test-with-http (lambda (_) '(:ok ((join_rule . "knock"))))
        (neoment-moderation-fetch-join-rules "!r:s" (lambda (r) (setq got r)))
        (should (equal (plist-get (car neoment-test--requests) :url)
                       neoment-moderation-test-join-path))
        (should (eq (plist-get (car neoment-test--requests) :method) 'get)))
      (should (equal got '(:ok ((join_rule . "knock")))))
      (should (equal (neoment-room-join-rules room) '(:rule "knock" :allow nil))))))

(ert-deftest neoment-moderation-fetch-join-rules-404 ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Not found")))
      (neoment-moderation-fetch-join-rules "!r:s"))
    (should (equal (neoment-room-join-rules room) '(:rule "invite" :allow nil)))))

(ert-deftest neoment-moderation-fetch-join-rules-error-keeps-slot ()
  (neoment-moderation-test
    (setf (neoment-room-join-rules room) '(:rule "public" :allow nil))
    (let (calls)
      (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "Boom")))
        (neoment-moderation-fetch-join-rules "!r:s" (lambda (_) (push t calls))))
      (should (equal calls '(t))))
    (should (equal (neoment-room-join-rules room) '(:rule "public" :allow nil)))
    (should-not neoment-test--messages)))

(ert-deftest neoment-moderation-fetch-join-rules-live-event-wins ()
  (neoment-moderation-test
    (let (answer)
      (neoment-test-with-http (lambda (req) (setq answer (plist-get req :callback)) 'pending)
        (neoment-moderation-fetch-join-rules "!r:s")
        ;; A live event arrives while the request is in flight.
        (neoment-events-handle room (neoment-test-event
                                     "m.room.join_rules" :state-key ""
                                     :content '((join_rule . "public"))))
        (funcall answer '(:ok ((join_rule . "invite"))))))
    (should (equal (plist-get (neoment-room-join-rules room) :rule) "public"))))

(ert-deftest neoment-moderation-join-rule-prompt-default ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '()
        (neoment-moderation-set-join-rule "!r:s")
        (let ((read (neoment-moderation-test-read 'completing-read)))
          (should (equal (plist-get read :prompt) "Who can join Dev: "))
          (should (equal (plist-get read :candidates)
                         '("Public (anyone can join)" "Invite only" "Ask to join (knock)"
                           "Space members" "Space members or ask to join")))
          (should (equal (plist-get read :default) "Invite only"))))
      ;; The version was known: only the join rules were fetched.
      (should (equal (neoment-test-request-urls)
                     (list neoment-moderation-test-join-path))))))

(ert-deftest neoment-moderation-join-rule-404-default ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler
         '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Not found")))
      (neoment-moderation-test-join '()
        (neoment-moderation-set-join-rule "!r:s")
        (should (equal (plist-get (neoment-moderation-test-read 'completing-read) :default)
                       "Invite only"))))))

(ert-deftest neoment-moderation-join-rule-fetch-fails ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:error (:message "Connection refused")))
      (neoment-moderation-test-join '()
        (neoment-moderation-set-join-rule "!r:s")
        (should-not neoment-moderation-test--reads)))
    (should (seq-some (lambda (m) (string-prefix-p "[Neoment] Failed to fetch who can join Dev: " m))
                      neoment-test--messages))))

(ert-deftest neoment-moderation-join-rule-fetch-forbidden ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler
         '(:error (:status 403 :errcode "M_FORBIDDEN" :error "No")))
      (neoment-moderation-test-join '()
        (neoment-moderation-set-join-rule "!r:s")
        (should-not neoment-moderation-test--reads)))
    (let ((msg "[Neoment] Failed to fetch who can join Dev: No"))
      (should (member msg neoment-test--messages))
      (should (eq (neoment-test-message-level msg) 'error)))
    (should-not (seq-some (lambda (m) (string-search "Not allowed to change" m))
                          neoment-test--messages))))

(ert-deftest neoment-moderation-join-rule-fetch-fails-known-rule ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10"
          (neoment-room-join-rules room) '(:rule "public" :allow nil))
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:error (:status 500 :error "Boom")))
      (neoment-moderation-test-join '(:rule "Invite only")
        (neoment-moderation-set-join-rule "!r:s")
        (should (equal (plist-get (neoment-moderation-test-read 'completing-read) :default)
                       "Public (anyone can join)")))
      (should (equal (neoment-moderation-test-join-puts) '("{\"join_rule\":\"invite\"}"))))
    (should-not (seq-some (lambda (m) (string-search "Failed" m)) neoment-test--messages))))

(ert-deftest neoment-moderation-join-rule-empty-answer ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "private"))))
      (neoment-moderation-test-join '(:rule "")
        (neoment-moderation-set-join-rule "!r:s")
        (should-not (plist-get (neoment-moderation-test-read 'completing-read) :default)))
      (should-not (neoment-moderation-test-join-puts)))
    (should (neoment-test-message-p "Who can join Dev is unchanged"))))

(ert-deftest neoment-moderation-join-rule-space-label-trimmed ()
  (neoment-moderation-test
    (neoment-moderation-test-space "!t:s" "Team,")
    (neoment-moderation-test-space "!u:s" " Core ")
    (should (equal (neoment-moderation--space-label "!t:s") "Team (!t:s)"))
    (should (equal (neoment-moderation--space-label "!u:s") "Core (!u:s)"))))

(defun neoment-moderation-test-join-candidates (version)
  "Return the join rule candidates offered in a room of VERSION."
  (setf (neoment-room-room-version (neoment-get-room "!r:s")) version)
  (neoment-test-with-http
      (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
    (neoment-moderation-test-join '()
      (neoment-moderation-set-join-rule "!r:s")
      (plist-get (neoment-moderation-test-read 'completing-read) :candidates))))

(ert-deftest neoment-moderation-join-rule-version-7 ()
  (neoment-moderation-test
    (should (equal (neoment-moderation-test-join-candidates "7")
                   '("Public (anyone can join)" "Invite only" "Ask to join (knock)")))))

(ert-deftest neoment-moderation-join-rule-version-6 ()
  (neoment-moderation-test
    (should (equal (neoment-moderation-test-join-candidates "6")
                   '("Public (anyone can join)" "Invite only")))))

(ert-deftest neoment-moderation-join-rule-unknown-version ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-join-handler
         '(:ok ((join_rule . "invite")))
         :create '(:ok ((type . "m.room.create") (sender . "@a:s") (state_key . "")
                        (content . ((room_version . "8"))))))
      (neoment-moderation-test-join '()
        (neoment-moderation-set-join-rule "!r:s")
        (should (equal (plist-get (neoment-moderation-test-read 'completing-read)
                                  :candidates)
                       '("Public (anyone can join)" "Invite only" "Ask to join (knock)"
                         "Space members"))))
      (should (member (neoment-moderation-test-url "state" "m.room.create" "")
                      (neoment-test-request-urls))))
    (should (equal (neoment-room-room-version room) "8"))
    (should (neoment-room-creators-known room))))

(ert-deftest neoment-moderation-join-rule-create-fetch-fails ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-join-handler
         '(:ok ((join_rule . "invite"))) :create '(:error (:status 500 :error "Boom")))
      (neoment-moderation-test-join '()
        (neoment-moderation-set-join-rule "!r:s")
        (should (= (length (plist-get (neoment-moderation-test-read 'completing-read)
                                      :candidates))
                   5))))))

(ert-deftest neoment-moderation-join-rule-level-too-low ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"events\": {\"m.room.join_rules\": 50}}")
    (neoment-test-with-http (neoment-moderation-test-join-handler '(:ok nil))
      (neoment-moderation-test-join '()
        (neoment-moderation-set-join-rule "!r:s")
        (should-not neoment-moderation-test--reads))
      (should-not neoment-test--requests))
    (should (neoment-test-message-p "You need power level 50 to change who can join in Dev"))))

(ert-deftest neoment-moderation-join-rule-restrict-to-space ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-moderation-test-space "!t:s" "Team" "!r:s")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Space members" :spaces ("Team (!t:s)"))
        (neoment-moderation-set-join-rule "!r:s")
        (let ((read (neoment-moderation-test-read 'completing-read-multiple)))
          (should (equal (plist-get read :prompt) "Spaces whose members can join: "))
          (should (equal (plist-get read :candidates) '("Team (!t:s)")))
          (should (equal (plist-get read :default) "Team (!t:s)"))))
      (should (equal (neoment-moderation-test-join-puts)
                     '("{\"join_rule\":\"restricted\",\"allow\":[{\"type\":\"m.room_membership\",\"room_id\":\"!t:s\"}]}"))))
    (should (equal (neoment-room-join-rules room) '(:rule "restricted" :allow ("!t:s"))))
    (should (neoment-test-message-p "Changed who can join Dev: Members of Team"))))

(ert-deftest neoment-moderation-join-rule-space-candidates ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-moderation-test-space "!t:s" "Team, core")
    (neoment-moderation-test-space "!a:s" "alpha")
    ;; The room itself, even as a space, is not offered.
    (setf (neoment-room-room-type room) "m.space")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler
         '(:ok ((join_rule . "restricted")
                (allow . (((type . "m.room_membership") (room_id . "!x:s")))))))
      (neoment-moderation-test-join '(:rule "Space members" :spaces ("!x:s"))
        (neoment-moderation-set-join-rule "!r:s")
        (let ((read (neoment-moderation-test-read 'completing-read-multiple)))
          (should (equal (plist-get read :candidates)
                         '("!x:s" "alpha (!a:s)" "Team  core (!t:s)")))
          ;; The allowed space is the default.
          (should (equal (plist-get read :default) "!x:s")))))
    (should (neoment-test-message-p "Who can join Dev is unchanged"))))

(ert-deftest neoment-moderation-join-rule-no-space ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Space members")
        (neoment-moderation-set-join-rule "!r:s")
        (should-not (neoment-moderation-test-read 'completing-read-multiple)))
      (should-not (neoment-moderation-test-join-puts)))
    (should (neoment-test-message-p "You are not in any space"))))

(ert-deftest neoment-moderation-join-rule-no-space-chosen ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-moderation-test-space "!t:s" "Team" "!r:s")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Space members" :spaces nil)
        (neoment-moderation-set-join-rule "!r:s"))
      (should-not (neoment-moderation-test-join-puts)))
    (should (neoment-test-message-p "Choose at least one space"))))

(ert-deftest neoment-moderation-join-rule-make-invite-only ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "public"))))
      (neoment-moderation-test-join '(:rule "Invite only")
        (neoment-moderation-set-join-rule "!r:s")
        (should-not (neoment-moderation-test-read 'y-or-n-p)))
      (let ((put (car (last neoment-test--requests))))
        (should (eq (plist-get put :method) 'put))
        (should (equal (plist-get put :url) neoment-moderation-test-join-path))
        (should (equal (neoment-json-encode (plist-get put :json))
                       "{\"join_rule\":\"invite\"}"))))))

(ert-deftest neoment-moderation-join-rule-two-spaces ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-moderation-test-space "!a:s" "A")
    (neoment-moderation-test-space "!b:s" "B")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Space members" :spaces ("A (!a:s)" "B (!b:s)"))
        (neoment-moderation-set-join-rule "!r:s"))
      (should (equal (neoment-moderation-test-join-puts)
                     '("{\"join_rule\":\"restricted\",\"allow\":[{\"type\":\"m.room_membership\",\"room_id\":\"!a:s\"},{\"type\":\"m.room_membership\",\"room_id\":\"!b:s\"}]}"))))))

(ert-deftest neoment-moderation-join-rule-unchanged ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Invite only")
        (neoment-moderation-set-join-rule "!r:s"))
      (should-not (neoment-moderation-test-join-puts)))
    (should (neoment-test-message-p "Who can join Dev is unchanged"))))

(ert-deftest neoment-moderation-join-rule-success-shown-at-once ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10"
          (neoment-room-join-rules room) '(:rule "public" :allow nil))
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "public"))))
      (neoment-moderation-test-info-buffer
        (should (string-search "Access: Public (anyone can join) [J] change" (buffer-string)))
        (neoment-moderation-test-join '(:rule "Invite only")
          (neoment-moderation-set-join-rule "!r:s"))
        (should (string-search "Access: Invite only [J] change" (buffer-string)))))
    (should (neoment-test-message-p "Changed who can join Dev: Invite only"))
    (should (equal (neoment-room-join-rules room) '(:rule "invite" :allow nil)))))

(ert-deftest neoment-moderation-join-rule-server-refuses ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler
         '(:ok ((join_rule . "public")))
         :put '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Not allowed")))
      (neoment-moderation-test-join '(:rule "Invite only")
        (neoment-moderation-set-join-rule "!r:s")))
    (let ((msg "[Neoment] Not allowed to change who can join in Dev: Not allowed"))
      (should (member msg neoment-test--messages))
      (should (eq (neoment-test-message-level msg) 'error)))
    (should (equal (neoment-room-join-rules room) '(:rule "public" :allow nil)))))

(ert-deftest neoment-moderation-join-rule-publish ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Public (anyone can join)" :yn t)
        (neoment-moderation-set-join-rule "!r:s")
        (should (equal (plist-get (neoment-moderation-test-read 'y-or-n-p) :prompt)
                       "Publish Dev in the room directory of s? ")))
      (let ((put (car (last neoment-test--requests))))
        (should (eq (plist-get put :method) 'put))
        (should (equal (plist-get put :url)
                       "https://hs.example/_matrix/client/v3/directory/list/room/%21r%3As"))
        (should (equal (neoment-json-encode (plist-get put :json))
                       "{\"visibility\":\"public\"}"))))
    (should (neoment-test-message-p "Changed who can join Dev: Public (anyone can join)"))
    (should (neoment-test-message-p "Published Dev in the room directory"))))

(ert-deftest neoment-moderation-join-rule-publish-refused ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler
         '(:ok ((join_rule . "invite")))
         :directory '(:error (:status 403 :errcode "M_FORBIDDEN" :error "No")))
      (neoment-moderation-test-join '(:rule "Public (anyone can join)" :yn t)
        (neoment-moderation-set-join-rule "!r:s")))
    (should (neoment-test-message-p
             "Not allowed to publish the room in the room directory in Dev: No"))))

(ert-deftest neoment-moderation-join-rule-decline-publishing ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Public (anyone can join)" :yn nil)
        (neoment-moderation-set-join-rule "!r:s")
        (should (neoment-moderation-test-read 'y-or-n-p)))
      (should-not (seq-some (lambda (url) (string-search "/directory/" url))
                            (neoment-test-request-urls))))))

(ert-deftest neoment-moderation-join-rule-other-than-public ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Ask to join (knock)" :yn t)
        (neoment-moderation-set-join-rule "!r:s")
        (should-not (neoment-moderation-test-read 'y-or-n-p))))
    (should (neoment-test-message-p "Changed who can join Dev: Ask to join"))))

(ert-deftest neoment-moderation-join-rule-prompt-deferred ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Invite only")
        (neoment-moderation-test-deferring
          (neoment-moderation-set-join-rule "!r:s")
          (should-not neoment-moderation-test--reads)
          (should (= (length deferred) 1))
          (funcall (car deferred)))
        (should (neoment-moderation-test-read 'completing-read))))))

;;;; Access line and join rule key

(ert-deftest neoment-moderation-info-access-lines ()
  (neoment-moderation-test
    (cl-flet ((access () (seq-find (lambda (l) (string-prefix-p "Access:" l))
                                   (neoment-moderation-test-info-lines))))
      (should (equal (access) "Access: Unknown [J] change"))
      (setf (neoment-room-join-rules room) '(:rule "invite" :allow nil))
      (should (equal (access) "Access: Invite only [J] change"))
      (neoment-moderation-test-space "!t:s" "Team")
      (setf (neoment-room-join-rules room) '(:rule "restricted" :allow ("!t:s" "!x:s")))
      (should (equal (access) "Access: Members of Team, !x:s [J] change"))
      ;; Right after the room type and the room version.
      (should (equal (cddr (member "Room Type: Room" (neoment-moderation-test-info-lines)))
                     (cdr (member "Room version: Unknown [^] upgrade"
                                  (neoment-moderation-test-info-lines)))))
      (should (equal (nth 2 (member "Room Type: Room" (neoment-moderation-test-info-lines)))
                     "Access: Members of Team, !x:s [J] change")))))

(ert-deftest neoment-moderation-info-access-line-of-invite ()
  (neoment-moderation-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (should-not (seq-some (lambda (l) (string-prefix-p "Access:" l))
                          (neoment-moderation-test-info-lines "!i:s")))))

(ert-deftest neoment-moderation-info-join-rule-key ()
  (should (eq (keymap-lookup neoment-room-info-mode-map "J")
              'neoment-room-info-set-join-rule)))

(ert-deftest neoment-moderation-info-change-join-rule ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10"
          (neoment-room-join-rules room) '(:rule "invite" :allow nil))
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "Room ID:")
        (neoment-moderation-test-join '()
          (call-interactively (keymap-lookup neoment-room-info-mode-map "J"))
          (should (equal (plist-get (neoment-moderation-test-read 'completing-read)
                                    :prompt)
                         "Who can join Dev: ")))))))

(ert-deftest neoment-moderation-info-join-rule-on-invite ()
  (neoment-moderation-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (save-window-excursion
      (let ((buffer (neoment-room-info-open "!i:s")))
        (unwind-protect
            (with-current-buffer buffer
              (neoment-moderation-test-join '()
                (call-interactively (keymap-lookup neoment-room-info-mode-map "J"))
                (should-not neoment-moderation-test--reads)))
          (kill-buffer buffer))))
    (should (neoment-test-message-p "Only available in joined rooms"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-info-open-fetches-unknown-join-rules ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (req)
          (if (string-search "m.room.join_rules" (plist-get req :url))
              '(:ok ((join_rule . "public")))
            'pending))
      (neoment-moderation-test-info-buffer
        (should (member neoment-moderation-test-join-path (neoment-test-request-urls)))
        (should (string-search "Access: Public (anyone can join) [J] change"
                               (buffer-string)))))))

(ert-deftest neoment-moderation-info-open-known-join-rules ()
  (neoment-moderation-test
    (setf (neoment-room-join-rules room) '(:rule "invite" :allow nil))
    (neoment-moderation-test-info-buffer
      (should-not (seq-some (lambda (url) (string-search "m.room.join_rules" url))
                            (neoment-test-request-urls))))))

;;;; Addresses (issue #261)

(defconst neoment-moderation-test-hs "https://hs.example/_matrix/client/v3"
  "Client API URL prefix of the test homeserver.")

(defun neoment-moderation-test-alias-url (alias)
  "Return the URL of the room address ALIAS in the room directory."
  (concat neoment-moderation-test-hs "/directory/room/" (url-hexify-string alias)))

(defconst neoment-moderation-test-canonical-url
  (concat "https://hs.example"
          (neoment-api-room-path "!r:s" "state" "m.room.canonical_alias" ""))
  "URL of the `m.room.canonical_alias' state of !r:s.")

(defconst neoment-moderation-test-visibility-url
  (concat neoment-moderation-test-hs "/directory/list/room/%21r%3As")
  "URL of the room directory visibility of !r:s.")

(defvar neoment-moderation-test--address-requests nil
  "Requests answered by the last `neoment-moderation-test-address-handler'.")

(defun neoment-moderation-test-address-handler (&rest props)
  "Return a request handler for the address requests.
PROPS answer each request: :canonical the canonical alias GET (default
404), :local the local addresses GET (default none), :visibility the
directory visibility GET (default private), :create the address PUT,
:delete the address DELETE, :publish the canonical alias PUT and
:directory the directory PUT (default success).  Other requests stay
pending.  Requests are also recorded in
`neoment-moderation-test--address-requests', which outlives BODY."
  (setq neoment-moderation-test--address-requests nil)
  (lambda (req)
    (setq neoment-moderation-test--address-requests
          (append neoment-moderation-test--address-requests (list req)))
    (let ((url (plist-get req :url))
          (method (plist-get req :method)))
      (cond
       ((equal url neoment-moderation-test-canonical-url)
        (if (eq method 'get)
            (or (plist-get props :canonical)
                '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Not found")))
          (or (plist-get props :publish) '(:ok ((event_id . "$e"))))))
       ((string-suffix-p "/aliases" url)
        (or (plist-get props :local) '(:ok ((aliases)))))
       ((equal url neoment-moderation-test-visibility-url)
        (if (eq method 'get)
            (or (plist-get props :visibility) '(:ok ((visibility . "private"))))
          (or (plist-get props :directory) '(:ok nil))))
       ((string-search "/directory/room/" url)
        (if (eq method 'put)
            (or (plist-get props :create) '(:ok nil))
          (or (plist-get props :delete) '(:ok nil))))
       ((string-search "/members" url) '(:ok ((chunk))))
       (t 'pending)))))

(defvar neoment-moderation-test--address-reads nil
  "Reads during `neoment-moderation-test-addresses', oldest first.
Each is a plist (:fn FN :prompt P :candidates C :default D).")

(defmacro neoment-moderation-test-addresses (answers &rest body)
  "Run BODY answering the prompts from the plist ANSWERS.
:string is a list of answers to `read-string', used in turn; :choice
answers `completing-read' (a string, or `default' for its default),
:multi (a list) `completing-read-multiple' and :yn `y-or-n-p'."
  (declare (indent 1))
  `(let ((neoment-moderation-test--address-reads nil)
         (answers ,answers))
     (cl-flet ((record (fn prompt &optional collection default)
                 (setq neoment-moderation-test--address-reads
                       (append neoment-moderation-test--address-reads
                               (list (list :fn fn :prompt prompt
                                           :candidates (and collection
                                                            (all-completions "" collection))
                                           :default default))))))
       (cl-letf (((symbol-function 'read-string)
                  (lambda (prompt &rest _)
                    (record 'read-string prompt)
                    (pop (plist-get answers :string))))
                 ((symbol-function 'completing-read)
                  (lambda (prompt collection &optional _pred _req _initial _hist default
                                  &rest _)
                    (record 'completing-read prompt collection default)
                    (let ((a (plist-get answers :choice)))
                      (if (eq a 'default) (or default "") a))))
                 ((symbol-function 'completing-read-multiple)
                  (lambda (prompt collection &optional _pred _req initial &rest _)
                    (record 'completing-read-multiple prompt collection initial)
                    (plist-get answers :multi)))
                 ((symbol-function 'y-or-n-p)
                  (lambda (prompt)
                    (record 'y-or-n-p prompt)
                    (plist-get answers :yn))))
         ,@body))))

(defun neoment-moderation-test-address-read (fn)
  "Return the first read recorded with FN."
  (seq-find (lambda (r) (eq (plist-get r :fn) fn))
            neoment-moderation-test--address-reads))

(defun neoment-moderation-test-requests-to (url &optional method)
  "Return the requests to URL, with METHOD when non-nil.
They are those of the last address handler."
  (seq-filter (lambda (r) (and (equal (plist-get r :url) url)
                               (or (null method) (eq (plist-get r :method) method))))
              neoment-moderation-test--address-requests))

(defun neoment-moderation-test-published ()
  "Return the JSON bodies of the canonical alias PUTs."
  (mapcar (lambda (r) (neoment-json-encode (plist-get r :json)))
          (neoment-moderation-test-requests-to
           neoment-moderation-test-canonical-url 'put)))

(defun neoment-moderation-test-admin (room)
  "Make the user an admin of ROOM."
  (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}"))

;;;; API

(ert-deftest neoment-moderation-api-address-requests ()
  (neoment-moderation-test
    (neoment-api-room-aliases "!r:s" #'ignore)
    (neoment-api-create-alias "#dev:s" "!r:s" #'ignore)
    (neoment-api-delete-alias "#dev:s" #'ignore)
    (neoment-api-room-visibility "!r:s" #'ignore)
    (pcase-let ((`(,aliases ,create ,delete ,visibility) neoment-test--requests))
      (should (eq (plist-get aliases :method) 'get))
      (should (equal (plist-get aliases :url) (neoment-moderation-test-url "aliases")))
      (should (eq (plist-get create :method) 'put))
      (should (equal (plist-get create :url)
                     (concat neoment-moderation-test-hs "/directory/room/%23dev%3As")))
      (should (equal (neoment-json-encode (plist-get create :json))
                     "{\"room_id\":\"!r:s\"}"))
      (should (eq (plist-get delete :method) 'delete))
      (should (equal (plist-get delete :url)
                     (concat neoment-moderation-test-hs "/directory/room/%23dev%3As")))
      (should (eq (plist-get visibility :method) 'get))
      (should (equal (plist-get visibility :url) neoment-moderation-test-visibility-url)))))

;;;; Fetches

(ert-deftest neoment-moderation-fetch-local-addresses-sorted ()
  (neoment-moderation-test
    (should (eq (neoment-room-local-aliases room) :unknown))
    (let (got)
      (neoment-test-with-http (lambda (_) '(:ok ((aliases "#dev:s" "#a:s"))))
        (neoment-moderation-fetch-local-addresses "!r:s" (lambda (r) (setq got r))))
      (should (plist-get got :ok)))
    (should (equal (neoment-room-local-aliases room) '("#a:s" "#dev:s")))))

(ert-deftest neoment-moderation-fetch-canonical-alias-404 ()
  (neoment-moderation-test
    (let ((count (hash-table-count (neoment-room-messages room))))
      (neoment-test-with-http (neoment-moderation-test-address-handler)
        (neoment-moderation-fetch-canonical-alias "!r:s"))
      (should (equal (neoment-room-canonical-alias room) '(:alias nil :alt nil)))
      (should (= count (hash-table-count (neoment-room-messages room)))))))

(ert-deftest neoment-moderation-fetch-canonical-alias-success ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#d:s"))))
      (neoment-moderation-fetch-canonical-alias "!r:s"))
    (should (equal (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt ("#d:s"))))
    (should (equal (neoment-room-aliases room) '("#dev:s" "#d:s")))
    (should (zerop (hash-table-count (neoment-room-messages room))))))

(ert-deftest neoment-moderation-fetch-directory-visibility-public ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler :visibility '(:ok ((visibility . "public"))))
      (neoment-moderation-fetch-directory-visibility "!r:s"))
    (should (equal (neoment-room-directory-visibility room) "public"))))

(ert-deftest neoment-moderation-address-fetch-errors-keep-slots ()
  (neoment-moderation-test
    (setf (neoment-room-local-aliases room) '("#a:s")
          (neoment-room-canonical-alias room) '(:alias "#a:s" :alt nil)
          (neoment-room-directory-visibility room) "public")
    (let ((calls 0))
      (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "Boom")))
        (neoment-moderation-fetch-local-addresses "!r:s" (lambda (_) (cl-incf calls)))
        (neoment-moderation-fetch-canonical-alias "!r:s" (lambda (_) (cl-incf calls)))
        (neoment-moderation-fetch-directory-visibility "!r:s" (lambda (_) (cl-incf calls))))
      (should (= calls 3)))
    (should (equal (neoment-room-local-aliases room) '("#a:s")))
    (should (equal (neoment-room-canonical-alias room) '(:alias "#a:s" :alt nil)))
    (should (equal (neoment-room-directory-visibility room) "public"))
    (should-not neoment-test--messages)))

(ert-deftest neoment-moderation-fetch-canonical-alias-live-event-wins ()
  (neoment-moderation-test
    (let (answer)
      (neoment-test-with-http (lambda (req) (setq answer (plist-get req :callback)) 'pending)
        (neoment-moderation-fetch-canonical-alias "!r:s")
        (neoment-events-handle room (neoment-test-event
                                     "m.room.canonical_alias" :state-key ""
                                     :content '((alias . "#new:s"))))
        (funcall answer '(:ok ((alias . "#old:s"))))))
    (should (equal (neoment-room-canonical-alias room) '(:alias "#new:s" :alt nil)))))

;;;; Local addresses

(ert-deftest neoment-moderation-read-alias-localpart-prompts ()
  (neoment-moderation-test
    (neoment-moderation-test-addresses '(:string ("dev team" "#dev"))
      (should (equal (neoment-read-alias-localpart "New address") "dev"))
      (should (equal (mapcar (lambda (r) (plist-get r :prompt))
                             neoment-moderation-test--address-reads)
                     '("New address: #" "New address (no spaces or ':'): #"))))))

(ert-deftest neoment-moderation-add-address ()
  (neoment-moderation-test
    (setf (neoment-room-local-aliases room) '("#z:s"))
    (neoment-moderation-test-levels room "{}")
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:string ("dev"))
        (neoment-moderation-add-address "!r:s")
        (should (equal (plist-get (car neoment-moderation-test--address-reads) :prompt)
                       "New address: #"))
        ;; No permission to publish: no question.
        (should-not (neoment-moderation-test-address-read 'y-or-n-p)))
      (let ((put (car (neoment-moderation-test-requests-to
                       (neoment-moderation-test-alias-url "#dev:s") 'put))))
        (should put)
        (should (equal (neoment-json-encode (plist-get put :json))
                       "{\"room_id\":\"!r:s\"}"))))
    (should (neoment-test-message-p "Added #dev:s"))
    (should (equal (neoment-room-local-aliases room) '("#dev:s" "#z:s")))))

(ert-deftest neoment-moderation-add-address-leading-hash-and-invalid ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:string ("dev team" "#dev"))
        (neoment-moderation-add-address "!r:s"))
      (should (= (length (seq-filter (lambda (r) (eq (plist-get r :method) 'put))
                                     neoment-test--requests))
                 1))
      (should (neoment-moderation-test-requests-to
               (neoment-moderation-test-alias-url "#dev:s") 'put)))))

(ert-deftest neoment-moderation-add-address-taken ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :create '(:error (:status 409 :errcode "M_UNKNOWN" :error "Room alias already exists")))
      (neoment-moderation-test-addresses '(:string ("dev"))
        (neoment-moderation-add-address "!r:s")))
    (let ((msg "[Neoment] #dev:s is already taken"))
      (should (member msg neoment-test--messages))
      (should (eq (neoment-test-message-level msg) 'error)))
    (should-not (neoment-test-message-p "Added #dev:s"))))

(ert-deftest neoment-moderation-add-address-forbidden ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :create '(:error (:status 403 :errcode "M_FORBIDDEN" :error "No")))
      (neoment-moderation-test-addresses '(:string ("dev"))
        (neoment-moderation-add-address "!r:s")))
    (should (neoment-test-message-p "Not allowed to add the address #dev:s in Dev: No"))))

(ert-deftest neoment-moderation-add-first-address-becomes-main ()
  (neoment-moderation-test
    (neoment-moderation-test-admin room)
    (setf (neoment-room-canonical-alias room) '(:alias nil :alt nil))
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:string ("dev") :yn t)
        (neoment-moderation-add-address "!r:s")
        (should (equal (plist-get (neoment-moderation-test-address-read 'y-or-n-p) :prompt)
                       "Make #dev:s the main address of Dev? "))))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#dev:s\",\"alt_aliases\":[]}")))
    (should (equal (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt nil)))
    (should (neoment-test-message-p "Changed the published addresses of Dev"))))

(ert-deftest neoment-moderation-add-address-offered-as-alternative ()
  (neoment-moderation-test
    (neoment-moderation-test-admin room)
    (setf (neoment-room-canonical-alias room) '(:alias "#main:s" :alt nil))
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#main:s"))))
      (neoment-moderation-test-addresses '(:string ("dev") :yn t)
        (neoment-moderation-add-address "!r:s")
        (should (equal (plist-get (neoment-moderation-test-address-read 'y-or-n-p) :prompt)
                       "Publish #dev:s as an alternative address of Dev? "))))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#main:s\",\"alt_aliases\":[\"#dev:s\"]}")))))

(ert-deftest neoment-moderation-add-address-unknown-main-is-fetched ()
  (neoment-moderation-test
    (neoment-moderation-test-admin room)
    ;; Unknown recorded published addresses, but the room has a main one.
    (setf (neoment-room-canonical-alias room) nil)
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#main:s") (alt_aliases "#o:s"))))
      (neoment-moderation-test-addresses '(:string ("dev") :yn t)
        (neoment-moderation-add-address "!r:s")
        (should (equal (mapcar (lambda (r) (plist-get r :prompt))
                               (seq-filter (lambda (r) (eq (plist-get r :fn) 'y-or-n-p))
                                           neoment-moderation-test--address-reads))
                       '("Publish #dev:s as an alternative address of Dev? ")))))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#main:s\",\"alt_aliases\":[\"#o:s\",\"#dev:s\"]}")))))

(ert-deftest neoment-moderation-add-address-stale-no-main ()
  (neoment-moderation-test
    (neoment-moderation-test-admin room)
    ;; Recorded without a main address, but one was set since.
    (setf (neoment-room-canonical-alias room) '(:alias nil :alt nil))
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#main:s"))))
      (neoment-moderation-test-addresses '(:string ("dev") :yn t)
        (neoment-moderation-add-address "!r:s")
        (should (equal (plist-get (neoment-moderation-test-address-read 'y-or-n-p) :prompt)
                       "Publish #dev:s as an alternative address of Dev? "))))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#main:s\",\"alt_aliases\":[\"#dev:s\"]}")))))

(ert-deftest neoment-moderation-add-address-offer-declined ()
  (neoment-moderation-test
    (neoment-moderation-test-admin room)
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:string ("dev") :yn nil)
        (neoment-moderation-add-address "!r:s")
        (should (neoment-moderation-test-address-read 'y-or-n-p))))
    (should-not (neoment-moderation-test-published))))

(ert-deftest neoment-moderation-add-address-unknown-local-fetched ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (should (eq (neoment-room-local-aliases room) :unknown))
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :local '(:ok ((aliases "#z:s" "#dev:s"))))
      (neoment-moderation-test-addresses '(:string ("dev"))
        (neoment-moderation-add-address "!r:s"))
      (should (neoment-moderation-test-requests-to
               (neoment-moderation-test-url "aliases") 'get)))
    (should (equal (neoment-room-local-aliases room) '("#dev:s" "#z:s")))))

(ert-deftest neoment-moderation-remove-address-at-point ()
  (neoment-moderation-test
    (setf (neoment-room-local-aliases room) '("#a:s" "#old:s"))
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-moderation-remove-address "!r:s" "#old:s")
        (should (equal (plist-get (neoment-moderation-test-address-read 'y-or-n-p) :prompt)
                       "Remove the address #old:s? ")))
      (should (neoment-moderation-test-requests-to
               (neoment-moderation-test-alias-url "#old:s") 'delete))
      ;; Not published: nothing else is sent.
      (should-not (neoment-moderation-test-published)))
    (should (neoment-test-message-p "Removed #old:s"))
    (should (equal (neoment-room-local-aliases room) '("#a:s")))))

(ert-deftest neoment-moderation-remove-address-declined ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:yn nil)
        (neoment-moderation-remove-address "!r:s" "#old:s"))
      (should-not neoment-test--requests))))

(ert-deftest neoment-moderation-remove-address-reads-local-addresses ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler :local '(:ok ((aliases "#b:s" "#a:s"))))
      (neoment-moderation-test-addresses '(:choice "#b:s" :yn t)
        (neoment-moderation-remove-address "!r:s")
        (should (equal (plist-get (neoment-moderation-test-address-read 'completing-read)
                                  :candidates)
                       '("#a:s" "#b:s"))))
      (should (neoment-moderation-test-requests-to
               (neoment-moderation-test-alias-url "#b:s") 'delete)))))

(ert-deftest neoment-moderation-remove-address-none ()
  (neoment-moderation-test
    (setf (neoment-room-local-aliases room) nil)
    (neoment-moderation-test-addresses '()
      (neoment-moderation-remove-address "!r:s")
      (should-not neoment-moderation-test--address-reads))
    (should (neoment-test-message-p "Dev has no local addresses"))))

(ert-deftest neoment-moderation-remove-someone-elses-address ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :delete '(:error (:status 403 :errcode "M_FORBIDDEN"
                                   :error "You don't have permission")))
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-moderation-remove-address "!r:s" "#x:s")))
    (should (neoment-test-message-p
             "Not allowed to remove the address #x:s in Dev: You don't have permission"))))

(ert-deftest neoment-moderation-removed-main-address-unpublished ()
  (neoment-moderation-test
    (neoment-moderation-test-admin room)
    (setf (neoment-room-local-aliases room) '("#dev:s"))
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#d:s"))))
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-moderation-remove-address "!r:s" "#dev:s")))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alt_aliases\":[\"#d:s\"]}")))))

(ert-deftest neoment-moderation-removed-address-not-unpublished-without-level ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (neoment-test-with-http
        (neoment-moderation-test-address-handler :canonical '(:ok ((alias . "#dev:s"))))
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-moderation-remove-address "!r:s" "#dev:s")))
    (should-not (neoment-moderation-test-published))))

;;;; Published addresses

(ert-deftest neoment-moderation-published-addresses-regular-member ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (dolist (fn (list #'neoment-moderation-set-main-address
                      #'neoment-moderation-set-alt-addresses))
      (setq neoment-test--messages nil)
      (neoment-moderation-test-addresses '()
        (funcall fn "!r:s")
        (should-not neoment-moderation-test--address-reads))
      (should (neoment-test-message-p
               "You need power level 50 to change the published addresses in Dev")))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-stale-published-addresses ()
  (neoment-moderation-test
    (setf (neoment-room-canonical-alias room) '(:alias "#old:s" :alt nil))
    (neoment-test-with-http
        (neoment-moderation-test-address-handler :canonical '(:ok ((alias . "#new:s"))))
      (neoment-moderation-test-addresses '(:choice default)
        (neoment-moderation-set-main-address "!r:s")
        (should (equal (plist-get (neoment-moderation-test-address-read 'completing-read)
                                  :default)
                       "#new:s"))))
    (should (neoment-test-message-p "Main address of Dev is unchanged"))
    (should-not (neoment-moderation-test-published))))

(ert-deftest neoment-moderation-published-addresses-fetch-fails ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler :canonical '(:error (:status 500 :error "Boom")))
      (neoment-moderation-test-addresses '()
        (neoment-moderation-set-main-address "!r:s")
        (should-not neoment-moderation-test--address-reads)))
    (should (neoment-test-message-p "Failed to fetch the addresses of Dev: Boom"))))

(ert-deftest neoment-moderation-published-address-of-another-room ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :publish '(:error (:status 400 :errcode "M_BAD_ALIAS"
                                    :error "Room alias #x:s does not point to the room")))
      (neoment-moderation-test-addresses '(:choice "#x:s")
        (neoment-moderation-set-main-address "!r:s")))
    (should (neoment-test-message-p
             "Failed to change the published addresses: Room alias #x:s does not point to the room"))
    (should (equal (neoment-room-canonical-alias room) '(:alias nil :alt nil)))))

(ert-deftest neoment-moderation-choose-main-address ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s")))
         :local '(:ok ((aliases "#dev:s" "#a:s"))))
      (neoment-moderation-test-addresses '(:choice "#a:s")
        (neoment-moderation-set-main-address "!r:s")
        (let ((read (neoment-moderation-test-address-read 'completing-read)))
          (should (equal (plist-get read :prompt) "Main address of Dev: "))
          (should (equal (plist-get read :candidates) '("#a:s" "#dev:s" "No main address")))
          (should (equal (plist-get read :default) "#dev:s")))))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#a:s\",\"alt_aliases\":[]}")))
    (should (neoment-test-message-p "Changed the published addresses of Dev"))))

(ert-deftest neoment-moderation-main-address-typed ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:choice " #dev:other ")
        (neoment-moderation-set-main-address "!r:s")))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#dev:other\",\"alt_aliases\":[]}")))))

(ert-deftest neoment-moderation-main-address-not-an-address ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:choice "dev")
        (neoment-moderation-set-main-address "!r:s")))
    (should (neoment-test-message-p "Not a room address: dev"))
    (should-not (neoment-moderation-test-published))))

(ert-deftest neoment-moderation-alternative-made-main ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#a:s") (alt_aliases "#b:s"))))
      (neoment-moderation-test-addresses '(:choice "#b:s")
        (neoment-moderation-set-main-address "!r:s")))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#b:s\",\"alt_aliases\":[]}")))
    (should (equal (neoment-room-canonical-alias room) '(:alias "#b:s" :alt nil)))))

(ert-deftest neoment-moderation-clear-main-address ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#a:s") (alt_aliases "#b:s"))))
      (neoment-moderation-test-addresses '(:choice "No main address")
        (neoment-moderation-set-main-address "!r:s")))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alt_aliases\":[\"#b:s\"]}")))))

(ert-deftest neoment-moderation-main-address-unchanged ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler :canonical '(:ok ((alias . "#a:s"))))
      (neoment-moderation-test-addresses '(:choice "#a:s")
        (neoment-moderation-set-main-address "!r:s")))
    (should (neoment-test-message-p "Main address of Dev is unchanged"))
    (should-not (neoment-moderation-test-published))))

(ert-deftest neoment-moderation-add-an-alternative ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#d:s")))
         :local '(:ok ((aliases "#x:s"))))
      (neoment-moderation-test-addresses '(:multi ("#d:s" " #x:s"))
        (neoment-moderation-set-alt-addresses "!r:s")
        (let ((read (neoment-moderation-test-address-read 'completing-read-multiple)))
          (should (equal (plist-get read :prompt) "Alternative addresses of Dev: "))
          (should (equal (plist-get read :candidates) '("#d:s" "#x:s")))
          (should (equal (plist-get read :default) "#d:s")))))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#dev:s\",\"alt_aliases\":[\"#d:s\",\"#x:s\"]}")))))

(ert-deftest neoment-moderation-unchanged-alternatives ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alt_aliases "#a:s" "#b:s"))))
      (neoment-moderation-test-addresses '(:multi ("#b:s" "#a:s"))
        (neoment-moderation-set-alt-addresses "!r:s")))
    (should (neoment-test-message-p "Alternative addresses of Dev are unchanged"))
    (should-not (neoment-moderation-test-published))))

(ert-deftest neoment-moderation-clear-alternatives ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#a:s"))))
      (neoment-moderation-test-addresses '(:multi nil)
        (neoment-moderation-set-alt-addresses "!r:s")))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#dev:s\",\"alt_aliases\":[]}")))))

(ert-deftest neoment-moderation-unpublish-main-address ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#d:s"))))
      (neoment-moderation-test-addresses '()
        (neoment-moderation-unpublish-address "!r:s" "#dev:s")
        (should-not neoment-moderation-test--address-reads)))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alt_aliases\":[\"#d:s\"]}")))))

(ert-deftest neoment-moderation-publish-local-address-as-alternative ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#d:s"))))
      (neoment-moderation-publish-address "!r:s" "#x:s"))
    (should (equal (neoment-moderation-test-published)
                   '("{\"alias\":\"#dev:s\",\"alt_aliases\":[\"#d:s\",\"#x:s\"]}")))))

;;;; Room directory

(ert-deftest neoment-moderation-toggle-directory-publish ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-moderation-toggle-directory "!r:s")
        (should (equal (plist-get (neoment-moderation-test-address-read 'y-or-n-p) :prompt)
                       "Publish Dev in the room directory of s? ")))
      (let ((put (car (neoment-moderation-test-requests-to
                       neoment-moderation-test-visibility-url 'put))))
        (should (equal (neoment-json-encode (plist-get put :json))
                       "{\"visibility\":\"public\"}"))))
    (should (equal (neoment-room-directory-visibility room) "public"))
    (should (neoment-test-message-p "Published Dev in the room directory"))))

(ert-deftest neoment-moderation-toggle-directory-remove ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler :visibility '(:ok ((visibility . "public"))))
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-moderation-toggle-directory "!r:s")
        (should (equal (plist-get (neoment-moderation-test-address-read 'y-or-n-p) :prompt)
                       "Remove Dev from the room directory of s? ")))
      (let ((put (car (neoment-moderation-test-requests-to
                       neoment-moderation-test-visibility-url 'put))))
        (should (equal (neoment-json-encode (plist-get put :json))
                       "{\"visibility\":\"private\"}"))))
    (should (equal (neoment-room-directory-visibility room) "private"))
    (should (neoment-test-message-p "Removed Dev from the room directory"))))

(ert-deftest neoment-moderation-toggle-directory-invite-only-room ()
  (neoment-moderation-test
    (setf (neoment-room-join-rules room) '(:rule "invite" :allow nil))
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-addresses '(:yn nil)
        (neoment-moderation-toggle-directory "!r:s")
        (should (equal (plist-get (neoment-moderation-test-address-read 'y-or-n-p) :prompt)
                       "Dev is not public. Publish it in the room directory of s anyway? ")))
      (should-not (neoment-moderation-test-requests-to
                   neoment-moderation-test-visibility-url 'put)))))

(ert-deftest neoment-moderation-toggle-directory-server-refuses ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :directory '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Not allowed")))
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-moderation-toggle-directory "!r:s")))
    (should (neoment-test-message-p
             "Not allowed to publish the room in the room directory in Dev: Not allowed"))
    (should (equal (neoment-room-directory-visibility room) "private"))))

(ert-deftest neoment-moderation-toggle-directory-fetch-fails ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler :visibility '(:error (:status 500 :error "Boom")))
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-moderation-toggle-directory "!r:s")
        (should-not neoment-moderation-test--address-reads)))
    (should (neoment-test-message-p
             "Failed to fetch the directory visibility of Dev: Boom"))))

(ert-deftest neoment-moderation-publish-offer-records-visibility ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http
        (neoment-moderation-test-join-handler '(:ok ((join_rule . "invite"))))
      (neoment-moderation-test-join '(:rule "Public (anyone can join)" :yn t)
        (neoment-moderation-set-join-rule "!r:s")))
    (should (equal (neoment-room-directory-visibility room) "public"))
    (should (member "Room directory: Published [V] toggle"
                    (neoment-moderation-test-info-lines)))))

(ert-deftest neoment-moderation-address-commands-need-joined-room ()
  (neoment-moderation-test
    (dolist (fn (list #'neoment-moderation-add-address
                      #'neoment-moderation-remove-address
                      #'neoment-moderation-set-main-address
                      #'neoment-moderation-set-alt-addresses
                      #'neoment-moderation-toggle-directory))
      (setq neoment-test--messages nil)
      (neoment-moderation-test-addresses '()
        (funcall fn "!invite:s")
        (should-not neoment-moderation-test--address-reads))
      (should (neoment-test-message-p "Only available in joined rooms")))
    (should-not neoment-test--requests)))

;;;; Room info: addresses

(defun neoment-moderation-test-links ()
  "Return the lines of the Links section of !r:s, without its title."
  (let ((lines (neoment-moderation-test-info-lines)))
    (seq-take-while (lambda (l) (not (string-empty-p l)))
                    (cdr (member "── Links ──" lines)))))

(ert-deftest neoment-moderation-info-room-with-addresses ()
  (neoment-moderation-test
    (setf (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt ("#d:s"))
          (neoment-room-local-aliases room) '("#d:s" "#dev:s")
          (neoment-room-directory-visibility room) "public")
    (should (equal (neoment-moderation-test-links)
                   '("Room ID: !r:s"
                     "Main address: #dev:s"
                     "Alternative addresses:"
                     "  - #d:s"
                     "Local addresses: [A] add"
                     "  - #d:s"
                     "  - #dev:s"
                     "Room directory: Published [V] toggle"
                     "[RET] address actions [m] main [p] alternatives [D] remove")))
    (let ((main (neoment-moderation-test-info-line "Main address:"))
          (hint (neoment-moderation-test-info-line "[RET] address actions")))
      (should (equal (get-text-property 0 'neoment-address main) "#dev:s"))
      (should (eq (get-text-property 0 'face hint) 'neoment-comment)))
    (should (eq (get-text-property
                 (string-search "[V]" (neoment-moderation-test-info-line "Room directory"))
                 'face (neoment-moderation-test-info-line "Room directory"))
                'neoment-comment))))

(ert-deftest neoment-moderation-info-room-without-addresses ()
  (neoment-moderation-test
    (setf (neoment-room-canonical-alias room) '(:alias nil :alt nil)
          (neoment-room-local-aliases room) nil
          (neoment-room-directory-visibility room) "private")
    (should (equal (neoment-moderation-test-links)
                   '("Room ID: !r:s"
                     "Main address: None"
                     "Local addresses: [A] add"
                     "Room directory: Not published [V] toggle"
                     "[RET] address actions [m] main [p] alternatives [D] remove")))
    (should-not (get-text-property 0 'neoment-address
                                   (neoment-moderation-test-info-line "Main address:")))))

(ert-deftest neoment-moderation-info-invite-aliases ()
  (neoment-moderation-test
    (let ((invite (neoment-get-invited-room "!i:s")))
      (setf (neoment-invited-room-name invite) "inv"
            (neoment-invited-room-alias invite) "#dev:s"))
    (let ((lines (neoment-moderation-test-info-lines "!i:s")))
      (should (equal (cadr (member "Aliases:" lines)) "  - #dev:s"))
      (should-not (seq-some (lambda (l) (string-prefix-p "Main address" l)) lines)))))

(ert-deftest neoment-moderation-info-address-hint-shown ()
  (neoment-moderation-test
    (let ((lines (neoment-moderation-test-info-lines)))
      (should (equal (cadr (cl-member "Room directory:" lines :test #'string-prefix-p))
                     "[RET] address actions [m] main [p] alternatives [D] remove")))))

(ert-deftest neoment-moderation-info-directory-visibility-on-open ()
  (neoment-moderation-test
    (setf (neoment-room-canonical-alias room) '(:alias nil :alt nil))
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-info-buffer
        (should (neoment-moderation-test-requests-to
                 neoment-moderation-test-visibility-url 'get))
        (should (neoment-moderation-test-requests-to
                 (neoment-moderation-test-url "aliases") 'get))
        (should (string-search "Room directory: Not published [V] toggle"
                               (buffer-string)))))))

(ert-deftest neoment-moderation-info-known-published-addresses ()
  (neoment-moderation-test
    (setf (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt nil))
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-info-buffer
        (should-not (neoment-moderation-test-requests-to
                     neoment-moderation-test-canonical-url))))))

(ert-deftest neoment-moderation-info-unknown-published-addresses-fetched ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s")))
         :local '(:ok ((aliases "#dev:s"))))
      (neoment-moderation-test-info-buffer
        (should (string-search "Main address: #dev:s" (buffer-string)))
        (should (string-search "Local addresses: [A] add\n  - #dev:s" (buffer-string)))))))

(ert-deftest neoment-moderation-info-address-keys ()
  (should (eq (keymap-lookup neoment-room-info-mode-map "A") 'neoment-room-info-add-address))
  (should (eq (keymap-lookup neoment-room-info-mode-map "m")
              'neoment-room-info-set-main-address))
  (should (eq (keymap-lookup neoment-room-info-mode-map "p")
              'neoment-room-info-set-alt-addresses))
  (should (eq (keymap-lookup neoment-room-info-mode-map "V")
              'neoment-room-info-toggle-directory)))

(ert-deftest neoment-moderation-info-add-address-key ()
  (neoment-moderation-test
    (setf (neoment-room-canonical-alias room) '(:alias nil :alt nil))
    ;; No permission to publish: the published addresses are not fetched,
    ;; and nor are the local ones again (the fake server would leave the
    ;; new address out).
    (neoment-moderation-test-levels room "{}")
    (neoment-test-with-http (neoment-moderation-test-address-handler)
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "Room ID:")
        (neoment-moderation-test-addresses '(:string ("dev"))
          (call-interactively (keymap-lookup neoment-room-info-mode-map "A"))
          (should (equal (plist-get (neoment-moderation-test-address-read 'read-string)
                                    :prompt)
                         "New address: #")))
        (should (string-search "Local addresses: [A] add\n  - #dev:s" (buffer-string)))))))

(defun neoment-moderation-test-room-info-addresses (room)
  "Give ROOM addresses: main #dev:s, alternative #dev:other, local #dev:s, #x:s."
  (setf (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt ("#dev:other"))
        (neoment-room-local-aliases room) '("#dev:s" "#x:s")))

(defun neoment-moderation-test-info-handler ()
  "Return an address handler agreeing with the addresses of the info tests."
  (neoment-moderation-test-address-handler
   :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#dev:other")))
   :local '(:ok ((aliases "#dev:s" "#x:s")))))

(ert-deftest neoment-moderation-info-unpublish-another-servers-address ()
  (neoment-moderation-test
    (neoment-moderation-test-room-info-addresses room)
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#dev:other")))
         :local '(:ok ((aliases "#dev:s" "#x:s"))))
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "- #dev:other")
        (neoment-moderation-test-addresses '(:yn t)
          (call-interactively (keymap-lookup neoment-room-info-mode-map "D"))
          (should (equal (mapcar (lambda (r) (plist-get r :prompt))
                                 neoment-moderation-test--address-reads)
                         '("Unpublish the address #dev:other? "))))
        (should-not (seq-some (lambda (r) (eq (plist-get r :method) 'delete))
                              neoment-test--requests))
        (should (equal (neoment-moderation-test-published)
                       '("{\"alias\":\"#dev:s\",\"alt_aliases\":[]}")))))))

(ert-deftest neoment-moderation-info-unpublish-needs-level ()
  (neoment-moderation-test
    (neoment-moderation-test-room-info-addresses room)
    (neoment-moderation-test-levels room "{}")
    (neoment-test-with-http (neoment-moderation-test-info-handler)
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "- #dev:other")
        (neoment-moderation-test-addresses '(:yn t)
          (call-interactively (keymap-lookup neoment-room-info-mode-map "D")))
        (should-not (neoment-moderation-test-published))))
    (should (neoment-test-message-p
             "You need power level 50 to change the published addresses in Dev"))))

(ert-deftest neoment-moderation-info-unpublish-declined ()
  (neoment-moderation-test
    (neoment-moderation-test-room-info-addresses room)
    (neoment-test-with-http (neoment-moderation-test-info-handler)
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "- #dev:other")
        (neoment-moderation-test-addresses '(:yn nil)
          (call-interactively (keymap-lookup neoment-room-info-mode-map "D")))
        (should-not (neoment-moderation-test-published))
        (should-not (neoment-moderation-test-requests-to
                     neoment-moderation-test-canonical-url))))))

(ert-deftest neoment-moderation-info-remove-unknown-local-fetches-first ()
  (neoment-moderation-test
    (setf (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt ("#x:s"))
          (neoment-room-local-aliases room) :unknown)
    ;; #x:s turns out to be local: it is removed, not unpublished.
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#x:s")))
         :local '(:ok ((aliases "#x:s"))))
      (neoment-moderation-test-addresses '(:yn nil)
        (neoment-room-info--remove-or-unpublish "!r:s" "#x:s")
        (should (equal (mapcar (lambda (r) (plist-get r :prompt))
                               neoment-moderation-test--address-reads)
                       '("Remove the address #x:s? ")))))
    (should (equal (neoment-room-local-aliases room) '("#x:s")))
    ;; #dev:s turns out not to be local: it is unpublished.
    (setf (neoment-room-local-aliases room) :unknown)
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :canonical '(:ok ((alias . "#dev:s") (alt_aliases "#x:s")))
         :local '(:ok ((aliases "#x:s"))))
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-room-info--remove-or-unpublish "!r:s" "#dev:s")
        (should (equal (plist-get (car neoment-moderation-test--address-reads) :prompt)
                       "Unpublish the address #dev:s? ")))
      (should (equal (neoment-moderation-test-published)
                     '("{\"alt_aliases\":[\"#x:s\"]}"))))))

(ert-deftest neoment-moderation-info-remove-unknown-local-fetch-fails ()
  (neoment-moderation-test
    (setf (neoment-room-local-aliases room) :unknown)
    (neoment-test-with-http
        (neoment-moderation-test-address-handler
         :local '(:error (:status 500 :error "Boom")))
      (neoment-moderation-test-addresses '(:yn t)
        (neoment-room-info--remove-or-unpublish "!r:s" "#dev:s")
        (should-not neoment-moderation-test--address-reads))
      (should-not (neoment-moderation-test-published)))
    (should (neoment-test-message-p "Failed to fetch the addresses of Dev: Boom"))))

(ert-deftest neoment-moderation-info-render-keeps-address-line ()
  (neoment-moderation-test
    (setf (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt nil)
          (neoment-room-local-aliases room) '("#dev:s" "#x:s"))
    (neoment-test-with-http (neoment-moderation-test-address-handler
                             :canonical '(:ok ((alias . "#dev:s")))
                             :local '(:ok ((aliases "#dev:s" "#x:s"))))
      (neoment-moderation-test-info-buffer
        ;; On the local #dev:s, also shown as the main address.
        (neoment-moderation-test-goto "Local addresses:")
        (forward-line 1)
        (should (equal (neoment-room-info--line-address) "#dev:s"))
        ;; Alternatives appear above: point follows the local #dev:s line.
        (setf (neoment-room-canonical-alias room)
              '(:alias "#dev:s" :alt ("#a:o" "#b:o")))
        (neoment-room-info-render-buffer)
        (should (equal (neoment-room-info--line-address) "#dev:s"))
        (should (save-excursion (forward-line -1)
                                (looking-at "Local addresses:")))
        ;; On the alternative #b:o, the alternative #a:o is removed.
        (neoment-moderation-test-goto "- #b:o")
        (setf (neoment-room-canonical-alias room) '(:alias "#dev:s" :alt ("#b:o")))
        (neoment-room-info-render-buffer)
        (should (equal (neoment-room-info--line-address) "#b:o"))))))

(ert-deftest neoment-moderation-info-main-address-line ()
  (neoment-moderation-test
    (neoment-moderation-test-room-info-addresses room)
    (neoment-test-with-http (neoment-moderation-test-info-handler)
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "Main address:")
        (neoment-moderation-test-addresses '(:yn nil)
          (call-interactively (keymap-lookup neoment-room-info-mode-map "D"))
          (should (equal (plist-get (neoment-moderation-test-address-read 'y-or-n-p)
                                    :prompt)
                         "Remove the address #dev:s? ")))))))

(ert-deftest neoment-moderation-info-local-address-actions ()
  (neoment-moderation-test
    (neoment-moderation-test-room-info-addresses room)
    (neoment-test-with-http (neoment-moderation-test-info-handler)
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "- #x:s")
        (neoment-moderation-test-addresses '(:choice nil)
          (call-interactively (keymap-lookup neoment-room-info-mode-map "RET"))
          (let ((read (neoment-moderation-test-address-read 'completing-read)))
            (should (equal (plist-get read :prompt) "Action for #x:s: "))
            (should (equal (plist-get read :candidates)
                           '("Make main address" "Publish as alternative"
                             "Remove address" "Copy address")))))
        ;; The main address and a published address of another server.
        (should (equal (mapcar #'car (neoment-room-info--address-actions room "#dev:s"))
                       '("Unpublish" "Remove address" "Copy address")))
        (should (equal (mapcar #'car (neoment-room-info--address-actions
                                      room "#dev:other"))
                       '("Make main address" "Unpublish" "Copy address")))))))

(ert-deftest neoment-moderation-info-copy-address ()
  (neoment-moderation-test
    (neoment-moderation-test-room-info-addresses room)
    (neoment-test-with-http (neoment-moderation-test-info-handler)
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "- #x:s")
        (let ((kill-ring nil))
          (neoment-moderation-test-addresses '(:choice "Copy address")
            (neoment-room-info-member-actions))
          (should (equal (car kill-ring) "#x:s"))
          (should (neoment-test-message-p "Copied #x:s")))))))

(ert-deftest neoment-moderation-info-make-main-from-line ()
  (neoment-moderation-test
    (neoment-moderation-test-room-info-addresses room)
    (neoment-test-with-http
        (neoment-moderation-test-info-handler)
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "- #x:s")
        (neoment-moderation-test-addresses '(:choice "Make main address")
          (neoment-room-info-member-actions)
          ;; Only the action is read.
          (should (= (length neoment-moderation-test--address-reads) 1)))
        (should (equal (neoment-moderation-test-published)
                       '("{\"alias\":\"#x:s\",\"alt_aliases\":[\"#dev:other\"]}")))
        (should (string-search "Main address: #x:s" (buffer-string)))))))

(ert-deftest neoment-moderation-info-remove-avatar-off-address-line ()
  (neoment-moderation-test
    (neoment-moderation-test-room-info-addresses room)
    (setf (neoment-room-avatar-url room) "mxc://s/av")
    (neoment-test-with-http (neoment-moderation-test-info-handler)
      (neoment-moderation-test-info-buffer
        (neoment-moderation-test-goto "Room ID:")
        (neoment-moderation-test-addresses '(:yn nil)
          (call-interactively (keymap-lookup neoment-room-info-mode-map "D"))
          (should (equal (plist-get (neoment-moderation-test-address-read 'y-or-n-p)
                                    :prompt)
                         "Remove the avatar of Dev? ")))))))

;;;; Permissions

(defun neoment-moderation-test-permission (label)
  "Return the permission LABEL, failing when there is none."
  (or (neoment-moderation--permission label)
      (error "No permission %s" label)))

(defun neoment-moderation-test-permission-level (label json)
  "Return the level of the permission LABEL under the content JSON."
  (neoment-moderation--permission-level
   (neoment-moderation-test-permission label)
   (neoment-power-levels-from-content (neoment-json-decode json))))

(ert-deftest neoment-moderation-permissions-order ()
  (should (equal (mapcar (lambda (p) (plist-get p :label)) neoment-moderation-permissions)
                 '("Default level for members" "Send messages" "Invite users"
                   "Kick users" "Ban users" "Remove others' messages"
                   "Notify everyone (@room)" "Change the name" "Change the topic"
                   "Change the avatar" "Change who can join"
                   "Change history visibility" "Change guest access"
                   "Change addresses" "Change other settings"
                   "Change permissions"))))

(ert-deftest neoment-moderation-permissions-moderation-keys ()
  (dolist (pair '(("Default level for members" . (top users_default))
                  ("Invite users" . (top invite))
                  ("Kick users" . (top kick))
                  ("Ban users" . (top ban))
                  ("Remove others' messages" . (top redact))
                  ("Notify everyone (@room)" . (notifications "room"))
                  ("Change other settings" . (top state_default))))
    (should (equal (plist-get (neoment-moderation-test-permission (car pair)) :key)
                   (cdr pair)))))

(ert-deftest neoment-moderation-permissions-state-keys ()
  (dolist (pair '(("Change the name" . "m.room.name")
                  ("Change the topic" . "m.room.topic")
                  ("Change the avatar" . "m.room.avatar")
                  ("Change who can join" . "m.room.join_rules")
                  ("Change history visibility" . "m.room.history_visibility")
                  ("Change guest access" . "m.room.guest_access")
                  ("Change addresses" . "m.room.canonical_alias")
                  ("Change permissions" . "m.room.power_levels")))
    (should (equal (plist-get (neoment-moderation-test-permission (car pair)) :key)
                   (list 'event (cdr pair))))))

(ert-deftest neoment-moderation-permission-messages-without-entry ()
  (let* ((content (neoment-json-decode "{\"events_default\": 0}"))
         (target (neoment-moderation--permission-target
                  (neoment-moderation-test-permission "Send messages") content)))
    (should (equal target '(top events_default)))
    (should (equal (neoment-json-encode
                    (neoment-moderation--content-with-permission content target 50))
                   "{\"events_default\":50}"))))

(ert-deftest neoment-moderation-permission-messages-with-entry ()
  (let* ((content (neoment-json-decode
                   "{\"events_default\": 0, \"events\": {\"m.room.message\": 10}}"))
         (target (neoment-moderation--permission-target
                  (neoment-moderation-test-permission "Send messages") content)))
    (should (equal target '(event "m.room.message")))
    (should (equal (neoment-json-encode
                    (neoment-moderation--content-with-permission content target 50))
                   "{\"events_default\":0,\"events\":{\"m.room.message\":50}}"))
    (should (equal (neoment-moderation-test-permission-level
                    "Send messages"
                    "{\"events_default\": 0, \"events\": {\"m.room.message\": 10}}")
                   10))))

(ert-deftest neoment-moderation-permission-state-without-entry ()
  (should (equal (neoment-moderation-test-permission-level
                  "Change the topic" "{\"state_default\": 75}")
                 75)))

(ert-deftest neoment-moderation-permission-empty-content ()
  (should (equal (neoment-moderation-test-permission-level "Kick users" "{}") 50))
  (should (equal (neoment-moderation-test-permission-level "Invite users" "{}") 0))
  (should (equal (neoment-moderation-test-permission-level "Default level for members" "{}")
                 0))
  (should (equal (neoment-moderation-test-permission-level "Send messages" "{}") 0))
  (should (equal (neoment-moderation-test-permission-level "Notify everyone (@room)" "{}")
                 50))
  (should (equal (neoment-moderation-test-permission-level "Change other settings" "{}")
                 50)))

(ert-deftest neoment-moderation-level-labels ()
  (should (equal (neoment-moderation-level-label 0 0) "Default (0)"))
  (should (equal (neoment-moderation-level-label 0 nil) "Default (0)"))
  (should (equal (neoment-moderation-level-label 75 0) "Custom (75)"))
  (should (equal (neoment-moderation-level-label 100 0) "Admin (100)"))
  (should (equal (neoment-moderation-level-label 50 50) "Moderator (50)"))
  (should (equal (neoment-moderation-level-label 10 10) "Default (10)"))
  (should (equal (neoment-moderation-level-label 'creator 0) "Creator")))

(ert-deftest neoment-moderation-permission-keeps-other-keys ()
  (let ((content (neoment-json-decode
                  "{\"ban\": 75, \"users\": {\"@me:s\": 100},
                    \"events\": {\"m.room.name\": 50}}")))
    (should (equal (neoment-json-encode
                    (neoment-moderation--content-with-permission
                     content '(notifications "room") 100))
                   (concat "{\"ban\":75,\"users\":{\"@me:s\":100},"
                           "\"events\":{\"m.room.name\":50},"
                           "\"notifications\":{\"room\":100}}")))
    ;; The fetched content is not modified.
    (should-not (assq 'notifications content))))

(ert-deftest neoment-moderation-permission-new-events-entry ()
  (let ((content (neoment-json-decode
                  "{\"events\": {\"m.room.name\": 50, \"m.room.topic\": 0}, \"kick\": 50}")))
    (should (equal (neoment-json-encode
                    (neoment-moderation--content-with-permission
                     content '(event "m.room.avatar") 100))
                   (concat "{\"events\":{\"m.room.name\":50,\"m.room.topic\":0,"
                           "\"m.room.avatar\":100},\"kick\":50}")))))

;;;; Change a required level

(ert-deftest neoment-moderation-required-kick-admin ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering
          (list :choice (lambda (prompt collection)
                          (should (equal prompt "Required level for Kick users (default Moderator (50)): "))
                          (should (equal collection '("Admin (100)" "Moderator (50)"
                                                      "Default (0)" "Custom...")))
                          "Admin (100)"))
        (neoment-moderation-set-required-level "!r:s" "Kick users"))
      (let ((put (car (neoment-moderation-test-posts))))
        (should (eq (plist-get put :method) 'put))
        (should (equal (plist-get put :url)
                       (neoment-moderation-test-url "state" "m.room.power_levels" ""))))
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"users\":{\"@me:s\":100},\"kick\":100}")))))

(ert-deftest neoment-moderation-required-current-as-default ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-accepting-defaults
        (neoment-moderation-set-required-level "!r:s" "Ban users")
        (should (equal (cl-third (car reads)) "Moderator (50)")))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "Ban users already needs Moderator (50)"))))

(ert-deftest neoment-moderation-required-custom ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering '(:choice "Custom..." :number 25)
        (neoment-moderation-set-required-level "!r:s" "Remove others' messages")
        (should (equal (neoment-moderation-test-prompted 'read-number) '("Level: "))))
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"users\":{\"@me:s\":100},\"redact\":25}")))))

(ert-deftest neoment-moderation-required-custom-default ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"kick\": 75}")
      (neoment-moderation-test-accepting-defaults
        (neoment-moderation-set-required-level "!r:s" "Kick users")
        (should (equal (reverse reads)
                       '((completing-read
                          "Required level for Kick users (default Custom...): "
                          "Custom...")
                         (read-number "Level: " 75)))))
      (should-not (neoment-moderation-test-posts)))))

(ert-deftest neoment-moderation-required-pick-permission ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}, \"kick\": 75}")
    (let (table)
      (neoment-test-with-http
          (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
        (neoment-moderation-test-answering
            (list :choice (lambda (prompt collection)
                            (if (equal prompt "Change permission: ")
                                (progn (setq table collection) "Invite users")
                              "Moderator (50)")))
          (neoment-moderation-set-required-level "!r:s")
          (should (equal (neoment-moderation-test-prompted 'completing-read)
                         '("Change permission: "
                           "Required level for Invite users (default Default (0)): ")))))
      (should (equal (all-completions "" table)
                     (mapcar (lambda (p) (plist-get p :label))
                             neoment-moderation-permissions)))
      (let* ((metadata (completion-metadata "" table nil))
             (annotate (completion-metadata-get metadata 'annotation-function)))
        (should (eq (completion-metadata-get metadata 'display-sort-function)
                    #'identity))
        (should (equal (funcall annotate "Kick users") "  Custom (75)"))
        (should (equal (funcall annotate "Invite users") "  Default (0)"))))
    (should (neoment-test-message-p "Invite users now needs Moderator (50) in Dev"))))

(ert-deftest neoment-moderation-required-regular-member ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"events\": {\"m.room.power_levels\": 100}}")
    (neoment-moderation-test-answering '(:choice "Kick users")
      (neoment-moderation-set-required-level "!r:s")
      (neoment-moderation-toggle-read-only "!r:s")
      (should-not neoment-moderation-test--prompts))
    (should-not neoment-test--requests)
    (should (equal neoment-test--messages
                   (make-list 2 "[Neoment] You need power level 100 to change permissions in Dev")))))

(ert-deftest neoment-moderation-required-keeps-other-content ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"ban\": 75, \"users\": {\"@me:s\": 100}, \"events\": {\"m.room.name\": 50}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-required-level "!r:s" "Notify everyone (@room)"))
      (should (equal (neoment-moderation-test-sent-content)
                     (concat "{\"ban\":75,\"users\":{\"@me:s\":100},"
                             "\"events\":{\"m.room.name\":50},"
                             "\"notifications\":{\"room\":100}}"))))))

(ert-deftest neoment-moderation-required-new-events-entry ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"events\": {\"m.room.name\": 50}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-required-level "!r:s" "Change the avatar"))
      (should (equal (neoment-moderation-test-sent-content)
                     (concat "{\"users\":{\"@me:s\":100},"
                             "\"events\":{\"m.room.name\":50,\"m.room.avatar\":100}}"))))))

(ert-deftest neoment-moderation-required-404 ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-levels-handler '(:error (:status 404)))
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-required-level "!r:s" "Kick users")
        (should-not (neoment-moderation-test-prompted 'completing-read)))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "Dev has no power levels to change"))))

(ert-deftest neoment-moderation-required-fetch-error ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler '(:error (:error "Connection refused")))
      (neoment-moderation-set-required-level "!r:s" "Kick users"))
    (should (neoment-test-message-p "Failed to change permissions: Connection refused"))))

(ert-deftest neoment-moderation-required-success ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (neoment-moderation-test-info-buffer
      (neoment-test-with-http
          (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
        (neoment-moderation-test-answering '(:choice "Moderator (50)")
          (neoment-moderation-set-required-level "!r:s" "Invite users")))
      (should (member "Invite users: Moderator (50)"
                      (split-string (buffer-substring-no-properties
                                     (point-min) (point-max))
                                    "\n"))))
    (should (neoment-test-message-p "Invite users now needs Moderator (50) in Dev"))
    (should (equal (plist-get (neoment-room-power-levels room) :invite) 50))))

(ert-deftest neoment-moderation-required-server-refuses ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}}"
         '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Not allowed")))
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-required-level "!r:s" "Kick users")))
    (should (neoment-test-message-p "Not allowed to change permissions in Dev: Not allowed"))
    (should-not (neoment-room-power-levels room))))

(ert-deftest neoment-moderation-required-same-level ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)")
        (neoment-moderation-set-required-level "!r:s" "Kick users"))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "Kick users already needs Moderator (50)"))))

(ert-deftest neoment-moderation-required-choice-above-own ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 50}, \"events\": {\"m.room.power_levels\": 50}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-required-level "!r:s" "Invite users"))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "You cannot set a level above your own (50)"))))

(ert-deftest neoment-moderation-required-current-above-own ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 50}, \"state_default\": 50,
           \"events\": {\"m.room.power_levels\": 100}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-required-level "!r:s" "Change permissions")
        (should-not neoment-moderation-test--prompts))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "You need power level 100 to change permissions in Dev")))
  ;; Allowed to send power levels, but the permission is above the user.
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 50}, \"ban\": 100,
           \"events\": {\"m.room.power_levels\": 50}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-set-required-level "!r:s" "Ban users")
        (should-not neoment-moderation-test--prompts))
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "You cannot change a level above your own (50)"))))

(ert-deftest neoment-moderation-required-lower-permissions-declined ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"events\": {\"m.room.power_levels\": 100}}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)" :yes nil)
        (neoment-moderation-set-required-level "!r:s" "Change permissions")
        (should (equal (neoment-moderation-test-prompted 'yes-or-no-p)
                       '("Let members at level 50 change every permission in Dev? "))))
      (should-not (neoment-moderation-test-posts)))))

(ert-deftest neoment-moderation-required-lower-permissions-confirmed ()
  (neoment-moderation-test
    (setf (neoment-room-creators room) '("@me:s"))
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"events\": {\"m.room.power_levels\": 100}}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)" :yes t)
        (neoment-moderation-set-required-level "!r:s" "Change permissions")
        ;; Creators are asked too.
        (should (neoment-moderation-test-prompted 'yes-or-no-p)))
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"events\":{\"m.room.power_levels\":50}}")))))

;; With no `events' entry for `m.room.power_levels', lowering
;; `state_default' lowers the level needed to change permissions too.
(ert-deftest neoment-moderation-required-lower-state-default-warns ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"state_default\": 100}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)" :yes nil)
        (neoment-moderation-set-required-level "!r:s" "Change other settings")
        (should (equal (neoment-moderation-test-prompted 'yes-or-no-p)
                       '("Let members at level 50 change every permission in Dev? "))))
      (should-not (neoment-moderation-test-posts))))
  ;; An `events' entry keeps the level: no question.
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"state_default\": 100,
           \"events\": {\"m.room.power_levels\": 100}}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)" :yes nil)
        (neoment-moderation-set-required-level "!r:s" "Change other settings")
        (should-not (neoment-moderation-test-prompted 'yes-or-no-p)))
      (should (neoment-moderation-test-posts)))))

(ert-deftest neoment-moderation-required-users-default-reaches-permissions ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"events\": {\"m.room.power_levels\": 50}}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)" :yes nil)
        (neoment-moderation-set-required-level "!r:s" "Default level for members")
        (should (equal (neoment-moderation-test-prompted 'yes-or-no-p)
                       '("Let every member change every permission in Dev? "))))
      (should-not (neoment-moderation-test-posts))))
  ;; Confirmed, it is sent.
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"events\": {\"m.room.power_levels\": 50}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)" :yes t)
        (neoment-moderation-set-required-level "!r:s" "Default level for members"))
      (should (equal (neoment-moderation-test-sent-content)
                     (concat "{\"users\":{\"@me:s\":100},"
                             "\"events\":{\"m.room.power_levels\":50},"
                             "\"users_default\":100}")))))
  ;; Below the level: no question.
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"events\": {\"m.room.power_levels\": 100}}")
      (neoment-moderation-test-answering '(:choice "Moderator (50)" :yes nil)
        (neoment-moderation-set-required-level "!r:s" "Default level for members")
        (should-not (neoment-moderation-test-prompted 'yes-or-no-p)))
      (should (neoment-moderation-test-posts)))))

(ert-deftest neoment-moderation-required-raise-permissions ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"events\": {\"m.room.power_levels\": 50}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)" :yes nil)
        (neoment-moderation-set-required-level "!r:s" "Change permissions")
        (should-not (neoment-moderation-test-prompted 'yes-or-no-p)))
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"users\":{\"@me:s\":100},\"events\":{\"m.room.power_levels\":100}}")))))

(ert-deftest neoment-moderation-required-prompt-deferred ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
      (neoment-moderation-test-answering '(:choice "Admin (100)")
        (neoment-moderation-test-deferring
          (neoment-moderation-set-required-level "!r:s" "Kick users")
          (should-not neoment-moderation-test--prompts)
          (should (= (length deferred) 1))
          (funcall (car deferred))))
      (should (neoment-moderation-test-posts)))))

;;;; Read-only

(ert-deftest neoment-moderation-make-read-only ()
  (neoment-moderation-test
    (setf (neoment-room-name room) "News")
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"users_default\": 0, \"events_default\": 0}")
      (neoment-moderation-test-answering '()
        (neoment-moderation-toggle-read-only "!r:s")
        (should-not neoment-moderation-test--prompts))
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"users\":{\"@me:s\":100},\"users_default\":0,\"events_default\":50}")))
    (should (neoment-test-message-p
             "News is now read-only: only moderators can send messages"))
    (should (equal (plist-get (neoment-room-power-levels room) :events-default) 50))))

(ert-deftest neoment-moderation-leave-read-only ()
  (neoment-moderation-test
    (setf (neoment-room-name room) "News")
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"users_default\": 0, \"events_default\": 50}")
      (neoment-moderation-toggle-read-only "!r:s")
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"users\":{\"@me:s\":100},\"users_default\":0,\"events_default\":0}")))
    (should (neoment-test-message-p "Everyone can send messages in News again"))))

(ert-deftest neoment-moderation-read-only-members-already-moderators ()
  (neoment-moderation-test
    (setf (neoment-room-name room) "News")
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"users_default\": 50, \"events_default\": 0}")
      (neoment-moderation-toggle-read-only "!r:s")
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "Members already have moderator level in News"))))

(ert-deftest neoment-moderation-read-only-above-own ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 50}, \"events_default\": 100,
           \"events\": {\"m.room.power_levels\": 50}}")
      (neoment-moderation-toggle-read-only "!r:s")
      (should-not (neoment-moderation-test-posts)))
    (should (neoment-test-message-p "You cannot change a level above your own (50)"))))

(ert-deftest neoment-moderation-read-only-message-entry ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"events_default\": 0,
           \"events\": {\"m.room.message\": 0}}")
      (neoment-moderation-toggle-read-only "!r:s")
      (should (equal (neoment-moderation-test-sent-content)
                     (concat "{\"users\":{\"@me:s\":100},\"events_default\":0,"
                             "\"events\":{\"m.room.message\":50}}"))))))

(ert-deftest neoment-moderation-read-only-custom-default ()
  ;; `users_default' 10: read-only goes to 50 and back to 10.
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-levels-handler
         "{\"users\": {\"@me:s\": 100}, \"users_default\": 10, \"events_default\": 50}")
      (neoment-moderation-toggle-read-only "!r:s")
      (should (equal (neoment-moderation-test-sent-content)
                     "{\"users\":{\"@me:s\":100},\"users_default\":10,\"events_default\":10}")))))

(ert-deftest neoment-moderation-read-only-of-invite ()
  (neoment-moderation-test
    (neoment-moderation-test-answering '()
      (neoment-moderation-toggle-read-only "!invite:s")
      (neoment-moderation-set-required-level "!invite:s")
      (should-not neoment-moderation-test--prompts))
    (should-not neoment-test--requests)
    (should (neoment-test-message-p "Only available in joined rooms"))))

;;;; Permissions in the room info buffer

(defun neoment-moderation-test-line-text ()
  "Return the text of the current line, without properties."
  (buffer-substring-no-properties (line-beginning-position) (line-end-position)))

(ert-deftest neoment-moderation-info-ret-on-permission ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Ban users:")
      (neoment-test-with-http
          (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
        (neoment-moderation-test-answering '(:choice "Admin (100)")
          (call-interactively (keymap-lookup neoment-room-info-mode-map "RET"))
          (should (equal (neoment-moderation-test-prompted 'completing-read)
                         '("Required level for Ban users (default Moderator (50)): "))))
        (should (equal (neoment-moderation-test-sent-content)
                       "{\"users\":{\"@me:s\":100},\"ban\":100}"))))))

(ert-deftest neoment-moderation-info-rerender-keeps-permission-line ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Invite users:")
      (neoment-test-with-http
          (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
        (neoment-moderation-test-answering '(:choice "Moderator (50)")
          ;; New addresses above the section move its lines down.
          (setf (neoment-room-local-aliases room) '("#a:s" "#b:s"))
          (call-interactively (keymap-lookup neoment-room-info-mode-map "S"))))
      (should (equal (neoment-moderation-test-line-text) "Invite users: Moderator (50)"))
      (neoment-room-info-render-buffer)
      (should (equal (neoment-moderation-test-line-text) "Invite users: Moderator (50)")))))

(ert-deftest neoment-moderation-info-s-off-permission-line ()
  (neoment-moderation-test
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Room ID:")
      (neoment-moderation-test-answering '(:choice nil)
        (call-interactively (keymap-lookup neoment-room-info-mode-map "S"))
        (should (equal (neoment-moderation-test-prompted 'completing-read)
                       '("Change permission: ")))))))

(ert-deftest neoment-moderation-info-toggle-read-only ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Room ID:")
      (neoment-test-with-http
          (neoment-moderation-test-levels-handler "{\"users\": {\"@me:s\": 100}}")
        (call-interactively (keymap-lookup neoment-room-info-mode-map "!"))
        (should (equal (neoment-moderation-test-sent-content)
                       "{\"users\":{\"@me:s\":100},\"events_default\":50}")))
      (should (string-search "Send messages: Moderator (50)" (buffer-string))))
    (should (neoment-test-message-p
             "Dev is now read-only: only moderators can send messages"))))

(ert-deftest neoment-moderation-info-read-only-of-invite ()
  (neoment-moderation-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (save-window-excursion
      (let ((buffer (neoment-room-info-open "!i:s")))
        (unwind-protect
            (with-current-buffer buffer
              (neoment-moderation-test-answering '()
                (call-interactively (keymap-lookup neoment-room-info-mode-map "!"))
                (should-not neoment-moderation-test--prompts)))
          (kill-buffer buffer))))
    (should (neoment-test-message-p "Only available in joined rooms"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-info-fetches-unknown-power-levels ()
  (neoment-moderation-test
    (neoment-test-with-http
        (lambda (req)
          (if (string-search "m.room.power_levels" (plist-get req :url))
              '(:ok ((kick . 75)))
            'pending))
      (neoment-moderation-test-info-buffer
        (should (seq-some (lambda (url) (string-search "m.room.power_levels" url))
                          (neoment-test-request-urls)))
        (should (string-search "Kick users: Custom (75)" (buffer-string)))))))

(ert-deftest neoment-moderation-info-known-power-levels-not-fetched ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (neoment-moderation-test-info-buffer
      (should-not (seq-some (lambda (url) (string-search "m.room.power_levels" url))
                            (neoment-test-request-urls))))))

(ert-deftest neoment-moderation-info-ret-off-member-and-permission ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Room ID:")
      (neoment-moderation-test-answering '()
        (call-interactively (keymap-lookup neoment-room-info-mode-map "RET"))
        (should-not neoment-moderation-test--prompts))
      (should (neoment-test-message-p "No member on this line")))))

(ert-deftest neoment-moderation-info-s-on-own-level-line ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 100}}")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Your level:")
      (neoment-moderation-test-answering '(:choice nil)
        (call-interactively (keymap-lookup neoment-room-info-mode-map "S"))
        (should (equal (neoment-moderation-test-prompted 'completing-read)
                       '("Change permission: ")))))))

(ert-deftest neoment-moderation-info-ret-on-own-level-line ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Your level:")
      (neoment-moderation-test-answering '()
        (call-interactively (keymap-lookup neoment-room-info-mode-map "RET"))
        (should-not neoment-moderation-test--prompts))
      (should (neoment-test-message-p "No member on this line")))))

(ert-deftest neoment-moderation-info-own-level-follows-change ()
  (neoment-moderation-test
    (neoment-moderation-test-levels room "{}")
    (neoment-moderation-test-info-buffer
      (should (string-search "Your level: Default (0)" (buffer-string)))
      (neoment-moderation-test-levels room "{\"users\": {\"@me:s\": 50}}")
      (neoment-room-info-render-buffer)
      (should (string-search "Your level: Moderator (50)" (buffer-string)))
      (should-not (string-search "Your level: Default (0)" (buffer-string))))))

(ert-deftest neoment-moderation-info-permission-keys ()
  (should (eq (keymap-lookup neoment-room-info-mode-map "S")
              'neoment-room-info-set-required-level))
  (should (eq (keymap-lookup neoment-room-info-mode-map "!")
              'neoment-room-info-toggle-read-only)))

;;;; Room upgrade

(defconst neoment-moderation-test-upgrade-versions
  (concat "{\"default\": \"10\", \"available\": {\"1\": \"unstable\", \"9\": \"stable\","
          " \"10\": \"stable\", \"11\": \"stable\"}}")
  "The `m.room_versions' JSON of the upgrade tests.")

(defun neoment-moderation-test-capabilities (&optional room-versions)
  "Return a capabilities answer whose `m.room_versions' is ROOM-VERSIONS.
ROOM-VERSIONS is JSON, by default `neoment-moderation-test-upgrade-versions';
the symbol `none' gives capabilities without room versions."
  (list :ok (neoment-json-decode
             (if (eq room-versions 'none)
                 "{\"capabilities\": {}}"
               (format "{\"capabilities\": {\"m.room_versions\": %s}}"
                       (or room-versions neoment-moderation-test-upgrade-versions))))))

(defun neoment-moderation-test-versions (&optional room-versions)
  "Return the room versions parsed from the ROOM-VERSIONS JSON.
See `neoment-moderation-test-capabilities'."
  (neoment-room-versions-from-capabilities
   (alist-get 'capabilities
              (plist-get (neoment-moderation-test-capabilities room-versions) :ok))))

(defun neoment-moderation-test-upgrade-handler (&rest props)
  "Return a request handler for the upgrade tests.
PROPS: :capabilities answers the capabilities GET (default
`neoment-moderation-test-capabilities'), :upgrade the upgrade POST
\(default: replacement room !new:s) and :create the `m.room.create' GET
\(default pending)."
  (lambda (req)
    (let ((url (plist-get req :url)))
      (cond
       ((string-search "/capabilities" url)
        (or (plist-get props :capabilities) (neoment-moderation-test-capabilities)))
       ((string-search "/upgrade" url)
        (or (plist-get props :upgrade) '(:ok ((replacement_room . "!new:s")))))
       ((string-search "m.room.create" url) (or (plist-get props :create) 'pending))
       (t 'pending)))))

(defvar neoment-moderation-test--upgrade-reads nil
  "Reads during `neoment-moderation-test-upgrade', as plists, oldest first.")

(defvar neoment-moderation-test--opened nil
  "Rooms opened during `neoment-moderation-test-upgrade', as (ID IS-SPACE).")

(defmacro neoment-moderation-test-upgrade (answers &rest body)
  "Run BODY answering the upgrade prompts from the plist ANSWERS.
:version answers `completing-read' and :yes `yes-or-no-p'.  Each read is
recorded in `neoment-moderation-test--upgrade-reads'; rooms opened are
recorded in `neoment-moderation-test--opened' instead of being opened.
The server's room versions start unknown."
  (declare (indent 1))
  `(let ((neoment-moderation-test--upgrade-reads nil)
         (neoment-moderation-test--opened nil)
         (neoment-moderation--room-versions nil)
         (answers ,answers))
     (cl-letf (((symbol-function 'completing-read)
                (lambda (prompt collection _pred require &optional _initial _hist default
                                &rest _)
                  (setq neoment-moderation-test--upgrade-reads
                        (append neoment-moderation-test--upgrade-reads
                                (list (list :fn 'completing-read :prompt prompt
                                            :candidates (all-completions "" collection)
                                            :require require :default default))))
                  (plist-get answers :version)))
               ((symbol-function 'yes-or-no-p)
                (lambda (prompt)
                  (setq neoment-moderation-test--upgrade-reads
                        (append neoment-moderation-test--upgrade-reads
                                (list (list :fn 'yes-or-no-p :prompt prompt))))
                  (plist-get answers :yes)))
               ((symbol-function 'neoment-rooms-open-room)
                (lambda (id &optional is-space)
                  (push (list id is-space) neoment-moderation-test--opened))))
       ,@body)))

(defun neoment-moderation-test-upgrade-read (fn)
  "Return the first upgrade read recorded with FN."
  (seq-find (lambda (r) (eq (plist-get r :fn) fn)) neoment-moderation-test--upgrade-reads))

(defun neoment-moderation-test-upgrade-requests (path)
  "Return the captured requests whose URL contains PATH."
  (seq-filter (lambda (r) (string-search path (plist-get r :url))) neoment-test--requests))

(defmacro neoment-moderation-test-upgrade-refused (message &rest body)
  "Run BODY, which starts an upgrade, and check it is refused with MESSAGE.
Nothing is read and no request is sent."
  (declare (indent 1))
  `(neoment-test-with-http (neoment-moderation-test-upgrade-handler)
     (neoment-moderation-test-upgrade '(:version "11" :yes t)
       ,@body
       (should-not neoment-moderation-test--upgrade-reads)
       (should-not neoment-test--requests)
       (should (neoment-test-message-p ,message)))))

(ert-deftest neoment-moderation-api-upgrade-room ()
  (neoment-moderation-test
    (neoment-test-with-http (lambda (_) '(:ok ((replacement_room . "!new:s"))))
      (let (result)
        (neoment-api-upgrade-room "!r:s" "11" (lambda (r) (setq result r)))
        (let ((req (neoment-moderation-test-last-request)))
          (should (eq (plist-get req :method) 'post))
          (should (equal (plist-get req :url)
                         "https://hs.example/_matrix/client/v3/rooms/%21r%3As/upgrade"))
          (should (equal (neoment-json-encode (plist-get req :json))
                         "{\"new_version\":\"11\"}")))
        (should (equal result '(:ok "!new:s")))))
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (let (result)
        (neoment-api-upgrade-room "!r:s" "11" (lambda (r) (setq result r)))
        (should (equal result '(:error (:error "No replacement room in the answer"))))))
    (let ((err '(:status 400 :errcode "M_UNSUPPORTED_ROOM_VERSION" :error "Unknown")))
      (neoment-test-with-http (lambda (_) (list :error err))
        (let (result)
          (neoment-api-upgrade-room "!r:s" "11" (lambda (r) (setq result r)))
          (should (equal result (list :error err))))))))

(ert-deftest neoment-moderation-upgrade-version-choices ()
  (let ((versions (neoment-moderation-test-versions)))
    (should (equal (neoment-moderation--upgrade-version-choices versions "9")
                   '(("10 (default)" . "10") ("11" . "11") ("9 (current)" . "9")
                     ("1 (unstable)" . "1")))))
  (let ((versions (neoment-moderation-test-versions
                   (concat "{\"default\": \"10\", \"available\":"
                           " {\"10\": \"stable\", \"org.example.v1\": \"unstable\","
                           " \"org.example.a\": \"stable\"}}"))))
    (should (equal (neoment-moderation--upgrade-version-choices versions nil)
                   '(("10 (default)" . "10") ("org.example.a" . "org.example.a")
                     ("org.example.v1 (unstable)" . "org.example.v1"))))))

(ert-deftest neoment-moderation-room-versions-cache-reset ()
  (let ((neoment--client nil)
        (neoment-moderation--room-versions '(:default "10" :available (("10" . "stable")))))
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-client-reset "https://hs.example"))
    (should-not neoment-moderation--room-versions)))

(ert-deftest neoment-moderation-room-versions-cache-filled ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler
                             :capabilities (neoment-moderation-test-capabilities 'none))
      (neoment-moderation-test-upgrade '()
        (neoment-moderation--read-room-versions #'ignore)
        ;; Read, though the server lists none.
        (should (equal neoment-moderation--room-versions '(:default nil :available nil)))
        (should-not (neoment-moderation-room-version-unstable-p "1"))))
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '()
        (neoment-moderation--read-room-versions #'ignore)
        (should (neoment-moderation-room-version-unstable-p "1"))
        (should-not (neoment-moderation-room-version-unstable-p "10"))
        (should-not (neoment-moderation-room-version-unstable-p "12"))
        (should-not (neoment-moderation-room-version-unstable-p nil))))))

(ert-deftest neoment-moderation-upgrade-prompts-and-request ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "9")
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '(:version "11" :yes t)
        (neoment-moderation-upgrade-room "!r:s")
        (should (equal (plist-get (car neoment-test--requests) :url)
                       "https://hs.example/_matrix/client/v3/capabilities"))
        (let ((read (neoment-moderation-test-upgrade-read 'completing-read)))
          (should (equal (plist-get read :prompt) "Upgrade Dev to version: "))
          (should (equal (plist-get read :candidates)
                         '("10 (default)" "11" "9 (current)" "1 (unstable)")))
          (should (eq (plist-get read :require) t))
          (should (equal (plist-get read :default) "10 (default)")))
        (should (equal (plist-get (neoment-moderation-test-upgrade-read 'yes-or-no-p) :prompt)
                       (concat "Upgrade Dev to version 11? The room will be closed and"
                               " its members will have to join the new room ")))
        (let ((post (car (neoment-moderation-test-upgrade-requests "/upgrade"))))
          (should (eq (plist-get post :method) 'post))
          (should (equal (plist-get post :url)
                         "https://hs.example/_matrix/client/v3/rooms/%21r%3As/upgrade"))
          (should (equal (neoment-json-encode (plist-get post :json))
                         "{\"new_version\":\"11\"}")))
        (should (equal neoment-moderation-test--opened '(("!new:s" nil))))
        ;; The capabilities read fills the session cache.
        (should (neoment-moderation-room-version-unstable-p "1"))))
    (should (neoment-test-message-p "Upgrading Dev..."))
    (should (neoment-test-message-p "Upgraded Dev to version 11"))))

(ert-deftest neoment-moderation-upgrade-default-answer ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '(:version "10 (default)" :yes t)
        (neoment-moderation-upgrade-room "!r:s")
        (should (equal (neoment-json-encode
                        (plist-get (car (neoment-moderation-test-upgrade-requests "/upgrade"))
                                   :json))
                       "{\"new_version\":\"10\"}"))))))

(ert-deftest neoment-moderation-upgrade-space-opens-as-space ()
  (neoment-moderation-test
    (setf (neoment-room-room-type room) "m.space")
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '(:version "11" :yes t)
        (neoment-moderation-upgrade-room "!r:s")
        (should (equal neoment-moderation-test--opened '(("!new:s" t))))))))

(ert-deftest neoment-moderation-upgrade-minibuffer-busy ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '(:version "11" :yes t)
        (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () t)))
          (neoment-moderation-upgrade-room "!r:s"))
        (should-not neoment-moderation-test--opened)))
    (should (neoment-test-message-p "Upgraded Dev to version 11"))
    (should (neoment-test-message-p
             "Dev not opened: minibuffer is busy; open it from the room list"))))

(ert-deftest neoment-moderation-upgrade-prompt-deferred ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '(:version "11" :yes t)
        (neoment-moderation-test-deferring
          (neoment-moderation-upgrade-room "!r:s")
          (should-not neoment-moderation-test--upgrade-reads)
          (should (= (length deferred) 1))
          (funcall (car deferred)))
        (should (neoment-moderation-test-upgrade-read 'completing-read))))))

(ert-deftest neoment-moderation-upgrade-declined ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '(:version "11" :yes nil)
        (neoment-moderation-upgrade-room "!r:s")
        (should (neoment-moderation-test-upgrade-read 'yes-or-no-p)))
      (should-not (neoment-moderation-test-upgrade-requests "/upgrade")))))

(ert-deftest neoment-moderation-upgrade-quit ()
  (neoment-moderation-test
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '()
        (cl-letf (((symbol-function 'completing-read)
                   (lambda (&rest _) (signal 'quit nil))))
          (neoment-moderation-upgrade-room "!r:s")))
      (should (neoment-moderation-test-upgrade-requests "/capabilities"))
      (should-not (neoment-moderation-test-upgrade-requests "/upgrade")))))

(ert-deftest neoment-moderation-upgrade-level-too-low ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 50}, \"events\": {\"m.room.tombstone\": 100}}")
    (neoment-moderation-test-upgrade-refused
        "You need power level 100 to upgrade the room in Dev"
      (neoment-moderation-upgrade-room "!r:s"))))

(ert-deftest neoment-moderation-upgrade-level-from-state-default ()
  (neoment-moderation-test
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 50}, \"state_default\": 50}")
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '()
        (neoment-moderation-upgrade-room "!r:s")
        (should (neoment-moderation-test-upgrade-requests "/capabilities"))))))

(ert-deftest neoment-moderation-upgrade-creator-of-v12-room ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "12"
          (neoment-room-creators room) '("@me:s"))
    (neoment-moderation-test-levels room "{\"state_default\": 100}")
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '()
        (neoment-moderation-upgrade-room "!r:s")
        (should (neoment-moderation-test-upgrade-requests "/capabilities"))))))

(ert-deftest neoment-moderation-upgrade-already-upgraded ()
  (neoment-moderation-test
    (setf (neoment-room-tombstone room) '(:body "Moved" :replacement-room "!new:s"))
    (neoment-moderation-test-upgrade-refused "This room has already been upgraded"
      (neoment-moderation-upgrade-room "!r:s"))))

(ert-deftest neoment-moderation-upgrade-needs-joined-room ()
  (neoment-moderation-test
    (neoment-get-invited-room "!i:s")
    (neoment-moderation-test-upgrade-refused "Only available in joined rooms"
      (neoment-moderation-upgrade-room "!i:s"))
    ;; From the room info buffer of the invite.
    (setq neoment-test--messages nil)
    (neoment-moderation-test-upgrade-refused "Only available in joined rooms"
      (with-temp-buffer
        (neoment-room-info-mode)
        (setq neoment--room-id "!i:s")
        (call-interactively (keymap-lookup neoment-room-info-mode-map "^"))))))

(ert-deftest neoment-moderation-upgrade-no-room-versions ()
  (dolist (capabilities (list (neoment-moderation-test-capabilities 'none)
                              (neoment-moderation-test-capabilities
                               "{\"default\": \"10\", \"available\": {}}")))
    (neoment-moderation-test
      (neoment-test-with-http
          (neoment-moderation-test-upgrade-handler :capabilities capabilities)
        (neoment-moderation-test-upgrade '(:version "11" :yes t)
          (neoment-moderation-upgrade-room "!r:s")
          (should-not neoment-moderation-test--upgrade-reads))
        (should-not (neoment-moderation-test-upgrade-requests "/upgrade")))
      (should (neoment-test-message-p
               "The server does not list the room versions it supports")))))

(ert-deftest neoment-moderation-upgrade-capabilities-error ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-upgrade-handler
         :capabilities '(:error (:status 500 :error "Internal error")))
      (neoment-moderation-test-upgrade '(:version "11" :yes t)
        (neoment-moderation-upgrade-room "!r:s")
        (should-not neoment-moderation-test--upgrade-reads)
        (should-not neoment-moderation--room-versions))
      (should-not (neoment-moderation-test-upgrade-requests "/upgrade")))
    (should (neoment-test-message-p "Failed to upgrade the room: Internal error"))))

(ert-deftest neoment-moderation-upgrade-unsupported-version ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-upgrade-handler
         :upgrade '(:error (:status 400 :errcode "M_UNSUPPORTED_ROOM_VERSION"
                                    :error "Unknown room version")))
      (neoment-moderation-test-upgrade '(:version "11" :yes t)
        (neoment-moderation-upgrade-room "!r:s")
        (should-not neoment-moderation-test--opened)))
    (should (neoment-test-message-p "Failed to upgrade the room: Unknown room version"))))

(ert-deftest neoment-moderation-upgrade-forbidden ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-upgrade-handler
         :upgrade '(:error (:status 403 :errcode "M_FORBIDDEN" :error "You cannot upgrade")))
      (neoment-moderation-test-upgrade '(:version "11" :yes t)
        (neoment-moderation-upgrade-room "!r:s")
        (should-not neoment-moderation-test--opened)))
    (should (neoment-test-message-p
             "Not allowed to upgrade the room in Dev: You cannot upgrade"))))

(ert-deftest neoment-moderation-may-upgrade-p ()
  (neoment-moderation-test
    ;; Unknown power levels allow it.
    (should (neoment-moderation--may-upgrade-p room))
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 100}, \"events\": {\"m.room.tombstone\": 100}}")
    (should (neoment-moderation--may-upgrade-p room))
    (neoment-moderation-test-levels
     room "{\"users\": {\"@me:s\": 50}, \"events\": {\"m.room.tombstone\": 100}}")
    (should-not (neoment-moderation--may-upgrade-p room))
    (setf (neoment-room-power-levels room) nil
          (neoment-room-tombstone room) '(:body "Moved" :replacement-room "!new:s"))
    (should-not (neoment-moderation--may-upgrade-p room))))

;;;; Room info: room version

(defun neoment-moderation-test-version-line (&optional room-id)
  "Return the line after `Room Type:' in the room info of ROOM-ID."
  (cadr (cl-member "Room Type:" (neoment-moderation-test-info-lines room-id)
                   :test #'string-prefix-p)))

(defmacro neoment-moderation-test-with-versions (json &rest body)
  "Run BODY with the server's room versions read from the JSON string.
A nil JSON leaves them unknown."
  (declare (indent 1))
  `(let ((neoment-moderation--room-versions
          (and ,json (neoment-moderation-test-versions ,json))))
     ,@body))

(defconst neoment-moderation-test-low-tombstone-level
  "{\"users\": {\"@me:s\": 50}, \"events\": {\"m.room.tombstone\": 100}}"
  "Power levels JSON in which @me:s may not send `m.room.tombstone'.")

(ert-deftest neoment-moderation-info-version-stable ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-moderation-test-with-versions neoment-moderation-test-upgrade-versions
      (should (equal (neoment-moderation-test-version-line)
                     "Room version: 10 [^] upgrade"))
      (let ((line (neoment-moderation-test-info-line "Room version:")))
        (should (eq (get-text-property (string-search "[^]" line) 'face line)
                    'neoment-comment))))))

(ert-deftest neoment-moderation-info-version-unstable ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "1")
    (neoment-moderation-test-with-versions neoment-moderation-test-upgrade-versions
      (should (equal (neoment-moderation-test-version-line)
                     "Room version: 1 (unstable) [^] upgrade"))
      (neoment-moderation-test-levels room neoment-moderation-test-low-tombstone-level)
      (should (equal (neoment-moderation-test-version-line)
                     "Room version: 1 (unstable)")))))

(ert-deftest neoment-moderation-info-version-capabilities-unknown ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "1")
    (neoment-moderation-test-with-versions nil
      (should (equal (neoment-moderation-test-version-line)
                     "Room version: 1 [^] upgrade")))))

(ert-deftest neoment-moderation-info-version-unknown ()
  (neoment-moderation-test
    (neoment-moderation-test-with-versions neoment-moderation-test-upgrade-versions
      (should (equal (neoment-moderation-test-version-line)
                     "Room version: Unknown [^] upgrade")))))

(ert-deftest neoment-moderation-info-version-low-level ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-moderation-test-levels room neoment-moderation-test-low-tombstone-level)
    (neoment-moderation-test-with-versions nil
      (should (equal (neoment-moderation-test-version-line) "Room version: 10")))))

(ert-deftest neoment-moderation-info-version-tombstoned ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10"
          (neoment-room-tombstone room) '(:body "Moved" :replacement-room "!new:s"))
    (neoment-moderation-test-with-versions nil
      (should (equal (neoment-moderation-test-version-line) "Room version: 10")))))

(ert-deftest neoment-moderation-info-version-invite ()
  (neoment-moderation-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (should-not (seq-some (lambda (l) (string-prefix-p "Room version" l))
                          (neoment-moderation-test-info-lines "!i:s")))))

(ert-deftest neoment-moderation-info-upgrade-key ()
  (should (eq (keymap-lookup neoment-room-info-mode-map "^") 'neoment-room-info-upgrade))
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '()
        (setq neoment-moderation--room-versions '(:default "10" :available (("10" . "stable"))))
        (neoment-moderation-test-info-buffer
          (setq neoment-test--requests nil)
          (neoment-moderation-test-goto "Room ID:")
          (call-interactively (keymap-lookup neoment-room-info-mode-map "^"))
          (should (neoment-moderation-test-upgrade-requests "/capabilities"))
          (should (equal (plist-get (neoment-moderation-test-upgrade-read 'completing-read)
                                    :prompt)
                         "Upgrade Dev to version: ")))))))

(ert-deftest neoment-moderation-info-upgrade-key-tombstoned ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10"
          (neoment-room-tombstone room) '(:body "Moved" :replacement-room "!new:s"))
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '()
        (setq neoment-moderation--room-versions '(:default "10" :available (("10" . "stable"))))
        (neoment-moderation-test-info-buffer
          (should (string-search "Room version: 10\n" (buffer-string)))
          (setq neoment-test--requests nil)
          (call-interactively (keymap-lookup neoment-room-info-mode-map "^"))
          (should-not neoment-test--requests)
          (should-not neoment-moderation-test--upgrade-reads))))
    (should (neoment-test-message-p "This room has already been upgraded"))))

(ert-deftest neoment-moderation-info-version-fetched-on-open ()
  (neoment-moderation-test
    (neoment-test-with-http
        (neoment-moderation-test-upgrade-handler
         :create '(:ok ((room_version . "11"))))
      (neoment-moderation-test-upgrade '()
        (neoment-moderation-test-info-buffer
          (should (neoment-moderation-test-upgrade-requests "m.room.create"))
          (should (equal (neoment-room-room-version room) "11"))
          (should (string-search "Room version: 11 [^] upgrade\n" (buffer-string))))))))

(ert-deftest neoment-moderation-info-capabilities-read-on-open ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "1")
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '()
        (neoment-moderation-test-info-buffer
          (should (= (length (neoment-moderation-test-upgrade-requests "/capabilities")) 1))
          (should (string-search "Room version: 1 (unstable) [^] upgrade\n"
                                 (buffer-string))))))))

(ert-deftest neoment-moderation-info-capabilities-read-once ()
  (neoment-moderation-test
    (setf (neoment-room-room-version room) "10")
    (neoment-test-with-http (neoment-moderation-test-upgrade-handler)
      (neoment-moderation-test-upgrade '()
        (setq neoment-moderation--room-versions '(:default "10" :available (("10" . "stable"))))
        (neoment-moderation-test-info-buffer
          (should-not (neoment-moderation-test-upgrade-requests "/capabilities"))
          ;; A known version is not fetched again.
          (should-not (neoment-moderation-test-upgrade-requests "m.room.create")))))))

;;;; Ignored users

(defconst neoment-moderation-test-ignore-url
  "https://hs.example/_matrix/client/v3/user/%40me%3As/account_data/m.ignored_user_list"
  "URL of the ignored users list of @me:s.")

(defmacro neoment-moderation-test-ignore (ignored &rest body)
  "Run BODY in `neoment-moderation-test' with the users IGNORED ignored.
No ignore change is in flight at the start."
  (declare (indent 1))
  `(neoment-moderation-test
     (let ((neoment-moderation--ignore-in-flight nil))
       (neoment-client-set-ignored-users ,ignored)
       ,@body)))

(defun neoment-moderation-test-ignore-body (request)
  "Return the JSON body of REQUEST as a string."
  (neoment-json-encode (plist-get request :json)))

(ert-deftest neoment-moderation-ignore-put-adds-to-full-list ()
  (neoment-moderation-test-ignore '("@c:s")
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-moderation-test-answering '(:yes t)
        (neoment-moderation-ignore-user "!r:s" "@b:s")
        (should (equal (neoment-moderation-test-prompted 'yes-or-no-p)
                       '("Ignore Bob (@b:s)? Their messages and invites will be hidden in every room. "))))
      (let ((req (car neoment-test--requests)))
        (should (= (length neoment-test--requests) 1))
        (should (eq (plist-get req :method) 'put))
        (should (equal (plist-get req :url) neoment-moderation-test-ignore-url))
        (should (equal (neoment-moderation-test-ignore-body req)
                       "{\"ignored_users\":{\"@c:s\":{},\"@b:s\":{}}}"))))
    (should (equal (neoment-ignored-users) '("@b:s" "@c:s")))
    (should (neoment-test-message-p "Ignored Bob (@b:s)"))))

(ert-deftest neoment-moderation-unignore-put-removes-from-full-list ()
  (neoment-moderation-test-ignore '("@b:s" "@c:s")
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-moderation-test-answering
          (list :choice (lambda (prompt collection)
                          (should (equal prompt "Unignore user: "))
                          (should (equal (neoment-moderation-test-candidates collection)
                                         '("@b:s" "@c:s")))
                          "@b:s"))
        (call-interactively #'neoment-unignore-user)
        (should-not (neoment-moderation-test-prompted 'yes-or-no-p)))
      (should (equal (neoment-moderation-test-ignore-body (car neoment-test--requests))
                     "{\"ignored_users\":{\"@c:s\":{}}}")))
    (should (equal (neoment-ignored-users) '("@c:s")))
    (should (neoment-test-message-p "Unignored @b:s"))
    ;; The last one leaves an empty object.
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (neoment-moderation-unignore-user "@c:s")
      (should (equal (neoment-moderation-test-ignore-body (car neoment-test--requests))
                     "{\"ignored_users\":{}}")))
    (should (neoment-ignored-users-known-p))
    (should-not (neoment-ignored-users))))

(ert-deftest neoment-moderation-ignore-error-keeps-list ()
  (neoment-moderation-test-ignore nil
    (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "Boom")))
      (neoment-moderation-test-answering '(:yes t)
        (neoment-moderation-ignore-user "!r:s" "@b:s")))
    (should-not (neoment-user-ignored-p "@b:s"))
    (should (neoment-test-message-p "Failed to ignore @b:s: Boom"))
    (should-not neoment-moderation--ignore-in-flight)
    (neoment-client-set-ignored-users '("@b:s"))
    (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "Boom")))
      (neoment-moderation-unignore-user "@b:s"))
    (should (neoment-user-ignored-p "@b:s"))
    (should (neoment-test-message-p "Failed to unignore @b:s: Boom"))))

(ert-deftest neoment-moderation-ignore-in-flight-refused ()
  (neoment-moderation-test-ignore nil
    (neoment-moderation-test-answering '(:yes t)
      (neoment-moderation-ignore-user "!r:s" "@b:s")
      (should (= (length neoment-test--requests) 1))
      (neoment-moderation-ignore-user "!r:s" "@c:s")
      (neoment-moderation-unignore-user "@b:s")
      (should (= (length neoment-test--requests) 1))
      (should (neoment-test-message-p "An ignore change is still being sent"))
      ;; The answer clears the flag.
      (funcall (plist-get (car neoment-test--requests) :callback) '(:ok nil))
      (should-not neoment-moderation--ignore-in-flight)
      (neoment-moderation-ignore-user "!r:s" "@c:s")
      (should (= (length neoment-test--requests) 2)))
    ;; A client reset clears it too.
    (setq neoment-moderation--ignore-in-flight t)
    (neoment-client-reset "https://hs.example")
    (should-not neoment-moderation--ignore-in-flight)))

(ert-deftest neoment-moderation-ignore-unknown-list-fetched-first ()
  (neoment-moderation-test
    (let ((neoment-moderation--ignore-in-flight nil))
      (neoment-test-with-http (lambda (request)
                                (if (eq (plist-get request :method) 'get)
                                    '(:ok ((ignored_users . ((@c:s)))))
                                  '(:ok nil)))
        (neoment-moderation-test-answering '(:yes t)
          (neoment-moderation-ignore-user "!r:s" "@b:s"))
        (should (equal (mapcar (lambda (r) (plist-get r :method)) neoment-test--requests)
                       '(get put)))
        (should (equal (neoment-moderation-test-ignore-body (cadr neoment-test--requests))
                       "{\"ignored_users\":{\"@c:s\":{},\"@b:s\":{}}}")))
      (should (equal (neoment-ignored-users) '("@b:s" "@c:s"))))))

(ert-deftest neoment-moderation-ignore-self-refused ()
  (neoment-moderation-test-ignore nil
    (neoment-moderation-test-answering '(:yes t)
      (neoment-moderation-ignore-user "!r:s" "@me:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "You cannot ignore yourself"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-ignore-already-ignored-refused ()
  (neoment-moderation-test-ignore '("@b:s")
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (neoment-moderation-test-answering '(:yes t)
      (neoment-moderation-ignore-user "!r:s" "@b:s")
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "Bob (@b:s) is already ignored"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-ignore-declined ()
  (neoment-moderation-test-ignore nil
    (neoment-moderation-test-answering '(:yes nil)
      (neoment-moderation-ignore-user "!r:s" "@b:s"))
    (should-not neoment-test--requests)
    (should-not (neoment-user-ignored-p "@b:s"))))

(ert-deftest neoment-moderation-ignore-reads-user ()
  (neoment-moderation-test-ignore '("@c:s")
    (dolist (id '("@b:s" "@c:s" "@d:s"))
      (puthash id t (neoment-room-members room)))
    (neoment-moderation-test-answering
        (list :choice (lambda (prompt collection)
                        (should (equal prompt "Ignore user: "))
                        ;; Not the user, not the ignored.
                        (should (equal (neoment-moderation-test-candidates collection)
                                       '("@b:s" "@d:s")))
                        "  @z:other ")
              :yes t)
      (neoment-moderation-ignore-user "!r:s")
      (should (equal (neoment-moderation-test-prompted 'yes-or-no-p)
                     '("Ignore @z:other? Their messages and invites will be hidden in every room. "))))
    (should (equal (neoment-moderation-test-ignore-body (car neoment-test--requests))
                   "{\"ignored_users\":{\"@c:s\":{},\"@z:other\":{}}}"))))

(ert-deftest neoment-moderation-ignore-invalid-id ()
  (neoment-moderation-test-ignore nil
    (neoment-moderation-test-answering '(:choice "bob" :yes t)
      (neoment-moderation-ignore-user "!r:s")
      (should-not (neoment-moderation-test-prompted 'yes-or-no-p)))
    (should (neoment-test-message-p "Not a user id: bob"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-unignore-nobody-ignored ()
  (neoment-moderation-test-ignore nil
    (neoment-moderation-test-answering '(:choice "@b:s")
      (call-interactively #'neoment-unignore-user)
      (should-not neoment-moderation-test--prompts))
    (should (neoment-test-message-p "You are not ignoring anyone"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-moderation-unignore-unknown-list-fetched-first ()
  (neoment-moderation-test
    (let ((neoment-moderation--ignore-in-flight nil))
      (should-not (neoment-ignored-users-known-p))
      (neoment-test-with-http (lambda (request)
                                (if (eq (plist-get request :method) 'get)
                                    '(:ok ((ignored_users . ((@b:s) (@c:s)))))
                                  '(:ok nil)))
        (neoment-moderation-test-answering
            (list :choice (lambda (prompt collection)
                            (should (equal prompt "Unignore user: "))
                            (should (equal (neoment-moderation-test-candidates collection)
                                           '("@b:s" "@c:s")))
                            "@b:s"))
          (call-interactively #'neoment-unignore-user))
        (should (equal (mapcar (lambda (r) (plist-get r :method)) neoment-test--requests)
                       '(get put)))
        (should (equal (plist-get (car neoment-test--requests) :url)
                       neoment-moderation-test-ignore-url))
        (should (equal (neoment-moderation-test-ignore-body (cadr neoment-test--requests))
                       "{\"ignored_users\":{\"@c:s\":{}}}")))
      (should (equal (neoment-ignored-users) '("@c:s"))))))

(ert-deftest neoment-moderation-unignore-unknown-list-missing ()
  (neoment-moderation-test
    (let ((neoment-moderation--ignore-in-flight nil))
      ;; No list on the server (404 M_NOT_FOUND) means nobody ignored.
      (neoment-test-with-http (lambda (_) '(:error (:status 404 :errcode "M_NOT_FOUND")))
        (neoment-moderation-test-answering '(:choice "@b:s")
          (call-interactively #'neoment-unignore-user)
          (should-not neoment-moderation-test--prompts)))
      (should (neoment-ignored-users-known-p))
      (should (neoment-test-message-p "You are not ignoring anyone"))
      (should-not (neoment-moderation-test-posts)))))

(ert-deftest neoment-moderation-unignore-unknown-list-nobody ()
  (neoment-moderation-test
    (let ((neoment-moderation--ignore-in-flight nil))
      (neoment-test-with-http (lambda (_) '(:ok ((ignored_users . nil))))
        (neoment-moderation-test-answering '(:choice "@b:s")
          (call-interactively #'neoment-unignore-user)
          (should-not neoment-moderation-test--prompts)))
      (should (neoment-ignored-users-known-p))
      (should (neoment-test-message-p "You are not ignoring anyone")))))

(ert-deftest neoment-moderation-unignore-fetch-error ()
  (neoment-moderation-test
    (let ((neoment-moderation--ignore-in-flight nil))
      (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "Boom")))
        (neoment-moderation-test-answering '(:choice "@b:s")
          (call-interactively #'neoment-unignore-user)
          (should-not neoment-moderation-test--prompts)))
      (should (neoment-test-message-p "Failed to load the ignored users: Boom"))
      (should-not (neoment-ignored-users-known-p))
      (should-not neoment-moderation--ignore-in-flight))))

(ert-deftest neoment-moderation-global-ignore-user ()
  (neoment-moderation-test-ignore '("@c:s")
    (neoment-test-with-http (lambda (_) '(:ok nil))
      (with-temp-buffer
        (neoment-moderation-test-answering
            (list :choice (lambda (prompt collection)
                            (should (equal prompt "Ignore user: "))
                            ;; No room: nothing is offered.
                            (should-not (neoment-moderation-test-candidates collection))
                            " @z:other ")
                  :yes t)
          (call-interactively #'neoment-ignore-user)
          (should (equal (neoment-moderation-test-prompted 'yes-or-no-p)
                         '("Ignore @z:other? Their messages and invites will be hidden in every room. ")))))
      (should (equal (neoment-moderation-test-ignore-body (car neoment-test--requests))
                     "{\"ignored_users\":{\"@c:s\":{},\"@z:other\":{}}}")))
    (should (neoment-user-ignored-p "@z:other"))
    (should (neoment-test-message-p "Ignored @z:other"))))

(ert-deftest neoment-moderation-global-ignore-refusals ()
  (neoment-moderation-test-ignore '("@c:s")
    (dolist (case '(("@me:s" . "You cannot ignore yourself")
                    ("@c:s" . "@c:s is already ignored")
                    ("bob" . "Not a user id: bob")))
      (neoment-moderation-test-answering (list :choice (car case) :yes t)
        (call-interactively #'neoment-ignore-user)
        (should-not (neoment-moderation-test-prompted 'yes-or-no-p)))
      (should (neoment-test-message-p (cdr case))))
    ;; Declined: nothing is sent.
    (neoment-moderation-test-answering '(:choice "@d:s" :yes nil)
      (call-interactively #'neoment-ignore-user))
    (should-not neoment-test--requests))
  ;; Logged out.
  (let ((neoment--client nil))
    (neoment-test-with-messages
      (call-interactively #'neoment-ignore-user)
      (should (neoment-test-message-p "Not logged in")))))

;;;; Ignored users in room info

(ert-deftest neoment-moderation-info-ignored-marker ()
  (neoment-moderation-test-ignore '("@b:s")
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-test-set-member-name "!r:s" "@b:s" "Bob")
    (let ((line (neoment-moderation-test-info-line "@b:s")))
      (should (equal (substring-no-properties line) "  - Bob (@b:s) (ignored)"))
      (should (eq (get-text-property (string-search "(ignored)" line) 'face line)
                  'neoment-comment)))
    (should (member "  - @me:s" (neoment-moderation-test-info-lines)))))

(ert-deftest neoment-moderation-info-ignored-member-actions ()
  (neoment-moderation-test-ignore '("@b:s" "@c:s" "@x:s")
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-room-set-membership room "@c:s" "invite")
    (neoment-room-set-membership room "@x:s" "ban")
    (neoment-moderation-test-info-buffer
      (should (equal (neoment-moderation-test-actions-at "- @b:s")
                     '("Open direct message" "Kick" "Ban" "Set power level" "Unignore"
                       "Report" "Copy user id")))
      (should (equal (neoment-moderation-test-actions-at "- @c:s")
                     '("Open direct message" "Revoke invitation" "Ban" "Set power level"
                       "Unignore" "Report" "Copy user id")))
      (should (equal (neoment-moderation-test-actions-at "- @x:s")
                     '("Unban" "Unignore" "Report" "Copy user id")))
      ;; Picking Unignore unignores without a prompt.
      (neoment-moderation-test-goto "- @b:s")
      (neoment-moderation-test-answering '(:choice "Unignore")
        (neoment-room-info-member-actions)
        (should-not (neoment-moderation-test-prompted 'yes-or-no-p)))
      (should (equal (mapcar #'neoment-moderation-test-ignore-body
                             (neoment-test-requests-to "account_data"))
                     '("{\"ignored_users\":{\"@c:s\":{},\"@x:s\":{}}}"))))))

(ert-deftest neoment-moderation-info-ignore-key ()
  (should (eq (keymap-lookup neoment-room-info-mode-map "h")
              'neoment-room-info-toggle-ignore))
  ;; On the line of a member who is not ignored: confirmation.
  (neoment-moderation-test-ignore nil
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (neoment-moderation-test-answering '(:yes nil)
        (call-interactively (keymap-lookup neoment-room-info-mode-map "h"))
        (should (equal (neoment-moderation-test-prompted 'yes-or-no-p)
                       '("Ignore @b:s? Their messages and invites will be hidden in every room. "))))
      (should-not (neoment-test-requests-to "account_data"))))
  ;; On the line of an ignored member: unignored without a prompt.
  (neoment-moderation-test-ignore '("@b:s")
    (puthash "@b:s" t (neoment-room-members room))
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @b:s")
      (neoment-test-with-http (lambda (_) '(:ok nil))
        (neoment-moderation-test-answering '()
          (neoment-room-info-toggle-ignore)
          (should-not neoment-moderation-test--prompts)))
      (should-not (neoment-ignored-users))
      ;; The buffer is scheduled for a re-render, after which the
      ;; marker is gone.
      (should (gethash (current-buffer) neoment-ui--dirty))
      (neoment-room-info-render-buffer)
      (should-not (string-search "(ignored)" (buffer-string)))))
  ;; On the own line: refused.
  (neoment-moderation-test-ignore nil
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "- @me:s")
      (neoment-moderation-test-answering '(:yes t)
        (neoment-room-info-toggle-ignore)
        (should-not neoment-moderation-test--prompts))
      (should (neoment-test-message-p "You cannot ignore yourself"))
      (should-not (neoment-test-requests-to "account_data"))))
  ;; Off a member line: a user is read.
  (neoment-moderation-test-ignore nil
    (neoment-moderation-test-info-buffer
      (neoment-moderation-test-goto "Room ID:")
      (neoment-moderation-test-answering '(:choice "")
        (neoment-room-info-toggle-ignore)
        (should (equal (neoment-moderation-test-prompted 'completing-read)
                       '("Ignore user: ")))))))

(provide 'neoment-moderation-test)
;;; neoment-moderation-test.el ends here

;;; neoment-left-rooms-test.el --- Tests for the left rooms list  -*- lexical-binding: t; -*-

;;; Commentary:

;; The list of rooms the user left: the one-off sync request, parsing
;; of `rooms.leave', rendering, loads and stale responses, and the
;; forget and join actions on the room at point.

;;; Code:

(require 'test-helper)
(require 'neoment)
(require 'neoment-left-rooms)

(defmacro neoment-left-rooms-test (&rest body)
  "Run BODY with a client @me:s, captured messages and no network.
Requests stay unanswered unless BODY installs another handler.  The
left rooms buffer left by BODY is killed."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-room-time-zone t))
         (neoment-test-new-client)
         (cl-letf (((symbol-function 'neoment--defer) #'ignore))
           (neoment-test-with-http (lambda (_) 'pending)
             (save-window-excursion
               (unwind-protect (progn ,@body)
                 (when (get-buffer neoment-left-rooms-buffer-name)
                   (kill-buffer neoment-left-rooms-buffer-name))))))))))

(cl-defun neoment-left-rooms-test-member (user membership &key sender ts reason
                                               previous displayname)
  "Return the `m.room.member' event of USER with MEMBERSHIP.
SENDER defaults to USER, TS to 1000.  REASON, PREVIOUS (the previous
membership) and DISPLAYNAME are added when non-nil."
  (neoment-test-event
   "m.room.member" :state-key user :sender (or sender user) :ts (or ts 1000)
   :content `((membership . ,membership)
              ,@(and reason `((reason . ,reason)))
              ,@(and displayname `((displayname . ,displayname))))
   :unsigned (and previous `((prev_content . ((membership . ,previous)))))))

(cl-defun neoment-left-rooms-test-data (&key timeline state)
  "Return the sync data of a left room with the TIMELINE and STATE events."
  `((timeline . ((events . ,timeline)))
    (state . ((events . ,state)))))

(defun neoment-left-rooms-test-name-event (name)
  "Return an `m.room.name' state event naming the room NAME."
  (neoment-test-event "m.room.name" :state-key "" :content `((name . ,name))))

(defun neoment-left-rooms-test-left (name &optional ts)
  "Return the data of a left room called NAME, left by the user at TS."
  (neoment-left-rooms-test-data
   :timeline (list (neoment-left-rooms-test-member "@me:s" "leave" :ts (or ts 1000)))
   :state (list (neoment-left-rooms-test-name-event name))))

(defun neoment-left-rooms-test-response (rooms &rest extra)
  "Return a sync response whose `rooms.leave' is ROOMS.
ROOMS is a list of (ROOM-ID . DATA).  EXTRA is added to `rooms', as
an alist."
  `((next_batch . "s9")
    (rooms . ((leave . ,(mapcar (lambda (pair) (cons (intern (car pair)) (cdr pair)))
                                rooms))
              ,@extra))))

(defun neoment-left-rooms-test-ok (rooms)
  "Return a successful result listing ROOMS, (ROOM-ID . NAME) pairs.
Rooms are left in order, the first one most recently."
  (let ((ts (* 1000 (length rooms))))
    (list :ok (neoment-left-rooms-test-response
               (mapcar (lambda (pair)
                         (prog1 (cons (car pair)
                                      (neoment-left-rooms-test-left (cdr pair) ts))
                           (setq ts (- ts 1000))))
                       rooms)))))

(defun neoment-left-rooms-test-sync-requests ()
  "Return the captured left rooms requests."
  (neoment-test-requests-to "/_matrix/client/v3/sync"))

(defun neoment-left-rooms-test-answer (n result)
  "Answer the Nth left rooms request with RESULT."
  (funcall (plist-get (nth n (neoment-left-rooms-test-sync-requests)) :callback)
           result))

(defun neoment-left-rooms-test-filter (request)
  "Return the decoded filter of REQUEST."
  (neoment-json-decode (alist-get 'filter (plist-get request :query))))

(defun neoment-left-rooms-test-lines ()
  "Return the lines of the current buffer, without properties."
  (split-string (buffer-substring-no-properties (point-min) (point-max)) "\n"))

(defun neoment-left-rooms-test-ids ()
  "Return the room ids listed in the current buffer, in order."
  (let (ids)
    (save-excursion
      (goto-char (point-min))
      (while (not (eobp))
        (let ((entry (get-text-property (point) 'neoment-left-rooms-room)))
          (when entry (push (plist-get entry :room-id) ids)))
        (forward-line 1)))
    (nreverse ids)))

(defun neoment-left-rooms-test-goto (id)
  "Move point to the line of the room ID."
  (goto-char (point-min))
  (while (not (equal (plist-get (get-text-property (point) 'neoment-left-rooms-room)
                                :room-id)
                     id))
    (forward-line 1)
    (when (eobp) (error "Room %s not listed" id))))

(defun neoment-left-rooms-test-at-point ()
  "Return the room id of the line at point, or nil."
  (plist-get (get-text-property (line-beginning-position) 'neoment-left-rooms-room)
             :room-id))

(defmacro neoment-left-rooms-test-open (rooms other &rest body)
  "Open the list showing ROOMS and run BODY in its buffer.
ROOMS is as in `neoment-left-rooms-test-ok'.  OTHER answers the
requests other than the left rooms request, or keeps them pending
when nil.  In BODY, `opened' lists (KIND ID) for each room or space
opened, newest first."
  (declare (indent 2))
  `(let ((first t))
     (neoment-test-with-http
         (lambda (args)
           (if (string-search "/_matrix/client/v3/sync" (plist-get args :url))
               (if first
                   (progn (setq first nil) (neoment-left-rooms-test-ok ,rooms))
                 'pending)
             (if ,other (funcall ,other args) 'pending)))
       (let ((opened nil))
         (cl-letf (((symbol-function 'neoment-room-open)
                    (lambda (id) (push (list 'room id) opened)))
                   ((symbol-function 'neoment-space-open)
                    (lambda (id) (push (list 'space id) opened))))
           (with-current-buffer (neoment-left-rooms)
             ,@body))))))

(defun neoment-left-rooms-test-reset-and-login (user-id)
  "Reset the client, as logout does, then log in as USER-ID."
  (neoment-client-reset "https://hs.example")
  (neoment-test-new-client user-id))

(defun neoment-left-rooms-test-urls (part)
  "Return the URLs of the captured requests containing PART."
  (seq-filter (lambda (url) (string-search part url)) (neoment-test-request-urls)))

;;;; Request

(ert-deftest neoment-left-rooms-api-query ()
  (neoment-left-rooms-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-api-left-rooms nil #'ignore)
    (let* ((request (car neoment-test--requests))
           (query (plist-get request :query))
           (filter (neoment-left-rooms-test-filter request))
           (room (alist-get 'room filter)))
      (should (eq (plist-get request :method) 'get))
      (should (equal (plist-get request :url) "https://hs.example/_matrix/client/v3/sync"))
      (should (equal (plist-get request :timeout) 120))
      (should (equal (alist-get 'timeout query) "0"))
      (should (equal (alist-get 'set_presence query) "offline"))
      (should-not (assq 'since query))
      (should-not (assq 'full_state query))
      (should (eq (alist-get 'include_leave room) t))
      (should-not (assq 'not_rooms room))
      (should (equal (neoment-json-get room 'timeline 'limit) 1))
      (should (eq (neoment-json-get room 'timeline 'lazy_load_members) t))
      (should (equal (neoment-json-get room 'timeline 'types) '("m.room.member")))
      (should (eq (neoment-json-get room 'state 'lazy_load_members) t))
      (should (equal (neoment-json-get room 'state 'types)
                     '("m.room.name" "m.room.canonical_alias" "m.room.create"
                       "m.room.join_rules" "m.room.member")))
      (should (equal (neoment-json-get filter 'presence 'not_types) '("*")))
      (should (equal (neoment-json-get filter 'account_data 'not_types) '("*")))
      (should (equal (neoment-json-get room 'account_data 'not_types) '("*")))
      (should (equal (neoment-json-get room 'ephemeral 'not_types) '("*"))))))

(ert-deftest neoment-left-rooms-api-not-rooms ()
  (neoment-left-rooms-test
    (neoment-api-left-rooms '("!a:s" "!b:s") #'ignore)
    (should (equal (neoment-json-get (neoment-left-rooms-test-filter
                                      (car neoment-test--requests))
                                     'room 'not_rooms)
                   '("!a:s" "!b:s")))))

(ert-deftest neoment-left-rooms-main-sync-filter-unchanged ()
  (neoment-left-rooms-test
    (neoment-left-rooms)
    (let ((filter (alist-get 'filter (neoment-sync--query))))
      (should (equal filter neoment-sync-filter))
      (should-not (string-search "include_leave" filter)))))

(ert-deftest neoment-left-rooms-excluded-few ()
  (neoment-left-rooms-test
    (neoment-get-room "!b:s")
    (neoment-get-room "!a:s")
    (neoment-get-invited-room "!c:s")
    (should (equal (neoment-left-rooms--excluded) '("!a:s" "!b:s" "!c:s")))
    (neoment-left-rooms)
    (should (equal (neoment-json-get (neoment-left-rooms-test-filter
                                      (car (neoment-left-rooms-test-sync-requests)))
                                     'room 'not_rooms)
                   '("!a:s" "!b:s" "!c:s")))))

(ert-deftest neoment-left-rooms-excluded-many ()
  (neoment-left-rooms-test
    (dotimes (i 51)
      (neoment-get-room (format "!r%d:s" i)))
    (should-not (neoment-left-rooms--excluded))
    (neoment-left-rooms)
    (should-not (assq 'not_rooms (alist-get 'room (neoment-left-rooms-test-filter
                                                   (car (neoment-left-rooms-test-sync-requests))))))))

(ert-deftest neoment-left-rooms-excluded-fifty ()
  (neoment-left-rooms-test
    (dotimes (i 50)
      (neoment-get-room (format "!r%02d:s" i)))
    (should (= (length (neoment-left-rooms--excluded)) 50))))

;;;; Parsing

(defun neoment-left-rooms-test-status (data)
  "Return the status of the left room with the sync DATA."
  (plist-get (car (neoment-left-rooms--entries
                   (neoment-left-rooms-test-response (list (cons "!x:s" data)))
                   "@me:s"))
             :status))

(ert-deftest neoment-left-rooms-status-left ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :previous "join"))))
                 "left")))

(ert-deftest neoment-left-rooms-status-kicked ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :sender "@mod:s" :reason "spam"
                                    :previous "join"))
                   :state (list (neoment-left-rooms-test-member
                                 "@mod:s" "join" :displayname "Mod"))))
                 "kicked by Mod: spam")))

(ert-deftest neoment-left-rooms-status-banned ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "ban" :sender "@mod:s"))))
                 "banned by @mod:s")))

(ert-deftest neoment-left-rooms-status-unbanned ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :sender "@mod:s" :previous "ban"))
                   :state (list (neoment-left-rooms-test-member
                                 "@mod:s" "join" :displayname "Mod"))))
                 "unbanned by Mod")))

(ert-deftest neoment-left-rooms-status-invite-rejected ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :previous "invite"))))
                 "invite rejected")))

(ert-deftest neoment-left-rooms-status-invite-withdrawn ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :sender "@mod:s" :previous "invite"))))
                 "invite withdrawn by @mod:s")))

(ert-deftest neoment-left-rooms-status-knock-withdrawn ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :previous "knock"))))
                 "knock withdrawn")))

(ert-deftest neoment-left-rooms-status-knock-declined ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :sender "@mod:s" :previous "knock"
                                    :reason "not now"))
                   :state (list (neoment-left-rooms-test-member
                                 "@mod:s" "join" :displayname "Mod"))))
                 "knock declined by Mod: not now")))

(ert-deftest neoment-left-rooms-status-reason-first-line ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :reason "bye\nfor now"))))
                 "left: bye"))
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :reason ""))))
                 "left")))

(ert-deftest neoment-left-rooms-status-who ()
  ;; The display name of the sender's member event in the timeline.
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@mod:s" "join" :displayname "Moderator")
                                   (neoment-left-rooms-test-member
                                    "@me:s" "ban" :sender "@mod:s"))))
                 "banned by Moderator"))
  ;; An empty display name falls back to the user id.
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :timeline (list (neoment-left-rooms-test-member
                                    "@me:s" "leave" :sender "@mod:s"))
                   :state (list (neoment-left-rooms-test-member
                                 "@mod:s" "join" :displayname ""))))
                 "kicked by @mod:s")))

(ert-deftest neoment-left-rooms-status-from-state ()
  (should (equal (neoment-left-rooms-test-status
                  (neoment-left-rooms-test-data
                   :state (list (neoment-left-rooms-test-member
                                 "@me:s" "ban" :sender "@mod:s"))))
                 "banned by @mod:s")))

(ert-deftest neoment-left-rooms-no-membership-event ()
  (let ((entry (car (neoment-left-rooms--entries
                     (neoment-left-rooms-test-response
                      (list (cons "!x:s" (neoment-left-rooms-test-data))))
                     "@me:s"))))
    (should (equal (plist-get entry :status) "left"))
    (should-not (plist-get entry :date))
    (should-not (plist-get entry :timestamp))
    (should (equal (plist-get entry :via) '("s")))))

(ert-deftest neoment-left-rooms-entry-fields ()
  (let* ((neoment-room-time-zone t)
         (entry (car (neoment-left-rooms--entries
                      (neoment-left-rooms-test-response
                       (list (cons "!x:a.org"
                                   (neoment-left-rooms-test-data
                                    :timeline (list (neoment-left-rooms-test-member
                                                     "@me:s" "leave" :sender "@mod:b.org"
                                                     :ts 86460000))
                                    :state (list (neoment-test-event
                                                  "m.room.create" :state-key ""
                                                  :content '((type . "m.space")))
                                                 (neoment-test-event
                                                  "m.room.join_rules" :state-key ""
                                                  :content '((join_rule . "knock"))))))))
                      "@me:s"))))
    (should (equal (plist-get entry :room-id) "!x:a.org"))
    (should (equal (plist-get entry :date) "1970-01-02 00:01"))
    (should (equal (plist-get entry :timestamp) 86460000))
    (should (eq (plist-get entry :space) t))
    (should (equal (plist-get entry :join-rule) "knock"))
    (should (equal (plist-get entry :via) '("a.org" "b.org")))))

(ert-deftest neoment-left-rooms-names ()
  (cl-flet ((name (state &optional (id "!x:s"))
              (plist-get (car (neoment-left-rooms--entries
                               (neoment-left-rooms-test-response
                                (list (cons id (neoment-left-rooms-test-data :state state))))
                               "@me:s"))
                         :name)))
    (should (equal (name (list (neoment-left-rooms-test-name-event "dev")
                               (neoment-test-event "m.room.canonical_alias" :state-key ""
                                                   :content '((alias . "#dev:s")))))
                   "dev"))
    (should (equal (name (list (neoment-left-rooms-test-name-event "")
                               (neoment-test-event "m.room.canonical_alias" :state-key ""
                                                   :content '((alias . "#dev:s")))))
                   "#dev:s"))
    (should (equal (name (list (neoment-test-event "m.room.canonical_alias" :state-key ""
                                                   :content '((alt_aliases "#alt:s")))))
                   "#alt:s"))
    (should (equal (name nil) "!x:s"))))

(ert-deftest neoment-left-rooms-order ()
  (let ((entries (neoment-left-rooms--entries
                  (neoment-left-rooms-test-response
                   (list (cons "!d:s" (neoment-left-rooms-test-data))
                         (cons "!a:s" (neoment-left-rooms-test-left "a" 1000))
                         (cons "!c:s" (neoment-left-rooms-test-data))
                         (cons "!b:s" (neoment-left-rooms-test-left "b" 2000))))
                  "@me:s")))
    (should (equal (mapcar (lambda (e) (plist-get e :room-id)) entries)
                   '("!b:s" "!a:s" "!c:s" "!d:s")))))

(ert-deftest neoment-left-rooms-entries-leave-client-untouched ()
  (neoment-left-rooms-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-get-room "!j:s")
    (neoment-left-rooms--entries
     (neoment-left-rooms-test-response
      (list (cons "!x:s" (neoment-left-rooms-test-left "x")))
      `(join . ((!new:s . ,(neoment-left-rooms-test-data)))))
     "@me:s")
    (should (equal (neoment-client-sync-token neoment--client) "s1"))
    (should (equal (hash-table-keys (neoment-client-rooms neoment--client)) '("!j:s")))
    (should (= (hash-table-count (neoment-client-invited-rooms neoment--client)) 0))))

;;;; Rendering

(defun neoment-left-rooms-test-entry (id name status &optional date)
  "Return an entry for ID called NAME with STATUS and DATE."
  (list :room-id id :name name :status status :date date))

(ert-deftest neoment-left-rooms-render-rooms ()
  (let* ((entries (list (neoment-left-rooms-test-entry "!a:s" "dev" "left"
                                                       "2026-01-02 03:04")
                        (neoment-left-rooms-test-entry "!b:s" "general" "kicked by Mod")))
         (text (neoment-left-rooms-render entries nil nil 80)))
    (should (equal (split-string (substring-no-properties text) "\n")
                   '("dev      2026-01-02 03:04  left"
                     "general                    kicked by Mod")))
    (should (equal (plist-get (get-text-property 0 'neoment-left-rooms-room text) :room-id)
                   "!a:s"))
    (should (equal (plist-get (get-text-property (1+ (string-search "\n" text))
                                                 'neoment-left-rooms-room text)
                              :room-id)
                   "!b:s"))))

(ert-deftest neoment-left-rooms-render-truncates ()
  (let* ((long (make-string 50 ?n))
         (text (substring-no-properties
                (neoment-left-rooms-render
                 (list (neoment-left-rooms-test-entry "!a:s" long
                                                      "kicked by Mod: a long reason"))
                 nil nil 70))))
    (should (= (string-width text) 70))
    (should (string-prefix-p (concat (make-string 39 ?n) "…  ") text))
    (should (string-suffix-p "…" text))))

(ert-deftest neoment-left-rooms-render-states ()
  (let ((entries (list (neoment-left-rooms-test-entry "!a:s" "dev" "left"))))
    (should (equal (neoment-left-rooms-render nil t nil 80) "Loading…"))
    (should (string-suffix-p "\nLoading…" (neoment-left-rooms-render entries t nil 80)))
    (should (equal (neoment-left-rooms-render nil nil nil 80) "No left rooms"))
    (should (equal (neoment-left-rooms-render nil nil t 80)
                   "Could not load left rooms; press g to try again"))))

;;;; Buffer

(ert-deftest neoment-left-rooms-keys ()
  (dolist (pair '(("f" . neoment-left-rooms-forget)
                  ("j" . neoment-left-rooms-join)
                  ("n" . next-line)
                  ("p" . previous-line)
                  ("g" . neoment-left-rooms-reload)
                  ("q" . quit-window)
                  ("?" . describe-mode)))
    (should (eq (keymap-lookup neoment-left-rooms-mode-map (car pair)) (cdr pair))))
  (should-not (keymap-lookup neoment-left-rooms-mode-map "RET")))

(ert-deftest neoment-left-rooms-mode-settings ()
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (should (derived-mode-p 'special-mode))
      (should hl-line-mode)
      (should truncate-lines)
      (should (equal header-line-format '(:eval (neoment-left-rooms--header)))))))

(ert-deftest neoment-left-rooms-next-room-and-quit ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!a:s" . "a") ("!b:s" . "b")) nil
      (goto-char (point-min))
      (execute-kbd-macro (kbd "n"))
      (should (equal (neoment-left-rooms-test-at-point) "!b:s"))
      (execute-kbd-macro (kbd "p"))
      (should (equal (neoment-left-rooms-test-at-point) "!a:s"))
      (let ((buffer (current-buffer)))
        (quit-window)
        (should (buffer-live-p buffer))))))

;;;; Loads

(ert-deftest neoment-left-rooms-loading ()
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (should (equal (neoment-left-rooms-test-lines) '("Loading…")))
      (should (equal (neoment-left-rooms--header) "Left rooms"))
      (neoment-left-rooms-test-answer 0 (neoment-left-rooms-test-ok
                                         '(("!a:s" . "a") ("!b:s" . "b") ("!c:s" . "c"))))
      (should (equal (neoment-left-rooms-test-ids) '("!a:s" "!b:s" "!c:s")))
      (should (equal (neoment-left-rooms--header) "Left rooms (3)"))
      (should (= (line-number-at-pos) 1))
      ;; A reload keeps the rooms, ending with Loading…, and they still work.
      (neoment-left-rooms-test-goto "!b:s")
      (neoment-left-rooms-reload)
      (should (equal (car (last (neoment-left-rooms-test-lines))) "Loading…"))
      (should (equal (neoment-left-rooms-test-ids) '("!a:s" "!b:s" "!c:s")))
      (should (equal (neoment-left-rooms-test-at-point) "!b:s"))
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t)))
        (neoment-left-rooms-forget))
      (should (neoment-left-rooms-test-urls "/rooms/%21b%3As/forget")))))

(ert-deftest neoment-left-rooms-empty ()
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (neoment-left-rooms-test-answer 0 '(:ok ((next_batch . "s9"))))
      (should (equal (neoment-left-rooms-test-lines) '("No left rooms")))
      (should (equal (neoment-left-rooms--header) "Left rooms (0)")))))

(ert-deftest neoment-left-rooms-server-error ()
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (neoment-left-rooms-test-answer 0 '(:error (:status 500 :error "Internal error")))
      (should (neoment-test-message-p "Failed to load left rooms: Internal error"))
      (should (eq (neoment-test-message-level "[Neoment] Failed to load left rooms: Internal error")
                  'error))
      (should (equal (neoment-left-rooms-test-lines)
                     '("Could not load left rooms; press g to try again"))))))

(ert-deftest neoment-left-rooms-error-after-rooms ()
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (neoment-left-rooms-test-answer 0 (neoment-left-rooms-test-ok '(("!a:s" . "a"))))
      (neoment-left-rooms-reload)
      (neoment-left-rooms-test-answer 1 '(:error (:status nil :error "Timeout")))
      (should (equal (neoment-left-rooms-test-lines)
                     '("Could not load left rooms; press g to try again")))
      (should (equal (neoment-left-rooms--header) "Left rooms")))))

(ert-deftest neoment-left-rooms-rate-limited ()
  (neoment-left-rooms-test
    (neoment-left-rooms)
    (neoment-left-rooms-test-answer
     0 '(:error (:status 429 :errcode "M_LIMIT_EXCEEDED" :error "Too many")))
    (should (neoment-test-message-p
             "Failed to load left rooms: The server is rate limiting requests; try again later"))))

(ert-deftest neoment-left-rooms-stale-response ()
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (neoment-left-rooms-reload)
      (neoment-left-rooms-reload)
      (should (= (length (neoment-left-rooms-test-sync-requests)) 3))
      (neoment-left-rooms-test-answer 2 (neoment-left-rooms-test-ok '(("!b:s" . "b"))))
      (neoment-left-rooms-test-answer 1 (neoment-left-rooms-test-ok '(("!a:s" . "a"))))
      (neoment-left-rooms-test-answer 0 '(:error (:status 500 :error "x")))
      (should (equal (neoment-left-rooms-test-ids) '("!b:s")))
      (should-not neoment-test--messages))))

(ert-deftest neoment-left-rooms-killed-buffer ()
  (neoment-left-rooms-test
    (kill-buffer (neoment-left-rooms))
    (neoment-left-rooms-test-answer 0 (neoment-left-rooms-test-ok '(("!a:s" . "a"))))
    (neoment-left-rooms-test-answer 0 '(:error (:status 500 :error "x")))
    (should-not (get-buffer neoment-left-rooms-buffer-name))
    (should-not neoment-test--messages)))

(ert-deftest neoment-left-rooms-logout-before-answer ()
  ;; The reset at logout kills the buffer, so it never stays loading.
  (neoment-left-rooms-test
    (let ((buffer (neoment-left-rooms)))
      (neoment-client-reset "https://hs.example")
      (should-not (buffer-live-p buffer))
      (should-not (get-buffer neoment-left-rooms-buffer-name))
      (neoment-left-rooms-test-answer 0 (neoment-left-rooms-test-ok '(("!a:s" . "a"))))
      (neoment-left-rooms-test-answer 0 '(:error (:status 500 :error "x")))
      (should-not (get-buffer neoment-left-rooms-buffer-name))
      (should-not neoment-test--messages))))

(ert-deftest neoment-left-rooms-reopen-after-reset ()
  ;; After a reset (logout, or login as another account) the command
  ;; creates a new buffer and loads it for the new session.
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (neoment-left-rooms-test-answer 0 (neoment-left-rooms-test-ok '(("!a:s" . "a")))))
    (neoment-left-rooms-test-reset-and-login "@other:s")
    (let ((buffer (neoment-left-rooms)))
      (should (= (length (neoment-left-rooms-test-sync-requests)) 2))
      (with-current-buffer buffer
        (should (equal (neoment-left-rooms-test-lines) '("Loading…")))
        (should-not (neoment-left-rooms-test-ids))
        ;; The late answer of the old session changes nothing.
        (neoment-left-rooms-test-answer 0 (neoment-left-rooms-test-ok '(("!a:s" . "a"))))
        (should (equal (neoment-left-rooms-test-lines) '("Loading…")))
        (neoment-left-rooms-test-answer 1 (neoment-left-rooms-test-ok '(("!b:s" . "b"))))
        (should (equal (neoment-left-rooms-test-ids) '("!b:s")))
        (should (eq neoment-left-rooms--client neoment--client))))))

(ert-deftest neoment-left-rooms-handle-other-client ()
  ;; Even if the HTTP layer delivered it, an answer for an old client is dropped.
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (let ((old neoment--client))
        (neoment-test-new-client "@other:s")
        (neoment-left-rooms--handle (current-buffer) neoment-left-rooms--load old
                                    (neoment-left-rooms-test-ok '(("!a:s" . "a"))))
        (should (equal (neoment-left-rooms-test-lines) '("Loading…")))))))

(ert-deftest neoment-left-rooms-response-leaves-client-untouched ()
  (neoment-left-rooms-test
    (setf (neoment-client-sync-token neoment--client) "s1")
    (neoment-get-room "!j:s")
    (let ((hook-called nil))
      (cl-letf (((symbol-function 'neoment-sync-process)
                 (lambda (&rest _) (error "Sync processing ran"))))
        (let ((neoment-sync-after-functions (list (lambda (_) (setq hook-called t)))))
          (with-current-buffer (neoment-left-rooms)
            (neoment-left-rooms-test-answer
             0 (list :ok (neoment-left-rooms-test-response
                          (list (cons "!x:s" (neoment-left-rooms-test-left "x")))
                          `(join . ((!new:s . ,(neoment-left-rooms-test-data))))
                          `(invite . ((!inv:s . ((invite_state . ((events))))))))))
            (should (equal (neoment-left-rooms-test-ids) '("!x:s"))))))
      (should-not hook-called)
      (should (equal (neoment-client-sync-token neoment--client) "s1"))
      (should (equal (hash-table-keys (neoment-client-rooms neoment--client)) '("!j:s")))
      (should (= (hash-table-count (neoment-client-invited-rooms neoment--client)) 0))
      (should-not (neoment-has-room "!x:s"))
      (should-not neoment-test--messages))))

;;;; Command

(ert-deftest neoment-left-rooms-logged-out ()
  (neoment-left-rooms-test
    (setq neoment--client nil)
    (should-not (neoment-left-rooms))
    (should (neoment-test-message-p "Not logged in"))
    (should-not (get-buffer neoment-left-rooms-buffer-name))
    (should-not neoment-test--requests)))

(ert-deftest neoment-left-rooms-first-open-and-again ()
  (neoment-left-rooms-test
    (let ((buffer (neoment-left-rooms)))
      (should (equal (buffer-name buffer) "*neoment: left rooms*"))
      (should (eq (window-buffer (selected-window)) buffer))
      (should (= (length neoment-test--requests) 1))
      (neoment-left-rooms-test-answer 0 (neoment-left-rooms-test-ok '(("!a:s" . "a"))))
      (let ((text (with-current-buffer buffer (buffer-string))))
        (switch-to-buffer (get-buffer-create " *other*"))
        (should (eq (neoment-left-rooms) buffer))
        (should (eq (window-buffer (selected-window)) buffer))
        (should (equal (with-current-buffer buffer (buffer-string)) text))
        (should (= (length neoment-test--requests) 1))
        (kill-buffer " *other*")))))

(ert-deftest neoment-left-rooms-from-room-list ()
  (neoment-left-rooms-test
    (delete-other-windows)
    (let ((list-window (neoment-rooms--show)))
      (unwind-protect
          (progn
            (should (eq (selected-window) list-window))
            (let ((buffer (neoment-left-rooms)))
              (should (window-live-p list-window))
              (should (eq (window-buffer list-window) (neoment-rooms--buffer)))
              (should-not (eq (selected-window) list-window))
              (should (eq (window-buffer (selected-window)) buffer))))
        (when (window-live-p list-window) (delete-window list-window))
        (kill-buffer (neoment-rooms--buffer))))))

(ert-deftest neoment-left-rooms-reload-keeps-point ()
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (neoment-left-rooms-test-answer
       0 (neoment-left-rooms-test-ok '(("!a:s" . "a") ("!b:s" . "b") ("!c:s" . "c"))))
      (neoment-left-rooms-test-goto "!b:s")
      (revert-buffer)
      (should (= (length (neoment-left-rooms-test-sync-requests)) 2))
      (neoment-left-rooms-test-answer
       1 (neoment-left-rooms-test-ok '(("!c:s" . "c") ("!b:s" . "b"))))
      (should (equal (neoment-left-rooms-test-at-point) "!b:s"))
      ;; A room no longer listed: the first line.
      (neoment-left-rooms-reload)
      (neoment-left-rooms-test-answer 2 (neoment-left-rooms-test-ok '(("!d:s" . "d")
                                                                      ("!c:s" . "c"))))
      (should (= (line-number-at-pos) 1)))))

(ert-deftest neoment-left-rooms-reload-logged-out ()
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      (setq neoment--client nil)
      (neoment-left-rooms-reload)
      (should (neoment-test-message-p "Not logged in"))
      (should (= (length neoment-test--requests) 1)))))

(ert-deftest neoment-left-rooms-reload-outside-buffer ()
  (neoment-left-rooms-test
    (with-temp-buffer
      (should-error (neoment-left-rooms-reload) :type 'user-error))))

;;;; Checks

(ert-deftest neoment-left-rooms-no-room-at-point ()
  (neoment-left-rooms-test
    (with-current-buffer (neoment-left-rooms)
      ;; Loading…
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) (error "Asked"))))
        (neoment-left-rooms-forget)
        (neoment-left-rooms-join))
      (should (equal neoment-test--messages
                     '("[Neoment] No room under the cursor"
                       "[Neoment] No room under the cursor")))
      ;; No left rooms.
      (neoment-left-rooms-test-answer 0 '(:ok nil))
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) (error "Asked"))))
        (neoment-left-rooms-forget))
      (should (= (length neoment-test--requests) 1)))))

(ert-deftest neoment-left-rooms-actions-logged-out ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!a:s" . "a")) nil
      (setq neoment--client nil)
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) (error "Asked"))))
        (neoment-left-rooms-forget)
        (neoment-left-rooms-join))
      (should (equal neoment-test--messages
                     '("[Neoment] Not logged in" "[Neoment] Not logged in")))
      (should (= (length neoment-test--requests) 1)))))

(ert-deftest neoment-left-rooms-actions-other-session ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!a:s" . "a")) nil
      (neoment-test-new-client "@other:s")
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) (error "Asked"))))
        (neoment-left-rooms-forget)
        (neoment-left-rooms-join))
      (should (equal neoment-test--messages
                     '("[Neoment] This list belongs to another session; press g to reload"
                       "[Neoment] This list belongs to another session; press g to reload")))
      (should (= (length neoment-test--requests) 1))
      ;; While the reload for the new session is pending, the old rooms
      ;; still belong to the old session.
      (neoment-left-rooms-reload)
      (neoment-left-rooms-forget)
      (should (= (length neoment-test--requests) 2)))))

;;;; Forget

(ert-deftest neoment-left-rooms-forget-confirmed ()
  (neoment-left-rooms-test
    (let ((forget-result 'pending)
          (asked nil))
      (neoment-left-rooms-test-open '(("!a:s" . "a") ("!d:s" . "dev") ("!c:s" . "c"))
          (lambda (_) forget-result)
        (neoment-left-rooms-test-goto "!d:s")
        (cl-letf (((symbol-function 'yes-or-no-p)
                   (lambda (prompt)
                     (setq asked prompt)
                     (should-not (neoment-left-rooms-test-urls "/forget"))
                     t)))
          (neoment-left-rooms-forget))
        (should (equal asked "Forget the room dev for good? "))
        (should (equal (neoment-left-rooms-test-urls "/forget")
                       '("https://hs.example/_matrix/client/v3/rooms/%21d%3As/forget")))
        (should (eq (plist-get (car (last neoment-test--requests)) :method) 'post))
        ;; Pending: the line stays.
        (should (equal (neoment-left-rooms-test-ids) '("!a:s" "!d:s" "!c:s")))
        (funcall (plist-get (car (last neoment-test--requests)) :callback) '(:ok nil))
        (should (equal (neoment-left-rooms-test-ids) '("!a:s" "!c:s")))
        (should (equal (neoment-left-rooms--header) "Left rooms (2)"))
        (should (neoment-test-message-p "Forgot room dev"))
        ;; Point is on the next room.
        (should (equal (neoment-left-rooms-test-at-point) "!c:s"))
        ;; Forgetting the last line leaves point on the new last line.
        (setq forget-result '(:ok nil))
        (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t)))
          (neoment-left-rooms-forget))
        (should (equal (neoment-left-rooms-test-ids) '("!a:s")))
        (should (equal (neoment-left-rooms-test-at-point) "!a:s"))
        (should (bolp))))))

(ert-deftest neoment-left-rooms-forget-declined ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!d:s" . "dev")) nil
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) nil)))
        (neoment-left-rooms-forget))
      (should-not (neoment-left-rooms-test-urls "/forget"))
      (should (equal (neoment-left-rooms-test-ids) '("!d:s"))))))

(ert-deftest neoment-left-rooms-forget-refused ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!d:s" . "dev"))
        (lambda (_) '(:error (:status 400 :errcode "M_UNKNOWN" :error "User is in room")))
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t)))
        (neoment-left-rooms-forget))
      (should (neoment-test-message-p "Could not forget room dev: User is in room"))
      (should (eq (neoment-test-message-level
                   "[Neoment] Could not forget room dev: User is in room")
                  'error))
      (should (equal (neoment-left-rooms-test-ids) '("!d:s"))))))

(ert-deftest neoment-left-rooms-forget-buffer-killed ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!d:s" . "dev")) nil
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t)))
        (neoment-left-rooms-forget))
      (let ((callback (plist-get (car (last neoment-test--requests)) :callback)))
        (kill-buffer (current-buffer))
        (funcall callback '(:ok nil))
        (should (neoment-test-message-p "Forgot room dev"))))))

;;;; Join

(ert-deftest neoment-left-rooms-join-succeeds ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!a:s" . "a") ("!d:o.org" . "dev"))
        (lambda (args) (if (string-search "/join/" (plist-get args :url))
                           '(:ok ((room_id . "!d:o.org")))
                         'pending))
      (neoment-left-rooms-test-goto "!d:o.org")
      (cl-letf (((symbol-function 'read-multiple-choice) (lambda (&rest _) (error "Asked")))
                ((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Asked"))))
        (neoment-left-rooms-join))
      (should (equal (neoment-left-rooms-test-urls "/join/")
                     '("https://hs.example/_matrix/client/v3/join/%21d%3Ao.org")))
      (should (equal (alist-get 'via (plist-get (car (last neoment-test--requests)) :query))
                     '("s" "matrix.org" "o.org")))
      (should (equal (neoment-left-rooms-test-ids) '("!a:s")))
      (should (equal opened '((room "!d:o.org")))))))

(ert-deftest neoment-left-rooms-join-via-sender ()
  (neoment-left-rooms-test
    (neoment-test-with-http
        (lambda (args)
          (if (string-search "/sync" (plist-get args :url))
              (list :ok (neoment-left-rooms-test-response
                         (list (cons "!k:a.org"
                                     (neoment-left-rooms-test-data
                                      :timeline (list (neoment-left-rooms-test-member
                                                       "@me:s" "leave"
                                                       :sender "@mod:b.org")))))))
            'pending))
      (with-current-buffer (neoment-left-rooms)
        (neoment-left-rooms-join)
        (should (equal (alist-get 'via (plist-get (car (last neoment-test--requests))
                                                  :query))
                       '("s" "matrix.org" "a.org" "b.org")))))))

(ert-deftest neoment-left-rooms-join-space ()
  (neoment-left-rooms-test
    (neoment-test-with-http
        (lambda (args)
          (cond
           ((string-search "/sync" (plist-get args :url))
            (list :ok (neoment-left-rooms-test-response
                       (list (cons "!sp:s"
                                   (neoment-left-rooms-test-data
                                    :state (list (neoment-test-event
                                                  "m.room.create" :state-key ""
                                                  :content '((type . "m.space"))))))))))
           ((string-search "/join/" (plist-get args :url)) '(:ok ((room_id . "!sp:s"))))
           (t 'pending)))
      (let ((opened nil))
        (cl-letf (((symbol-function 'neoment-room-open)
                   (lambda (id) (push (list 'room id) opened)))
                  ((symbol-function 'neoment-space-open)
                   (lambda (id) (push (list 'space id) opened))))
          (with-current-buffer (neoment-left-rooms)
            (neoment-left-rooms-join)))
        (should (equal opened '((space "!sp:s"))))))))

(ert-deftest neoment-left-rooms-join-refused ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!d:s" . "dev"))
        (lambda (_) '(:error (:status 403 :errcode "M_FORBIDDEN"
                              :error "You are banned from the room")))
      (neoment-left-rooms-join)
      (should (neoment-test-message-p "Error joining room: You are banned from the room"))
      (should (equal (neoment-left-rooms-test-ids) '("!d:s")))
      (should-not opened))))

(ert-deftest neoment-left-rooms-join-minibuffer-busy ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!d:s" . "dev"))
        (lambda (_) '(:ok ((room_id . "!d:s"))))
      (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () t)))
        (neoment-left-rooms-join))
      ;; The message names the room by its name in the list.
      (should (neoment-test-message-p
               "dev not opened: minibuffer is busy; open it from the room list"))
      (should-not opened)
      (should-not (neoment-left-rooms-test-ids)))))

(ert-deftest neoment-left-rooms-join-knock ()
  (neoment-left-rooms-test
    (neoment-test-with-http
        (lambda (args)
          (cond
           ((string-search "/sync" (plist-get args :url))
            (list :ok (neoment-left-rooms-test-response
                       (list (cons "!k:s"
                                   (neoment-left-rooms-test-data
                                    :state (list (neoment-test-event
                                                  "m.room.join_rules" :state-key ""
                                                  :content '((join_rule . "knock"))))))))))
           ((string-search "/knock/" (plist-get args :url)) '(:ok ((room_id . "!k:s"))))
           (t 'pending)))
      (with-current-buffer (neoment-left-rooms)
        (let ((asked nil))
          (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (error "Asked")))
                    ((symbol-function 'read-string)
                     (lambda (prompt &rest _) (push prompt asked) "")))
            (neoment-left-rooms-join))
          (should (equal asked '("Reason (optional): "))))
        (should (neoment-left-rooms-test-urls "/knock/%21k%3As"))
        (should-not (neoment-left-rooms-test-urls "/join/"))
        (should (equal (neoment-left-rooms-test-ids) '("!k:s")))))))

;;;; Entry points

(ert-deftest neoment-left-rooms-subcommand ()
  (should (eq (cdr (assoc "left_rooms" neoment-subcommands)) 'neoment-left-rooms))
  (let ((called nil))
    (cl-letf (((symbol-function 'neoment-left-rooms)
               (lambda () (interactive) (setq called t)))
              ((symbol-function 'neoment--init) #'ignore))
      (neoment-command "left_rooms"))
    (should called)))

(ert-deftest neoment-left-rooms-menu ()
  (let ((suffix (transient-get-suffix 'neoment-menu "x")))
    (should suffix)
    (should (member "Left rooms" (flatten-tree suffix)))
    (should (eq (cadr (memq :command (flatten-tree suffix))) 'neoment-left-rooms))))

(ert-deftest neoment-left-rooms-quit-kills-buffer ()
  (neoment-left-rooms-test
    (let ((buffer (neoment-left-rooms))
          (callback (plist-get (car neoment-test--requests) :callback)))
      (neoment-quit)
      (should-not (buffer-live-p buffer))
      (funcall callback (neoment-left-rooms-test-ok '(("!a:s" . "a"))))
      (should-not (get-buffer neoment-left-rooms-buffer-name))
      (should-not neoment-test--messages))))

(ert-deftest neoment-left-rooms-not-in-room-list ()
  (neoment-left-rooms-test
    (neoment-left-rooms-test-open '(("!d:s" . "dev")) nil
      (should-not (neoment-has-room "!d:s"))
      (should-not (rassoc "!d:s" (mapcar (lambda (id) (neoment-rooms-picker-item id))
                                         (hash-table-keys
                                          (neoment-client-rooms neoment--client))))))))

(provide 'neoment-left-rooms-test)
;;; neoment-left-rooms-test.el ends here

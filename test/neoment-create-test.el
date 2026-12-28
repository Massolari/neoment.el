;;; neoment-create-test.el --- Tests for room creation  -*- lexical-binding: t; -*-

;;; Commentary:

;; The `createRoom' and capabilities requests, the questions of the
;; create room command, the body built from the answers, the room
;; version of rooms restricted to space members, the result messages
;; and the entry points.

;;; Code:

(require 'test-helper)
(require 'neoment)
(require 'neoment-create)

(defmacro neoment-create-test (handler &rest body)
  "Run BODY logged in as @me:s, with HANDLER answering the requests."
  (declare (indent 1))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil))
         (neoment-test-new-client)
         (neoment-test-with-http ,handler
           ,@body)))))

(defvar neoment-create-test--prompts nil
  "Prompts shown by `neoment-create-test-answers', oldest first.
Each is (FUNCTION PROMPT EXTRA INITIAL): EXTRA is the choices of
`read-multiple-choice' and the candidates of `completing-read-multiple'
and `completing-read'; INITIAL is the initial input of
`completing-read-multiple'.  FUNCTION is `encrypt' for the encryption
question, asked with `completing-read'.")

(defconst neoment-create-test-encryption
  (concat "{\"type\":\"m.room.encryption\",\"state_key\":\"\","
          "\"content\":{\"algorithm\":\"m.megolm.v1.aes-sha2\"}}")
  "JSON of the event that makes a new room encrypted.")

(defmacro neoment-create-test-each-status (&rest body)
  "Run BODY with the helper installed, once for each `neoment-crypto-status'."
  (declare (indent 0))
  `(dolist (status '(ready starting off))
     (let ((neoment-crypto-program "sh"))
       (cl-letf (((symbol-function 'neoment-crypto-status) (lambda () status)))
         ,@body))))

(defmacro neoment-create-test-answers (answers &rest body)
  "Run BODY answering the minibuffer questions with ANSWERS.
ANSWERS is a plist: :strings (answers of `read-string', in order),
:choices (keys of `read-multiple-choice'), :yes (answers of
`y-or-n-p', `quit' to signal `quit'), :encrypt (answers of the
encryption question, or `quit'; its default when there is none left),
:invites (raw answers of `completing-read-multiple',
split at commas, or `quit' to signal `quit') and :picks (answers of `completing-read', the
user directory results prompt; the symbol `quit' signals `quit').
Running out of answers fails the test.  Deferred functions run at
once."
  (declare (indent 1))
  `(let* ((answers ,answers)
          (strings (plist-get answers :strings))
          (choices (plist-get answers :choices))
          (yes (plist-get answers :yes))
          (encrypt (plist-get answers :encrypt))
          (invites (plist-get answers :invites))
          (picks (plist-get answers :picks)))
     (setq neoment-create-test--prompts nil)
     (cl-flet ((record (fn prompt &optional extra initial)
                 (setq neoment-create-test--prompts
                       (append neoment-create-test--prompts
                               (list (list fn prompt extra initial))))))
       (cl-letf (((symbol-function 'read-string)
                  (lambda (prompt &rest _)
                    (record 'read-string prompt)
                    (if strings (pop strings) (ert-fail (list "Unexpected prompt" prompt)))))
                 ((symbol-function 'read-multiple-choice)
                  (lambda (prompt options &rest _)
                    (record 'read-multiple-choice prompt options)
                    (if choices
                        (assq (pop choices) options)
                      (ert-fail (list "Unexpected choice" prompt)))))
                 ((symbol-function 'y-or-n-p)
                  (lambda (prompt)
                    (record 'y-or-n-p prompt)
                    (if (null yes)
                        (ert-fail (list "Unexpected question" prompt))
                      (let ((answer (pop yes)))
                        (if (eq answer 'quit) (signal 'quit nil) (eq answer 'y))))))
                 ((symbol-function 'completing-read-multiple)
                  (lambda (prompt collection &optional _pred _req initial &rest _)
                    (record 'completing-read-multiple prompt collection initial)
                    (if (null invites)
                        (ert-fail (list "Unexpected invite prompt" prompt))
                      (let ((invite (pop invites)))
                        (if (eq invite 'quit)
                            (signal 'quit nil)
                          (split-string invite "," t))))))
                 ((symbol-function 'completing-read)
                  (lambda (prompt collection &optional _pred require-match _initial
                                  _hist default &rest _)
                    (let ((encrypt-p (string-prefix-p "Encrypt " prompt)))
                      (record (if encrypt-p 'encrypt 'completing-read)
                              prompt (all-completions "" collection))
                      (when encrypt-p (should (eq require-match t)))
                      (if (not (or encrypt-p picks))
                          (ert-fail (list "Unexpected results prompt" prompt))
                        (let ((pick (if encrypt-p (or (pop encrypt) default) (pop picks))))
                          (if (eq pick 'quit) (signal 'quit nil) pick))))))
                 ((symbol-function 'neoment--defer)
                  (lambda (fn &rest args) (apply fn args))))
         ,@body))))

(defun neoment-create-test-read-answers (space-p)
  "Return the answers `neoment-create--read-answers' passes to its callback.
SPACE-P is passed on.  Return nil when the callback was not called."
  (let (got)
    (neoment-create--read-answers space-p (lambda (answers) (setq got answers)))
    got))

(defun neoment-create-test-invite-prompts ()
  "Return the invite prompts shown, oldest first, as (PROMPT INITIAL)."
  (delq nil (mapcar (lambda (p) (and (eq (car p) 'completing-read-multiple)
                                     (list (nth 1 p) (nth 3 p))))
                    neoment-create-test--prompts)))

(defun neoment-create-test-directory (results &optional create)
  "Return a handler answering user directory searches with RESULTS.
RESULTS is a list of (ID . NAME), or an error plist (:error ...), or
the symbol `pending'.  `createRoom' is answered with CREATE, or left
pending when nil."
  (lambda (args)
    (let ((url (plist-get args :url)))
      (cond
       ((string-search "/user_directory/search" url)
        (cond ((eq results 'pending) 'pending)
              ((eq (car-safe results) :error) results)
              (t (list :ok `((limited . :false)
                             (results . ,(mapcar (lambda (r)
                                                   `((user_id . ,(car r))
                                                     (display_name . ,(cdr r))))
                                                 results)))))))
       ((and create (string-search "/createRoom" url)) create)
       (t 'pending)))))

(defmacro neoment-create-test-no-prompt (&rest body)
  "Run BODY failing the test if any minibuffer question is asked."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'read-string)
              (lambda (&rest _) (ert-fail "Unexpected read-string")))
             ((symbol-function 'read-multiple-choice)
              (lambda (&rest _) (ert-fail "Unexpected read-multiple-choice")))
             ((symbol-function 'y-or-n-p)
              (lambda (&rest _) (ert-fail "Unexpected y-or-n-p")))
             ((symbol-function 'completing-read-multiple)
              (lambda (&rest _) (ert-fail "Unexpected completing-read-multiple"))))
     ,@body))

(defun neoment-create-test-prompts (fn)
  "Return the prompts shown by FN, oldest first."
  (delq nil (mapcar (lambda (p) (and (eq (car p) fn) (cadr p)))
                    neoment-create-test--prompts)))

(defun neoment-create-test-requests (fragment)
  "Return the captured requests whose URL contains FRAGMENT."
  (seq-filter (lambda (r) (string-search fragment (plist-get r :url)))
              neoment-test--requests))

(defun neoment-create-test-body (answers &optional space-id room-version)
  "Return the JSON of the body of ANSWERS in SPACE-ID with ROOM-VERSION."
  (neoment-json-encode (neoment-create--room-body answers space-id room-version)))

(defun neoment-create-test-handler (create &optional capabilities)
  "Return a handler answering `createRoom' with CREATE.
CAPABILITIES answers the capabilities request; other requests stay
unanswered."
  (lambda (args)
    (let ((url (plist-get args :url)))
      (cond ((string-search "/createRoom" url) create)
            ((and capabilities (string-search "/capabilities" url)) capabilities)
            (t 'pending)))))

(defun neoment-create-test-capabilities (json)
  "Return a capabilities answer whose `m.room_versions' is JSON."
  (list :ok (neoment-json-decode
             (format "{\"capabilities\": {\"m.room_versions\": %s}}" json))))

;;;; Create room request

(ert-deftest neoment-create-api-create-room-request ()
  (neoment-create-test (lambda (_) '(:ok ((room_id . "!new:s"))))
    (let (result)
      (neoment-api-create-room '((name . "Project X") (preset . "private_chat"))
                               (lambda (r) (setq result r)))
      (let ((request (car neoment-test--requests)))
        (should (eq (plist-get request :method) 'post))
        (should (equal (plist-get request :url)
                       "https://hs.example/_matrix/client/v3/createRoom"))
        (should (equal (neoment-json-encode (plist-get request :json))
                       "{\"name\":\"Project X\",\"preset\":\"private_chat\"}")))
      (should (equal result '(:ok "!new:s"))))))

(ert-deftest neoment-create-api-create-room-no-room-id ()
  (neoment-create-test (lambda (_) '(:ok nil))
    (let (result)
      (neoment-api-create-room '((name . "x")) (lambda (r) (setq result r)))
      (should (equal result '(:error (:error "No room id in the answer")))))))

(ert-deftest neoment-create-api-create-room-server-error ()
  (let ((err '(:status 400 :errcode "M_ROOM_IN_USE" :error "Room alias already taken")))
    (neoment-create-test (lambda (_) (list :error err))
      (let (result)
        (neoment-api-create-room '((name . "x")) (lambda (r) (setq result r)))
        (should (equal result (list :error err)))
        (should (equal (neoment-http-error-message (plist-get result :error))
                       "Room alias already taken"))))))

(ert-deftest neoment-create-api-capabilities ()
  (neoment-create-test (lambda (_) (neoment-create-test-capabilities
                                    "{\"default\": \"10\", \"available\": {\"10\": \"stable\"}}"))
    (let (result)
      (neoment-api-capabilities (lambda (r) (setq result r)))
      (let ((request (car neoment-test--requests)))
        (should (eq (plist-get request :method) 'get))
        (should (equal (plist-get request :url)
                       "https://hs.example/_matrix/client/v3/capabilities")))
      (should (equal (alist-get 'default (alist-get 'm.room_versions (plist-get result :ok)))
                     "10"))))
  (neoment-create-test (lambda (_) '(:error (:status 500 :error "Internal error")))
    (let (result)
      (neoment-api-capabilities (lambda (r) (setq result r)))
      (should (equal result '(:error (:status 500 :error "Internal error")))))))

;;;; Direct messages

(ert-deftest neoment-create-dm-body ()
  (neoment-create-test (lambda (_) '(:ok ((room_id . "!dm:s"))))
    (let (opened)
      (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened))))
        (neoment-join "@bob:s"))
      (let ((request (car neoment-test--requests)))
        (should (string-suffix-p "/_matrix/client/v3/createRoom" (plist-get request :url)))
        (should (equal (neoment-json-encode (plist-get request :json))
                       "{\"invite\":[\"@bob:s\"],\"is_direct\":true,\"preset\":\"trusted_private_chat\"}")))
      (should (neoment-test-message-p "Created DM with @bob:s"))
      (should (equal opened '("!dm:s"))))))

(ert-deftest neoment-create-dm-no-room-id ()
  (neoment-create-test (lambda (_) '(:ok nil))
    (let (opened)
      (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened))))
        (neoment-join "@bob:s"))
      (should (neoment-test-message-p "Failed to create DM: No room id in the answer"))
      (should-not opened))))

(ert-deftest neoment-create-dm-encryption ()
  ;; No question is asked, and the state of the helper does not matter.
  (let ((plain "{\"invite\":[\"@bob:s\"],\"is_direct\":true,\"preset\":\"trusted_private_chat\"}"))
    (cl-flet ((check (json)
                (dolist (command '(neoment-join neoment-direct-message))
                  (neoment-create-test (lambda (_) 'pending)
                    (neoment-create-test-answers nil
                      (funcall command "@bob:s")
                      (should-not neoment-create-test--prompts))
                    (should (equal (mapcar (lambda (r) (neoment-json-encode (plist-get r :json)))
                                           neoment-test--requests)
                                   (list json)))))))
      (neoment-create-test-each-status
        (check (concat (substring plain 0 -1) ",\"initial_state\":["
                       neoment-create-test-encryption "]}")))
      (check plain)
      (let ((neoment-crypto-program nil))
        (check plain)))))

(ert-deftest neoment-create-dm-existing-not-encrypted ()
  (let ((neoment-crypto-program "sh"))
    (neoment-create-test (lambda (_) 'pending)
      (let ((dm (neoment-get-room "!dm:s"))
            opened)
        (puthash "@me:s" t (neoment-room-members dm))
        (puthash "@bob:s" t (neoment-room-members dm))
        (cl-letf (((symbol-function 'neoment-rooms-open-room)
                   (lambda (id &optional _) (push id opened))))
          (neoment-join "@bob:s")
          (neoment-direct-message "@bob:s"))
        (should (equal opened '("!dm:s" "!dm:s")))
        (should-not (neoment-room-encrypted-p dm))
        (should-not neoment-test--requests)))))

;;;; Request body

(defun neoment-create-test-answers-plist (&rest props)
  "Return default answers (an invite-only room Project X) overridden by PROPS."
  (let ((answers (list :name "Project X" :topic "" :join 'invite
                       :alias nil :publish nil :invite nil)))
    (cl-loop for (k v) on props by #'cddr
             do (setq answers (plist-put answers k v)))
    answers))

(ert-deftest neoment-create-body-invite-only ()
  (neoment-create-test (lambda (_) 'pending)
    (should (equal (neoment-create-test-body (neoment-create-test-answers-plist))
                   "{\"name\":\"Project X\",\"preset\":\"private_chat\"}"))))

(ert-deftest neoment-create-body-public ()
  (neoment-create-test (lambda (_) 'pending)
    (should (equal (neoment-create-test-body
                    (neoment-create-test-answers-plist :join 'public :alias "my-room"))
                   "{\"name\":\"Project X\",\"preset\":\"public_chat\",\"room_alias_name\":\"my-room\"}"))))

(ert-deftest neoment-create-body-topic ()
  (neoment-create-test (lambda (_) 'pending)
    (should-not (string-search "topic" (neoment-create-test-body
                                        (neoment-create-test-answers-plist :topic ""))))
    (should-not (string-search "topic" (neoment-create-test-body
                                        (neoment-create-test-answers-plist :topic "   "))))
    (should (equal (neoment-create-test-body
                    (neoment-create-test-answers-plist :topic "Planning for X"))
                   "{\"name\":\"Project X\",\"topic\":\"Planning for X\",\"preset\":\"private_chat\"}"))))

(ert-deftest neoment-create-body-published ()
  (neoment-create-test (lambda (_) 'pending)
    (should (equal (neoment-create-test-body
                    (neoment-create-test-answers-plist :join 'public :alias "my-room" :publish t))
                   (concat "{\"name\":\"Project X\",\"preset\":\"public_chat\","
                           "\"room_alias_name\":\"my-room\",\"visibility\":\"public\"}")))
    ;; Not published, or not public: no visibility.
    (should-not (string-search "visibility"
                               (neoment-create-test-body
                                (neoment-create-test-answers-plist :join 'public :alias "a"))))
    (should-not (string-search "visibility"
                               (neoment-create-test-body
                                (neoment-create-test-answers-plist :publish t))))))

(ert-deftest neoment-create-body-invite ()
  (neoment-create-test (lambda (_) 'pending)
    (should (equal (neoment-create-test-body
                    (neoment-create-test-answers-plist :invite '("@bob:s" "@carol:t")))
                   (concat "{\"name\":\"Project X\",\"preset\":\"private_chat\","
                           "\"invite\":[\"@bob:s\",\"@carol:t\"]}")))
    (should-not (string-search "invite" (neoment-create-test-body
                                         (neoment-create-test-answers-plist))))))

(ert-deftest neoment-create-body-encrypted ()
  (neoment-create-test (lambda (_) 'pending)
    (let ((start "{\"name\":\"Project X\",\"preset\":\"private_chat\",\"initial_state\":[")
          (parent (concat "{\"type\":\"m.space.parent\",\"state_key\":\"!sp:s\","
                          "\"content\":{\"via\":[\"s\"],\"canonical\":true}},")))
      (should (equal (neoment-create-test-body (neoment-create-test-answers-plist :encrypted t))
                     (concat start neoment-create-test-encryption "]}")))
      (should (equal (neoment-create-test-body
                      (neoment-create-test-answers-plist :encrypted t) "!sp:s")
                     (concat start parent neoment-create-test-encryption "]}")))
      (should (equal (neoment-create-test-body
                      (neoment-create-test-answers-plist :join 'space :encrypted t) "!sp:s" "10")
                     (concat start parent
                             "{\"type\":\"m.room.join_rules\",\"state_key\":\"\","
                             "\"content\":{\"join_rule\":\"restricted\",\"allow\":"
                             "[{\"type\":\"m.room_membership\",\"room_id\":\"!sp:s\"}]}},"
                             neoment-create-test-encryption "],\"room_version\":\"10\"}"))))))

(ert-deftest neoment-create-body-not-encrypted ()
  (neoment-create-test (lambda (_) 'pending)
    (dolist (answers (list (neoment-create-test-answers-plist)
                           (neoment-create-test-answers-plist :join 'public :alias "a" :publish t)
                           (neoment-create-test-answers-plist :join 'space)))
      (should-not (string-search "m.room.encryption"
                                 (neoment-create-test-body answers "!sp:s" "10"))))))

(ert-deftest neoment-create-body-space-parent ()
  (neoment-create-test (lambda (_) 'pending)
    (should (equal (neoment-create-test-body (neoment-create-test-answers-plist) "!sp:s")
                   (concat "{\"name\":\"Project X\",\"preset\":\"private_chat\","
                           "\"initial_state\":[{\"type\":\"m.space.parent\",\"state_key\":\"!sp:s\","
                           "\"content\":{\"via\":[\"s\"],\"canonical\":true}}]}")))))

(ert-deftest neoment-create-body-space-members ()
  (neoment-create-test (lambda (_) 'pending)
    (should (equal (neoment-create-test-body
                    (neoment-create-test-answers-plist :join 'space) "!sp:s" "10")
                   (concat "{\"name\":\"Project X\",\"preset\":\"private_chat\","
                           "\"initial_state\":[{\"type\":\"m.space.parent\",\"state_key\":\"!sp:s\","
                           "\"content\":{\"via\":[\"s\"],\"canonical\":true}},"
                           "{\"type\":\"m.room.join_rules\",\"state_key\":\"\","
                           "\"content\":{\"join_rule\":\"restricted\",\"allow\":"
                           "[{\"type\":\"m.room_membership\",\"room_id\":\"!sp:s\"}]}}],"
                           "\"room_version\":\"10\"}")))
    ;; `:default' leaves the version to the server.
    (should-not (string-search "room_version"
                               (neoment-create-test-body
                                (neoment-create-test-answers-plist :join 'space) "!sp:s" :default)))))

;;;; Room version

(defun neoment-create-test-version (json)
  "Return the restricted room version for the `m.room_versions' JSON."
  (neoment-create--restricted-version
   (alist-get 'capabilities (plist-get (neoment-create-test-capabilities json) :ok))))

(ert-deftest neoment-create-restricted-version ()
  (should (eq (neoment-create-test-version
               "{\"default\": \"10\", \"available\": {\"10\": \"stable\"}}")
              :default))
  (should (equal (neoment-create-test-version
                  (concat "{\"default\": \"6\", \"available\": {\"6\": \"stable\", \"9\": \"stable\","
                          " \"10\": \"stable\", \"11\": \"unstable\"}}"))
                 "10"))
  (should-not (neoment-create-test-version
               "{\"default\": \"6\", \"available\": {\"6\": \"stable\", \"7\": \"stable\"}}"))
  ;; Non-numeric versions are ignored.
  (should (equal (neoment-create-test-version
                  (concat "{\"default\": \"org.matrix.msc2176\", \"available\":"
                          " {\"org.matrix.msc3787\": \"stable\", \"8\": \"stable\"}}"))
                 "8"))
  ;; No room versions at all.
  (should-not (neoment-create--restricted-version nil))
  (should-not (neoment-create--restricted-version '((m.change_password (enabled . t))))))

;;;; Shared room version helpers

(defun neoment-create-test-versions (json)
  "Return the room versions parsed from the `m.room_versions' JSON."
  (neoment-room-versions-from-capabilities
   (alist-get 'capabilities (plist-get (neoment-create-test-capabilities json) :ok))))

(ert-deftest neoment-create-room-version-number ()
  (should (equal (neoment-room-version-number "10") 10))
  (should (equal (neoment-room-version-number '\10) 10))
  (should-not (neoment-room-version-number "org.example.v1"))
  (should-not (neoment-room-version-number 'org.example.v1))
  (should-not (neoment-room-version-number "1.5"))
  (should-not (neoment-room-version-number nil))
  (should-not (neoment-room-version-number 10)))

(ert-deftest neoment-create-room-versions-from-capabilities ()
  ;; Symbol keys become strings, numeric and non-numeric alike.
  (should (equal (neoment-create-test-versions
                  (concat "{\"default\": \"10\", \"available\":"
                          " {\"1\": \"unstable\", \"10\": \"stable\","
                          " \"org.example.v1\": \"unstable\"}}"))
                 '(:default "10"
                   :available (("1" . "unstable") ("10" . "stable")
                               ("org.example.v1" . "unstable")))))
  ;; Empty `available'.
  (should-not (neoment-create-test-versions "{\"default\": \"10\", \"available\": {}}"))
  ;; No `m.room_versions'.
  (should-not (neoment-room-versions-from-capabilities nil))
  (should-not (neoment-room-versions-from-capabilities
               '((m.change_password (enabled . t))))))

;;;; Questions

(ert-deftest neoment-create-read-name-asked-again ()
  (neoment-create-test (lambda (_) 'pending)
    (neoment-create-test-answers '(:strings ("   " "Project X " "") :choices (?i) :invites (""))
      (let ((answers (neoment-create-test-read-answers nil)))
        (should (equal (plist-get answers :name) "Project X"))
        (should (equal (neoment-create-test-prompts 'read-string)
                       '("Room name: " "Room name (required): " "Topic (empty to skip): ")))))))

(ert-deftest neoment-create-read-address ()
  (neoment-create-test (lambda (_) 'pending)
    (neoment-create-test-answers '(:strings ("Project X" "" "#my-room") :choices (?p)
                                   :yes (n) :invites (""))
      (should (equal (plist-get (neoment-create-test-read-answers nil) :alias) "my-room"))
      (should (equal (neoment-create-test-prompts 'read-string)
                     '("Room name: " "Topic (empty to skip): " "Address: #"))))
    (neoment-create-test-answers '(:strings ("Project X" "" "my room:s" "my-room") :choices (?p)
                                   :yes (n) :invites (""))
      (should (equal (plist-get (neoment-create-test-read-answers nil) :alias) "my-room"))
      (should (equal (seq-count (lambda (p) (equal p "Address (no spaces or ':'): #"))
                                (neoment-create-test-prompts 'read-string))
                     1)))
    ;; Blank asked again too.
    (neoment-create-test-answers '(:strings ("Project X" "" "  " "#" "ok") :choices (?p)
                                   :yes (n) :invites (""))
      (should (equal (plist-get (neoment-create-test-read-answers nil) :alias) "ok")))))

(ert-deftest neoment-create-read-publish-prompt ()
  (neoment-create-test (lambda (_) 'pending)
    (neoment-create-test-answers '(:strings ("Project X" "" "my-room") :choices (?p)
                                   :yes (y) :invites (""))
      (should (plist-get (neoment-create-test-read-answers nil) :publish))
      (should (equal (neoment-create-test-prompts 'y-or-n-p)
                     '("Publish Project X in the room directory of s? "))))
    ;; Not asked for an invite-only room.
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i) :invites (""))
      (should-not (plist-get (neoment-create-test-read-answers nil) :publish))
      (should-not (neoment-create-test-prompts 'y-or-n-p)))))

(ert-deftest neoment-create-read-invite ()
  (neoment-create-test (lambda (_) 'pending)
    (let ((room (neoment-get-room "!r:s")))
      (puthash "@me:s" t (neoment-room-members room))
      (puthash "@bob:s" t (neoment-room-members room)))
    (let ((other (neoment-get-room "!o:s")))
      (puthash "@bob:s" t (neoment-room-members other))
      (puthash "@carol:t" t (neoment-room-members other)))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i)
                                   :invites (" @bob:s, @carol:t ,@bob:s,@me:s"))
      (should (equal (plist-get (neoment-create-test-read-answers nil) :invite)
                     '("@bob:s" "@carol:t")))
      (let ((prompt (assq 'completing-read-multiple neoment-create-test--prompts)))
        (should (equal (nth 1 prompt) "Invite (comma-separated user ids, empty to skip): "))
        (should (equal (nth 2 prompt) '("@bob:s" "@carol:t")))))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i) :invites (""))
      (should-not (plist-get (neoment-create-test-read-answers nil) :invite)))))

(ert-deftest neoment-create-invite-candidates-bounded ()
  (neoment-create-test (lambda (_) 'pending)
    (let ((big (neoment-get-room "!big:s"))
          (dm (neoment-get-room "!dm:s")))
      (puthash "@me:s" t (neoment-room-members big))
      (dotimes (i 50)
        (puthash (format "@u%d:s" i) t (neoment-room-members big)))
      (setf (neoment-room-is-direct dm) t)
      (setf (neoment-room-joined-member-count dm) 100)
      (puthash "@me:s" t (neoment-room-members dm))
      (puthash "@d:s" t (neoment-room-members dm)))
    ;; The 51-member room that is not a direct chat offers nobody.
    (should (equal (neoment-create--invite-candidates) '("@d:s")))))

(ert-deftest neoment-create-read-invalid-invitee ()
  (neoment-create-test (neoment-create-test-directory '(("@bob:s" . "Bob")))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i)
                                   :invites ("bob" "@bob:s, ")
                                   :picks ("@bob:s"))
      (should (equal (plist-get (neoment-create-test-read-answers nil) :invite) '("@bob:s")))
      (should-not (neoment-test-message-p "Not a user id: bob"))
      (should (equal (neoment-create-test-invite-prompts)
                     '(("Invite (comma-separated user ids, empty to skip): " nil)
                       ("Invite (comma-separated user ids, empty to skip): " "@bob:s, "))))
      (should (equal (neoment-create-test-prompts 'completing-read) '("Invite: "))))))

(ert-deftest neoment-create-invite-name-among-ids ()
  (neoment-create-test (neoment-create-test-directory
                        '(("@bob:s" . "Bob") ("@carol:t" . "Carol"))
                        '(:ok ((room_id . "!new:s"))))
    (cl-letf (((symbol-function 'neoment-rooms-open-room) #'ignore))
      (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i)
                                     :invites ("bob, @carol:t" "@bob:s, @carol:t, ")
                                     :picks ("@bob:s"))
        (neoment-create--run)
        (let ((search (car (neoment-create-test-requests "/user_directory/search"))))
          (should (equal (neoment-json-encode (plist-get search :json))
                         "{\"search_term\":\"bob\",\"limit\":20}")))
        ;; The other entry is not offered.
        (should (equal (nth 2 (assq 'completing-read neoment-create-test--prompts))
                       '("@bob:s")))
        (should (equal (cadr (nth 1 (neoment-create-test-invite-prompts)))
                       "@bob:s, @carol:t, "))))
    (let ((create (car (neoment-create-test-requests "/createRoom"))))
      (should create)
      (should (equal (alist-get 'invite (plist-get create :json))
                     ["@bob:s" "@carol:t"])))))

(ert-deftest neoment-create-invite-search-pending ()
  (neoment-create-test (neoment-create-test-directory 'pending '(:ok ((room_id . "!new:s"))))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i) :invites ("bob"))
      (neoment-create--run))
    (should (neoment-create-test-requests "/user_directory/search"))
    (should-not (neoment-create-test-requests "/createRoom"))))

(ert-deftest neoment-create-invite-no-user-found ()
  (neoment-create-test (neoment-create-test-directory nil '(:ok ((room_id . "!new:s"))))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i)
                                   :invites ("zzz, @carol:t" ""))
      (should-not (plist-get (neoment-create-test-read-answers nil) :invite))
      (should (equal (nth 1 (neoment-create-test-invite-prompts))
                     '("No users found for \"zzz\". Invite (comma-separated user ids, empty to skip): "
                       "zzz, @carol:t, ")))
      (should-not (neoment-create-test-prompts 'completing-read)))))

(ert-deftest neoment-create-invite-search-fails ()
  (neoment-create-test (neoment-create-test-directory '(:error (:status 500))
                                                      '(:ok ((room_id . "!new:s"))))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i)
                                   :invites ("bob" quit))
      (neoment-create--run)
      (should (string-prefix-p "Failed to search users: HTTP 500. Invite"
                               (car (nth 1 (neoment-create-test-invite-prompts))))))
    (should-not (neoment-create-test-requests "/createRoom"))))

(ert-deftest neoment-create-invite-lone-at ()
  (neoment-create-test (lambda (_) 'pending)
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i)
                                   :invites ("@" "@bob:s"))
      (should (equal (plist-get (neoment-create-test-read-answers nil) :invite) '("@bob:s")))
      (should (equal (nth 1 (neoment-create-test-invite-prompts))
                     '("Not a user id: @. Invite (comma-separated user ids, empty to skip): "
                       "@, ")))
      (should-not neoment-test--requests))))

(ert-deftest neoment-create-invite-blank-results-answer ()
  (neoment-create-test (neoment-create-test-directory '(("@bob:s" . "Bob"))
                                                      '(:ok ((room_id . "!new:s"))))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i)
                                   :invites ("bob, @carol:t" quit)
                                   :picks (""))
      ;; The invite prompt is asked again, and quit there.
      (neoment-create--run)
      (should (equal (nth 1 (neoment-create-test-invite-prompts))
                     '("Invite (comma-separated user ids, empty to skip): "
                       "bob, @carol:t, "))))
    (should-not (neoment-create-test-requests "/createRoom"))))

(ert-deftest neoment-create-invite-quit-results ()
  (neoment-create-test (neoment-create-test-directory '(("@bob:s" . "Bob"))
                                                      '(:ok ((room_id . "!new:s"))))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i)
                                   :invites ("bob")
                                   :picks (quit))
      (neoment-create--run)
      (should (= (length (neoment-create-test-invite-prompts)) 1)))
    (should-not (neoment-create-test-requests "/createRoom"))
    (should-not (seq-some (lambda (m) (string-search "rror" m)) neoment-test--messages))))

(ert-deftest neoment-create-read-join-choices ()
  (neoment-create-test (lambda (_) 'pending)
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i) :invites (""))
      (neoment-create-test-read-answers nil)
      (let ((prompt (assq 'read-multiple-choice neoment-create-test--prompts)))
        (should (equal (nth 1 prompt) "Who can join Project X?"))
        (should (equal (mapcar #'car (nth 2 prompt)) '(?i ?p)))))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?s) :invites (""))
      (should (eq (plist-get (neoment-create-test-read-answers t) :join) 'space))
      (should (equal (mapcar #'car (nth 2 (assq 'read-multiple-choice
                                                neoment-create-test--prompts)))
                     '(?i ?p ?s))))))

;;;; Encryption question

(defun neoment-create-test-run-encrypt (answers &optional join space-id)
  "Create a room answering its encryption questions with the plist ANSWERS.
JOIN is the key of the join choice, `?i' by default, and SPACE-ID the
space.  Return `quit' when a question was quit, else whether the create
request has the encryption event, as t or nil.  Without a quit, exactly
one room is created."
  (neoment-create-test (neoment-create-test-handler
                        'pending (neoment-create-test-capabilities "{\"default\": \"10\"}"))
    (let ((quit nil))
      (neoment-create-test-answers
          (append answers (list :strings (list "Project X" "" "my-room")
                                :choices (list (or join ?i)) :invites (list "")))
        (condition-case nil
            (neoment-create--run :space-id space-id)
          (quit (setq quit t))))
      (if quit
          (progn (should-not neoment-test--requests) 'quit)
        (let ((requests (neoment-create-test-requests "/createRoom")))
          (should (= (length requests) 1))
          (and (string-search neoment-create-test-encryption
                              (neoment-json-encode (plist-get (car requests) :json)))
               t))))))

(defconst neoment-create-test-encrypt-warning
  (concat "Neoment cannot read or write in an encrypted room without the encryption helper."
          " Create it encrypted anyway? ")
  "Warning shown without the helper, without the hint to install it.")

(ert-deftest neoment-create-encrypt-with-helper ()
  (neoment-create-test-each-status
    (dolist (case '((nil . t) (("yes") . t) (("no") . nil)))
      (should (eq (neoment-create-test-run-encrypt (list :encrypt (car case))) (cdr case)))
      (should (equal (neoment-create-test-prompts 'encrypt)
                     '("Encrypt Project X (default yes): ")))
      (should (equal (nth 2 (assq 'encrypt neoment-create-test--prompts)) '("yes" "no")))
      (should-not (neoment-create-test-prompts 'y-or-n-p)))
    ;; Asked after the join choice and before the invitees.
    (should (equal (mapcar #'car neoment-create-test--prompts)
                   '(read-string read-string read-multiple-choice encrypt
                                 completing-read-multiple)))))

(ert-deftest neoment-create-encrypt-without-helper ()
  (dolist (neoment-crypto-program '("neoment-crypto-not-installed" nil))
    (dolist (answer '(nil ("no")))
      (should-not (neoment-create-test-run-encrypt (list :encrypt answer)))
      (should (equal (neoment-create-test-prompts 'encrypt)
                     '("Encrypt Project X (default no): ")))
      (should-not (neoment-create-test-prompts 'y-or-n-p)))
    (should (eq (neoment-create-test-run-encrypt '(:encrypt ("yes") :yes (y))) t))
    (should (equal (neoment-create-test-prompts 'y-or-n-p)
                   (list neoment-create-test-encrypt-warning)))
    ;; Back to the question, which can then be answered either way.
    (should-not (neoment-create-test-run-encrypt '(:encrypt ("yes") :yes (n))))
    (should (equal (neoment-create-test-prompts 'encrypt)
                   '("Encrypt Project X (default no): " "Encrypt Project X (default no): ")))
    (should (eq (neoment-create-test-run-encrypt '(:encrypt ("yes" "yes") :yes (n y))) t))))

(ert-deftest neoment-create-encrypt-install-hint ()
  (let ((neoment-crypto-program "neoment-crypto")
        (exec-path nil))
    (should (eq (neoment-create-test-run-encrypt '(:encrypt ("yes") :yes (y))) t))
    (should (equal (neoment-create-test-prompts 'y-or-n-p)
                   (list (string-replace "helper." "helper (M-x neoment-crypto-install)."
                                         neoment-create-test-encrypt-warning))))))

(ert-deftest neoment-create-encrypt-quit ()
  (let ((neoment-crypto-program "sh"))
    (should (eq (neoment-create-test-run-encrypt '(:encrypt (quit))) 'quit)))
  (should (eq (neoment-create-test-run-encrypt '(:encrypt (quit))) 'quit))
  (should (eq (neoment-create-test-run-encrypt '(:encrypt ("yes") :yes (quit))) 'quit))
  (should (eq (neoment-create-test-run-encrypt '(:encrypt ("yes" quit) :yes (n))) 'quit)))

(ert-deftest neoment-create-encrypt-public-not-asked ()
  (let ((neoment-crypto-program "sh"))
    (dolist (space-id '(nil "!sp:s"))
      (should-not (neoment-create-test-run-encrypt '(:yes (n)) ?p space-id))
      (should-not (neoment-create-test-prompts 'encrypt)))))

(ert-deftest neoment-create-encrypt-in-space ()
  (let ((neoment-crypto-program "sh"))
    (dolist (join '(?i ?s))
      (should (eq (neoment-create-test-run-encrypt nil join "!sp:s") t))
      (should (equal (neoment-create-test-prompts 'encrypt)
                     '("Encrypt Project X (default yes): ")))
      (should-not (neoment-create-test-run-encrypt '(:encrypt ("no")) join "!sp:s")))))

;;;; Creating

(ert-deftest neoment-create-run-success ()
  (neoment-create-test (neoment-create-test-handler '(:ok ((room_id . "!new:s"))))
    (let (opened)
      (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened))))
        (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i) :invites (""))
          (neoment-create--run)))
      (should (equal neoment-test--messages
                     '("[Neoment] Creating room Project X..." "[Neoment] Created room Project X")))
      (should (equal opened '("!new:s")))
      (should-not (neoment-create-test-requests "/capabilities")))))

(ert-deftest neoment-create-run-address-taken ()
  (neoment-create-test (neoment-create-test-handler
                        '(:error (:status 400 :errcode "M_ROOM_IN_USE"
                                  :error "Room alias already taken")))
    (let (opened)
      (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened))))
        (neoment-create-test-answers '(:strings ("Project X" "" "my-room") :choices (?p)
                                       :yes (n) :invites (""))
          (neoment-create--run)))
      (should (neoment-test-message-p "Failed to create room: Room alias already taken"))
      (should-not opened)
      (should-not (neoment-create-test-requests "/capabilities")))))

(ert-deftest neoment-create-run-capabilities-failure ()
  (neoment-create-test (neoment-create-test-handler
                        '(:ok ((room_id . "!new:s")))
                        '(:error (:status 500 :error "Internal error")))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?s) :invites (""))
      (neoment-create--run :space-id "!sp:s" :on-created #'ignore))
    (should (neoment-test-message-p "Failed to create room: Internal error"))
    (should (neoment-create-test-requests "/capabilities"))
    (should-not (neoment-create-test-requests "/createRoom"))))

(ert-deftest neoment-create-run-no-suitable-version ()
  (neoment-create-test (neoment-create-test-handler
                        '(:ok ((room_id . "!new:s")))
                        (neoment-create-test-capabilities
                         "{\"default\": \"6\", \"available\": {\"6\": \"stable\", \"7\": \"stable\"}}"))
    (neoment-create-test-answers '(:strings ("Project X" "") :choices (?s) :invites (""))
      (neoment-create--run :space-id "!sp:s" :on-created #'ignore))
    (should (neoment-test-message-p
             "The server does not support rooms restricted to space members"))
    (should-not (neoment-create-test-requests "/createRoom"))))

(ert-deftest neoment-create-run-old-default-version ()
  (neoment-create-test (neoment-create-test-handler
                        '(:ok ((room_id . "!new:s")))
                        (neoment-create-test-capabilities
                         (concat "{\"default\": \"6\", \"available\": {\"6\": \"stable\","
                                 " \"9\": \"stable\", \"10\": \"stable\", \"11\": \"unstable\"}}")))
    (let (created)
      (neoment-create-test-answers '(:strings ("Project X" "") :choices (?s) :invites (""))
        (neoment-create--run :space-id "!sp:s"
                             :on-created (lambda (id name) (setq created (list id name)))))
      (should (equal created '("!new:s" "Project X")))
      (should (equal (alist-get 'room_version
                                (plist-get (car (neoment-create-test-requests "/createRoom")) :json))
                     "10")))))

;;;; Command

(ert-deftest neoment-create-room-logged-out ()
  (neoment-test-with-messages
    (let ((neoment--client nil))
      (neoment-test-with-http (lambda (_) 'pending)
        (neoment-create-test-no-prompt
          (neoment-create-room))
        (should (neoment-test-message-p "Not logged in"))
        (should-not neoment-test--requests)))))

(ert-deftest neoment-create-room-end-to-end ()
  (neoment-create-test (neoment-create-test-handler '(:ok ((room_id . "!new:s"))))
    (let ((room (neoment-get-room "!r:s")))
      (puthash "@me:s" t (neoment-room-members room))
      (puthash "@bob:s" t (neoment-room-members room)))
    (let (opened)
      (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened))))
        (neoment-create-test-answers '(:strings (" Project X " " Planning " "#my-room")
                                       :choices (?p) :yes (y) :invites ("@bob:s"))
          (call-interactively #'neoment-create-room)))
      (should (= (length neoment-test--requests) 1))
      (let ((request (car neoment-test--requests)))
        (should (eq (plist-get request :method) 'post))
        (should (string-suffix-p "/_matrix/client/v3/createRoom" (plist-get request :url)))
        (should (equal (neoment-json-encode (plist-get request :json))
                       (concat "{\"name\":\"Project X\",\"topic\":\"Planning\","
                               "\"preset\":\"public_chat\",\"room_alias_name\":\"my-room\","
                               "\"visibility\":\"public\",\"invite\":[\"@bob:s\"]}"))))
      (should (neoment-test-message-p "Created room Project X"))
      (should (equal opened '("!new:s"))))))

(ert-deftest neoment-create-room-minibuffer-busy ()
  (neoment-create-test (neoment-create-test-handler '(:ok ((room_id . "!new:s"))))
    (let ((window (selected-window))
          opened)
      (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened)))
                ((symbol-function 'active-minibuffer-window) (lambda () 'window)))
        (neoment-create-test-answers '(:strings ("Project X" "") :choices (?i) :invites (""))
          (call-interactively #'neoment-create-room)))
      (should (eq (selected-window) window))
      (should (neoment-test-message-p "Created room Project X"))
      (should (neoment-test-message-p
               "Project X not opened: minibuffer is busy; open it from the room list"))
      (should-not opened))))

;;;; Entry points

(ert-deftest neoment-create-keys ()
  (should (eq (keymap-lookup neoment-rooms-mode-map "c r") 'neoment-create-room))
  (should (eq (keymap-lookup neoment-space-mode-map "c r") 'neoment-space-create-room)))

(ert-deftest neoment-create-subcommand ()
  (should (eq (cdr (assoc "create_room" neoment-subcommands)) 'neoment-create-room))
  (let ((called nil))
    (cl-letf (((symbol-function 'neoment-create-room)
               (lambda () (interactive) (setq called t)))
              ((symbol-function 'neoment--init) #'ignore))
      (neoment-command "create_room"))
    (should called)))

(ert-deftest neoment-create-menu-key ()
  (let ((suffix (transient-get-suffix 'neoment-menu "R")))
    (should suffix)
    (should (member "Create a room" (flatten-tree suffix)))
    (should (eq (cadr (memq :command (flatten-tree suffix)))
                'neoment-create-room))))

(provide 'neoment-create-test)
;;; neoment-create-test.el ends here

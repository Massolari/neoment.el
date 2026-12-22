;;; neoment-profile-test.el --- Tests for the user's profile  -*- lexical-binding: t; -*-

;;; Commentary:

;; The profile buffer, the standalone profile commands, their requests
;; and the local name update after a rename.

;;; Code:

(require 'test-helper)
(require 'neoment)
(require 'neoment-profile)

(defvar neoment-profile-test--responses nil
  "Alist of (METHOD . URL-SUFFIX) -> result for the fake HTTP layer.")

(defun neoment-profile-test--handler (args)
  "Answer the request ARGS from `neoment-profile-test--responses'."
  (let ((url (plist-get args :url))
        (method (plist-get args :method)))
    (or (cdr (seq-find (lambda (entry)
                         (and (eq (caar entry) method)
                              (string-suffix-p (cdar entry) url)))
                       neoment-profile-test--responses))
        'pending)))

(defmacro neoment-profile-test (responses &rest body)
  "Run BODY logged in as @me:s with the fake HTTP RESPONSES.
RESPONSES is an alist of ((METHOD . URL-SUFFIX) . RESULT)."
  (declare (indent 1))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-profile--state nil)
             (neoment-client-room-changed-functions nil)
             (neoment-profile-test--responses ,responses))
         (neoment-test-new-client)
         (cl-letf (((symbol-function 'neoment--defer)
                    (lambda (function &rest args) (apply function args))))
           (neoment-test-with-http #'neoment-profile-test--handler
             (unwind-protect (progn ,@body)
               (when (get-buffer neoment-profile-buffer-name)
                 (kill-buffer neoment-profile-buffer-name)))))))))

(defconst neoment-profile-test--get
  '(get . "/_matrix/client/v3/profile/%40me%3As")
  "The profile fetch request key.")

(defconst neoment-profile-test--put-name
  '(put . "/_matrix/client/v3/profile/%40me%3As/displayname")
  "The display name request key.")

(defconst neoment-profile-test--put-avatar
  '(put . "/_matrix/client/v3/profile/%40me%3As/avatar_url")
  "The avatar request key.")

(defun neoment-profile-test--requests (method suffix)
  "Return the captured requests with METHOD whose URL ends in SUFFIX."
  (seq-filter (lambda (r) (and (eq (plist-get r :method) method)
                               (string-suffix-p suffix (plist-get r :url))))
              neoment-test--requests))

(defun neoment-profile-test--text ()
  "Return the text of the profile buffer without properties."
  (with-current-buffer neoment-profile-buffer-name
    (buffer-substring-no-properties (point-min) (point-max))))

(defun neoment-profile-test--loaded (name avatar)
  "Mark the profile as loaded with NAME and AVATAR."
  (setq neoment-profile--state (list :displayname name :avatar-url avatar :loaded t)))

;;;; 1.1 Local name update

(ert-deftest neoment-profile-apply-own-display-name ()
  (neoment-profile-test nil
    (let ((changed nil))
      (add-hook 'neoment-client-room-changed-functions (lambda (id) (push id changed)))
      (neoment-set-display-name "@me:s" "Me" 7)
      (neoment-test-set-member-name "!a:s" "@me:s" "Me" 10)
      (neoment-test-set-member-name "!b:s" "@me:s" "Captain" 11)
      (neoment-apply-own-display-name "New Me")
      (should (equal changed '(nil)))
      ;; Rooms list header (global name) and the room that used it.
      (should (equal (neoment-display-name "@me:s") "New Me"))
      (should (equal (neoment-display-name "@me:s" "!a:s") "New Me"))
      (should (equal (neoment-display-name "@me:s" "!b:s") "Captain"))
      ;; Timestamps are kept.
      (should (equal (gethash "@me:s" (neoment-client-display-names neoment--client))
                     '("New Me" . 7)))
      (should (equal (gethash "@me:s" (neoment-room-member-names (neoment-get-room "!a:s")))
                     '("New Me" . 10)))
      ;; Sync still wins.
      (neoment-events--store-member-name
       (neoment-get-room "!a:s")
       (neoment-test-event "m.room.member" :sender "@me:s" :state-key "@me:s" :ts 20
                           :content '((membership . "join") (displayname . "Other")))
       nil)
      (should (equal (neoment-display-name "@me:s" "!a:s") "Other")))))

(ert-deftest neoment-profile-apply-own-display-name-removal ()
  (neoment-profile-test nil
    (neoment-set-display-name "@me:s" "Me" 7)
    (neoment-test-set-member-name "!a:s" "@me:s" "Me" 10)
    (neoment-apply-own-display-name nil)
    (should (equal (neoment-display-name "@me:s") "@me:s"))
    (should (equal (neoment-display-name "@me:s" "!a:s") "@me:s"))
    (should-not (neoment-has-display-name "@me:s" "!a:s")))
  ;; No previous global entry: timestamp 0.
  (neoment-profile-test nil
    (neoment-apply-own-display-name "Me")
    (should (equal (gethash "@me:s" (neoment-client-display-names neoment--client))
                   '("Me" . 0)))))

(ert-deftest neoment-profile-apply-own-display-name-global-is-nickname ()
  ;; Sync stored the newest live room name, a nickname, as the global name.
  (neoment-profile-test nil
    (neoment-test-set-member-name "!a:s" "@me:s" "Me" 10)
    (neoment-test-set-member-name "!b:s" "@me:s" "Me" 11)
    (neoment-test-set-member-name "!nick:s" "@me:s" "Captain" 12)
    (neoment-set-display-name "@me:s" "Captain" 12)
    (neoment-apply-own-display-name "New Me" "Me")
    (should (equal (neoment-display-name "@me:s") "New Me"))
    (should (equal (neoment-display-name "@me:s" "!a:s") "New Me"))
    (should (equal (neoment-display-name "@me:s" "!b:s") "New Me"))
    (should (equal (neoment-display-name "@me:s" "!nick:s") "Captain")))
  ;; No global entry: rooms with the old profile name are still renamed.
  (neoment-profile-test nil
    (neoment-test-set-member-name "!a:s" "@me:s" "Me" 10)
    (neoment-apply-own-display-name "New Me" "Me")
    (should (equal (neoment-display-name "@me:s" "!a:s") "New Me"))))

(ert-deftest neoment-profile-rename-uses-profile-name ()
  (neoment-profile-test
      (list (cons neoment-profile-test--put-name '(:ok nil)))
    (neoment-profile-test--loaded "Me" nil)
    (neoment-test-set-member-name "!a:s" "@me:s" "Me" 10)
    (neoment-test-set-member-name "!nick:s" "@me:s" "Captain" 12)
    (neoment-set-display-name "@me:s" "Captain" 12)
    (neoment-profile-test-reading "New Me" nil
      (neoment-profile-set-display-name))
    (should (equal (neoment-display-name "@me:s" "!a:s") "New Me"))
    (should (equal (neoment-display-name "@me:s" "!nick:s") "Captain"))))

;;;; 2.1 Fetch

(ert-deftest neoment-profile-fetch ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get
                  '(:ok ((displayname . "Me") (avatar_url . "mxc://s/a")))))
    (neoment-profile--fetch)
    (should (equal (neoment-test-request-urls)
                   '("https://hs.example/_matrix/client/v3/profile/%40me%3As")))
    (should (equal (neoment-profile--get :displayname) "Me"))
    (should (equal (neoment-profile--get :avatar-url) "mxc://s/a"))
    (should (neoment-profile--get :loaded))
    ;; A failure keeps the previous state.
    (setq neoment-profile-test--responses
          (list (cons neoment-profile-test--get '(:error (:status nil :error "Network down")))))
    (neoment-profile--fetch)
    (should (neoment-test-message-p "Error loading profile: Network down"))
    (should (equal (neoment-profile--get :displayname) "Me"))
    (should-not (neoment-profile--get :failed))))

(ert-deftest neoment-profile-fetch-after-reset ()
  (neoment-profile-test nil
    (neoment-profile--fetch)
    (let ((request (car neoment-test--requests)))
      (neoment-client-reset "https://hs.example")
      (funcall (plist-get request :callback) '(:ok ((displayname . "Me"))))
      (should-not neoment-profile--state)
      (should-not neoment-test--messages))))

(ert-deftest neoment-profile-state-cleared-on-reset ()
  (neoment-profile-test nil
    (neoment-profile-test--loaded "Me" nil)
    (neoment-client-reset "https://hs.example")
    (should-not neoment-profile--state)))

(ert-deftest neoment-profile-buffer-refreshed-on-reset ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get '(:ok ((displayname . "Me")))))
    (save-window-excursion
      (let ((buffer (neoment-profile)))
        (should (string-search "Display name: Me" (neoment-profile-test--text)))
        (neoment-client-reset "https://hs.example")
        (should (buffer-live-p buffer))
        (let ((text (neoment-profile-test--text)))
          (should (string-search "Not logged in" text))
          (should-not (string-search "@me:s" text))
          (should-not (string-search "Display name" text)))
        ;; g does not fetch with no user.
        (setq neoment-test--requests nil
              neoment-test--messages nil)
        (with-current-buffer buffer (revert-buffer))
        (should-not neoment-test--requests)
        (should (neoment-test-message-p "Not logged in"))
        (should (string-search "Not logged in" (neoment-profile-test--text)))))))

;;;; 2.2 Display name

(defmacro neoment-profile-test-reading (input answer &rest body)
  "Run BODY with the minibuffer returning INPUT and `y-or-n-p' ANSWER.
The prompts and the initial input are recorded in `prompts'."
  (declare (indent 2))
  `(let ((prompts nil))
     (cl-letf (((symbol-function 'read-string)
                (lambda (prompt &optional initial &rest _)
                  (push (list prompt initial) prompts)
                  ,input))
               ((symbol-function 'y-or-n-p)
                (lambda (prompt) (push prompt prompts) ,answer)))
       ,@body)))

(ert-deftest neoment-profile-rename ()
  (neoment-profile-test
      (list (cons neoment-profile-test--put-name '(:ok nil)))
    (neoment-profile-test--loaded "Me" nil)
    (neoment-set-display-name "@me:s" "Me" 1)
    (neoment-profile-test-reading "  New Me " nil
      (neoment-profile-set-display-name)
      (should (equal prompts '(("Display name: " "Me")))))
    (let ((put (neoment-profile-test--requests 'put "/displayname")))
      (should (= (length put) 1))
      (should (equal (plist-get (car put) :json) '((displayname . "New Me")))))
    (should (neoment-test-message-p "Display name set to New Me"))
    (should (equal (neoment-profile--get :displayname) "New Me"))
    (should (equal (neoment-display-name "@me:s") "New Me"))))

(ert-deftest neoment-profile-rename-unchanged ()
  (neoment-profile-test nil
    (neoment-profile-test--loaded "Me" nil)
    (neoment-profile-test-reading "Me " nil
      (neoment-profile-set-display-name))
    (should (neoment-test-message-p "Display name unchanged"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-profile-clear-name ()
  (neoment-profile-test
      (list (cons neoment-profile-test--put-name '(:ok nil)))
    (neoment-profile-test--loaded "Me" nil)
    (neoment-set-display-name "@me:s" "Me" 1)
    (neoment-profile-test-reading "  " t
      (neoment-profile-set-display-name)
      (should (member "Remove your display name? " prompts)))
    (should (equal (plist-get (car (neoment-profile-test--requests 'put "/displayname")) :json)
                   '((displayname . ""))))
    (should (neoment-test-message-p "Display name removed"))
    (should-not (neoment-profile--get :displayname))
    (should (equal (neoment-display-name "@me:s") "@me:s"))))

(ert-deftest neoment-profile-clear-name-declined ()
  (neoment-profile-test nil
    (neoment-profile-test--loaded "Me" nil)
    (neoment-profile-test-reading "" nil
      (neoment-profile-set-display-name))
    (should (neoment-test-message-p "Operation canceled"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-profile-rename-refused ()
  (neoment-profile-test
      (list (cons neoment-profile-test--put-name
                  '(:error (:status 403 :errcode "M_FORBIDDEN"
                                    :error "Changing display name is disabled"))))
    (neoment-profile-test--loaded "Me" nil)
    (neoment-set-display-name "@me:s" "Me" 1)
    (neoment-profile)
    (neoment-profile-test-reading "New Me" nil
      (neoment-profile-set-display-name))
    (should (neoment-test-message-p
             "Error setting display name: Changing display name is disabled"))
    (should (equal (neoment-profile--get :displayname) "Me"))
    (should (equal (neoment-display-name "@me:s") "Me"))
    (should (string-search "Display name: Me" (neoment-profile-test--text)))))

(ert-deftest neoment-profile-rename-late-response ()
  (neoment-profile-test nil
    (neoment-profile-test--loaded "Me" nil)
    (neoment-profile-test-reading "New Me" nil
      (neoment-profile-set-display-name))
    (let ((request (car (neoment-profile-test--requests 'put "/displayname"))))
      (should request)
      (neoment-client-reset "https://hs.example")
      (setf (neoment-client-user-id neoment--client) "@me:s")
      (funcall (plist-get request :callback) '(:ok nil))
      (should-not (gethash "@me:s" (neoment-client-display-names neoment--client)))
      (should-not neoment-test--messages))))

;;;; 2.3 Avatar

(ert-deftest neoment-profile-set-avatar ()
  (neoment-profile-test
      (list (cons '(post . "/_matrix/media/v3/upload")
                  '(:ok ((content_uri . "mxc://s/new"))))
            (cons neoment-profile-test--put-avatar '(:ok nil)))
    (neoment-profile-test--loaded "Me" nil)
    (let ((file (neoment-test-write-image
                 (expand-file-name "me.png" user-emacs-directory) 'png))
          (predicate nil))
      (cl-letf (((symbol-function 'read-file-name)
                 (lambda (_prompt _dir _default mustmatch _initial pred)
                   (should mustmatch)
                   (setq predicate pred)
                   file)))
        (neoment-profile-set-avatar))
      (should (funcall predicate file))
      (should (funcall predicate user-emacs-directory))
      (should-not (funcall predicate "/tmp/notes.txt")))
    (should (equal (plist-get (car (neoment-profile-test--requests 'put "/avatar_url")) :json)
                   '((avatar_url . "mxc://s/new"))))
    (should (neoment-test-message-p "Avatar updated"))
    (should (equal (neoment-profile--get :avatar-url) "mxc://s/new"))))

(ert-deftest neoment-profile-set-avatar-bad-files ()
  (neoment-profile-test nil
    (neoment-profile-test--loaded "Me" nil)
    (let ((text (expand-file-name "notes.txt" user-emacs-directory))
          (missing (expand-file-name "missing.png" user-emacs-directory)))
      (write-region "hello" nil text nil 'silent)
      (dolist (file (list text missing))
        (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file)))
          (neoment-profile-set-avatar)))
      (should (neoment-test-message-p (concat "Not an image file: " text)))
      (should (neoment-test-message-p (concat "File does not exist: " missing)))
      (should-not neoment-test--requests))))

(ert-deftest neoment-profile-set-avatar-upload-refused ()
  (neoment-profile-test
      (list (cons '(post . "/_matrix/media/v3/upload")
                  '(:error (:status 413 :errcode "M_TOO_LARGE" :error "File too large"))))
    (neoment-profile-test--loaded "Me" "mxc://s/old")
    (let ((file (neoment-test-write-image
                 (expand-file-name "me.png" user-emacs-directory) 'png)))
      (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file)))
        (neoment-profile-set-avatar)))
    (should (neoment-test-message-p "Error uploading avatar: File too large"))
    (should-not (neoment-profile-test--requests 'put "/avatar_url"))
    (should (equal (neoment-profile--get :avatar-url) "mxc://s/old"))))

(ert-deftest neoment-profile-set-avatar-put-refused ()
  (neoment-profile-test
      (list (cons '(post . "/_matrix/media/v3/upload")
                  '(:ok ((content_uri . "mxc://s/new"))))
            (cons neoment-profile-test--put-avatar
                  '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Disabled"))))
    (neoment-profile-test--loaded "Me" "mxc://s/old")
    (let ((file (neoment-test-write-image
                 (expand-file-name "me.png" user-emacs-directory) 'png)))
      (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file)))
        (neoment-profile-set-avatar)))
    (should (neoment-test-message-p "Error setting avatar: Disabled"))
    (should (equal (neoment-profile--get :avatar-url) "mxc://s/old"))))

;;;; 2.4 Remove avatar

(ert-deftest neoment-profile-remove-avatar ()
  (neoment-profile-test
      (list (cons neoment-profile-test--put-avatar '(:ok nil)))
    (neoment-profile-test--loaded "Me" "mxc://s/a")
    (neoment-profile-test-reading nil t
      (neoment-profile-remove-avatar)
      (should (equal prompts '("Remove your avatar? "))))
    (should (equal (plist-get (car (neoment-profile-test--requests 'put "/avatar_url")) :json)
                   '((avatar_url . ""))))
    (should (neoment-test-message-p "Avatar removed"))
    (should-not (neoment-profile--get :avatar-url))))

(ert-deftest neoment-profile-remove-avatar-declined-or-none ()
  (neoment-profile-test nil
    (neoment-profile-test--loaded "Me" "mxc://s/a")
    (neoment-profile-test-reading nil nil
      (neoment-profile-remove-avatar))
    (should (neoment-test-message-p "Operation canceled"))
    (setq neoment-test--messages nil)
    (neoment-profile-test--loaded "Me" nil)
    (neoment-profile-test-reading nil t
      (neoment-profile-remove-avatar)
      (should-not prompts))
    (should (neoment-test-message-p "No avatar to remove"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-profile-remove-avatar-refused ()
  (neoment-profile-test
      (list (cons neoment-profile-test--put-avatar
                  '(:error (:status 400 :errcode "M_UNKNOWN" :error "Nope"))))
    (neoment-profile-test--loaded "Me" "mxc://s/a")
    (neoment-profile-test-reading nil t
      (neoment-profile-remove-avatar))
    (should (neoment-test-message-p "Error removing avatar: Nope"))
    (should (equal (neoment-profile--get :avatar-url) "mxc://s/a"))))

;;;; 2.5 Standalone commands

(ert-deftest neoment-profile-standalone-fetches-first ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get '(:ok ((displayname . "Me"))))
            (cons neoment-profile-test--put-name '(:ok nil)))
    (should-not (get-buffer neoment-profile-buffer-name))
    (neoment-profile-test-reading "New Me" nil
      (neoment-profile-set-display-name)
      (should (equal prompts '(("Display name: " "Me")))))
    (should (neoment-test-message-p "Display name set to New Me"))
    (should-not (get-buffer neoment-profile-buffer-name))))

(ert-deftest neoment-profile-standalone-prompt-deferred-across-reset ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get '(:ok ((displayname . "Me")))))
    (let ((deferred nil))
      (cl-letf (((symbol-function 'neoment--defer)
                 (lambda (function &rest args) (push (cons function args) deferred))))
        (neoment-profile-test-reading "New Me" nil
          (neoment-profile-set-display-name)
          (should (= (length deferred) 1))
          (neoment-client-reset "https://hs.example")
          (setf (neoment-client-user-id neoment--client) "@me:s"
                (neoment-client-access-token neoment--client) "TOKEN")
          (apply (caar deferred) (cdar deferred))
          (should-not prompts)))
      (should-not (neoment-profile-test--requests 'put "/displayname")))))

(ert-deftest neoment-profile-standalone-not-logged-in ()
  (neoment-profile-test nil
    (setq neoment--client nil)
    (dolist (command '(neoment-profile-set-display-name neoment-profile-set-avatar
                       neoment-profile-remove-avatar neoment-profile))
      (should (commandp command))
      (setq neoment-test--messages nil)
      (funcall command)
      (should (neoment-test-message-p "Not logged in")))
    (should-not neoment-test--requests)
    (should-not (get-buffer neoment-profile-buffer-name))))

;;;; 3.1 Mode and keys

(ert-deftest neoment-profile-keys ()
  (dolist (pair '(("n" . neoment-profile-set-display-name)
                  ("a" . neoment-profile-set-avatar)
                  ("A" . neoment-profile-remove-avatar)
                  ("o" . neoment-profile-open-avatar)
                  ("z" . neoment-profile-toggle-avatar-zoom)
                  ("g" . revert-buffer)
                  ("q" . neoment-profile-quit)
                  ("?" . describe-mode)))
    (should (eq (keymap-lookup neoment-profile-mode-map (car pair)) (cdr pair)))
    (should (commandp (cdr pair)))))

;;;; 3.2 Rendering

(ert-deftest neoment-profile-render-layout ()
  (neoment-profile-test nil
    (should (equal (split-string (neoment-profile-render :width 20) "\n")
                   (list "───── Profile ──────" "User ID: @me:s" "Loading profile…" ""
                         "[n] set display name" "[a] set avatar" "[A] remove avatar")))
    (neoment-profile-test--loaded "Me" "mxc://s/a")
    (should (equal (seq-take (cdr (split-string (neoment-profile-render) "\n")) 3)
                   '("Avatar [o] open with attachment handler" "User ID: @me:s"
                     "Display name: Me")))
    (neoment-profile-test--loaded nil nil)
    (should (equal (seq-take (cdr (split-string (neoment-profile-render) "\n")) 3)
                   '("No image" "User ID: @me:s" "Display name: (none)")))))

(ert-deftest neoment-profile-render-fetch-errors ()
  ;; First fetch fails.
  (neoment-profile-test
      (list (cons neoment-profile-test--get '(:error (:status 500))))
    (neoment-profile)
    (should (neoment-test-message-p "Error loading profile: HTTP 500"))
    (should (string-search "Profile could not be loaded [g] retry"
                           (neoment-profile-test--text)))
    (should-not (string-search "Loading profile" (neoment-profile-test--text))))
  ;; A refresh fails: the old values stay.
  (neoment-profile-test
      (list (cons neoment-profile-test--get '(:ok ((displayname . "Me")))))
    (neoment-profile)
    (should (string-search "Display name: Me" (neoment-profile-test--text)))
    (setq neoment-profile-test--responses
          (list (cons neoment-profile-test--get '(:error (:status nil :error "Network down")))))
    (with-current-buffer neoment-profile-buffer-name (revert-buffer))
    (should (neoment-test-message-p "Error loading profile: Network down"))
    (should (string-search "Display name: Me" (neoment-profile-test--text)))))

(ert-deftest neoment-profile-new-fetch-clears-failure ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get '(:error (:status 500))))
    (save-window-excursion
      (neoment-profile)
      (should (neoment-profile--get :failed))
      ;; Opening again shows Loading while the new fetch is pending.
      (setq neoment-profile-test--responses nil)
      (neoment-profile)
      (should-not (neoment-profile--get :failed))
      (should (string-search "Loading profile…" (neoment-profile-test--text)))
      (should-not (string-search "could not be loaded" (neoment-profile-test--text)))
      ;; So does g after another failure.
      (funcall (plist-get (car neoment-test--requests) :callback)
               '(:error (:status 500)))
      (should (string-search "could not be loaded" (neoment-profile-test--text)))
      (with-current-buffer neoment-profile-buffer-name (revert-buffer))
      (should-not (neoment-profile--get :failed))
      (should (string-search "Loading profile…" (neoment-profile-test--text))))))

;;;; 3.3 Buffer

(ert-deftest neoment-profile-open ()
  (neoment-profile-test nil
    (save-window-excursion
      (let ((buffer (neoment-profile)))
        (should (equal (buffer-name buffer) "*neoment-profile*"))
        (should (eq (window-buffer (selected-window)) buffer))
        (should (eq (buffer-local-value 'major-mode buffer) 'neoment-profile-mode))
        (should (equal (neoment-test-request-urls)
                       '("https://hs.example/_matrix/client/v3/profile/%40me%3As")))
        (should (string-search "Loading profile…" (neoment-profile-test--text)))
        ;; The answer re-renders the buffer.
        (funcall (plist-get (car neoment-test--requests) :callback)
                 '(:ok ((displayname . "Me"))))
        (should (string-search "Display name: Me" (neoment-profile-test--text)))
        ;; Open twice: same buffer, fetched again.
        (should (eq (neoment-profile) buffer))
        (should (= (length neoment-test--requests) 2))
        ;; A rename re-renders it.
        (setq neoment-profile-test--responses
              (list (cons neoment-profile-test--put-name '(:ok nil))))
        (neoment-profile-test-reading "New Me" nil
          (with-current-buffer buffer
            (call-interactively (keymap-lookup neoment-profile-mode-map "n"))))
        (should (string-search "Display name: New Me" (neoment-profile-test--text)))
        ;; q kills it.
        (with-current-buffer buffer (neoment-profile-quit))
        (should-not (buffer-live-p buffer))))))

(ert-deftest neoment-profile-open-avatar ()
  (neoment-profile-test nil
    (let ((opened nil))
      (cl-letf (((symbol-function 'neoment-media-open-image)
                 (lambda (&rest args) (setq opened args))))
        (neoment-profile-test--loaded "Me" "mxc://s/a")
        (neoment-profile-open-avatar)
        (should (equal opened '("mxc://s/a" "Me" avatar)))
        (neoment-profile-test--loaded nil "mxc://s/a")
        (neoment-profile-open-avatar)
        (should (equal opened '("mxc://s/a" "@me:s" avatar)))
        (setq opened nil)
        (neoment-profile-test--loaded "Me" nil)
        (neoment-profile-open-avatar)
        (should-not opened)
        (should (neoment-test-message-p "No avatar image to open"))))))

(ert-deftest neoment-profile-open-avatar-file-name ()
  (neoment-profile-test nil
    (let ((got nil)
          (cache (expand-file-name "a" user-emacs-directory)))
      (neoment-test-write-image cache 'jpeg)
      (cl-letf (((symbol-function 'neoment-media-image-file)
                 (lambda (_mxc callback) (funcall callback (list :ok cache))))
                ((symbol-function 'executable-find) #'ignore))
        (let ((neoment-on-open-attachment-function
               (lambda (path attachment) (setq got (list path attachment)))))
          (neoment-profile-test--loaded "Me" "mxc://s/a")
          (neoment-profile-open-avatar)))
      (should (equal (plist-get (cadr got) :filename) "Me.jpg"))
      (should (eq (plist-get (cadr got) :origin) 'avatar)))))

(ert-deftest neoment-profile-zoom-without-avatar ()
  (neoment-profile-test nil
    (with-temp-buffer
      (neoment-profile-mode)
      (neoment-profile-toggle-avatar-zoom)
      (should (neoment-test-message-p "No avatar image to zoom")))))

;;;; 4 Entry points

(ert-deftest neoment-profile-from-room-list ()
  (neoment-profile-test nil
    (save-window-excursion
      (delete-other-windows)
      (let ((list-window (neoment-rooms--show)))
        (unwind-protect
            (progn
              (should (eq (keymap-lookup neoment-rooms-mode-map "P")
                          'neoment-rooms-show-profile))
              (should (eq (selected-window) list-window))
              (neoment-rooms-show-profile)
              (should (window-live-p list-window))
              (should (eq (window-buffer list-window) (neoment-rooms--buffer)))
              (should-not (eq (selected-window) list-window))
              (should (equal (buffer-name (window-buffer (selected-window)))
                             "*neoment-profile*")))
          (when (window-live-p list-window) (delete-window list-window))
          (kill-buffer (neoment-rooms--buffer)))))))

(ert-deftest neoment-profile-command-from-room-list ()
  ;; M-x neoment-profile (and the menu and subcommand) from the room list.
  (neoment-profile-test nil
    (save-window-excursion
      (delete-other-windows)
      (let ((list-window (neoment-rooms--show)))
        (unwind-protect
            (progn
              (should (eq (selected-window) list-window))
              (neoment-profile)
              (should (eq (window-buffer list-window) (neoment-rooms--buffer)))
              (should-not (eq (selected-window) list-window))
              (should (equal (buffer-name (window-buffer (selected-window)))
                             "*neoment-profile*")))
          (when (window-live-p list-window) (delete-window list-window))
          (kill-buffer (neoment-rooms--buffer)))))))

(ert-deftest neoment-profile-menu-and-subcommand ()
  (let ((suffix (transient-get-suffix 'neoment-menu "P")))
    (should suffix)
    (should (member "Profile" (flatten-tree suffix)))
    (should (eq (cadr (memq :command (flatten-tree suffix))) 'neoment-profile)))
  (should (eq (cdr (assoc "profile" neoment-subcommands)) 'neoment-profile))
  (let ((called nil))
    (cl-letf (((symbol-function 'neoment-profile) (lambda () (interactive) (setq called t)))
              ((symbol-function 'neoment--init) #'ignore))
      (neoment-command "profile"))
    (should called)))

(ert-deftest neoment-profile-killed-by-quit ()
  (neoment-profile-test nil
    (save-window-excursion
      (let ((buffer (neoment-profile)))
        (cl-letf (((symbol-function 'neoment-sync-stop) #'ignore)
                  ((symbol-function 'message) #'ignore))
          (neoment-quit))
        (should-not (buffer-live-p buffer))))))

;;;; Room profile

(defconst neoment-profile-test--member
  "/_matrix/client/v3/rooms/%21dev%3As/state/m.room.member/%40me%3As"
  "The path of @me:s's member state in !dev:s.")

(defun neoment-profile-test--dev ()
  "Create the joined room !dev:s named Dev and return its id."
  (setf (neoment-room-name (neoment-get-room "!dev:s")) "Dev")
  "!dev:s")

(defmacro neoment-profile-test-in-room (mode &rest body)
  "Run BODY in a buffer of major MODE showing !dev:s."
  (declare (indent 1))
  `(with-temp-buffer
     (setq major-mode ,mode)
     (setq neoment--room-id (neoment-profile-test--dev))
     ,@body))

(defun neoment-profile-test--member-put ()
  "Return the JSON of the single member event PUT."
  (let ((puts (neoment-profile-test--requests 'put neoment-profile-test--member)))
    (should (= (length puts) 1))
    (plist-get (car puts) :json)))

(defun neoment-profile-test--same-alist (a b)
  "Return non-nil when the alists A and B have the same entries."
  (and (= (length a) (length b))
       (seq-every-p (lambda (e) (member e b)) a)))

;;;;; 2.1 Local room name

(ert-deftest neoment-profile-apply-own-room-display-name ()
  (neoment-profile-test nil
    (let ((changed nil))
      (add-hook 'neoment-client-room-changed-functions (lambda (id) (push id changed)))
      (neoment-set-display-name "@me:s" "Me" 7)
      (neoment-test-set-member-name "!dev:s" "@me:s" "Me" 10)
      (neoment-test-set-member-name "!ops:s" "@me:s" "Me" 11)
      (neoment-apply-own-room-display-name "!dev:s" "Captain")
      (should (equal changed '("!dev:s")))
      (should (equal (neoment-display-name "@me:s" "!dev:s") "Captain"))
      (should (equal (neoment-display-name "@me:s" "!ops:s") "Me"))
      (should (equal (neoment-display-name "@me:s") "Me"))
      (should (equal (gethash "@me:s" (neoment-room-member-names (neoment-get-room "!dev:s")))
                     '("Captain" . 10)))
      ;; Sync still wins.
      (neoment-events--store-member-name
       (neoment-get-room "!dev:s")
       (neoment-test-event "m.room.member" :sender "@me:s" :state-key "@me:s" :ts 20
                           :content '((membership . "join") (displayname . "Other")))
       nil)
      (should (equal (neoment-display-name "@me:s" "!dev:s") "Other"))))
  ;; No entry yet: timestamp 0.
  (neoment-profile-test nil
    (neoment-get-room "!dev:s")
    (neoment-apply-own-room-display-name "!dev:s" "Captain")
    (should (equal (gethash "@me:s" (neoment-room-member-names (neoment-get-room "!dev:s")))
                   '("Captain" . 0)))))

(ert-deftest neoment-profile-apply-own-room-display-name-sync-replaces ()
  ;; A later member event from sync, with a newer timestamp, replaces the
  ;; name set locally.
  (neoment-profile-test nil
    (neoment-set-display-name "@me:s" "Me" 1)
    (neoment-test-set-member-name "!dev:s" "@me:s" "Me" 10)
    (neoment-apply-own-room-display-name "!dev:s" "Captain")
    (should (equal (neoment-display-name "@me:s" "!dev:s") "Captain"))
    (neoment-test-with-http (lambda (_) 'pending)
      (neoment-events-handle
       (neoment-get-room "!dev:s")
       (neoment-test-event "m.room.member" :sender "@me:s" :state-key "@me:s" :ts 30
                           :content '((membership . "join") (displayname . "Skipper"))
                           :unsigned '((prev_content . ((membership . "join")
                                                        (displayname . "Me")))))))
    (should (equal (gethash "@me:s" (neoment-room-member-names (neoment-get-room "!dev:s")))
                   '("Skipper" . 30)))
    (should (equal (neoment-display-name "@me:s" "!dev:s") "Skipper"))
    ;; The global name is kept.
    (should (equal (neoment-display-name "@me:s") "Me"))))

;;;;; 2.2 Target room, member event update, errors

(ert-deftest neoment-profile-room-target ()
  (neoment-profile-test nil
    ;; Outside a room buffer.
    (with-temp-buffer
      (dolist (command '(neoment-set-room-display-name neoment-set-room-avatar
                         neoment-reset-room-avatar))
        (should (commandp command))
        (should (equal (cadr (should-error (funcall command) :type 'user-error))
                       "Not in a room buffer"))))
    ;; Invited room.
    (neoment-get-invited-room "!inv:s")
    (with-temp-buffer
      (setq major-mode 'neoment-room-info-mode
            neoment--room-id "!inv:s")
      (neoment-profile-test-reading "X" t
        (neoment-set-room-display-name)
        (neoment-set-room-avatar)
        (should-not prompts))
      (should (neoment-test-message-p "Only available in joined rooms")))
    ;; Not logged in.
    (neoment-profile-test-in-room 'neoment-room-mode
      (setf (neoment-client-access-token neoment--client) nil)
      (setq neoment-test--messages nil)
      (neoment-profile-test-reading "X" t
        (neoment-set-room-display-name)
        (should-not prompts))
      (should (neoment-test-message-p "Not logged in")))
    (should-not neoment-test--requests)))

(ert-deftest neoment-profile-room-target-from-room-info ()
  (neoment-profile-test nil
    (neoment-profile-test-in-room 'neoment-room-info-mode
      (neoment-profile-test-reading "Captain" t
        (neoment-set-room-display-name)
        (should (equal (car prompts) '("Display name in Dev: " nil)))))))

(ert-deftest neoment-profile-room-merge-member ()
  (should (equal (neoment-profile--merge-member
                  '((membership . "join") (displayname . "Me") (avatar_url . "mxc://s/a"))
                  'displayname "Captain")
                 '((membership . "join") (displayname . "Captain")
                   (avatar_url . "mxc://s/a"))))
  ;; Nil values are dropped, membership is kept as fetched, nil removes
  ;; the key.
  (should (equal (neoment-profile--merge-member
                  '((membership . "join") (reason . nil) (displayname . "Me")
                    (is_direct . t))
                  'displayname nil)
                 '((membership . "join") (is_direct . t))))
  (should (equal (neoment-profile--merge-member nil 'avatar_url "mxc://s/x")
                 '((avatar_url . "mxc://s/x"))))
  ;; The input is not modified.
  (let ((content (list (cons 'membership "join") (cons 'displayname "Me"))))
    (neoment-profile--merge-member content 'displayname "X")
    (should (equal content '((membership . "join") (displayname . "Me"))))))

(ert-deftest neoment-profile-room-rename-keeps-avatar ()
  (neoment-profile-test
      (list (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "join") (displayname . "Me")
                         (avatar_url . "mxc://s/a"))))
            (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Me" 10)
      (neoment-profile-test-reading "  Captain " nil
        (neoment-set-room-display-name)
        (should (equal prompts '(("Display name in Dev: " "Me"))))))
    ;; The user id is encoded in the path.
    (should (seq-find (lambda (url) (string-suffix-p "/m.room.member/%40me%3As" url))
                      (neoment-test-request-urls)))
    (should (neoment-profile-test--same-alist
             (neoment-profile-test--member-put)
             '((membership . "join") (displayname . "Captain")
               (avatar_url . "mxc://s/a"))))
    (should (neoment-test-message-p "Display name in Dev set to Captain"))))

(ert-deftest neoment-profile-room-member-not-found ()
  ;; No member event: the user is not joined, and nothing is sent that
  ;; would join the room again.
  (neoment-profile-test
      (list (cons (cons 'get neoment-profile-test--member)
                  '(:error (:status 404 :errcode "M_NOT_FOUND" :error "Not found")))
            (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Me" 10)
      (neoment-profile-test-reading "Captain" nil
        (neoment-set-room-display-name)))
    (should (neoment-test-message-p
             "Error setting display name in Dev: you are not joined"))
    (should-not (neoment-profile-test--requests 'put neoment-profile-test--member))
    (should (equal (neoment-display-name "@me:s" "!dev:s") "Me"))))

(ert-deftest neoment-profile-room-member-not-joined ()
  ;; Stale local state: the user left or was kicked meanwhile.
  (dolist (membership '("leave" "ban" "invite"))
    (neoment-profile-test
        (list (cons (cons 'get neoment-profile-test--member)
                    `(:ok ((membership . ,membership) (displayname . "Me"))))
              (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
      (neoment-profile-test-in-room 'neoment-room-mode
        (neoment-test-set-member-name "!dev:s" "@me:s" "Me" 10)
        (neoment-profile-test-reading "Captain" nil
          (neoment-set-room-display-name)))
      (should (neoment-test-message-p
               "Error setting display name in Dev: you are not joined"))
      (should-not (neoment-profile-test--requests 'put neoment-profile-test--member))
      (should (equal (neoment-display-name "@me:s" "!dev:s") "Me")))))

(ert-deftest neoment-profile-room-avatar-reset-not-joined ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get
                  '(:ok ((displayname . "Me") (avatar_url . "mxc://s/global"))))
            (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "leave") (avatar_url . "mxc://s/room"))))
            (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-profile-test-reading nil t
        (neoment-reset-room-avatar)))
    (should (neoment-test-message-p "Error setting avatar in Dev: you are not joined"))
    (should-not (neoment-profile-test--requests 'put neoment-profile-test--member))))

(ert-deftest neoment-profile-room-member-fetch-fails ()
  (neoment-profile-test
      (list (cons (cons 'get neoment-profile-test--member)
                  '(:error (:status 500 :errcode "M_UNKNOWN" :error "Boom"))))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Me" 10)
      (neoment-profile-test-reading "Captain" nil
        (neoment-set-room-display-name)))
    (should (neoment-test-message-p "Error setting display name in Dev: Boom"))
    (should-not (neoment-profile-test--requests 'put neoment-profile-test--member))
    (should (equal (neoment-display-name "@me:s" "!dev:s") "Me"))))

(ert-deftest neoment-profile-room-rename-forbidden ()
  (neoment-profile-test
      (list (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "join") (displayname . "Me"))))
            (cons (cons 'put neoment-profile-test--member)
                  '(:error (:status 403 :errcode "M_FORBIDDEN"
                                    :error "You don't have permission"))))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Me" 10)
      (neoment-profile-test-reading "Captain" nil
        (neoment-set-room-display-name)))
    (should (neoment-test-message-p
             "Error setting display name in Dev: You don't have permission"))
    (should (equal (neoment-display-name "@me:s" "!dev:s") "Me"))))

(ert-deftest neoment-profile-room-rename-late-response ()
  (neoment-profile-test
      (list (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "join") (displayname . "Me")))))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Me" 10)
      (neoment-profile-test-reading "Captain" nil
        (neoment-set-room-display-name)))
    (let ((request (car (neoment-profile-test--requests 'put neoment-profile-test--member))))
      (should request)
      (setq neoment-test--messages nil)
      (neoment-client-reset "https://hs.example")
      (setf (neoment-client-user-id neoment--client) "@me:s")
      (funcall (plist-get request :callback) '(:ok nil))
      (should-not (neoment-has-room "!dev:s"))
      (should-not neoment-test--messages))))

;;;;; 2.3 Room display name

(ert-deftest neoment-profile-room-rename-local-update ()
  (neoment-profile-test
      (list (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "join") (displayname . "Me"))))
            (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
    (neoment-set-display-name "@me:s" "Me" 1)
    (neoment-test-set-member-name "!ops:s" "@me:s" "Me" 11)
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Me" 10)
      (let ((refreshed nil))
        (cl-letf (((symbol-function 'neoment-room-info-refresh)
                   (lambda (id) (push id refreshed))))
          (neoment-profile-test-reading "Captain" nil
            (neoment-set-room-display-name)))
        (should (member "!dev:s" refreshed))))
    (should (equal (neoment-display-name "@me:s" "!dev:s") "Captain"))
    (should (equal (neoment-display-name "@me:s" "!ops:s") "Me"))
    (should (equal (neoment-display-name "@me:s") "Me"))))

(ert-deftest neoment-profile-room-rename-prefill-global ()
  (neoment-profile-test nil
    (neoment-set-display-name "@me:s" "Me" 1)
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-profile-test-reading "Me" nil
        (neoment-set-room-display-name)
        (should (equal prompts '(("Display name in Dev: " "Me"))))))))

(ert-deftest neoment-profile-room-rename-unchanged ()
  (neoment-profile-test nil
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Captain" 10)
      (neoment-profile-test-reading " Captain " nil
        (neoment-set-room-display-name)))
    (should (neoment-test-message-p "Display name unchanged"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-profile-room-rename-reset ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get '(:ok ((displayname . "Me"))))
            (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "join") (displayname . "Captain")
                         (avatar_url . "mxc://s/a"))))
            (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Captain" 10)
      (neoment-profile-test-reading "  " t
        (neoment-set-room-display-name)
        (should (member "Use your profile name in Dev? " prompts))))
    (should (neoment-profile-test--requests 'get "/profile/%40me%3As"))
    (should (neoment-profile-test--same-alist
             (neoment-profile-test--member-put)
             '((membership . "join") (displayname . "Me") (avatar_url . "mxc://s/a"))))
    (should (neoment-test-message-p "Display name in Dev reset to your profile name"))
    (should (equal (neoment-display-name "@me:s" "!dev:s") "Me"))))

(ert-deftest neoment-profile-room-rename-reset-no-profile-name ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get '(:ok nil))
            (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "join") (displayname . "Captain"))))
            (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Captain" 10)
      (neoment-profile-test-reading "" t
        (neoment-set-room-display-name)))
    (should (equal (neoment-profile-test--member-put) '((membership . "join"))))
    (should (equal (neoment-display-name "@me:s" "!dev:s") "@me:s"))))

(ert-deftest neoment-profile-room-rename-reset-declined ()
  (neoment-profile-test nil
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Captain" 10)
      (neoment-profile-test-reading "" nil
        (neoment-set-room-display-name)))
    (should (neoment-test-message-p "Operation canceled"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-profile-room-rename-reset-profile-fails ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get
                  '(:error (:status 500 :errcode "M_UNKNOWN" :error "Down"))))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-test-set-member-name "!dev:s" "@me:s" "Captain" 10)
      (neoment-profile-test-reading "" t
        (neoment-set-room-display-name)))
    (should (neoment-test-message-p "Error setting display name in Dev: Down"))
    (should-not (neoment-profile-test--requests 'put neoment-profile-test--member))
    (should (equal (neoment-display-name "@me:s" "!dev:s") "Captain"))))

(ert-deftest neoment-profile-room-commands-document-override ()
  (should (string-search "replace this room name"
                         (documentation 'neoment-set-room-display-name)))
  (should (string-search "replace this\nroom avatar"
                         (documentation 'neoment-set-room-avatar)))
  (should (string-search "replace the\navatar"
                         (documentation 'neoment-reset-room-avatar))))

;;;;; 2.4 Room avatar

(defconst neoment-profile-test--upload
  '(post . "/_matrix/media/v3/upload")
  "The media upload request key.")

(ert-deftest neoment-profile-room-set-avatar ()
  (neoment-profile-test
      (list (cons neoment-profile-test--upload '(:ok ((content_uri . "mxc://s/abc"))))
            (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "join") (displayname . "Captain"))))
            (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
    (let ((file (neoment-test-write-image
                 (expand-file-name "me.png" user-emacs-directory) 'png))
          (prompt nil)
          (predicate nil))
      (neoment-profile-test-in-room 'neoment-room-info-mode
        (cl-letf (((symbol-function 'read-file-name)
                   (lambda (p _dir _default mustmatch _initial pred)
                     (should mustmatch)
                     (setq prompt p predicate pred)
                     file)))
          (neoment-set-room-avatar)))
      (should (equal prompt "Avatar image for Dev: "))
      (should (eq predicate #'neoment-profile--image-candidate-p)))
    (should (neoment-profile-test--same-alist
             (neoment-profile-test--member-put)
             '((membership . "join") (displayname . "Captain")
               (avatar_url . "mxc://s/abc"))))
    (should (neoment-test-message-p "Avatar in Dev updated"))))

(ert-deftest neoment-profile-room-set-avatar-bad-files ()
  (neoment-profile-test nil
    (let ((text (expand-file-name "notes.txt" user-emacs-directory))
          (missing (expand-file-name "missing.png" user-emacs-directory)))
      (write-region "hello" nil text nil 'silent)
      (neoment-profile-test-in-room 'neoment-room-mode
        (dolist (file (list text missing))
          (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file)))
            (neoment-set-room-avatar))))
      (should (neoment-test-message-p (concat "Not an image file: " text)))
      (should (neoment-test-message-p (concat "File does not exist: " missing)))
      (should-not neoment-test--requests))))

(ert-deftest neoment-profile-room-set-avatar-upload-fails ()
  (neoment-profile-test
      (list (cons neoment-profile-test--upload
                  '(:error (:status 413 :errcode "M_TOO_LARGE" :error "File too large"))))
    (let ((file (neoment-test-write-image
                 (expand-file-name "me.png" user-emacs-directory) 'png)))
      (neoment-profile-test-in-room 'neoment-room-mode
        (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file)))
          (neoment-set-room-avatar))))
    (should (neoment-test-message-p "Error uploading avatar: File too large"))
    (should-not (neoment-profile-test--requests 'get neoment-profile-test--member))
    (should-not (neoment-profile-test--requests 'put neoment-profile-test--member))))

(ert-deftest neoment-profile-room-set-avatar-refused ()
  (neoment-profile-test
      (list (cons neoment-profile-test--upload '(:ok ((content_uri . "mxc://s/abc"))))
            (cons (cons 'get neoment-profile-test--member) '(:ok ((membership . "join"))))
            (cons (cons 'put neoment-profile-test--member)
                  '(:error (:status 403 :errcode "M_FORBIDDEN" :error "Nope"))))
    (let ((file (neoment-test-write-image
                 (expand-file-name "me.png" user-emacs-directory) 'png)))
      (neoment-profile-test-in-room 'neoment-room-mode
        (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file)))
          (neoment-set-room-avatar))))
    (should (neoment-test-message-p "Error setting avatar in Dev: Nope"))))

(ert-deftest neoment-profile-room-reset-avatar-prefix ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get
                  '(:ok ((displayname . "Me") (avatar_url . "mxc://s/global"))))
            (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "join") (displayname . "Captain")
                         (avatar_url . "mxc://s/room"))))
            (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
    (neoment-profile-test-in-room 'neoment-room-mode
      (cl-letf (((symbol-function 'read-file-name)
                 (lambda (&rest _) (error "No file should be read"))))
        (neoment-profile-test-reading nil t
          (neoment-set-room-avatar '(4))
          (should (equal prompts '("Use your profile avatar in Dev? "))))))
    (should (neoment-profile-test--same-alist
             (neoment-profile-test--member-put)
             '((membership . "join") (displayname . "Captain")
               (avatar_url . "mxc://s/global"))))
    (should (neoment-test-message-p "Avatar in Dev reset to your profile avatar"))))

(ert-deftest neoment-profile-room-reset-avatar-no-profile-avatar ()
  (neoment-profile-test
      (list (cons neoment-profile-test--get '(:ok ((displayname . "Me"))))
            (cons (cons 'get neoment-profile-test--member)
                  '(:ok ((membership . "join") (avatar_url . "mxc://s/room"))))
            (cons (cons 'put neoment-profile-test--member) '(:ok nil)))
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-profile-test-reading nil t
        (neoment-reset-room-avatar)))
    (should (equal (neoment-profile-test--member-put) '((membership . "join"))))))

(ert-deftest neoment-profile-room-reset-avatar-already ()
  (dolist (case '(("mxc://s/global" . ((membership . "join") (avatar_url . "mxc://s/global")))
                  (nil . ((membership . "join") (avatar_url . nil)))))
    (neoment-profile-test
        (list (cons neoment-profile-test--get
                    `(:ok ((displayname . "Me") (avatar_url . ,(car case)))))
              (cons (cons 'get neoment-profile-test--member) `(:ok ,(cdr case))))
      (neoment-profile-test-in-room 'neoment-room-mode
        (neoment-profile-test-reading nil t
          (neoment-reset-room-avatar)))
      (should (neoment-test-message-p "Already using your profile avatar"))
      (should-not (neoment-profile-test--requests 'put neoment-profile-test--member)))))

(ert-deftest neoment-profile-room-reset-avatar-declined ()
  (neoment-profile-test nil
    (neoment-profile-test-in-room 'neoment-room-mode
      (neoment-profile-test-reading nil nil
        (neoment-reset-room-avatar)))
    (should (neoment-test-message-p "Operation canceled"))
    (should-not neoment-test--requests)))

;;;; 5.1 Rename burst from sync

(ert-deftest neoment-profile-rename-burst-no-notification ()
  (require 'neoment-sync)
  (neoment-profile-test nil
    (let ((sent nil)
          (neoment-desktop-notifications-enabled t)
          (neoment-notify--initial-sync-p nil)
          (neoment-notify--focused t)
          (neoment-notify--current-room-function (lambda () "!other:s"))
          (neoment-notify--client nil)
          (neoment-notify--candidates (make-hash-table :test 'equal))
          (neoment-notify--last-notified (make-hash-table :test 'equal)))
      (let ((neoment-desktop-notifications-handler
             (lambda (title body) (push (list title body) sent)))
            (rooms '("!a:s" "!b:s" "!c:s")))
        (neoment-events-reset-caches)
        (dolist (id rooms)
          (puthash "@me:s" t (neoment-room-members (neoment-get-room id)))
          (neoment-test-set-member-name id "@me:s" "Me" 1))
        (setf (neoment-client-sync-token neoment--client) "s0")
        (let ((member (lambda (id)
                        `((type . "m.room.member") (event_id . ,(concat "$m" id))
                          (sender . "@me:s") (state_key . "@me:s")
                          (origin_server_ts . 50)
                          (content . ((membership . "join") (displayname . "New Me")))
                          (unsigned . ((prev_content . ((membership . "join")
                                                        (displayname . "Me")))))))))
          (neoment-sync-process
           `((next_batch . "s1")
             (rooms . ((join . ,(mapcar (lambda (id)
                                          (cons (intern id)
                                                `((timeline . ((events . ,(list (funcall member id)))))
                                                  (unread_notifications
                                                   . ((notification_count . 0))))))
                                        rooms)))))))
        (should-not sent)
        (dolist (id rooms)
          (let ((room (neoment-get-room id)))
            (should (equal (neoment-display-name "@me:s" id) "New Me"))
            (should (<= (seq-count
                         (lambda (m) (string-search "changed display name"
                                                    (or (neoment-message-content m) "")))
                         (hash-table-values (neoment-room-messages room)))
                        1))))))))

(provide 'neoment-profile-test)
;;; neoment-profile-test.el ends here

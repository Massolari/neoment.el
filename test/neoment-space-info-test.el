;;; neoment-space-info-test.el --- Tests for spaces and room info  -*- lexical-binding: t; -*-

;;; Commentary:

;; Group 9 of the port: the space hierarchy buffer and the room
;; information buffer.

;;; Code:

(require 'test-helper)
(require 'neoment-space)
(require 'neoment-room-info)

(defmacro neoment-space-test (&rest body)
  "Run BODY with a client, the space !sp:s and no network."
  (declare (indent 0))
  `(neoment-test-with-temp-dir
     (neoment-test-with-messages
       (let ((neoment--client nil)
             (neoment-space--created nil)
             (neoment--bubble-edges neoment-faces-bubble-edges-nerd)
             (neoment-icons neoment-default-icons))
         (neoment-test-new-client)
         (let ((space (neoment-get-room "!sp:s")))
           (setf (neoment-room-name space) "Neovim Brasil"
                 (neoment-room-topic space) "Line one\n\nLine two")
           (puthash "@me:s" t (neoment-room-members space))
           (neoment-test-with-http (lambda (_) 'pending)
             ,@body))))))

(defconst neoment-space-test-hierarchy
  (neoment-json-decode
   "{\"rooms\":[
     {\"room_id\":\"!sp:s\",\"name\":\"Neovim Brasil\",\"room_type\":\"m.space\",\"num_joined_members\":120,
      \"topic\":\"main\\nmore\",
      \"children_state\":[{\"state_key\":\"!geral:s\",\"content\":{\"via\":[\"s\"]}},
                          {\"state_key\":\"!off:s\",\"content\":{\"via\":[\"other\"]}},
                          {\"state_key\":\"!sub:s\",\"content\":{\"via\":[\"s\"]}}]},
     {\"room_id\":\"!geral:s\",\"name\":\"geral\",\"num_joined_members\":80,\"children_state\":[]},
     {\"room_id\":\"!off:s\",\"name\":\"\",\"num_joined_members\":40,\"children_state\":[]},
     {\"room_id\":\"!sub:s\",\"name\":\"Subespaco\",\"room_type\":\"m.space\",\"num_joined_members\":10,
      \"children_state\":[{\"state_key\":\"!x:s\",\"content\":{\"via\":[\"s\"]}},
                          {\"state_key\":\"!geral:s\",\"content\":{\"via\":[\"s\"]}}]},
     {\"room_id\":\"!x:s\",\"name\":\"sala-x\",\"num_joined_members\":5,\"children_state\":[]}]}")
  "A fixture /hierarchy response.")

;;;; 9.1 Space render

(ert-deftest neoment-space-render-layout ()
  (neoment-space-test
    (puthash "@me:s" t (neoment-room-members (neoment-get-room "!geral:s")))
    (let* ((rooms (alist-get 'rooms neoment-space-test-hierarchy))
           (text (neoment-space-render "!sp:s" rooms))
           (lines (split-string (substring-no-properties text) "\n"))
           (space (neoment-icon 'space))
           (room (neoment-icon 'room)))
      (should (equal lines
                     (list "Neovim Brasil" "" "Topic:" "Line one" "Line two" "" "Rooms:"
                           (concat space "  " "Joined Neovim Brasil (120 members) - main...")
                           (concat "  " room "  Joined geral (80 members)")
                           (concat "  " room "  (No Name) (40 members)")
                           (concat "  " space "  Subespaco (10 members)")
                           (concat "    " room "  sala-x (5 members)"))))
      (should (eq (get-text-property 0 'face text) 'neoment-rooms-title))
      (should (eq (get-text-property (string-search "Topic:" text) 'face text) 'bold))
      (should (eq (get-text-property (string-search " - main" text) 'face text) 'neoment-comment))
      (should (equal (get-text-property (string-search "geral" text) 'neoment-space-item text)
                     '(:room-id "!geral:s" :via ("s") :is-space nil
                       :parent "!sp:s" :content ((via "s"))
                       :world-readable nil :join-rule nil :alias nil))))))

(ert-deftest neoment-space-render-empty ()
  (neoment-space-test
    (setf (neoment-room-topic (neoment-get-room "!sp:s")) "")
    (let ((lines (split-string
                  (substring-no-properties
                   (neoment-space-render
                    "!sp:s" (list '((room_id . "!sp:s") (name . "S") (room_type . "m.space")
                                    (num_joined_members . 1) (children_state)))))
                  "\n")))
      (should (member "No topic" lines))
      (should (equal (car (last lines)) "  No rooms in this space")))))

;;;; 9.2 Space actions

(ert-deftest neoment-space-open-and-actions ()
  (neoment-space-test
    (save-window-excursion
      (let (opened)
        (neoment-test-with-http
            (lambda (args)
              (cond
               ((string-search "/hierarchy" (plist-get args :url))
                (list :ok neoment-space-test-hierarchy))
               ((string-search "/join/" (plist-get args :url)) '(:ok ((room_id . "!off:s"))))
               (t 'pending)))
          (let ((buffer (neoment-space-open "!sp:s")))
            (unwind-protect
                (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id &optional _) (push id opened))))
                  (should (equal (buffer-name buffer) "*neoment-space: Neovim Brasil*"))
                  (should (string-search "sala-x" (buffer-string)))
                  ;; Not an item.
                  (goto-char (point-min))
                  (neoment-space-enter)
                  (should (neoment-test-message-p "No room or space under the cursor"))
                  ;; Join with via.
                  (search-forward "(No Name)")
                  (cl-letf (((symbol-function 'read-multiple-choice)
                             (lambda (prompt &rest _)
                               (should (equal prompt "Do you want to join this room?"))
                               '(?j "Join"))))
                    (neoment-space-enter))
                  (let ((join (seq-find (lambda (r) (string-search "/join/" (plist-get r :url)))
                                        neoment-test--requests)))
                    (should (string-suffix-p "/join/%21off%3As" (plist-get join :url)))
                    (should (equal (plist-get join :query) '((via "s" "matrix.org" "other")))))
                  (should (equal (car opened) "!off:s"))
                  ;; Joined room opens.
                  (puthash "@me:s" t (neoment-room-members (neoment-get-room "!geral:s")))
                  (goto-char (point-min))
                  (search-forward "geral")
                  (neoment-space-enter)
                  (should (equal (car opened) "!geral:s"))
                  ;; Keys.
                  (should (eq (keymap-lookup neoment-space-mode-map "q") 'neoment-space-quit))
                  (should (eq (keymap-lookup neoment-space-mode-map "g") 'revert-buffer))
                  (should (eq (keymap-lookup neoment-space-mode-map "l") 'neoment-toggle-rooms-list)))
              (kill-buffer buffer))))))))

;; An unjoined sub-space opens as a space after the join, even before
;; sync delivers its state.
(ert-deftest neoment-space-join-sub-space-opens-space ()
  (neoment-space-test
    (save-window-excursion
      (let (spaces rooms)
        (neoment-test-with-http
            (lambda (args)
              (cond
               ((string-search "/hierarchy" (plist-get args :url))
                (list :ok neoment-space-test-hierarchy))
               ((string-search "/join/" (plist-get args :url)) '(:ok ((room_id . "!sub:s"))))
               (t 'pending)))
          (let ((buffer (neoment-space-open "!sp:s")))
            (unwind-protect
                (progn
                  (should-not (neoment-has-room "!sub:s"))
                  (search-forward "Subespaco")
                  (cl-letf (((symbol-function 'neoment-space-open) (lambda (id) (push id spaces)))
                            ((symbol-function 'neoment-room-open) (lambda (id) (push id rooms)))
                            ((symbol-function 'read-multiple-choice)
                             (lambda (&rest _) '(?j "Join"))))
                    (neoment-space-enter))
                  (should (equal spaces '("!sub:s")))
                  (should-not rooms))
              (kill-buffer buffer))))))))

(ert-deftest neoment-space-hierarchy-error ()
  (neoment-space-test
    (save-window-excursion
      (neoment-test-with-http (lambda (_) '(:error (:status 403 :error "Forbidden")))
        (let ((buffer (neoment-space-open "!sp:s")))
          (should (equal (with-current-buffer buffer (buffer-string)) "Loading space..."))
          (kill-buffer buffer)))
      (should (neoment-test-message-p "Failed to fetch space hierarchy: Forbidden")))))

;;;; Space name

(ert-deftest neoment-space-display-name ()
  (neoment-space-test
    (let ((entry (lambda (id &rest props) (cons (cons 'room_id id) props))))
      ;; A joined space keeps its local name.
      (should (equal (neoment-space--display-name
                      "!sp:s" (list (funcall entry "!sp:s" '(name . "Other"))))
                     "Neovim Brasil"))
      ;; An unknown room takes the hierarchy name.
      (should (equal (neoment-space--display-name
                      "!abc:s" (list (funcall entry "!abc:s" '(name . "Plugins")
                                              '(canonical_alias . "#plugins:s"))))
                     "Plugins"))
      ;; An empty name falls back to the canonical alias.
      (should (equal (neoment-space--display-name
                      "!abc:s" (list (funcall entry "!abc:s" '(name . "")
                                              '(canonical_alias . "#plugins:s"))))
                     "#plugins:s"))
      ;; No usable name or alias gives the room ID.
      (should (equal (neoment-space--display-name
                      "!abc:s" (list (funcall entry "!abc:s" '(name . "")
                                              '(canonical_alias . ""))))
                     "!abc:s"))
      (should (equal (neoment-space--display-name "!abc:s" (list (funcall entry "!abc:s")))
                     "!abc:s"))
      (should (equal (neoment-space--display-name "!abc:s" nil) "!abc:s"))
      ;; Another room's entry is never used.
      (should (equal (neoment-space--display-name
                      "!abc:s" (list (funcall entry "!other:s" '(name . "Other"))))
                     "!abc:s"))
      ;; An invited room keeps its invite name.
      (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
      (should (equal (neoment-space--display-name
                      "!i:s" (list (funcall entry "!i:s" '(name . "Hier"))))
                     "inv")))))

(defun neoment-space-test--topic (space-id rooms)
  "Return the lines between `Topic:' and `Rooms:' rendering SPACE-ID with ROOMS."
  (let* ((lines (split-string (substring-no-properties
                               (neoment-space-render space-id rooms))
                              "\n"))
         (after (cdr (member "Topic:" lines))))
    (seq-take-while (lambda (l) (not (string-empty-p l))) after)))

(ert-deftest neoment-space-topic ()
  (neoment-space-test
    (let ((entry (lambda (id &rest props)
                   (append (list (cons 'room_id id) '(room_type . "m.space")
                                 '(num_joined_members . 1) '(children_state))
                           props))))
      (should-not (neoment-has-room "!abc:s"))
      ;; An unjoined space takes the topic of its own hierarchy entry.
      (should (equal (neoment-space-test--topic
                      "!abc:s" (list (funcall entry "!abc:s"
                                              '(topic . "Plugins for Neovim\n\nSecond line"))))
                     '("Plugins for Neovim" "Second line")))
      ;; No topic, an empty or blank one, or a non-string one.
      (dolist (props '(nil ((topic . "")) ((topic . " \n ")) ((topic . 42))))
        (should (equal (neoment-space-test--topic
                        "!abc:s" (list (apply entry "!abc:s" props)))
                       '("No topic"))))
      ;; Another room's entry is never used, even the first one.
      (should (equal (neoment-space-test--topic
                      "!abc:s" (list (funcall entry "!other:s" '(topic . "Other"))))
                     '("No topic")))
      ;; A joined space keeps its local topic.
      (should (equal (neoment-space-test--topic
                      "!sp:s" (list (funcall entry "!sp:s" '(topic . "Other"))))
                     '("Line one" "Line two")))
      ;; A joined space with an empty local topic shows no topic.
      (setf (neoment-room-topic (neoment-get-room "!sp:s")) "")
      (should (equal (neoment-space-test--topic
                      "!sp:s" (list (funcall entry "!sp:s" '(topic . "Other"))))
                     '("No topic"))))))

(defconst neoment-space-test-unjoined-hierarchy
  (neoment-json-decode
   "{\"rooms\":[
     {\"room_id\":\"!abc:s\",\"name\":\"Plugins\",\"room_type\":\"m.space\",
      \"avatar_url\":\"mxc://s/plug\",\"num_joined_members\":3,\"children_state\":[]}]}")
  "A /hierarchy response of the unjoined space !abc:s.")

(defmacro neoment-space-test-unjoined (result &rest body)
  "Open the unjoined space !abc:s with hierarchy RESULT and run BODY in it.
The avatar is not downloaded.  The buffer is killed afterwards."
  (declare (indent 1))
  `(neoment-space-test
     (save-window-excursion
       (neoment-test-with-http
           (lambda (args)
             (if (string-search "/hierarchy" (plist-get args :url)) ,result 'pending))
         (cl-letf (((symbol-function 'neoment-space--fetch-avatar) #'ignore))
           (let ((buffer (neoment-space-open "!abc:s")))
             (unwind-protect
                 (with-current-buffer buffer ,@body)
               (kill-buffer buffer))))))))

(ert-deftest neoment-space-unjoined-name ()
  (neoment-space-test-unjoined (list :ok neoment-space-test-unjoined-hierarchy)
    (should-not (neoment-has-room "!abc:s"))
    (should (equal (buffer-name) "*neoment-space: Plugins*"))
    (should (equal (buffer-substring-no-properties (point-min) (line-end-position 1))
                   "Plugins"))
    (let* ((opened nil)
           (neoment-on-open-attachment-function
            (lambda (file info) (setq opened (list file info)))))
      (cl-letf (((symbol-function 'neoment-media-image-file)
                 (lambda (mxc callback)
                   (should (equal mxc "mxc://s/plug"))
                   (funcall callback
                            (list :ok (neoment-test-write-image
                                       (expand-file-name "image-plug" (neoment-storage-media-dir))
                                       'webp))))))
        (neoment-space-open-avatar))
      (should (equal (plist-get (cadr opened) :filename) "Plugins.webp")))
    ;; A reload keeps the name.
    (revert-buffer)
    (should (equal (buffer-name) "*neoment-space: Plugins*"))))

(ert-deftest neoment-space-unjoined-topic ()
  (neoment-space-test-unjoined
      (list :ok (neoment-json-decode
                 "{\"rooms\":[{\"room_id\":\"!abc:s\",\"name\":\"Plugins\",
                   \"topic\":\"Plugins for Neovim\",\"room_type\":\"m.space\",
                   \"num_joined_members\":3,\"children_state\":[]}]}"))
    (should (string-search "Topic:\nPlugins for Neovim\n"
                           (buffer-substring-no-properties (point-min) (point-max))))))

(ert-deftest neoment-space-unjoined-name-taken ()
  (let ((other (get-buffer-create "*neoment-space: Plugins*")))
    (unwind-protect
        (neoment-space-test-unjoined (list :ok neoment-space-test-unjoined-hierarchy)
          (should (string-match-p "\\`\\*neoment-space: Plugins\\*<[0-9]+>\\'" (buffer-name)))
          (should (equal (buffer-name other) "*neoment-space: Plugins*")))
      (kill-buffer other))))

(ert-deftest neoment-space-unjoined-name-error ()
  (neoment-space-test-unjoined '(:error (:status 403 :error "Forbidden"))
    (should (equal (buffer-name) "*neoment-space: !abc:s*"))
    (should (equal (buffer-string) "Loading space..."))))

(ert-deftest neoment-space-unjoined-name-superseded ()
  (neoment-space-test-unjoined 'pending
    (let ((old (plist-get (car neoment-test--requests) :callback)))
      (should (string-search "/hierarchy" (plist-get (car neoment-test--requests) :url)))
      ;; A newer load supersedes the pending one.
      (revert-buffer)
      (should (= (length neoment-test--requests) 2))
      (funcall old (list :ok neoment-space-test-unjoined-hierarchy))
      (should (equal (buffer-name) "*neoment-space: !abc:s*"))
      (should (equal (buffer-string) "Loading space...")))))

;;;; Space avatar

(defun neoment-space-test--rooms-with-avatar (url)
  "Return the fixture hierarchy rooms with the root `avatar_url' set to URL."
  (let ((rooms (copy-tree (alist-get 'rooms neoment-space-test-hierarchy))))
    (when url
      (setcar rooms (cons (cons 'avatar_url url) (car rooms))))
    rooms))

(defun neoment-space-test--avatar-count ()
  "Return the number of avatars in the current buffer."
  (let ((count 0) (pos (point-min)))
    (while (setq pos (text-property-any pos (point-max) 'neoment-space-avatar t))
      (setq count (1+ count) pos (1+ pos)))
    count))

(defun neoment-space-test--lines ()
  "Return the lines of the current buffer, without the avatar line."
  (let ((pos (text-property-any (point-min) (point-max) 'neoment-space-avatar t))
        (text (buffer-substring-no-properties (point-min) (point-max))))
    (when pos
      (setq text (concat (substring text 0 (1- pos)) (substring text (1+ pos)))))
    (split-string text "\n")))

(defun neoment-space-test-layout (rooms)
  "Return the lines of the space buffer of the fixture ROOMS, without avatar.
The topic lines and the start of the tree are checked against fixed
text, so that a change to the renderer cannot hide a layout change."
  (let* ((neoment--bubble-edges (neoment-faces-bubble-edges))
         (lines (split-string (substring-no-properties (neoment-space-render "!sp:s" rooms))
                              "\n")))
    (should (equal (seq-take lines 7)
                   '("Neovim Brasil" "" "Topic:" "Line one" "Line two" "" "Rooms:")))
    (should (string-suffix-p "  sala-x (5 members)" (car (last lines))))
    lines))

(defmacro neoment-space-test-with-avatar (url graphic result &rest body)
  "Open the space buffer whose root avatar is URL and run BODY in it.
GRAPHIC is whether the frame is graphical and RESULT is what the
stubbed `neoment-media-image-file' passes to its callback.  In BODY,
`downloads' holds the downloaded mxc URLs and `images' the
`create-image' calls, newest first."
  (declare (indent 3))
  `(neoment-space-test
     (save-window-excursion
       (let ((downloads nil) (images nil)
             (rooms (neoment-space-test--rooms-with-avatar ,url)))
         (ignore downloads images)
         (neoment-test-with-http
             (lambda (args)
               (if (string-search "/hierarchy" (plist-get args :url))
                   (list :ok (list (cons 'rooms rooms)))
                 'pending))
           (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) ,graphic))
                     ((symbol-function 'neoment-media-image-file)
                      (lambda (mxc callback)
                        (push mxc downloads)
                        (funcall callback ,result)))
                     ((symbol-function 'create-image)
                      (lambda (file &rest args)
                        (push (cons file args) images)
                        (list 'image :file file))))
             (let ((buffer (neoment-space-open "!sp:s")))
               (unwind-protect
                   (with-current-buffer buffer ,@body)
                 (kill-buffer buffer)))))))))

(defun neoment-space-test--image-size (images)
  "Return the (MAX-WIDTH MAX-HEIGHT) of the newest call in IMAGES."
  (let ((args (cdar images)))
    (list (plist-get (cddr args) :max-width) (plist-get (cddr args) :max-height))))

(ert-deftest neoment-space-avatar-url ()
  (neoment-space-test
    (should (equal (neoment-space--avatar-url
                    "!sp:s" (neoment-space-test--rooms-with-avatar "mxc://s/av"))
                   "mxc://s/av"))
    (should-not (neoment-space--avatar-url "!sp:s" (neoment-space-test--rooms-with-avatar nil)))
    (setf (neoment-room-avatar-url (neoment-get-room "!sp:s")) "mxc://s/local")
    (should (equal (neoment-space--avatar-url "!sp:s" (neoment-space-test--rooms-with-avatar nil))
                   "mxc://s/local"))
    (should (equal (neoment-space--avatar-url "!sp:s" (neoment-space-test--rooms-with-avatar ""))
                   "mxc://s/local"))
    (should (equal (neoment-space--avatar-url
                    "!sp:s" (neoment-space-test--rooms-with-avatar "mxc://s/av"))
                   "mxc://s/av"))))

(ert-deftest neoment-space-show-avatar ()
  (with-temp-buffer
    (insert "Title\n\nTopic:\n")
    (setq neoment-space--avatar "mxc://s/av")
    (cl-letf (((symbol-function 'create-image)
               (lambda (file &rest args) (list 'image :file file :args args))))
      ;; A stale mxc is ignored.
      (neoment-space--show-avatar "mxc://s/old" "/tmp/old.png")
      (should (= (neoment-space-test--avatar-count) 0))
      (neoment-space--show-avatar "mxc://s/av" "/tmp/av.png")
      (goto-char (point-min))
      (forward-line 1)
      (should (get-text-property (point) 'neoment-space-avatar))
      (let* ((image (get-text-property (point) 'display))
             (args (plist-get (cdr image) :args)))
        (should (equal (plist-get (cdr image) :file) "/tmp/av.png"))
        (should (equal (plist-get (cddr args) :max-width) (* 16 (frame-char-width))))
        (should (equal (plist-get (cddr args) :max-height) (* 8 (frame-char-height)))))
      ;; A second call adds no second avatar.
      (neoment-space--show-avatar "mxc://s/av" "/tmp/av.png")
      (should (= (neoment-space-test--avatar-count) 1))
      (should (equal (neoment-space-test--lines) '("Title" "" "Topic:" ""))))
    ;; An image that cannot be created shows nothing.
    (erase-buffer)
    (insert "Title\n\n")
    (cl-letf (((symbol-function 'create-image) (lambda (&rest _) (error "Bad image"))))
      (neoment-space--show-avatar "mxc://s/av" "/tmp/av.png")
      (should (= (neoment-space-test--avatar-count) 0)))))

(ert-deftest neoment-space-reload-avatar-shown ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
    (should (equal downloads '("mxc://s/av")))
    (should (equal neoment-space--avatar "mxc://s/av"))
    (goto-char (point-min))
    (forward-line 1)
    (should (get-text-property (point) 'neoment-space-avatar))
    (should (= (neoment-space-test--avatar-count) 1))
    (should (equal (neoment-space-test--lines) (neoment-space-test-layout rooms)))))

(ert-deftest neoment-space-reload-avatar-not-mxc ()
  (neoment-space-test-with-avatar "https://evil/x.png" t '(:ok "/tmp/x.png")
    (should-not downloads)
    (should (equal (split-string (buffer-string) "\n") (neoment-space-test-layout rooms)))))

(ert-deftest neoment-space-reload-avatar-terminal ()
  (neoment-space-test-with-avatar "mxc://s/av" nil '(:ok "/tmp/av.png")
    (should-not downloads)
    (should (equal neoment-space--avatar "mxc://s/av"))
    (should (equal (split-string (buffer-string) "\n") (neoment-space-test-layout rooms)))))

;;;; Space avatar fetched when shown

(defmacro neoment-space-test-with-other-buffer (&rest body)
  "Run BODY with `other' bound to a scratch buffer, killed afterwards."
  (declare (indent 0) (debug t))
  `(let ((other (generate-new-buffer "*neoment-space-test-other*")))
     (unwind-protect (progn ,@body)
       (kill-buffer other))))

(defun neoment-space-test--render-hidden (other)
  "Render the current space buffer while the buffer OTHER is in its window.
Return the window, which still shows OTHER."
  (let ((buffer (current-buffer))
        (window (get-buffer-window (current-buffer))))
    (set-window-buffer window other)
    (with-current-buffer buffer
      (neoment-space-reload))
    window))

(ert-deftest neoment-space-mode-window-shown-hook ()
  (with-temp-buffer
    (neoment-space-mode)
    (should (local-variable-p 'window-buffer-change-functions))
    (should (memq #'neoment-space--window-shown window-buffer-change-functions))))

(ert-deftest neoment-space-window-shown-other-mode ()
  ;; A window showing a buffer in another mode fetches nothing.
  (let (fetched)
    (cl-letf (((symbol-function 'neoment-space--fetch-avatar)
               (lambda (buffer) (push buffer fetched))))
      (neoment-space-test-with-other-buffer
        (save-window-excursion
          (set-window-buffer (selected-window) other)
          (neoment-space--window-shown (selected-window))
          (should-not fetched))))))

(ert-deftest neoment-space-avatar-fetched-when-shown ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
    (setq downloads nil)
    (neoment-space-test-with-other-buffer
      (let ((window (neoment-space-test--render-hidden other)))
        ;; Nothing is downloaded while the buffer is hidden.
        (should-not downloads)
        (should (= (neoment-space-test--avatar-count) 0))
        (should (equal (split-string (buffer-string) "\n") (neoment-space-test-layout rooms)))
        ;; Shown again: the avatar is fetched and shown once.
        (set-window-buffer window (current-buffer))
        (neoment-space--window-shown window)
        (should (equal downloads '("mxc://s/av")))
        (should (= (neoment-space-test--avatar-count) 1))
        (goto-char (point-min))
        (forward-line 1)
        (should (get-text-property (point) 'neoment-space-avatar))
        (should (equal (neoment-space-test--lines) (neoment-space-test-layout rooms)))))))

(ert-deftest neoment-space-avatar-shown-again-with-avatar ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
    (should (= (neoment-space-test--avatar-count) 1))
    (neoment-space-test-with-other-buffer
      (let ((window (get-buffer-window (current-buffer))))
        (set-window-buffer window other)
        (set-window-buffer window (current-buffer))
        (neoment-space--window-shown window)
        (should (= (neoment-space-test--avatar-count) 1))
        (should (equal (neoment-space-test--lines) (neoment-space-test-layout rooms)))))))

(ert-deftest neoment-space-avatar-shown-again-terminal ()
  (neoment-space-test-with-avatar "mxc://s/av" nil '(:ok "/tmp/av.png")
    (setq downloads nil)
    (neoment-space-test-with-other-buffer
      (let ((window (neoment-space-test--render-hidden other)))
        (set-window-buffer window (current-buffer))
        (neoment-space--window-shown window)
        (should-not downloads)
        (should (= (neoment-space-test--avatar-count) 0))
        (should (equal (split-string (buffer-string) "\n") (neoment-space-test-layout rooms)))))))

(ert-deftest neoment-space-reload-avatar-error ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:error (:status 404 :error "Not found"))
    (should (equal downloads '("mxc://s/av")))
    (should (equal (split-string (buffer-string) "\n") (neoment-space-test-layout rooms)))))

(ert-deftest neoment-space-reload-keeps-point-and-one-avatar ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
    (goto-char (point-min))
    (search-forward "sala-x")
    (let ((item (get-text-property (line-beginning-position) 'neoment-space-item)))
      (should (equal (plist-get item :room-id) "!x:s"))
      (dotimes (_ 2)
        (revert-buffer)
        (should (= (neoment-space-test--avatar-count) 1))
        (should (equal (get-text-property (line-beginning-position) 'neoment-space-item)
                       item))))))

(ert-deftest neoment-space-open-avatar ()
  (neoment-space-test-with-avatar "mxc://s/av" nil nil
    (let* ((opened nil)
           (neoment-on-open-attachment-function
            (lambda (file info) (setq opened (list file info)))))
      (cl-letf (((symbol-function 'neoment-media-image-file)
                 (lambda (mxc callback)
                   (should (equal mxc "mxc://s/av"))
                   (funcall callback
                            (list :ok (neoment-test-write-image
                                       (expand-file-name "image-av" (neoment-storage-media-dir))
                                       'webp))))))
        (neoment-space-open-avatar))
      (should (string-match-p "\\`Neovim_Brasil-[0-9a-f]\\{32\\}\\.webp\\'"
                              (file-name-nondirectory (car opened))))
      (should (equal (plist-get (cadr opened) :filename) "Neovim_Brasil.webp"))
      (should (equal (plist-get (cadr opened) :mimetype) "image/webp"))
      (should (eq (plist-get (cadr opened) :origin) 'avatar))
      (should (eq (plist-get (cadr opened) :type) 'image))
      (should (equal (plist-get (cadr opened) :mxc-url) "mxc://s/av"))
      (cl-letf (((symbol-function 'neoment-media-image-file)
                 (lambda (_mxc callback)
                   (funcall callback '(:error (:status 500 :error "boom"))))))
        (neoment-space-open-avatar))
      (should (neoment-test-message-p "Error fetching attachment: boom"))))
  (neoment-space-test-with-avatar nil t nil
    (neoment-space-open-avatar)
    (should (neoment-test-message-p "No avatar image to open")))
  (should (eq (keymap-lookup neoment-space-mode-map "o") 'neoment-space-open-avatar)))

(ert-deftest neoment-space-toggle-avatar-zoom ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
    (let ((window (get-buffer-window (current-buffer)))
          (small (list (* 16 (frame-char-width)) (* 8 (frame-char-height)))))
      (goto-char (point-min))
      (search-forward "sala-x")
      (let ((item (get-text-property (line-beginning-position) 'neoment-space-item))
            (large (list (window-body-width window t)
                         (- (window-body-height window t)
                            (* 3 (frame-char-height (window-frame window)))))))
        (should (equal (neoment-space-test--image-size images) small))
        ;; Zoom in, reload (the zoom survives it), zoom out.
        (dolist (step (list (cons #'neoment-space-toggle-avatar-zoom large)
                            (cons #'revert-buffer large)
                            (cons #'neoment-space-toggle-avatar-zoom small)))
          (funcall (car step))
          (should (equal (neoment-space-test--image-size images) (cdr step)))
          (should (= (neoment-space-test--avatar-count) 1))
          (should (equal (neoment-space-test--lines) (neoment-space-test-layout rooms)))
          (should (equal (get-text-property (line-beginning-position) 'neoment-space-item)
                         item))))))
  (neoment-space-test-with-avatar "mxc://s/av" nil '(:ok "/tmp/av.png")
    (neoment-space-toggle-avatar-zoom)
    (should (neoment-test-message-p "No avatar image to zoom")))
  (should (eq (keymap-lookup neoment-space-mode-map "z") 'neoment-space-toggle-avatar-zoom)))

;;;; Space avatar: late callbacks, point and fallbacks

(defmacro neoment-space-test-deferred (url &rest body)
  "Run BODY with the root avatar URL and deferred avatar downloads.
The frame is graphical.  BODY opens the space buffer itself.  In BODY,
`rooms' is the hierarchy returned by the next request (it may be set
to change later reloads), `downloads' holds (MXC . CALLBACK) pairs of
the pending avatar downloads, newest first, and `images' the
`create-image' calls."
  (declare (indent 1))
  `(neoment-space-test
     (save-window-excursion
       (let ((downloads nil) (images nil)
             (rooms (neoment-space-test--rooms-with-avatar ,url)))
         (ignore downloads images)
         (neoment-test-with-http
             (lambda (args)
               (if (string-search "/hierarchy" (plist-get args :url))
                   (list :ok (list (cons 'rooms rooms)))
                 'pending))
           (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                     ((symbol-function 'neoment-media-image-file)
                      (lambda (mxc callback) (push (cons mxc callback) downloads)))
                     ((symbol-function 'create-image)
                      (lambda (file &rest args)
                        (push (cons file args) images)
                        (list 'image :file file))))
             ,@body))))))

(defun neoment-space-test--avatar-file ()
  "Return the file of the avatar image shown in the current buffer."
  (plist-get (cdr (get-text-property (neoment-space--avatar-pos) 'display)) :file))

(ert-deftest neoment-space-avatar-late-callback-after-kill ()
  (neoment-space-test-deferred "mxc://s/av"
    (let ((buffer (neoment-space-open "!sp:s")))
      (should (equal (mapcar #'car downloads) '("mxc://s/av")))
      (kill-buffer buffer)
      ;; The download finishes after the buffer is gone: no error, no image.
      (funcall (cdar downloads) '(:ok "/tmp/av.png"))
      (should-not images))))

(ert-deftest neoment-space-avatar-late-callback-after-url-change ()
  (neoment-space-test-deferred "mxc://s/old"
    (let ((buffer (neoment-space-open "!sp:s")))
      (unwind-protect
          (with-current-buffer buffer
            (setq rooms (neoment-space-test--rooms-with-avatar "mxc://s/new"))
            (revert-buffer)
            (should (equal neoment-space--avatar "mxc://s/new"))
            (should (equal (mapcar #'car downloads) '("mxc://s/new" "mxc://s/old")))
            (let ((old (cdr (assoc "mxc://s/old" downloads)))
                  (new (cdr (assoc "mxc://s/new" downloads))))
              ;; The download of the old URL is dropped.
              (funcall old '(:ok "/tmp/old.png"))
              (should (= (neoment-space-test--avatar-count) 0))
              (funcall new '(:ok "/tmp/new.png"))
              (should (= (neoment-space-test--avatar-count) 1))
              (should (equal (neoment-space-test--avatar-file) "/tmp/new.png"))
              ;; Even after the new image is shown.
              (funcall old '(:ok "/tmp/old.png"))
              (should (= (neoment-space-test--avatar-count) 1))
              (should (equal (neoment-space-test--avatar-file) "/tmp/new.png"))
              (should (equal (neoment-space-test--lines) (neoment-space-test-layout rooms)))))
        (kill-buffer buffer)))))

(ert-deftest neoment-space-reload-point-on-title ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
    (goto-char (point-min))
    (end-of-line)
    (revert-buffer)
    (should (= (line-number-at-pos) 1))
    (should (= (neoment-space-test--avatar-count) 1))))

(ert-deftest neoment-space-reload-point-on-avatar-line ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
    (dolist (move (list #'ignore #'end-of-line))
      (goto-char (neoment-space--avatar-pos))
      (funcall move)
      (revert-buffer)
      ;; Point stays next to the avatar: the empty line right below it,
      ;; never the title.
      (should (= (neoment-space-test--avatar-count) 1))
      (should (= (line-number-at-pos) 3))
      (should (= (line-beginning-position) (1+ (1+ (neoment-space--avatar-pos)))))
      (should (looking-at-p "$")))))

(ert-deftest neoment-space-toggle-avatar-zoom-keeps-point ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
    (goto-char (neoment-space--avatar-pos))
    (end-of-line)
    (let ((pos (point)))
      (neoment-space-toggle-avatar-zoom)
      (should neoment-space--avatar-zoomed)
      (should (= (point) pos))
      (should (= (neoment-space-test--avatar-count) 1)))))

(ert-deftest neoment-space-toggle-avatar-zoom-image-fails ()
  (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
    (let ((display (get-text-property (neoment-space--avatar-pos) 'display))
          (lines (neoment-space-test--lines)))
      (cl-letf (((symbol-function 'create-image) (lambda (&rest _) (error "File gone"))))
        (neoment-space-toggle-avatar-zoom))
      (should (neoment-test-message-p "Cannot zoom the avatar image"))
      (should-not neoment-space--avatar-zoomed)
      (should (= (neoment-space-test--avatar-count) 1))
      (should (equal (get-text-property (neoment-space--avatar-pos) 'display) display))
      (should (equal (neoment-space-test--lines) lines)))))

(ert-deftest neoment-space-reload-local-avatar-fallback ()
  (neoment-space-test-deferred nil
    (setf (neoment-room-avatar-url (neoment-get-room "!sp:s")) "mxc://s/local")
    (let ((buffer (neoment-space-open "!sp:s")))
      (unwind-protect
          (with-current-buffer buffer
            (should (equal (mapcar #'car downloads) '("mxc://s/local")))
            (funcall (cdar downloads) '(:ok "/tmp/local.png"))
            (should (= (neoment-space-test--avatar-count) 1))
            (should (equal (neoment-space-test--avatar-file) "/tmp/local.png")))
        (kill-buffer buffer)))))

(ert-deftest neoment-space-avatar-non-mxc-root-falls-back-to-local ()
  (neoment-space-test-deferred "https://evil/x.png"
    (setf (neoment-room-avatar-url (neoment-get-room "!sp:s")) "mxc://s/local")
    (should (equal (neoment-space--avatar-url "!sp:s" rooms) "mxc://s/local"))
    (let ((buffer (neoment-space-open "!sp:s")))
      (unwind-protect
          (with-current-buffer buffer
            (should (equal neoment-space--avatar "mxc://s/local"))
            (should (equal (mapcar #'car downloads) '("mxc://s/local")))
            (funcall (cdar downloads) '(:ok "/tmp/local.png"))
            (should (= (neoment-space-test--avatar-count) 1)))
        (kill-buffer buffer)))))

;;;; Managing the rooms of a space

(defvar neoment-space-test--rooms-response nil
  "The /hierarchy response of `neoment-space-test-buffer', or nil for the fixture.")

(defun neoment-space-test--hierarchy-with (child json)
  "Return the fixture hierarchy whose root lists CHILD with content JSON."
  (let* ((hierarchy (copy-tree neoment-space-test-hierarchy))
         (root (car (alist-get 'rooms hierarchy)))
         (entry (seq-find (lambda (c) (equal (alist-get 'state_key c) child))
                          (alist-get 'children_state root))))
    (setf (alist-get 'content entry) (neoment-json-decode json))
    hierarchy))

(defmacro neoment-space-test-buffer (handler &rest body)
  "Open the space buffer of !sp:s and run BODY in it.
The /hierarchy request gets `neoment-space-test--rooms-response' (the
fixture when nil); HANDLER answers the other requests."
  (declare (indent 1))
  `(neoment-space-test
     (save-window-excursion
       (let ((handler ,handler)
             (response (or neoment-space-test--rooms-response neoment-space-test-hierarchy)))
         (neoment-test-with-http
             (lambda (args)
               (if (string-search "/hierarchy" (plist-get args :url))
                   (list :ok response)
                 (funcall handler args)))
           (let ((buffer (neoment-space-open "!sp:s")))
             (unwind-protect (with-current-buffer buffer ,@body)
               (kill-buffer buffer))))))))

(defun neoment-space-test-state-handler (&optional result)
  "Return a handler answering `m.space.child' requests with RESULT.
RESULT defaults to success with event id $e; other requests stay
unanswered."
  (lambda (args)
    (if (string-search "/state/m.space.child/" (plist-get args :url))
        (or result '(:ok ((event_id . "$e"))))
      'pending)))

(defun neoment-space-test-child-requests ()
  "Return the captured `m.space.child' requests."
  (seq-filter (lambda (r) (string-search "/state/m.space.child/" (plist-get r :url)))
              neoment-test--requests))

(defun neoment-space-test-hierarchy-count ()
  "Return the number of captured /hierarchy requests."
  (seq-count (lambda (r) (string-search "/hierarchy" (plist-get r :url)))
             neoment-test--requests))

(defun neoment-space-test-body (request)
  "Return the JSON body of REQUEST as a string."
  (neoment-json-encode (plist-get request :json)))

(defun neoment-space-test-goto (text)
  "Move point to the start of the buffer line containing TEXT."
  (goto-char (point-min))
  (search-forward text)
  (forward-line 0))

(defun neoment-space-test-deny ()
  "Make the user unable to manage the children of !sp:s."
  (setf (neoment-room-power-levels (neoment-get-room "!sp:s"))
        (neoment-power-levels-from-content
         (neoment-json-decode "{\"users\": {\"@me:s\": 0}}"))))

(defmacro neoment-space-test-no-prompt (&rest body)
  "Run BODY failing the test if a picker or a confirmation opens."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'read-multiple-choice)
              (lambda (&rest _) (ert-fail "Unexpected confirmation")))
             ((symbol-function 'neoment-rooms-pick)
              (lambda (&rest _) (ert-fail "Unexpected picker"))))
     ,@body))

(ert-deftest neoment-space-api-send-state ()
  (neoment-space-test
    (let (result)
      (neoment-test-with-http (lambda (_) '(:ok ((event_id . "$ev"))))
        (neoment-api-send-state "!sp:s" "m.space.child" "!r:s" nil
                                (lambda (r) (setq result r)))
        (let ((request (car neoment-test--requests)))
          (should (eq (plist-get request :method) 'put))
          (should (string-suffix-p
                   "/_matrix/client/v3/rooms/%21sp%3As/state/m.space.child/%21r%3As"
                   (plist-get request :url)))
          (should (equal (neoment-space-test-body request) "{}")))
        (should (equal result '(:ok "$ev"))))
      (neoment-test-with-http (lambda (_) '(:error (:status 403 :error "Forbidden")))
        (neoment-api-send-state "!sp:s" "m.space.child" "!r:s" '((via "s"))
                                (lambda (r) (setq result r)))
        (should (equal (neoment-space-test-body (car neoment-test--requests))
                       "{\"via\":[\"s\"]}"))
        (should (equal result '(:error (:status 403 :error "Forbidden"))))))))

(ert-deftest neoment-space-tree-parents-and-content ()
  (neoment-space-test
    (let ((items (mapcar (lambda (line) (get-text-property 0 'neoment-space-item line))
                         (neoment-space--tree "!sp:s" (alist-get 'rooms neoment-space-test-hierarchy)))))
      (cl-flet ((item (id) (seq-find (lambda (i) (equal (plist-get i :room-id) id)) items)))
        (should (equal (plist-get (item "!geral:s") :parent) "!sp:s"))
        (should (equal (plist-get (item "!geral:s") :content) '((via "s"))))
        (should (equal (plist-get (item "!x:s") :parent) "!sub:s"))
        (should (equal (plist-get (item "!sub:s") :parent) "!sp:s"))
        (should-not (plist-get (item "!sp:s") :parent))
        (should-not (plist-get (item "!sp:s") :content))))))

(ert-deftest neoment-space-open-fetches-unknown-power-levels ()
  (neoment-space-test-buffer (lambda (_) 'pending)
    (should (seq-find (lambda (url) (string-search "/state/m.room.power_levels/" url))
                      (neoment-test-request-urls)))))

(ert-deftest neoment-space-open-skips-known-power-levels ()
  (let ((neoment-space-test--rooms-response nil))
    (neoment-space-test
      (save-window-excursion
        (let ((space (neoment-get-room "!sp:s")))
          (setf (neoment-room-power-levels space) (neoment-power-levels-from-content nil)
                (neoment-room-creators-known space) t))
        (neoment-test-with-http (lambda (args)
                                  (if (string-search "/hierarchy" (plist-get args :url))
                                      (list :ok neoment-space-test-hierarchy)
                                    'pending))
          (let ((buffer (neoment-space-open "!sp:s")))
            (unwind-protect
                (with-current-buffer buffer
                  (neoment-space-reload)
                  (should (= (neoment-space-test-hierarchy-count) 2))
                  (should-not (seq-find (lambda (url) (string-search "/state/m.room." url))
                                        (neoment-test-request-urls))))
              (kill-buffer buffer))))))))

;;;;; Add (a)

(defun neoment-space-test-member-room (id name &rest props)
  "Make the joined room ID named NAME; PROPS may hold :direct and :space."
  (let ((room (neoment-get-room id)))
    (setf (neoment-room-name room) name
          (neoment-room-is-direct room) (plist-get props :direct))
    (puthash "@me:s" t (neoment-room-members room))
    (when (plist-get props :space)
      (neoment-room-add-space-child room "!inner:s"))
    room))

(ert-deftest neoment-space-add-candidates ()
  (neoment-space-test
    (let ((rooms (alist-get 'rooms neoment-space-test-hierarchy)))
      (neoment-space-test-member-room "!geral:s" "geral")
      (neoment-space-test-member-room "!r:s" "dev")
      (neoment-space-test-member-room "!other:s" "Other" :space t)
      (neoment-space-test-member-room "!dm:s" "Alice" :direct t)
      ;; A local child missing from the hierarchy, as an older cache
      ;; may hold, can be added again.
      (neoment-space-test-member-room "!stale:s" "stale")
      (neoment-room-add-space-child (neoment-get-room "!sp:s") "!stale:s")
      (let ((candidates (neoment-space--add-candidates "!sp:s" rooms)))
        (should (member "!r:s" candidates))
        (should (member "!other:s" candidates))
        (should (member "!dm:s" candidates))
        (should (member "!stale:s" candidates))
        (should-not (member "!geral:s" candidates))
        (should-not (member "!sp:s" candidates))))))

(ert-deftest neoment-space-add-candidates-exclude-ancestors ()
  ;; !sp:s is in !mid:s, itself in !top:s: adding either to !sp:s would
  ;; make a cycle.  A cycle already there (!loop:s and !top:s) ends.
  (neoment-space-test
    (let ((rooms (alist-get 'rooms neoment-space-test-hierarchy))
          (top (neoment-space-test-member-room "!top:s" "Top"))
          (mid (neoment-space-test-member-room "!mid:s" "Mid"))
          (loop (neoment-space-test-member-room "!loop:s" "Loop"))
          (side (neoment-space-test-member-room "!side:s" "Side")))
      (neoment-room-add-space-child top "!mid:s")
      (neoment-room-add-space-child mid "!sp:s")
      (neoment-room-add-space-child top "!loop:s")
      (neoment-room-add-space-child loop "!top:s")
      (neoment-room-add-space-child side "!other-room:s")
      (let ((candidates (neoment-space--add-candidates "!sp:s" rooms)))
        (should-not (member "!top:s" candidates))
        (should-not (member "!mid:s" candidates))
        (should-not (member "!loop:s" candidates))
        (should (member "!side:s" candidates)))
      (should (equal (sort (neoment-space--ancestors "!sp:s") #'string<)
                     '("!loop:s" "!mid:s" "!top:s"))))))

(ert-deftest neoment-space-add-no-candidates ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-member-room "!geral:s" "geral")
    (neoment-space-test-no-prompt
      (neoment-space-add-room))
    (should (neoment-test-message-p "No rooms to add to this space"))
    (should-not (neoment-space-test-child-requests))))

(ert-deftest neoment-space-add-room-added ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-member-room "!r:s" "dev")
    (let (picked)
      (cl-letf (((symbol-function 'neoment-rooms-pick)
                 (lambda (ids prompt callback &rest _)
                   (setq picked (list ids prompt))
                   (funcall callback "!r:s"))))
        (neoment-space-add-room))
      (should (equal picked '(("!r:s") "Add room to space:"))))
    (let ((request (car (neoment-space-test-child-requests))))
      (should (eq (plist-get request :method) 'put))
      (should (string-suffix-p "/rooms/%21sp%3As/state/m.space.child/%21r%3As"
                               (plist-get request :url)))
      (should (equal (neoment-space-test-body request) "{\"via\":[\"s\"]}")))
    (should (neoment-test-message-p "Added dev to Neovim Brasil"))
    (should (= (neoment-space-test-hierarchy-count) 2))))

(ert-deftest neoment-space-add-room-server-refuses ()
  (neoment-space-test-buffer
      (neoment-space-test-state-handler '(:error (:status 403 :error "Forbidden")))
    (neoment-space-test-member-room "!r:s" "dev")
    (cl-letf (((symbol-function 'neoment-rooms-pick)
               (lambda (_ids _prompt callback &rest _) (funcall callback "!r:s"))))
      (neoment-space-add-room))
    (should (neoment-test-message-p "Error adding room to space: Forbidden"))
    (should (= (neoment-space-test-hierarchy-count) 1))))

(ert-deftest neoment-space-add-room-no-permission ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-member-room "!r:s" "dev")
    (neoment-space-test-deny)
    (neoment-space-test-no-prompt
      (neoment-space-add-room))
    (should (neoment-test-message-p
             "You do not have permission to manage rooms in this space"))
    (should-not (neoment-space-test-child-requests))))

;;;;; Create (c r)

(defmacro neoment-space-test-create-answers (join &rest body)
  "Run BODY answering the create room questions: room dev, JOIN, nobody invited.
The room is not encrypted.
JOIN is the key of the join choice (`?i' or `?s')."
  (declare (indent 1))
  `(let ((strings (list "dev" "")))
     (cl-letf (((symbol-function 'read-string) (lambda (&rest _) (pop strings)))
               ((symbol-function 'read-multiple-choice)
                (lambda (_prompt choices &rest _) (assq ,join choices)))
               ((symbol-function 'completing-read) (lambda (&rest _) "no"))
               ((symbol-function 'completing-read-multiple) (lambda (&rest _) nil)))
       ,@body)))

(defun neoment-space-test-create-handler (create &optional child capabilities)
  "Return a handler answering `createRoom' with CREATE.
CHILD answers `m.space.child' requests (success by default) and
CAPABILITIES the capabilities request; other requests stay unanswered."
  (lambda (args)
    (let ((url (plist-get args :url)))
      (cond ((string-search "/createRoom" url) create)
            ((string-search "/state/m.space.child/" url)
             (or child '(:ok ((event_id . "$e")))))
            ((and capabilities (string-search "/capabilities" url)) capabilities)
            (t 'pending)))))

(defun neoment-space-test-create-requests ()
  "Return the captured `createRoom' requests."
  (seq-filter (lambda (r) (string-search "/createRoom" (plist-get r :url)))
              neoment-test--requests))

(defmacro neoment-space-test-capture-open (&rest body)
  "Run BODY recording the rooms opened in `opened', newest first."
  (declare (indent 0))
  `(let ((opened nil))
     (cl-letf (((symbol-function 'neoment-rooms-open-room)
                (lambda (id &rest _) (push id opened))))
       ,@body)))

(ert-deftest neoment-space-create-room-no-permission ()
  (neoment-space-test-buffer (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
    (neoment-space-test-deny)
    (cl-letf (((symbol-function 'read-string)
               (lambda (&rest _) (ert-fail "Unexpected prompt"))))
      (neoment-space-test-no-prompt
        (neoment-space-create-room)))
    (should (neoment-test-message-p
             "You do not have permission to manage rooms in this space"))
    (should-not (neoment-space-test-create-requests))
    (should-not (neoment-space-test-child-requests))))

(ert-deftest neoment-space-create-room-not-member ()
  (neoment-space-test-buffer (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
    (remhash "@me:s" (neoment-room-members (neoment-get-room "!sp:s")))
    (cl-letf (((symbol-function 'read-string)
               (lambda (&rest _) (ert-fail "Unexpected prompt"))))
      (neoment-space-test-no-prompt
        (neoment-space-create-room)))
    (should (neoment-test-message-p "Join this space to create a room in it"))
    (should-not (neoment-space-test-create-requests))
    (should-not (neoment-space-test-child-requests))))

(ert-deftest neoment-space-create-room-unjoined-preview ()
  (neoment-space-test-unjoined '(:ok ((rooms . [])))
    ;; Power levels are unknown here, so only membership stops it.
    (should-not (neoment-has-room "!abc:s"))
    (setq neoment-test--requests nil)
    (cl-letf (((symbol-function 'read-string)
               (lambda (&rest _) (ert-fail "Unexpected prompt"))))
      (neoment-space-test-no-prompt
        (neoment-space-create-room)))
    (should (neoment-test-message-p "Join this space to create a room in it"))
    (should-not (neoment-test-message-p
                 "You do not have permission to manage rooms in this space"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-space-create-room-child-added ()
  (neoment-space-test-buffer (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
    (let ((refreshes 0))
      (neoment-space-test-capture-open
        (cl-letf (((symbol-function 'neoment-rooms-schedule-refresh)
                   (lambda () (cl-incf refreshes))))
          (neoment-space-test-create-answers ?i
            (neoment-space-create-room)))
        (should (equal opened '("!new:s"))))
      (should (= refreshes 1)))
    (let ((request (car (neoment-space-test-child-requests))))
      (should (eq (plist-get request :method) 'put))
      (should (string-suffix-p "/rooms/%21sp%3As/state/m.space.child/%21new%3As"
                               (plist-get request :url)))
      (should (equal (neoment-space-test-body request) "{\"via\":[\"s\"]}")))
    (should (member "!new:s" (neoment-room-space-rooms (neoment-get-room "!sp:s"))))
    (should (neoment-test-message-p "Created dev in Neovim Brasil"))
    (should (= (neoment-space-test-hierarchy-count) 2))))

(ert-deftest neoment-space-create-room-invite-by-name ()
  ;; The invitee found by name in the user directory is invited, and the
  ;; room is still added to the space.
  (neoment-space-test-buffer
      (let ((create (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))))
        (lambda (args)
          (if (string-search "/user_directory/search" (plist-get args :url))
              '(:ok ((limited . :false)
                     (results ((user_id . "@bob:s") (display_name . "Bob")))))
            (funcall create args))))
    (let ((strings (list "dev" ""))
          (invites (list '("bob") '("@bob:s")))
          ;; The encryption question, then the results.
          (picks (list "no" "@bob:s")))
      (neoment-space-test-capture-open
        (cl-letf (((symbol-function 'read-string) (lambda (&rest _) (pop strings)))
                  ((symbol-function 'read-multiple-choice)
                   (lambda (_prompt choices &rest _) (assq ?i choices)))
                  ((symbol-function 'completing-read-multiple)
                   (lambda (&rest _) (pop invites)))
                  ((symbol-function 'completing-read)
                   (lambda (&rest _) (pop picks)))
                  ((symbol-function 'neoment--defer)
                   (lambda (fn &rest args) (apply fn args))))
          (neoment-space-create-room))
        (should (equal opened '("!new:s"))))
      (should-not invites)
      (should-not picks))
    (should (neoment-test-requests-to "/user_directory/search"))
    (let ((create (car (neoment-space-test-create-requests))))
      (should create)
      (should (equal (alist-get 'invite (plist-get create :json)) ["@bob:s"])))
    (let ((request (car (neoment-space-test-child-requests))))
      (should request)
      (should (eq (plist-get request :method) 'put))
      (should (string-suffix-p "/rooms/%21sp%3As/state/m.space.child/%21new%3As"
                               (plist-get request :url))))
    (should (neoment-test-message-p "Created dev in Neovim Brasil"))))

(ert-deftest neoment-space-create-room-child-refused ()
  (neoment-space-test-buffer
      (neoment-space-test-create-handler '(:ok ((room_id . "!new:s")))
                                         '(:error (:status 403 :error "Forbidden")))
    (neoment-space-test-capture-open
      (neoment-space-test-create-answers ?i
        (neoment-space-create-room))
      (should (equal opened '("!new:s"))))
    (should (neoment-test-message-p
             "Created dev, but could not add it to Neovim Brasil: Forbidden"))
    (should-not (member "!new:s" (neoment-room-space-rooms (neoment-get-room "!sp:s"))))
    (should (= (neoment-space-test-hierarchy-count) 1))))

(ert-deftest neoment-space-create-room-child-added-minibuffer-busy ()
  (neoment-space-test-buffer (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
    (let ((window (selected-window)))
      (neoment-space-test-capture-open
        (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window)))
          (neoment-space-test-create-answers ?i
            (neoment-space-create-room)))
        (should-not opened))
      (should (eq (selected-window) window)))
    (should (member "!new:s" (neoment-room-space-rooms (neoment-get-room "!sp:s"))))
    (should (neoment-test-message-p "Created dev in Neovim Brasil"))
    (should (neoment-test-message-p
             "dev not opened: minibuffer is busy; open it from the room list"))
    (should (= (neoment-space-test-hierarchy-count) 2))))

(ert-deftest neoment-space-create-room-child-refused-minibuffer-busy ()
  (neoment-space-test-buffer
      (neoment-space-test-create-handler '(:ok ((room_id . "!new:s")))
                                         '(:error (:status 403 :error "Forbidden")))
    (let ((window (selected-window)))
      (neoment-space-test-capture-open
        (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window)))
          (neoment-space-test-create-answers ?i
            (neoment-space-create-room)))
        (should-not opened))
      (should (eq (selected-window) window)))
    (should (neoment-test-message-p
             "Created dev, but could not add it to Neovim Brasil: Forbidden"))
    (should (neoment-test-message-p
             "dev not opened: minibuffer is busy; open it from the room list"))))

(ert-deftest neoment-space-create-room-creation-fails ()
  (neoment-space-test-buffer
      (neoment-space-test-create-handler '(:error (:status 400 :error "Bad name")))
    (neoment-space-test-capture-open
      (neoment-space-test-create-answers ?i
        (neoment-space-create-room))
      (should-not opened))
    (should (neoment-test-message-p "Failed to create room: Bad name"))
    (should-not (neoment-space-test-child-requests))))

(ert-deftest neoment-space-create-room-parent ()
  (neoment-space-test-buffer (neoment-space-test-create-handler 'pending)
    (neoment-space-test-create-answers ?i
      (neoment-space-create-room))
    (should (equal (neoment-space-test-body (car (neoment-space-test-create-requests)))
                   (concat "{\"name\":\"dev\",\"preset\":\"private_chat\","
                           "\"initial_state\":[{\"type\":\"m.space.parent\",\"state_key\":\"!sp:s\","
                           "\"content\":{\"via\":[\"s\"],\"canonical\":true}}]}")))
    (should-not (seq-find (lambda (url) (string-search "/capabilities" url))
                          (neoment-test-request-urls)))))

(ert-deftest neoment-space-create-room-space-members ()
  (neoment-space-test-buffer
      (neoment-space-test-create-handler
       'pending nil
       (list :ok (neoment-json-decode
                  "{\"capabilities\": {\"m.room_versions\": {\"default\": \"10\", \"available\": {\"10\": \"stable\"}}}}")))
    (neoment-space-test-create-answers ?s
      (neoment-space-create-room))
    (let* ((urls (neoment-test-request-urls))
           (capabilities (seq-position urls "/capabilities"
                                       (lambda (url fragment) (string-search fragment url))))
           (create (seq-position urls "/createRoom"
                                 (lambda (url fragment) (string-search fragment url)))))
      (should capabilities)
      (should create)
      (should (< capabilities create)))
    (should (equal (neoment-space-test-body (car (neoment-space-test-create-requests)))
                   (concat "{\"name\":\"dev\",\"preset\":\"private_chat\","
                           "\"initial_state\":[{\"type\":\"m.space.parent\",\"state_key\":\"!sp:s\","
                           "\"content\":{\"via\":[\"s\"],\"canonical\":true}},"
                           "{\"type\":\"m.room.join_rules\",\"state_key\":\"\","
                           "\"content\":{\"join_rule\":\"restricted\",\"allow\":"
                           "[{\"type\":\"m.room_membership\",\"room_id\":\"!sp:s\"}]}}]}")))))

(ert-deftest neoment-space-create-room-key-on-child-line ()
  (neoment-space-test-buffer (neoment-space-test-create-handler 'pending)
    (neoment-space-test-goto "geral (80")
    (should (eq (keymap-lookup neoment-space-mode-map "c r") 'neoment-space-create-room))
    (neoment-space-test-create-answers ?i
      (call-interactively (keymap-lookup neoment-space-mode-map "c r")))
    (let ((state (alist-get 'initial_state
                            (plist-get (car (neoment-space-test-create-requests)) :json))))
      (should (equal (alist-get 'state_key (aref state 0)) "!sp:s")))))

;;;;; Remove (d)

(defmacro neoment-space-test-confirm (answer &rest body)
  "Run BODY answering confirmations with ANSWER; bind `prompts' to them."
  (declare (indent 1))
  `(let ((prompts nil))
     (cl-letf (((symbol-function 'read-multiple-choice)
                (lambda (prompt choices &rest _)
                  (push prompt prompts)
                  (should (equal choices '((?r "Remove") (?c "Cancel"))))
                  (assq ,answer choices))))
       ,@body)))

(ert-deftest neoment-space-remove-direct-child ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-room-add-space-child (neoment-get-room "!sp:s") "!geral:s")
    (neoment-space-test-goto "geral (80")
    (let ((refreshes 0))
      (cl-letf (((symbol-function 'neoment-rooms-schedule-refresh)
                 (lambda () (cl-incf refreshes))))
        (neoment-space-test-confirm ?r
          (neoment-space-remove-room)
          (should (equal prompts '("Remove geral from Neovim Brasil?")))))
      (should (= refreshes 1)))
    (let ((request (car (neoment-space-test-child-requests))))
      (should (eq (plist-get request :method) 'put))
      (should (string-suffix-p "/rooms/%21sp%3As/state/m.space.child/%21geral%3As"
                               (plist-get request :url)))
      (should (equal (neoment-space-test-body request) "{}")))
    (should (neoment-test-message-p "Removed geral from Neovim Brasil"))
    (should-not (member "!geral:s" (neoment-room-space-rooms (neoment-get-room "!sp:s"))))
    (should (= (neoment-space-test-hierarchy-count) 2))))

(ert-deftest neoment-space-remove-nested-child ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-goto "sala-x")
    (neoment-space-test-confirm ?r
      (neoment-space-remove-room)
      (should (equal prompts '("Remove sala-x from Subespaco?"))))
    (should (string-suffix-p "/rooms/%21sub%3As/state/m.space.child/%21x%3As"
                             (plist-get (car (neoment-space-test-child-requests)) :url)))
    (should (neoment-test-message-p "Removed sala-x from Subespaco"))))

(ert-deftest neoment-space-remove-cancelled ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-goto "geral (80")
    (neoment-space-test-confirm ?c
      (neoment-space-remove-room))
    (should-not (neoment-space-test-child-requests))))

(ert-deftest neoment-space-remove-root-and-non-item ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-no-prompt
      (neoment-space-test-goto "Neovim Brasil (120")
      (neoment-space-remove-room)
      (should (neoment-test-message-p "The space itself cannot be removed"))
      (goto-char (point-min))
      (neoment-space-remove-room)
      (should (neoment-test-message-p "No room or space under the cursor")))
    (should-not (neoment-space-test-child-requests))))

(ert-deftest neoment-space-remove-no-permission ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-deny)
    (neoment-space-test-goto "geral (80")
    (neoment-space-test-no-prompt
      (neoment-space-remove-room))
    (should (neoment-test-message-p
             "You do not have permission to manage rooms in this space"))
    (should-not (neoment-space-test-child-requests))))

(ert-deftest neoment-space-remove-server-refuses ()
  (neoment-space-test-buffer
      (neoment-space-test-state-handler '(:error (:status 403 :error "Forbidden")))
    (neoment-room-add-space-child (neoment-get-room "!sp:s") "!geral:s")
    (neoment-space-test-goto "geral (80")
    (neoment-space-test-confirm ?r
      (neoment-space-remove-room))
    (should (neoment-test-message-p "Error removing room from space: Forbidden"))
    (should (member "!geral:s" (neoment-room-space-rooms (neoment-get-room "!sp:s"))))
    (should (= (neoment-space-test-hierarchy-count) 1))))

(defun neoment-space-test--remove-from-response (parent child)
  "Return a state handler that drops CHILD from PARENT in the response.
The response is `neoment-space-test--rooms-response', so the reload
after the removal shows the tree without CHILD under PARENT."
  (lambda (args)
    (if (string-search "/state/m.space.child/" (plist-get args :url))
        (let ((entry (seq-find (lambda (r) (equal (alist-get 'room_id r) parent))
                               (alist-get 'rooms neoment-space-test--rooms-response))))
          (setf (alist-get 'children_state entry)
                (seq-remove (lambda (c) (equal (alist-get 'state_key c) child))
                            (alist-get 'children_state entry)))
          '(:ok ((event_id . "$e"))))
      'pending)))

(ert-deftest neoment-space-remove-point-on-next-item ()
  (let ((neoment-space-test--rooms-response (copy-tree neoment-space-test-hierarchy)))
    (neoment-space-test-buffer (neoment-space-test--remove-from-response "!sp:s" "!geral:s")
      (neoment-space-test-goto "geral (80")
      (let ((line (line-number-at-pos)))
        (neoment-space-test-confirm ?r
          (neoment-space-remove-room))
        (should (= (neoment-space-test-hierarchy-count) 2))
        (should (= (line-number-at-pos) line))
        (should (equal (plist-get (get-text-property (point) 'neoment-space-item) :room-id)
                       "!off:s"))))))

(ert-deftest neoment-space-remove-last-item-point-on-last-line ()
  (let ((neoment-space-test--rooms-response (copy-tree neoment-space-test-hierarchy)))
    (neoment-space-test-buffer (neoment-space-test--remove-from-response "!sub:s" "!x:s")
      (neoment-space-test-goto "sala-x")
      (neoment-space-test-confirm ?r
        (neoment-space-remove-room))
      (should (= (neoment-space-test-hierarchy-count) 2))
      (should-not (string-search "sala-x" (buffer-string)))
      (should (= (line-number-at-pos) (line-number-at-pos (point-max))))
      (should (equal (plist-get (get-text-property (line-beginning-position)
                                                   'neoment-space-item)
                                :room-id)
                     "!sub:s")))))

;;;;; Point across reloads

(defun neoment-space-test--item-at-point ()
  "Return the room id and parent of the item on the line of point."
  (let ((item (get-text-property (line-beginning-position) 'neoment-space-item)))
    (list (plist-get item :room-id) (plist-get item :parent))))

(defun neoment-space-test--add-room (parent id name &optional append)
  "Add the room ID named NAME as a child of PARENT in the response.
The room is the first child of PARENT, or the last when APPEND."
  (let* ((rooms (alist-get 'rooms neoment-space-test--rooms-response))
         (entry (seq-find (lambda (r) (equal (alist-get 'room_id r) parent)) rooms))
         (child (list (cons 'state_key id) (list 'content (list 'via "s")))))
    (setf (alist-get 'children_state entry)
          (if append
              (append (alist-get 'children_state entry) (list child))
            (cons child (alist-get 'children_state entry))))
    (nconc rooms (list (list (cons 'room_id id) (cons 'name name)
                             (cons 'num_joined_members 2) (list 'children_state))))))

(ert-deftest neoment-space-reload-room-added-above-point ()
  (let ((neoment-space-test--rooms-response (copy-tree neoment-space-test-hierarchy)))
    (neoment-space-test-buffer (neoment-space-test-state-handler)
      (neoment-space-test-goto "sala-x")
      (neoment-space-test--add-room "!sp:s" "!new:s" "nova")
      (revert-buffer)
      (should (string-search "nova" (buffer-string)))
      (should (equal (neoment-space-test--item-at-point) '("!x:s" "!sub:s")))
      (neoment-space-test-confirm ?c
        (neoment-space-remove-room)
        (should (equal prompts '("Remove sala-x from Subespaco?")))))))

(ert-deftest neoment-space-reload-room-removed-above-point ()
  (let ((neoment-space-test--rooms-response (copy-tree neoment-space-test-hierarchy)))
    ;; A room after sala-x, so that sala-x is not on the last line.
    (neoment-space-test--add-room "!sub:s" "!y:s" "sala-y" t)
    (neoment-space-test-buffer (neoment-space-test-state-handler)
      (neoment-space-test-goto "sala-x")
      (let ((root (car (alist-get 'rooms neoment-space-test--rooms-response))))
        (setf (alist-get 'children_state root)
              (seq-remove (lambda (c) (equal (alist-get 'state_key c) "!off:s"))
                          (alist-get 'children_state root))))
      (revert-buffer)
      (should-not (string-search "(No Name)" (buffer-string)))
      (should (equal (neoment-space-test--item-at-point) '("!x:s" "!sub:s"))))))

(ert-deftest neoment-space-reload-root-stays-on-root ()
  (let ((neoment-space-test--rooms-response (copy-tree neoment-space-test-hierarchy)))
    (neoment-space-test-buffer (neoment-space-test-state-handler)
      (neoment-space-test-goto "Neovim Brasil (120")
      (neoment-space-test--add-room "!sp:s" "!new:s" "nova")
      ;; A longer topic moves the root line down, so restoring the old
      ;; line number would land on another line; only restoring by room
      ;; keeps point on the root.
      (setf (neoment-room-topic (neoment-get-room "!sp:s")) "Line one\nLine two\nLine three")
      (revert-buffer)
      (should (string-search "nova" (buffer-string)))
      (should (equal (neoment-space-test--item-at-point) '("!sp:s" nil))))))

;;;;; Suggested (s)

(defun neoment-space-test--lines-of (hierarchy)
  "Return the rendered tree lines of !sp:s for HIERARCHY, without properties."
  (mapcar #'substring-no-properties
          (neoment-space--tree "!sp:s" (alist-get 'rooms hierarchy))))

(ert-deftest neoment-space-suggested-badge ()
  (neoment-space-test
    (let ((room (neoment-icon 'room))
          (space (neoment-icon 'space))
          (joined (substring-no-properties (neoment-faces-bubble "Joined")))
          (suggested (substring-no-properties (neoment-faces-bubble "Suggested"))))
      (let ((lines (neoment-space-test--lines-of
                    (neoment-space-test--hierarchy-with
                     "!geral:s" "{\"via\":[\"s\"],\"suggested\":true}"))))
        (should (member (concat "  " room "  " suggested " geral (80 members)") lines))
        (should (member (concat space "  " joined " Neovim Brasil (120 members) - main...")
                        lines)))
      ;; After Joined.
      (puthash "@me:s" t (neoment-room-members (neoment-get-room "!geral:s")))
      (should (member (concat "  " room "  " joined " " suggested " geral (80 members)")
                      (neoment-space-test--lines-of
                       (neoment-space-test--hierarchy-with
                        "!geral:s" "{\"via\":[\"s\"],\"suggested\":true}"))))
      (dolist (json '("{\"via\":[\"other\"],\"suggested\":false}" "{\"via\":[\"other\"]}"))
        (should (member (concat "  " room "  (No Name) (40 members)")
                        (neoment-space-test--lines-of
                         (neoment-space-test--hierarchy-with "!off:s" json))))))))

(ert-deftest neoment-space-suggested-root-never-badged ()
  (neoment-space-test
    (let* ((hierarchy (copy-tree neoment-space-test-hierarchy))
           (root (car (alist-get 'rooms hierarchy))))
      (setcar (alist-get 'rooms hierarchy) (cons '(suggested . t) root))
      (should-not (string-search "Suggested"
                                 (car (neoment-space-test--lines-of hierarchy)))))))

(ert-deftest neoment-space-toggle-mark-suggested ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-goto "geral (80")
    (neoment-space-test-no-prompt
      (neoment-space-toggle-suggested))
    (let ((request (car (neoment-space-test-child-requests))))
      (should (eq (plist-get request :method) 'put))
      (should (string-suffix-p "/rooms/%21sp%3As/state/m.space.child/%21geral%3As"
                               (plist-get request :url)))
      (should (equal (neoment-space-test-body request)
                     "{\"via\":[\"s\"],\"suggested\":true}")))
    (should (neoment-test-message-p "Marked geral as suggested in Neovim Brasil"))
    (should (= (neoment-space-test-hierarchy-count) 2))))

(ert-deftest neoment-space-toggle-unmark-keeps-keys ()
  (let ((neoment-space-test--rooms-response
         (neoment-space-test--hierarchy-with
          "!geral:s" "{\"via\":[\"s\"],\"order\":\"a\",\"suggested\":true}")))
    (neoment-space-test-buffer (neoment-space-test-state-handler)
      (neoment-space-test-goto "geral (80")
      (neoment-space-toggle-suggested)
      (should (equal (neoment-space-test-body (car (neoment-space-test-child-requests)))
                     "{\"via\":[\"s\"],\"order\":\"a\",\"suggested\":false}"))
      (should (neoment-test-message-p "geral is no longer suggested in Neovim Brasil"))
      ;; The item content is not changed in place.
      (should (equal (plist-get (get-text-property (point) 'neoment-space-item) :content)
                     '((via "s") (order . "a") (suggested . t)))))))

(ert-deftest neoment-space-toggle-fills-missing-via ()
  (let ((neoment-space-test--rooms-response
         (neoment-space-test--hierarchy-with "!geral:s" "{\"order\":\"b\"}")))
    (neoment-space-test-buffer (neoment-space-test-state-handler)
      (neoment-space-test-goto "geral (80")
      (neoment-space-toggle-suggested)
      (should (equal (neoment-space-test-body (car (neoment-space-test-child-requests)))
                     "{\"order\":\"b\",\"suggested\":true,\"via\":[\"s\"]}")))))

(ert-deftest neoment-space-toggle-drops-null-keys ()
  ;; A key that is JSON null decodes to nil: it is not sent as {}.
  (let ((neoment-space-test--rooms-response
         (neoment-space-test--hierarchy-with
          "!geral:s" "{\"via\":[\"s\"],\"order\":null}")))
    (neoment-space-test-buffer (neoment-space-test-state-handler)
      (neoment-space-test-goto "geral (80")
      (neoment-space-toggle-suggested)
      (should (equal (neoment-space-test-body (car (neoment-space-test-child-requests)))
                     "{\"via\":[\"s\"],\"suggested\":true}")))))

(ert-deftest neoment-space-toggle-root-and-non-item ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-goto "Neovim Brasil (120")
    (neoment-space-toggle-suggested)
    (should (neoment-test-message-p "The space itself cannot be suggested"))
    (goto-char (point-min))
    (neoment-space-toggle-suggested)
    (should (neoment-test-message-p "No room or space under the cursor"))
    (should-not (neoment-space-test-child-requests))))

(ert-deftest neoment-space-toggle-no-permission ()
  (neoment-space-test-buffer (neoment-space-test-state-handler)
    (neoment-space-test-deny)
    (neoment-space-test-goto "geral (80")
    (neoment-space-toggle-suggested)
    (should (neoment-test-message-p
             "You do not have permission to manage rooms in this space"))
    (should-not (neoment-space-test-child-requests))))

(ert-deftest neoment-space-toggle-server-refuses ()
  (neoment-space-test-buffer
      (neoment-space-test-state-handler '(:error (:status 403 :error "Forbidden")))
    (neoment-space-test-goto "geral (80")
    (neoment-space-toggle-suggested)
    (should (neoment-test-message-p "Error changing suggested room: Forbidden"))
    (should (= (neoment-space-test-hierarchy-count) 1))))

(ert-deftest neoment-space-manage-keys ()
  (should (eq (keymap-lookup neoment-space-mode-map "a") 'neoment-space-add-room))
  (should (eq (keymap-lookup neoment-space-mode-map "d") 'neoment-space-remove-room))
  (should (eq (keymap-lookup neoment-space-mode-map "s") 'neoment-space-toggle-suggested))
  ;; `?' (describe-mode) lists the commands with their docstrings.
  (with-temp-buffer
    (neoment-space-mode)
    (let ((text (save-window-excursion
                  (describe-mode)
                  (with-current-buffer (help-buffer) (buffer-string)))))
      (dolist (command '("neoment-space-add-room" "neoment-space-remove-room"
                         "neoment-space-toggle-suggested"))
        (should (string-search command text))))))

;;;; 9.3 Room info

(ert-deftest neoment-room-info-layout ()
  (neoment-space-test
    (let ((room (neoment-get-room "!r:s")))
      (setf (neoment-room-name room) "dev"
            (neoment-room-topic room) "Daily"
            (neoment-room-is-favorite room) t
            (neoment-room-aliases room) '("#dev:s")
            (neoment-room-join-rules room) '(:rule "invite" :allow nil))
      (neoment-room-add-space-child (neoment-get-room "!sp:s") "!r:s")
      (dolist (m '(("@me:s" . "Me") ("@bob:s" . "bob") ("@alice:s" . "Alice")))
        (puthash (car m) t (neoment-room-members room))
        (neoment-test-set-member-name "!r:s" (car m) (cdr m)))
      (puthash "@noname:s" t (neoment-room-members room))
      (let* ((text (neoment-room-info-render "!r:s" :width 30))
             (lines (split-string (substring-no-properties text) "\n")))
        (should (equal lines
                       (list (concat (make-string 12 ?─) " dev " (make-string 13 ?─))
                             "No image [O] set [C] paste"
                             "Room Type: Room"
                             "Room version: Unknown [^] upgrade"
                             "Access: Invite only [J] change"
                             "History: Unknown [H] change"
                             "Guests: Unknown [G] change"
                             "Encryption: Unknown"
                             "My name here: Me [n] change [M] avatar" ""
                             "Topic:" "Daily" ""
                             "Space: Neovim Brasil" ""
                             "Status:"
                             (concat " " (neoment-icon 'favorite) " Favorite   [a] toggle")
                             (concat "  " (neoment-icon 'low_priority) " Low Priority   [l] toggle")
                             (concat "  " (neoment-icon 'people) " Direct Message   [d] toggle")
                             ""
                             "── Links ──"
                             "Room ID: !r:s"
                             "Main address: Unknown"
                             "Local addresses: Unknown [A] add"
                             "Room directory: Unknown [V] toggle"
                             "[RET] address actions [m] main [p] alternatives [D] remove"
                             ""
                             "── Permissions ──"
                             "[RET] change [S] change a permission [!] toggle read-only"
                             "Permissions unknown"
                             ""
                             "── Members (4) ── [Tab to expand]")))
        (should (eq (get-text-property (string-search "Favorite" text) 'face text)
                    'neoment-bubble-active-content))
        (should (eq (get-text-property (string-search "Low Priority" text) 'face text)
                    'neoment-comment))
        (should (eq (get-text-property (string-search "[J] change" text) 'face text)
                    'neoment-comment))
        (should-not (get-text-property (string-search "Invite only" text) 'face text)))
      (let ((lines (last (split-string (substring-no-properties
                                        (neoment-room-info-render "!r:s" :expanded t))
                                       "\n")
                         6)))
        (should (equal lines '("── Members (4) ──"
                               "[RET] actions [k] kick [b] ban [u] unban [P] power level [h] ignore [I] invite"
                               "  - @noname:s"
                               "  - Alice (@alice:s)"
                               "  - bob (@bob:s)"
                               "  - Me (@me:s)"))))
      (setf (neoment-room-avatar-url room) "mxc://s/av")
      (should (member "Room avatar [o] open [O] set [C] paste [D] remove"
                      (split-string (substring-no-properties
                                     (neoment-room-info-render "!r:s"))
                                    "\n")))
      ;; Not shown, but it can still be removed.
      (setf (neoment-room-avatar-url room) "https://evil/x.png")
      (should (member "Unsupported avatar [O] set [C] paste [D] remove"
                      (split-string (substring-no-properties
                                     (neoment-room-info-render "!r:s"))
                                    "\n"))))
    ;; Invited room: no direct status line.
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (should-not (string-search "Direct Message" (neoment-room-info-render "!i:s")))
    ;; Invited room: the avatar line has no setting keys.
    (should (member "No image" (split-string (substring-no-properties
                                              (neoment-room-info-render "!i:s"))
                                             "\n")))
    (setf (neoment-invited-room-avatar-url (neoment-get-invited-room "!i:s")) "mxc://s/inv")
    (let ((text (neoment-room-info-render "!i:s")))
      (should (member "Room avatar [o] open with attachment handler"
                      (split-string (substring-no-properties text) "\n")))
      (should (get-text-property (string-search "Room avatar" text) 'neoment-avatar text)))))

(defun neoment-space-test--permission-lines (room-id)
  "Return the lines of the Permissions section of ROOM-ID, header excluded."
  (let ((lines (split-string (substring-no-properties
                              (neoment-room-info-render room-id))
                             "\n")))
    (seq-take-while (lambda (line) (not (string-empty-p line)))
                    (cddr (member "── Permissions ──" lines)))))

(ert-deftest neoment-room-info-permissions-default-levels ()
  (neoment-space-test
    (let ((room (neoment-get-room "!r:s")))
      (setf (neoment-room-power-levels room)
            (neoment-power-levels-from-content
             '((users_default . 0) (events_default . 0))))
      (let ((lines (neoment-space-test--permission-lines "!r:s")))
        (should (equal lines
                       '("Your level: Default (0)"
                         "Default level for members: Default (0)"
                         "Send messages: Default (0)"
                         "Invite users: Default (0)"
                         "Kick users: Moderator (50)"
                         "Ban users: Moderator (50)"
                         "Remove others' messages: Moderator (50)"
                         "Notify everyone (@room): Moderator (50)"
                         "Change the name: Moderator (50)"
                         "Change the topic: Moderator (50)"
                         "Change the avatar: Moderator (50)"
                         "Change who can join: Moderator (50)"
                         "Change history visibility: Moderator (50)"
                         "Change guest access: Moderator (50)"
                         "Change addresses: Moderator (50)"
                         "Change other settings: Moderator (50)"
                         "Change permissions: Moderator (50)"))))
      (let* ((text (neoment-room-info-render "!r:s"))
             (pos (string-search "Ban users:" text)))
        (should (equal (get-text-property pos 'neoment-permission text) "Ban users"))
        (let ((own (string-search "Your level:" text)))
          (should-not (text-property-not-all own (string-search "\n" text own)
                                             'neoment-permission nil text)))
        (should (eq (get-text-property (string-search "── Permissions" text) 'face text)
                    'neoment-section-title))
        (should (eq (get-text-property (string-search "[RET] change" text) 'face text)
                    'neoment-comment))))))

(ert-deftest neoment-room-info-permissions-read-only ()
  (neoment-space-test
    (setf (neoment-room-power-levels (neoment-get-room "!r:s"))
          (neoment-power-levels-from-content '((events_default . 50))))
    (should (member "Send messages: Moderator (50)"
                    (neoment-space-test--permission-lines "!r:s")))))

(ert-deftest neoment-room-info-permissions-unknown ()
  (neoment-space-test
    (neoment-get-room "!r:s")
    (should (equal (neoment-space-test--permission-lines "!r:s")
                   '("Permissions unknown")))
    (should-not (string-search "Your level:" (neoment-room-info-render "!r:s")))))

(defun neoment-space-test--own-level-line (room-id)
  "Return the first line of the Permissions section of ROOM-ID."
  (car (neoment-space-test--permission-lines room-id)))

(ert-deftest neoment-room-info-own-level-moderator ()
  (neoment-space-test
    (setf (neoment-room-power-levels (neoment-get-room "!r:s"))
          (neoment-power-levels-from-content
           (neoment-json-decode "{\"users\": {\"@me:s\": 50}}")))
    (should (equal (neoment-space-test--own-level-line "!r:s")
                   "Your level: Moderator (50)"))))

(ert-deftest neoment-room-info-own-level-custom ()
  (neoment-space-test
    (setf (neoment-room-power-levels (neoment-get-room "!r:s"))
          (neoment-power-levels-from-content
           (neoment-json-decode "{\"users_default\": 0, \"users\": {\"@me:s\": 75}}")))
    (should (equal (neoment-space-test--own-level-line "!r:s")
                   "Your level: Custom (75)"))))

(ert-deftest neoment-room-info-own-level-creator ()
  (neoment-space-test
    (let ((room (neoment-get-room "!r:s")))
      (setf (neoment-room-power-levels room)
            (neoment-power-levels-from-content
             (neoment-json-decode "{\"users_default\": 0}"))
            (neoment-room-room-version room) "12"
            (neoment-room-creators room) '("@me:s")
            (neoment-room-creators-known room) t)
      (should (equal (neoment-space-test--own-level-line "!r:s")
                     "Your level: Creator")))))

(ert-deftest neoment-room-info-permissions-of-invite ()
  (neoment-space-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (should-not (string-search "Permissions" (neoment-room-info-render "!i:s")))))

(ert-deftest neoment-room-info-history-line ()
  (neoment-space-test
    (let ((room (neoment-get-room "!r:s")))
      (cl-flet ((after-type ()
                  (let* ((text (neoment-room-info-render "!r:s"))
                         (lines (split-string (substring-no-properties text) "\n")))
                    (cadr (cl-member "Access:" lines :test #'string-prefix-p)))))
        (should (equal (after-type) "History: Unknown [H] change"))
        (setf (neoment-room-history-visibility room) "joined")
        (should (equal (after-type) "History: Members, since they joined [H] change"))
        (let ((text (neoment-room-info-render "!r:s")))
          (should (eq (get-text-property (string-search "[H] change" text) 'face text)
                      'neoment-comment)))))
    ;; No history line for an invite.
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (should-not (string-search "History:" (neoment-room-info-render "!i:s")))))

(ert-deftest neoment-room-info-guests-line ()
  (neoment-space-test
    (let ((room (neoment-get-room "!r:s")))
      (cl-flet ((after-history ()
                  (let* ((text (neoment-room-info-render "!r:s"))
                         (lines (split-string (substring-no-properties text) "\n")))
                    (cadr (cl-member "History:" lines :test #'string-prefix-p)))))
        ;; Guest access not known yet.
        (should (equal (after-history) "Guests: Unknown [G] change"))
        ;; Guests allowed.
        (setf (neoment-room-guest-access room) "can_join")
        (should (equal (after-history) "Guests: Allowed [G] change"))
        (setf (neoment-room-guest-access room) "forbidden")
        (should (equal (after-history) "Guests: Forbidden [G] change"))
        (let ((text (neoment-room-info-render "!r:s")))
          (should (eq (get-text-property (string-search "[G] change" text) 'face text)
                      'neoment-comment))
          (should-not (get-text-property (string-search "Forbidden" text) 'face text)))))
    ;; No guests line for an invite.
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (should-not (string-search "Guests:" (neoment-room-info-render "!i:s")))))

;;;; My name line (#266)

(defun neoment-space-test--my-name-line (room-id)
  "Return the rendered `My name here:' line of ROOM-ID, or nil."
  (seq-find (lambda (line) (string-prefix-p "My name here:" line))
            (split-string (substring-no-properties (neoment-room-info-render room-id))
                          "\n")))

(ert-deftest neoment-room-info-my-name-line ()
  (neoment-space-test
    (setf (neoment-room-name (neoment-get-room "!r:s")) "Dev")
    ;; Same name as the profile.
    (neoment-set-display-name "@me:s" "Me" 0)
    (neoment-test-set-member-name "!r:s" "@me:s" "Me")
    (should (equal (neoment-space-test--my-name-line "!r:s")
                   "My name here: Me [n] change [M] avatar"))
    ;; Room nickname.
    (neoment-test-set-member-name "!r:s" "@me:s" "Captain" 2)
    (should (equal (neoment-space-test--my-name-line "!r:s")
                   "My name here: Captain (profile: Me) [n] change [M] avatar"))
    (let ((text (neoment-room-info-render "!r:s")))
      (should (eq (get-text-property (string-search "(profile: Me)" text) 'face text)
                  'neoment-comment))
      (should (eq (get-text-property (string-search "[n] change" text) 'face text)
                  'neoment-comment))
      (should-not (get-text-property (string-search "Captain" text) 'face text)))
    ;; It follows the Encryption: line.
    (let ((lines (split-string (substring-no-properties (neoment-room-info-render "!r:s"))
                               "\n")))
      (should (string-prefix-p "My name here:"
                               (cadr (cl-member "Encryption:" lines :test #'string-prefix-p)))))
    ;; No room name: the global name, without a suffix.
    (remhash "@me:s" (neoment-room-member-names (neoment-get-room "!r:s")))
    (should (equal (neoment-space-test--my-name-line "!r:s")
                   "My name here: Me [n] change [M] avatar"))
    ;; Nothing known: the user id.
    (neoment-forget-display-name "@me:s")
    (should (equal (neoment-space-test--my-name-line "!r:s")
                   "My name here: @me:s [n] change [M] avatar"))
    ;; No line for an invite.
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (should-not (neoment-space-test--my-name-line "!i:s"))))

(ert-deftest neoment-room-info-my-name-line-fetches-global ()
  (neoment-space-test
    (neoment-events-reset-caches)
    (neoment-test-set-member-name "!r:s" "@me:s" "Captain")
    (should (equal (neoment-space-test--my-name-line "!r:s")
                   "My name here: Captain [n] change [M] avatar"))
    (should (seq-find (lambda (url) (string-search "/profile/%40me%3As" url))
                      (neoment-test-request-urls)))))

(ert-deftest neoment-room-info-my-name-line-rerenders-on-fetch ()
  (require 'neoment)
  (neoment-space-test-info-buffer
    (let ((neoment-client-room-changed-functions (list #'neoment--room-changed)))
      (neoment-events-reset-caches)
      (neoment-test-set-member-name "!r:s" "@me:s" "Captain")
      (set-window-buffer (selected-window) buffer)
      (let ((request nil))
        (neoment-test-with-http (lambda (args) (setq request args) 'pending)
          (with-current-buffer buffer (neoment-room-info-render-buffer))
          (should request))
        (with-current-buffer buffer
          (should (string-search "My name here: Captain [n]" (buffer-string))))
        ;; The profile fetch lands: the buffer re-renders with the suffix.
        (funcall (plist-get request :callback) '(:ok ((displayname . "Me"))))
        (neoment-ui-flush)
        (with-current-buffer buffer
          (should (string-search "My name here: Captain (profile: Me) [n]"
                                 (buffer-string))))))))

(ert-deftest neoment-room-info-room-profile-keys ()
  (require 'neoment-profile)
  (should (eq (keymap-lookup neoment-room-info-mode-map "n") 'neoment-set-room-display-name))
  (should (eq (keymap-lookup neoment-room-info-mode-map "M") 'neoment-set-room-avatar))
  (neoment-space-test-info-buffer
    (setf (neoment-room-name (neoment-get-room "!r:s")) "Dev")
    (puthash "@bob:s" t (neoment-room-members (neoment-get-room "!r:s")))
    (with-current-buffer buffer
      (neoment-room-info-render-buffer)
      ;; From a member line.
      (neoment-room-info-toggle-members)
      (goto-char (point-max))
      (let ((prompts nil))
        (cl-letf (((symbol-function 'read-string)
                   (lambda (prompt &rest _) (push prompt prompts) "")))
          (cl-letf (((symbol-function 'y-or-n-p) #'ignore))
            (call-interactively (keymap-lookup neoment-room-info-mode-map "n"))))
        (should (equal prompts '("Display name in Dev: "))))
      ;; C-u M asks the reset question and reads no file.
      (let ((prompts nil)
            (current-prefix-arg '(4)))
        (cl-letf (((symbol-function 'read-file-name)
                   (lambda (&rest _) (error "No file should be read")))
                  ((symbol-function 'y-or-n-p)
                   (lambda (prompt) (push prompt prompts) nil)))
          (call-interactively (keymap-lookup neoment-room-info-mode-map "M")))
        (should (equal prompts '("Use your profile avatar in Dev? ")))))))

(ert-deftest neoment-room-info-room-profile-keys-invite ()
  (require 'neoment-profile)
  (neoment-space-test
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (save-window-excursion
      (let ((buffer (neoment-room-info-open "!i:s")))
        (unwind-protect
            (with-current-buffer buffer
              (cl-letf (((symbol-function 'read-file-name)
                         (lambda (&rest _) (error "No file should be read"))))
                (call-interactively (keymap-lookup neoment-room-info-mode-map "M")))
              (should (neoment-test-message-p "Only available in joined rooms")))
          (kill-buffer buffer))))))

;; The member list uses the names in the room (#35).
(ert-deftest neoment-room-info-members-use-room-name ()
  (neoment-space-test
    (let ((room (neoment-get-room "!r:s")))
      (puthash "@bob:s" t (neoment-room-members room))
      (neoment-test-set-member-name "!r:s" "@bob:s" "Bob Here")
      (neoment-test-set-member-name "!o:s" "@bob:s" "Bob There" 5)
      (should (equal (neoment-room-info--members room) '(("@bob:s" . "Bob Here")))))))

(ert-deftest neoment-room-info-actions ()
  (neoment-space-test
    (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
    (save-window-excursion
      (let ((buffer (neoment-room-info-open "!r:s")))
        (unwind-protect
            (with-current-buffer buffer
              (should (equal (buffer-name buffer) "*neoment-room-info: dev*"))
              (neoment-test-with-http (lambda (_) '(:ok nil))
                (neoment-room-info-toggle-low-priority)
                (should (string-suffix-p "/tags/m.lowpriority" (car (neoment-test-request-urls))))
                (should (neoment-test-message-p "dev added to low priority"))
                (should (string-search " " (buffer-string))))
              (neoment-test-with-http (lambda (_) '(:error (:status 500 :error "bad")))
                (neoment-room-info-toggle-favorite)
                (should (neoment-test-message-p "Error adding dev to favorites: bad")))
              (neoment-room-info-toggle-members)
              (should (string-search "── Members (0) ──\n" (concat (buffer-string) "\n")))
              (neoment-room-info-open-avatar)
              (should (neoment-test-message-p "No avatar image to open"))
              (neoment-room-info-toggle-avatar-zoom)
              (should (neoment-test-message-p "No avatar image to zoom")))
          (kill-buffer buffer))))
    ;; A JPEG avatar opens with its real type.
    (setf (neoment-room-name (neoment-get-room "!r:s")) "Dev Room"
          (neoment-room-avatar-url (neoment-get-room "!r:s")) "mxc://s/dev")
    (save-window-excursion
      (let* ((opened nil)
             (neoment-on-open-attachment-function
              (lambda (file info) (setq opened (list file info))))
             (buffer (cl-letf (((symbol-function 'display-graphic-p) #'ignore))
                       (neoment-room-info-open "!r:s"))))
        (unwind-protect
            (with-current-buffer buffer
              (cl-letf (((symbol-function 'neoment-media-image-file)
                         (lambda (mxc callback)
                           (should (equal mxc "mxc://s/dev"))
                           (funcall callback
                                    (list :ok (neoment-test-write-image
                                               (expand-file-name "image-dev"
                                                                 (neoment-storage-media-dir))
                                               'jpeg))))))
                (neoment-room-info-open-avatar))
              (should (string-match-p "\\`Dev_Room-[0-9a-f]\\{32\\}\\.jpg\\'"
                                              (file-name-nondirectory (car opened))))
              (should (equal (plist-get (cadr opened) :filename) "Dev_Room.jpg"))
              (should (equal (plist-get (cadr opened) :mimetype) "image/jpeg"))
              (should (eq (plist-get (cadr opened) :origin) 'avatar)))
          (kill-buffer buffer))))
    (save-window-excursion
      (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
      (let ((buffer (neoment-room-info-open "!i:s")))
        (with-current-buffer buffer
          (neoment-room-info-toggle-favorite)
          (should (neoment-test-message-p "Cannot modify status for invited rooms")))
        (kill-buffer buffer)))))

(ert-deftest neoment-room-info-toggle-avatar-zoom-size ()
  (neoment-space-test
    (setf (neoment-room-name (neoment-get-room "!r:s")) "dev"
          (neoment-room-avatar-url (neoment-get-room "!r:s")) "mxc://s/dev")
    (save-window-excursion
      (let ((images nil))
        (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                  ((symbol-function 'neoment-media-image-file)
                   (lambda (_mxc callback) (funcall callback '(:ok "/tmp/av.png"))))
                  ((symbol-function 'create-image)
                   (lambda (file &rest args)
                     (push (cons file args) images)
                     (list 'image :file file))))
          (let ((buffer (neoment-room-info-open "!r:s")))
            (unwind-protect
                (with-current-buffer buffer
                  (let ((window (get-buffer-window buffer)))
                    (should (equal (neoment-space-test--image-size images)
                                   (list (* 16 (frame-char-width))
                                         (* 8 (frame-char-height)))))
                    (neoment-room-info-toggle-avatar-zoom)
                    (should (equal (neoment-space-test--image-size images)
                                   (list (window-body-width window t)
                                         (- (window-body-height window t)
                                            (* 3 (frame-char-height
                                                  (window-frame window)))))))))
              (kill-buffer buffer))))))))

(ert-deftest neoment-room-info-quit-side-window ()
  (neoment-space-test
    (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
    (let ((room-buffer (generate-new-buffer "dev")))
      (unwind-protect
          (save-window-excursion
            (delete-other-windows)
            (switch-to-buffer room-buffer)
            (let* ((room-window (selected-window))
                   (buffer (neoment-room-info-open "!r:s" t)))
              (should (= (length (window-list)) 2))
              (should (eq (window-buffer (selected-window)) buffer))
              (with-current-buffer buffer (neoment-room-info-quit))
              (should-not (buffer-live-p buffer))
              (should (= (length (window-list)) 1))
              (should (eq (selected-window) room-window))
              (should (eq (window-buffer room-window) room-buffer))))
        (kill-buffer room-buffer)))))

;; Regression guard: a window that already existed must survive `q'.
;; The frame is split so that a quit which deletes the selected window
;; (for example `kill-buffer-and-window') would be able to and fail here.
(ert-deftest neoment-room-info-quit-existing-window ()
  (neoment-space-test
    (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
    (let ((scratch (generate-new-buffer "scratch")))
      (unwind-protect
          (save-window-excursion
            (delete-other-windows)
            (split-window-right)
            (switch-to-buffer scratch)
            (let* ((window (selected-window))
                   (count (length (window-list)))
                   (buffer (neoment-room-info-open "!r:s")))
              (should (eq (window-buffer window) buffer))
              (with-current-buffer buffer (neoment-room-info-quit))
              (should-not (buffer-live-p buffer))
              (should (= (length (window-list)) count))
              (should (window-live-p window))
              (should (eq (selected-window) window))
              (should (eq (window-buffer window) scratch))))
        (kill-buffer scratch)))))

;;;; Room info status bubble caps

(defvar neoment-space-test-measured nil
  "Strings measured inside `neoment-space-test-with-caps', newest first.")

(defvar neoment-space-test-measured-faces nil
  "Faces the strings in `neoment-space-test-measured' were measured in.")

(defmacro neoment-space-test-with-caps (metrics &rest body)
  "Run BODY in a stubbed graphic frame with SVG, measuring rows as METRICS."
  (declare (indent 1))
  `(let ((neoment-space-test-measured nil)
         (neoment-space-test-measured-faces nil))
     (cl-letf (((symbol-function 'neoment-faces-row-metrics)
                (lambda (string &optional _window face)
                  (push (substring-no-properties string) neoment-space-test-measured)
                  (push face neoment-space-test-measured-faces)
                  ,metrics))
               ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
               ((symbol-function 'image-type-available-p)
                (lambda (type) (eq type 'svg)))
               ((symbol-function 'default-font-width) (lambda () 8)))
       ,@body)))

(defun neoment-space-test-cap-p (string pos)
  "Return non-nil when POS of STRING carries an SVG cap image 18 px tall."
  (let ((img (get-text-property pos 'display string)))
    (and (eq (car-safe img) 'image)
         (eq (image-property img :type) 'svg)
         (= (image-property img :height) 18))))

(ert-deftest neoment-room-info-status-bubble-caps ()
  (neoment-space-test
    (let* ((icon (neoment-icon 'favorite))
           (content (format " %s %s " icon "Favorite"))
           (hint "  [a] toggle")
           (plain (neoment-room-info--status t icon "Favorite" "a"))
           ;; The bubble is CONTENT and its two edge characters.
           (end (+ (length content) 2)))
      (neoment-space-test-with-caps '(14 . 4)
        (let ((line (neoment-room-info--status t icon "Favorite" "a")))
          ;; The content is measured with the hint, in the content face.
          (should (equal neoment-space-test-measured (list (concat content hint))))
          (should (equal neoment-space-test-measured-faces
                         '(neoment-bubble-active-content)))
          (should (neoment-space-test-cap-p line 0))
          (should (neoment-space-test-cap-p line (1- end)))
          (should-not (text-property-not-all 1 (1- end) 'display nil line))
          (should-not (text-property-not-all end (length line) 'display nil line))
          (should (equal (substring-no-properties line)
                         (substring-no-properties plain)))))
      ;; Without metrics (a terminal), no display property.
      (neoment-space-test-with-caps nil
        (let ((line (neoment-room-info--status t icon "Favorite" "a")))
          (should-not (text-property-not-all 0 (length line) 'display nil line))))
      ;; An inactive status has no bubble and nothing is measured.
      (neoment-space-test-with-caps '(14 . 4)
        (let ((line (neoment-room-info--status nil icon "Favorite" "a")))
          (should-not neoment-space-test-measured)
          (should-not (text-property-not-all 0 (length line) 'display nil line))
          (should (eq (get-text-property 0 'face line) 'neoment-comment)))))))

(defmacro neoment-space-test-info-buffer (&rest body)
  "Run BODY with `buffer', a room info buffer of !r:s, and a fresh dirty table."
  (declare (indent 0))
  `(neoment-space-test
     (setf (neoment-room-name (neoment-get-room "!r:s")) "dev")
     (let ((neoment-ui--dirty (make-hash-table :test 'eq))
           (neoment-ui--timer nil)
           (buffer (generate-new-buffer " *neoment-test-info*")))
       (with-current-buffer buffer
         (neoment-room-info-mode)
         (setq neoment--room-id "!r:s"))
       (cl-letf (((symbol-function 'run-with-idle-timer) (lambda (&rest _) 'timer)))
         (unwind-protect
             (save-window-excursion
               (delete-other-windows)
               ,@body)
           (kill-buffer buffer))))))

(ert-deftest neoment-room-info-render-hidden-schedules ()
  (neoment-space-test-info-buffer
    ;; Hidden: rendered, then scheduled once for when it is shown.
    (with-current-buffer buffer
      (neoment-room-info-render-buffer)
      (neoment-room-info-render-buffer))
    (should (= (hash-table-count neoment-ui--dirty) 1))
    (should (eq (gethash buffer neoment-ui--dirty) #'neoment-room-info--render-in-window))
    ;; Still hidden: the flush skips it.
    (neoment-ui-flush)
    (should (gethash buffer neoment-ui--dirty))
    ;; Shown: the flush renders it in its window and nothing is left.
    (with-current-buffer buffer
      (let ((inhibit-read-only t)) (erase-buffer)))
    (set-window-buffer (selected-window) buffer)
    (neoment-ui-flush)
    (should (= (hash-table-count neoment-ui--dirty) 0))
    (should (with-current-buffer buffer
              (string-search "Status:" (buffer-string))))
    ;; Rendering while shown schedules nothing.
    (with-current-buffer buffer (neoment-room-info-render-buffer))
    (should (= (hash-table-count neoment-ui--dirty) 0))))

(ert-deftest neoment-room-info-text-scaled ()
  (neoment-space-test-info-buffer
    (with-current-buffer buffer
      (should (local-variable-p 'text-scale-mode-hook))
      (should (memq #'neoment-room-info--text-scaled text-scale-mode-hook))
      ;; No window: nothing is scheduled.
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
        (neoment-room-info--text-scaled))
      (should (= (hash-table-count neoment-ui--dirty) 0)))
    (set-window-buffer (selected-window) buffer)
    (with-current-buffer buffer
      ;; A terminal frame: nothing is scheduled.
      (cl-letf (((symbol-function 'display-graphic-p) #'ignore))
        (neoment-room-info--text-scaled))
      (should (= (hash-table-count neoment-ui--dirty) 0))
      ;; A graphic frame: one render, however many steps.
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
        (neoment-room-info--text-scaled)
        (neoment-room-info--text-scaled))
      (should (= (hash-table-count neoment-ui--dirty) 1))
      (should (eq (gethash buffer neoment-ui--dirty)
                  #'neoment-room-info--render-in-window))
      ;; A real `text-scale-increase' runs the hook and schedules one render.
      (clrhash neoment-ui--dirty)
      (unwind-protect
          (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
            (text-scale-increase 1))
        (text-scale-set 0))
      (should (eq (gethash buffer neoment-ui--dirty)
                  #'neoment-room-info--render-in-window)))))

;;;; Space badge caps and re-render (#288)

(ert-deftest neoment-space-room-line-bubble-caps ()
  (neoment-space-test
    (puthash "@me:s" t (neoment-room-members (neoment-get-room "!geral:s")))
    (let* ((room '((room_id . "!geral:s") (name . "geral") (num_joined_members . 80)
                   (topic . "chat")))
           (content '((via "s") (suggested . t)))
           (plain (neoment-space--room-line room 1 content))
           (rest (concat "  " (neoment-icon 'room) "  geral (80 members) - chat")))
      (neoment-space-test-with-caps '(14 . 4)
        (let* ((line (neoment-space--room-line room 1 content))
               (joined (1- (string-search "Joined" line)))
               (suggested (1- (string-search "Suggested" line)))
               (caps (list joined (+ joined 7) suggested (+ suggested 10))))
          ;; Each bubble word is measured with the rest of the line.
          (should (equal neoment-space-test-measured
                         (list (concat "Suggested" rest) (concat "Joined" rest))))
          (should (equal neoment-space-test-measured-faces
                         '(neoment-bubble-content neoment-bubble-content)))
          (dolist (pos caps)
            (should (neoment-space-test-cap-p line pos)))
          (dotimes (pos (length line))
            (unless (memq pos caps)
              (should-not (get-text-property pos 'display line))))
          (should (equal (substring-no-properties line)
                         (substring-no-properties plain)))))
      ;; Without metrics (a terminal), no display property.
      (neoment-space-test-with-caps nil
        (let ((line (neoment-space--room-line room 1 content)))
          (should-not (text-property-not-all 0 (length line) 'display nil line)))))))

(defmacro neoment-space-test-dirty (&rest body)
  "Run BODY with a fresh dirty table and no idle timer."
  (declare (indent 0))
  `(let ((neoment-ui--dirty (make-hash-table :test 'eq))
         (neoment-ui--timer nil))
     (cl-letf (((symbol-function 'run-with-idle-timer) (lambda (&rest _) 'timer)))
       ,@body)))

(ert-deftest neoment-space-render-buffer-from-cache ()
  (neoment-space-test-dirty
    (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
      (let ((requests (length neoment-test--requests)))
        (neoment-space-test-goto "sala-x")
        (let ((item (get-text-property (line-beginning-position) 'neoment-space-item)))
          (should (equal (plist-get item :room-id) "!x:s"))
          ;; Two re-renders in a row: no request, point on its item, one avatar.
          (dotimes (_ 2)
            (neoment-space--render-in-window)
            (should (= (length neoment-test--requests) requests))
            (should (= (neoment-space-test--avatar-count) 1))
            (should (equal (get-text-property (line-beginning-position) 'neoment-space-item)
                           item))
            (should (equal (neoment-space-test--lines) (neoment-space-test-layout rooms)))))
        ;; Shown: nothing is scheduled.
        (should (= (hash-table-count neoment-ui--dirty) 0))))))

(ert-deftest neoment-space-render-buffer-keeps-window-start ()
  (neoment-space-test-dirty
    (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
      (let ((window (get-buffer-window (current-buffer))))
        (should (eq (neoment-faces-measure-window) window))
        (should (= (neoment-space-test--avatar-count) 1))
        (neoment-space-test-goto "sala-x")
        (set-window-point window (point))
        (let ((item (get-text-property (line-beginning-position) 'neoment-space-item)))
          ;; Scrolled below the avatar line, on the avatar line, and at the top.
          (dolist (line '(4 2 1))
            (set-window-start window (save-excursion
                                       (goto-char (point-min))
                                       (forward-line (1- line))
                                       (point)))
            (neoment-space--render-in-window)
            (should (= (neoment-space-test--avatar-count) 1))
            (should (= (line-number-at-pos (window-start window)) line))
            (should (equal (get-text-property (window-point window) 'neoment-space-item)
                           item))))))))

(ert-deftest neoment-space-render-buffer-hidden-schedules ()
  (neoment-space-test-dirty
    (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
      (neoment-space-test-with-other-buffer
        (set-window-buffer (get-buffer-window (current-buffer)) other)
        (neoment-space--render-in-window)
        (should (= (hash-table-count neoment-ui--dirty) 1))
        (should (eq (gethash (current-buffer) neoment-ui--dirty)
                    #'neoment-space--render-in-window))))))

(ert-deftest neoment-space-render-buffer-loading ()
  (neoment-space-test-dirty
    (with-temp-buffer
      (neoment-space-mode)
      (setq neoment-space--id "!sp:s")
      (let ((inhibit-read-only t)) (insert "Loading space..."))
      (neoment-space--render-in-window)
      (should (equal (buffer-string) "Loading space..."))
      (should (= (hash-table-count neoment-ui--dirty) 0)))))

(ert-deftest neoment-space-loaded-hidden-schedules ()
  (neoment-space-test-dirty
    (neoment-space-test-with-avatar "mxc://s/av" t '(:ok "/tmp/av.png")
      ;; Loaded while shown: nothing is scheduled.
      (should (= (hash-table-count neoment-ui--dirty) 0))
      (neoment-space-test-with-other-buffer
        (let ((window (neoment-space-test--render-hidden other))
              (buffer (current-buffer))
              (count (neoment-space-test-hierarchy-count)))
          ;; Loaded while hidden: one render waits for a window.
          (should (= (hash-table-count neoment-ui--dirty) 1))
          (should (eq (gethash buffer neoment-ui--dirty)
                      #'neoment-space--render-in-window))
          ;; Still hidden: the flush skips it.
          (neoment-ui-flush)
          (should (gethash buffer neoment-ui--dirty))
          ;; Shown: the flush renders it from the cache, with no request.
          (let ((inhibit-read-only t)) (erase-buffer))
          (set-window-buffer window buffer)
          (neoment-ui-flush)
          (should (= (hash-table-count neoment-ui--dirty) 0))
          (should (= (neoment-space-test-hierarchy-count) count))
          (should (= (neoment-space-test--avatar-count) 1))
          (should (equal (neoment-space-test--lines) (neoment-space-test-layout rooms))))))))

(ert-deftest neoment-space-text-scaled ()
  (neoment-space-test-dirty
    (let ((buffer (generate-new-buffer " *neoment-test-space*")))
      (unwind-protect
          (save-window-excursion
            (delete-other-windows)
            (with-current-buffer buffer
              (neoment-space-mode)
              (should (local-variable-p 'text-scale-mode-hook))
              (should (memq #'neoment-space--text-scaled text-scale-mode-hook))
              ;; No window: nothing is scheduled.
              (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
                (neoment-space--text-scaled))
              (should (= (hash-table-count neoment-ui--dirty) 0)))
            (set-window-buffer (selected-window) buffer)
            (with-current-buffer buffer
              ;; A terminal frame: nothing is scheduled.
              (cl-letf (((symbol-function 'display-graphic-p) #'ignore))
                (neoment-space--text-scaled))
              (should (= (hash-table-count neoment-ui--dirty) 0))
              ;; A graphic frame: one render, however many steps.
              (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
                (neoment-space--text-scaled)
                (neoment-space--text-scaled))
              (should (= (hash-table-count neoment-ui--dirty) 1))
              (should (eq (gethash buffer neoment-ui--dirty)
                          #'neoment-space--render-in-window))
              ;; A real `text-scale-increase' runs the hook.
              (clrhash neoment-ui--dirty)
              (unwind-protect
                  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t)))
                    (text-scale-increase 1))
                (text-scale-set 0))
              (should (eq (gethash buffer neoment-ui--dirty)
                          #'neoment-space--render-in-window))))
        (kill-buffer buffer)))))

;;;; Hierarchy pagination

(defconst neoment-space-test-page-one
  (neoment-json-decode
   "{\"rooms\":[
     {\"room_id\":\"!sp:s\",\"name\":\"Neovim Brasil\",\"room_type\":\"m.space\",\"num_joined_members\":120,
      \"children_state\":[{\"state_key\":\"!geral:s\",\"content\":{\"via\":[\"s\"]}},
                          {\"state_key\":\"!dev:s\",\"content\":{\"via\":[\"s\"]}}]},
     {\"room_id\":\"!geral:s\",\"name\":\"geral\",\"num_joined_members\":80,\"children_state\":[]}],
    \"next_batch\":\"t1\"}")
  "The first page of a two-page /hierarchy response.")

(defconst neoment-space-test-page-two
  (neoment-json-decode
   "{\"rooms\":[
     {\"room_id\":\"!dev:s\",\"name\":\"dev\",\"num_joined_members\":30,\"children_state\":[]}]}")
  "The last page of a two-page /hierarchy response.")

(defun neoment-space-test--from (request)
  "Return the `from' query parameter of REQUEST, or nil."
  (alist-get 'from (plist-get request :query)))

(defun neoment-space-test-hierarchy-requests ()
  "Return the captured /hierarchy requests."
  (seq-filter (lambda (r) (string-search "/hierarchy" (plist-get r :url)))
              neoment-test--requests))

(defun neoment-space-test-pages (first rest &optional other)
  "Return a handler answering /hierarchy by its `from' parameter.
A request without `from' gets FIRST and one with `from' gets REST;
each is a result plist or the symbol `pending'.  OTHER answers the
other requests (unanswered when nil)."
  (lambda (args)
    (cond
     ((not (string-search "/hierarchy" (plist-get args :url)))
      (if other (funcall other args) 'pending))
     ((neoment-space-test--from args) rest)
     (t first))))

(defun neoment-space-test-hold-hierarchy (pending-var)
  "Return a handler keeping every request unanswered.
The /hierarchy requests are appended to the list in the symbol
PENDING-VAR."
  (lambda (args)
    (when (string-search "/hierarchy" (plist-get args :url))
      (set pending-var (append (symbol-value pending-var) (list args))))
    'pending))

(ert-deftest neoment-space-hierarchy-two-pages ()
  (neoment-space-test
    (save-window-excursion
      (neoment-test-with-http
          (neoment-space-test-pages (list :ok neoment-space-test-page-one)
                                    (list :ok neoment-space-test-page-two))
        (let ((buffer (neoment-space-open "!sp:s")))
          (unwind-protect
              (let ((requests (neoment-space-test-hierarchy-requests)))
                (should (= (length requests) 2))
                (should-not (neoment-space-test--from (car requests)))
                (should (equal (neoment-space-test--from (cadr requests)) "t1"))
                (should (string-suffix-p "/hierarchy?from=t1"
                                         (neoment-http-url (plist-get (cadr requests) :url)
                                                           (plist-get (cadr requests) :query))))
                (with-current-buffer buffer
                  (should (string-search "geral (80" (buffer-string)))
                  (should (string-search "dev (30" (buffer-string)))
                  (should (equal (mapcar (lambda (r) (alist-get 'room_id r))
                                         neoment-space--hierarchy)
                                 '("!sp:s" "!geral:s" "!dev:s")))))
            (kill-buffer buffer)))))))

(ert-deftest neoment-space-hierarchy-not-rendered-before-last-page ()
  (neoment-space-test
    (save-window-excursion
      (neoment-test-with-http
          (neoment-space-test-pages (list :ok neoment-space-test-page-one) 'pending)
        (let ((buffer (neoment-space-open "!sp:s")))
          (unwind-protect
              (progn
                (should (= (neoment-space-test-hierarchy-count) 2))
                (should (equal (with-current-buffer buffer (buffer-string))
                               "Loading space...")))
            (kill-buffer buffer)))))))

(ert-deftest neoment-space-hierarchy-later-page-room-actionable ()
  (neoment-space-test
    (save-window-excursion
      (neoment-test-with-http
          (neoment-space-test-pages (list :ok neoment-space-test-page-one)
                                    (list :ok neoment-space-test-page-two)
                                    (neoment-space-test-state-handler 'pending))
        (let ((buffer (neoment-space-open "!sp:s")))
          (unwind-protect
              (with-current-buffer buffer
                (neoment-space-test-goto "dev (30")
                (neoment-space-test-confirm ?r
                  (neoment-space-remove-room)
                  (should (equal prompts '("Remove dev from Neovim Brasil?"))))
                (should (string-suffix-p
                         "/rooms/%21sp%3As/state/m.space.child/%21dev%3As"
                         (plist-get (car (neoment-space-test-child-requests)) :url))))
            (kill-buffer buffer)))))))

(ert-deftest neoment-space-hierarchy-later-page-fails ()
  (neoment-space-test
    (save-window-excursion
      (let ((paged nil))
        (neoment-test-with-http
            (lambda (args)
              (cond
               ((not (string-search "/hierarchy" (plist-get args :url))) 'pending)
               ((neoment-space-test--from args)
                '(:error (:status 500 :error "Internal error")))
               (paged (list :ok neoment-space-test-page-one))
               (t (list :ok neoment-space-test-hierarchy))))
          (let ((buffer (neoment-space-open "!sp:s")))
            (unwind-protect
                (with-current-buffer buffer
                  (let ((before (buffer-string)))
                    (should (string-search "sala-x" before))
                    (setq paged t)
                    (neoment-space-reload)
                    (should (= (neoment-space-test-hierarchy-count) 3))
                    (should (neoment-test-message-p
                             "Failed to fetch space hierarchy: Internal error"))
                    (should (equal (buffer-string) before))))
              (kill-buffer buffer))))))))

(ert-deftest neoment-space-hierarchy-repeated-token ()
  (neoment-space-test
    (save-window-excursion
      (let ((page-two (copy-tree neoment-space-test-page-two)))
        (setf (alist-get 'next_batch page-two) "t1")
        (neoment-test-with-http
            (neoment-space-test-pages (list :ok neoment-space-test-page-one)
                                      (list :ok page-two))
          (let ((buffer (neoment-space-open "!sp:s")))
            (unwind-protect
                (progn
                  (should (= (neoment-space-test-hierarchy-count) 2))
                  (with-current-buffer buffer
                    (should (string-search "geral (80" (buffer-string)))
                    (should (string-search "dev (30" (buffer-string)))))
              (kill-buffer buffer))))))))

(ert-deftest neoment-space-hierarchy-single-page ()
  (neoment-space-test
    (save-window-excursion
      (neoment-test-with-http
          (neoment-space-test-pages (list :ok neoment-space-test-hierarchy) 'pending)
        (let ((buffer (neoment-space-open "!sp:s")))
          (unwind-protect
              (let ((requests (neoment-space-test-hierarchy-requests)))
                (should (= (length requests) 1))
                (should-not (plist-get (car requests) :query))
                (should (string-search "sala-x" (with-current-buffer buffer (buffer-string)))))
            (kill-buffer buffer)))))))

(defvar neoment-space-test--pending nil
  "The /hierarchy requests held by `neoment-space-test-hold-hierarchy'.")

(ert-deftest neoment-space-hierarchy-buffer-killed-while-paging ()
  (neoment-space-test
    (save-window-excursion
      (let ((neoment-space-test--pending nil))
        (neoment-test-with-http
            (neoment-space-test-hold-hierarchy 'neoment-space-test--pending)
          (let* ((buffer (neoment-space-open "!sp:s"))
                 (callback (plist-get (car neoment-space-test--pending) :callback)))
            (kill-buffer buffer)
            (should (= (length neoment-space-test--pending) 1))
            (funcall callback (list :ok neoment-space-test-page-one))
            (should (= (neoment-space-test-hierarchy-count) 1))
            (should-not (seq-some #'neoment-space-test--from neoment-test--requests))
            ;; An error of the killed load is not shown either.
            (funcall callback '(:error (:status 403 :error "Forbidden")))
            (should-not (neoment-test-message-p
                         "Failed to fetch space hierarchy: Forbidden"))))))))

(ert-deftest neoment-space-hierarchy-buffer-killed-between-pages ()
  (neoment-space-test
    (save-window-excursion
      (let ((neoment-space-test--pending nil))
        (neoment-test-with-http
            (neoment-space-test-hold-hierarchy 'neoment-space-test--pending)
          (let ((buffer (neoment-space-open "!sp:s")))
            (funcall (plist-get (nth 0 neoment-space-test--pending) :callback)
                     (list :ok neoment-space-test-page-one))
            (should (= (length neoment-space-test--pending) 2))
            (kill-buffer buffer)
            ;; Page two of the killed load arrives: no error, no request.
            (let ((page (copy-tree neoment-space-test-page-two)))
              (setf (alist-get 'next_batch page) "t2")
              (funcall (plist-get (nth 1 neoment-space-test--pending) :callback)
                       (list :ok page)))
            (should (= (neoment-space-test-hierarchy-count) 2))
            (should-not (seq-some (lambda (m) (string-search "Failed" m))
                                  neoment-test--messages))))))))

(ert-deftest neoment-space-hierarchy-newer-reload-while-paging ()
  (neoment-space-test
    (save-window-excursion
      (let ((neoment-space-test--pending nil))
        (neoment-test-with-http
            (neoment-space-test-hold-hierarchy 'neoment-space-test--pending)
          (let ((buffer (neoment-space-open "!sp:s")))
            (unwind-protect
                (with-current-buffer buffer
                  ;; The older load gets its first page and waits for the second.
                  (funcall (plist-get (nth 0 neoment-space-test--pending) :callback)
                           (list :ok neoment-space-test-page-one))
                  (should (equal (neoment-space-test--from (nth 1 neoment-space-test--pending))
                                 "t1"))
                  ;; `g' starts a newer load.
                  (revert-buffer)
                  (should (= (length neoment-space-test--pending) 3))
                  (should-not (neoment-space-test--from (nth 2 neoment-space-test--pending)))
                  ;; The older load's second page arrives and is dropped.
                  (let ((page (copy-tree neoment-space-test-page-two)))
                    (setf (alist-get 'next_batch page) "t2")
                    (funcall (plist-get (nth 1 neoment-space-test--pending) :callback)
                             (list :ok page)))
                  (should (= (length neoment-space-test--pending) 3))
                  (should (equal (buffer-string) "Loading space..."))
                  ;; An error of the superseded load is dropped too.
                  (funcall (plist-get (nth 1 neoment-space-test--pending) :callback)
                           '(:error (:status 500 :error "Internal error")))
                  (should-not (neoment-test-message-p
                               "Failed to fetch space hierarchy: Internal error"))
                  (should (= (neoment-space-test-hierarchy-count) 3))
                  ;; Only the newer load renders.
                  (funcall (plist-get (nth 2 neoment-space-test--pending) :callback)
                           (list :ok neoment-space-test-hierarchy))
                  (should (string-search "sala-x" (buffer-string))))
              (kill-buffer buffer))))))))

(ert-deftest neoment-space-hierarchy-older-response-late ()
  (neoment-space-test
    (save-window-excursion
      (let ((neoment-space-test--pending nil))
        (neoment-test-with-http
            (neoment-space-test-hold-hierarchy 'neoment-space-test--pending)
          (let ((buffer (neoment-space-open "!sp:s")))
            (unwind-protect
                (with-current-buffer buffer
                  (neoment-space-reload)
                  (should (= (length neoment-space-test--pending) 2))
                  (funcall (plist-get (nth 1 neoment-space-test--pending) :callback)
                           (list :ok neoment-space-test-hierarchy))
                  (let ((newer (buffer-string)))
                    (should (string-search "sala-x" newer))
                    (funcall (plist-get (nth 0 neoment-space-test--pending) :callback)
                             (list :ok neoment-space-test-page-two))
                    (should (equal (buffer-string) newer))
                    (should-not (string-search "dev (30" (buffer-string)))))
              (kill-buffer buffer))))))))

;;;; Paging guards

(defun neoment-space-test--paged-load (pages)
  "Open the space buffer answering /hierarchy with PAGES in order.
Each element of PAGES is the response of one request; the requests
after the last one stay unanswered.  Return a cons of the buffer text
and the `from' values of the /hierarchy requests, and kill the buffer."
  (let ((remaining pages))
    (neoment-test-with-http
        (lambda (args)
          (if (and (string-search "/hierarchy" (plist-get args :url)) remaining)
              (list :ok (pop remaining))
            'pending))
      (let ((buffer (neoment-space-open "!sp:s")))
        (unwind-protect
            (cons (with-current-buffer buffer (buffer-string))
                  (mapcar #'neoment-space-test--from
                          (neoment-space-test-hierarchy-requests)))
          (kill-buffer buffer))))))

(defun neoment-space-test--page (json next)
  "Return the hierarchy page decoded from JSON with `next_batch' NEXT."
  (let ((page (copy-tree (neoment-json-decode json))))
    (setf (alist-get 'next_batch page) next)
    page))

(ert-deftest neoment-space-hierarchy-empty-next-batch ()
  (neoment-space-test
    (save-window-excursion
      (let* ((page (copy-tree neoment-space-test-hierarchy))
             (result (progn (setf (alist-get 'next_batch page) "")
                            (neoment-space-test--paged-load
                             (list page neoment-space-test-page-two)))))
        (should (equal (cdr result) '(nil)))
        (should (string-search "sala-x" (car result)))
        (should-not (string-search "dev (30" (car result)))))))

(ert-deftest neoment-space-hierarchy-token-cycle ()
  (neoment-space-test
    (save-window-excursion
      ;; t1 -> t2 -> t1 again: the repeated t1 is not sent.
      (let ((result (neoment-space-test--paged-load
                     (list neoment-space-test-page-one
                           (neoment-space-test--page
                            "{\"rooms\":[{\"room_id\":\"!dev:s\",\"name\":\"dev\",
                              \"num_joined_members\":30,\"children_state\":[]}]}"
                            "t2")
                           (neoment-space-test--page
                            "{\"rooms\":[{\"room_id\":\"!x:s\",\"name\":\"sala-x\",
                              \"num_joined_members\":5,\"children_state\":[]}]}"
                            "t1")))))
        (should (equal (cdr result) '(nil "t1" "t2")))
        (should (string-search "geral (80" (car result)))
        (should (string-search "dev (30" (car result)))))))

(ert-deftest neoment-space-hierarchy-empty-rooms-page ()
  (neoment-space-test
    (save-window-excursion
      ;; A page without rooms ends the paging even with a new token.
      (let ((result (neoment-space-test--paged-load
                     (list neoment-space-test-page-one
                           (neoment-space-test--page "{\"rooms\":[]}" "t2")
                           neoment-space-test-page-two))))
        (should (equal (cdr result) '(nil "t1")))
        (should (string-search "geral (80" (car result)))
        (should-not (string-search "dev (30" (car result)))))))

(ert-deftest neoment-space-hierarchy-action-reload-while-paging ()
  (neoment-space-test
    (save-window-excursion
      (let ((neoment-space-test--pending nil)
            (hold (neoment-space-test-hold-hierarchy 'neoment-space-test--pending))
            (state (neoment-space-test-state-handler)))
        (neoment-test-with-http
            (lambda (args)
              (if (string-search "/hierarchy" (plist-get args :url))
                  (funcall hold args)
                (funcall state args)))
          (let ((buffer (neoment-space-open "!sp:s")))
            (unwind-protect
                (with-current-buffer buffer
                  (funcall (plist-get (nth 0 neoment-space-test--pending) :callback)
                           (list :ok neoment-space-test-hierarchy))
                  ;; A reload waits for its second page.
                  (neoment-space-reload)
                  (funcall (plist-get (nth 1 neoment-space-test--pending) :callback)
                           (list :ok neoment-space-test-page-one))
                  (should (= (length neoment-space-test--pending) 3))
                  (let ((before (buffer-string)))
                    ;; `s' succeeds and starts a newer load.
                    (neoment-space-test-goto "geral (80")
                    (neoment-space-test-no-prompt
                      (neoment-space-toggle-suggested))
                    (should (neoment-test-message-p
                             "Marked geral as suggested in Neovim Brasil"))
                    (should (= (length neoment-space-test--pending) 4))
                    (should-not (neoment-space-test--from (nth 3 neoment-space-test--pending)))
                    ;; The older page two arrives and is dropped.
                    (funcall (plist-get (nth 2 neoment-space-test--pending) :callback)
                             (list :ok (neoment-space-test--page
                                        "{\"rooms\":[{\"room_id\":\"!dev:s\",\"name\":\"dev\",
                                          \"num_joined_members\":30,\"children_state\":[]}]}"
                                        "t2")))
                    (should (= (neoment-space-test-hierarchy-count) 4))
                    (should (equal (buffer-string) before))
                    (should-not (string-search "dev (30" (buffer-string)))))
              (kill-buffer buffer))))))))

;;;;; Commands outside a space buffer

(ert-deftest neoment-space-reload-outside-space-buffer ()
  (neoment-space-test
    (with-temp-buffer
      (let ((err (should-error (neoment-space-reload) :type 'user-error)))
        (should (equal (cadr err) "Not in a space buffer")))
      (should (= (neoment-space-test-hierarchy-count) 0))
      (should-not (local-variable-p 'neoment-space--load))
      (should-not neoment-test--requests))))

(ert-deftest neoment-space-add-room-outside-space-buffer ()
  (neoment-space-test
    (neoment-space-test-member-room "!r:s" "dev")
    (with-temp-buffer
      (let ((picked nil))
        (cl-letf (((symbol-function 'neoment-rooms-pick)
                   (lambda (&rest _) (setq picked t))))
          (let ((err (should-error (neoment-space-add-room) :type 'user-error)))
            (should (equal (cadr err) "Not in a space buffer"))))
        (should-not picked))
      (should-not neoment-test--requests))))

(ert-deftest neoment-space-create-room-outside-space-buffer ()
  (neoment-space-test
    (with-temp-buffer
      (cl-letf (((symbol-function 'read-string)
                 (lambda (&rest _) (ert-fail "Unexpected prompt"))))
        (neoment-space-test-no-prompt
          (let ((err (should-error (neoment-space-create-room) :type 'user-error)))
            (should (equal (cadr err) "Not in a space buffer")))))
      (should-not neoment-test--requests))))

(ert-deftest neoment-space-quit-outside-space-buffer ()
  (neoment-space-test
    (with-temp-buffer
      (let ((buffer (current-buffer))
            (err (should-error (neoment-space-quit) :type 'user-error)))
        (should (equal (cadr err) "Not in a space buffer"))
        (should (buffer-live-p buffer))))))

;; A space line yanked into another buffer keeps its
;; `neoment-space-item' property, so the item alone is no proof of a
;; space buffer.
(defun neoment-space-test--yank-line-and-run (command)
  "Copy the geral line of the space buffer to a temp buffer, run COMMAND.
Return the error COMMAND signals; it must be a `user-error'."
  (let (line err)
    (neoment-space-test-buffer (neoment-space-test-state-handler)
      (neoment-space-test-goto "geral (80")
      (setq line (buffer-substring (line-beginning-position) (line-end-position)))
      (should (plist-get (get-text-property 0 'neoment-space-item line) :parent))
      (setq neoment-test--requests nil)
      (with-temp-buffer
        (insert line)
        (goto-char (point-min))
        (neoment-space-test-confirm ?r
          (setq err (should-error (funcall command) :type 'user-error))
          (should-not prompts)))
      (should-not neoment-test--requests))
    err))

(ert-deftest neoment-space-remove-room-outside-space-buffer ()
  (should (equal (cadr (neoment-space-test--yank-line-and-run #'neoment-space-remove-room))
                 "Not in a space buffer")))

(ert-deftest neoment-space-toggle-suggested-outside-space-buffer ()
  (should (equal (cadr (neoment-space-test--yank-line-and-run
                        #'neoment-space-toggle-suggested))
                 "Not in a space buffer")))

(ert-deftest neoment-space-revert-in-space-buffer-reloads ()
  (neoment-space-test-buffer (lambda (_) 'pending)
    (setq neoment-test--requests nil)
    (revert-buffer)
    (let ((request (seq-find (lambda (r) (string-search "/hierarchy" (plist-get r :url)))
                             neoment-test--requests)))
      (should request)
      (should (string-search "/rooms/%21sp%3As/hierarchy" (plist-get request :url))))))

;;;;; Preview (p)

(defun neoment-space-test--with-props (hierarchy id &rest props)
  "Add the alist PROPS (KEY VALUE ...) to the entry ID of HIERARCHY; return it."
  (let ((entry (seq-find (lambda (r) (equal (alist-get 'room_id r) id))
                         (alist-get 'rooms hierarchy))))
    (cl-loop for (key value) on props by #'cddr
             do (setf (alist-get key (cdr entry)) value))
    hierarchy))

(defun neoment-space-test--preview-buffers ()
  "Return the live preview buffers."
  (seq-filter (lambda (b) (eq (buffer-local-value 'major-mode b) 'neoment-preview-mode))
              (buffer-list)))

(defmacro neoment-space-test-preview (hierarchy handler &rest body)
  "Open the space buffer of !sp:s with HIERARCHY and run BODY in it.
HANDLER answers the requests other than /hierarchy.  Deferred
functions are recorded in `deferred', newest first.  Preview buffers
are killed afterwards."
  (declare (indent 2))
  `(let ((neoment-space-test--rooms-response ,hierarchy)
         (deferred nil))
     (cl-letf (((symbol-function 'neoment--defer)
                (lambda (f &rest args) (push (cons f args) deferred))))
       (unwind-protect
           (neoment-space-test-buffer ,handler ,@body)
         (mapc #'kill-buffer (neoment-space-test--preview-buffers))))))

(ert-deftest neoment-space-preview-badge ()
  (neoment-space-test
    (let* ((room (neoment-icon 'room))
           (joined (substring-no-properties (neoment-faces-bubble "Joined")))
           (suggested (substring-no-properties (neoment-faces-bubble "Suggested")))
           (preview (substring-no-properties (neoment-faces-bubble "Preview")))
           (hierarchy (neoment-space-test--with-props
                       (neoment-space-test--hierarchy-with
                        "!geral:s" "{\"via\":[\"s\"],\"suggested\":true}")
                       "!geral:s" 'world_readable t)))
      (neoment-space-test--with-props hierarchy "!off:s" 'world_readable :false)
      (neoment-space-test--with-props hierarchy "!sub:s" 'world_readable t)
      (neoment-space-test--with-props hierarchy "!sp:s" 'world_readable t)
      (let ((lines (neoment-space-test--lines-of hierarchy)))
        ;; After Suggested, before the name.
        (should (member (concat "  " room "  " suggested " " preview " geral (80 members)")
                        lines))
        ;; Not world readable, a space, the root: no bubble.
        (should (member (concat "  " room "  (No Name) (40 members)") lines))
        (should-not (seq-some (lambda (l) (and (string-search "Subespaco" l)
                                               (string-search "Preview" l)))
                              lines))
        (should-not (string-search "Preview" (car lines))))
      ;; Joined: no bubble.
      (puthash "@me:s" t (neoment-room-members (neoment-get-room "!geral:s")))
      (let ((line (seq-find (lambda (l) (string-search "geral" l))
                            (neoment-space-test--lines-of hierarchy))))
        (should (string-search joined line))
        (should-not (string-search "Preview" line))))))

(ert-deftest neoment-space-preview-item-fields ()
  (neoment-space-test
    (let* ((hierarchy (neoment-space-test--with-props
                       (copy-tree neoment-space-test-hierarchy)
                       "!geral:s" 'world_readable t 'join_rule "knock"
                       'canonical_alias "#geral:s"))
           (line (seq-find (lambda (l) (string-search "geral" l))
                           (neoment-space--tree "!sp:s" (alist-get 'rooms hierarchy))))
           (item (get-text-property 0 'neoment-space-item line)))
      (should (eq (plist-get item :world-readable) t))
      (should (equal (plist-get item :join-rule) "knock"))
      (should (equal (plist-get item :alias) "#geral:s")))))

(ert-deftest neoment-space-preview-child-and-join ()
  (let (opened)
    (neoment-space-test-preview
        (neoment-space-test--with-props
         (neoment-space-test--hierarchy-with "!geral:s" "{\"via\":[\"s2\"]}")
         "!geral:s" 'world_readable t 'join_rule "public")
        (lambda (args)
          (let ((url (plist-get args :url)))
            (cond
             ((string-search "/room_summary/" url)
              '(:ok ((room_id . "!geral:s") (name . "geral") (world_readable . t))))
             ((string-search "/messages" url)
              (list :ok `((chunk . (((type . "m.room.message") (event_id . "$1")
                                     (sender . "@a:s") (origin_server_ts . 1000)
                                     (content . ((msgtype . "m.text") (body . "oi"))))))
                          (end . "t1"))))
             ((string-search "/join/" url) '(:ok ((room_id . "!geral:s"))))
             (t 'pending))))
      (should (eq (keymap-lookup neoment-space-mode-map "p") 'neoment-space-preview))
      (neoment-space-test-goto "geral (80")
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push id opened))))
        (call-interactively (keymap-lookup neoment-space-mode-map "p"))
        (let ((summary (seq-find (lambda (r) (string-search "/room_summary/"
                                                             (plist-get r :url)))
                                 neoment-test--requests)))
          (should (string-suffix-p "/room_summary/%21geral%3As" (plist-get summary :url)))
          (should (member "s2" (alist-get 'via (plist-get summary :query)))))
        (let ((preview (car (neoment-space-test--preview-buffers))))
          (should preview)
          (should (equal (buffer-local-value 'neoment-preview--id preview) "!geral:s"))
          (cl-letf (((symbol-function 'read-multiple-choice)
                     (lambda (&rest _) '(?j "Join"))))
            (with-current-buffer preview (neoment-preview-join)))
          (let ((join (seq-find (lambda (r) (string-search "/join/" (plist-get r :url)))
                                neoment-test--requests)))
            (should (member "s2" (alist-get 'via (plist-get join :query)))))
          (should-not (buffer-live-p preview))
          (should (equal opened '("!geral:s"))))))))

(ert-deftest neoment-space-preview-no-item ()
  (neoment-space-test-preview nil (lambda (_) 'pending)
    (neoment-space-test-goto "Topic:")
    (setq neoment-test--requests nil)
    (neoment-space-preview)
    (should (neoment-test-message-p "No room or space under the cursor"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-space-preview-unreadable-joined-and-space ()
  (let (opened)
    (neoment-space-test-preview
        (neoment-space-test--with-props (copy-tree neoment-space-test-hierarchy)
                                        "!off:s" 'world_readable :false 'join_rule "public")
        (lambda (_) 'pending)
      (cl-letf (((symbol-function 'neoment-room-open) (lambda (id) (push (list 'room id) opened)))
                ((symbol-function 'neoment-space-open)
                 (lambda (id) (push (list 'space id) opened))))
        ;; Not world readable: the question, no /messages.
        (neoment-space-test-goto "(No Name) (40")
        (setq neoment-test--requests nil)
        (let (offered)
          (cl-letf (((symbol-function 'read-multiple-choice)
                     (lambda (prompt choices &rest _)
                       (should (equal prompt
                                      "This room can't be previewed; join it to read messages"))
                       (setq offered (mapcar #'cadr choices))
                       '(?c "Cancel"))))
            (neoment-space-preview))
          (should (equal offered '("Join" "Cancel"))))
        (should-not neoment-test--requests)
        ;; Joined child: opens.
        (puthash "@me:s" t (neoment-room-members (neoment-get-room "!geral:s")))
        (neoment-space-test-goto "geral (80")
        (neoment-space-preview)
        (should (equal (car opened) '(room "!geral:s")))
        ;; Sub-space: its space buffer, no join.
        (neoment-space-test-goto "Subespaco")
        (neoment-space-preview)
        (should (equal (car opened) '(space "!sub:s")))
        (should-not (seq-some (lambda (u) (string-search "/join/" u))
                              (neoment-test-request-urls)))))))

;;;;; Create a space (C)

(defmacro neoment-space-test-answers (answers &rest body)
  "Run BODY answering the creation prompts with ANSWERS, in order.
A string answers `read-string', a character `read-multiple-choice',
and `quit' quits the prompt.  The prompts shown are in `prompts', and
the choices offered by each `read-multiple-choice' are in `offered'."
  (declare (indent 1))
  `(let ((prompts nil)
         (offered nil)
         (answers ,answers))
     (cl-letf (((symbol-function 'read-string)
                (lambda (prompt &rest _)
                  (setq prompts (append prompts (list prompt)))
                  (let ((answer (pop answers)))
                    (when (eq answer 'quit) (signal 'quit nil))
                    (should (stringp answer))
                    answer)))
               ((symbol-function 'read-multiple-choice)
                (lambda (prompt choices &rest _)
                  (setq prompts (append prompts (list prompt)))
                  (setq offered (append offered (list choices)))
                  (let ((answer (pop answers)))
                    (when (eq answer 'quit) (signal 'quit nil))
                    (should (assq answer choices))
                    (assq answer choices)))))
       ,@body)))

(defun neoment-space-test-create-requests ()
  "Return the captured createRoom requests."
  (seq-filter (lambda (r) (string-search "/createRoom" (plist-get r :url)))
              neoment-test--requests))

(defun neoment-space-test-space-buffer (id)
  "Return the space buffer of ID, or nil."
  (seq-find (lambda (b) (and (eq (buffer-local-value 'major-mode b) 'neoment-space-mode)
                             (equal (buffer-local-value 'neoment-space--id b) id)))
            (buffer-list)))

(defmacro neoment-space-test-cleanup (&rest body)
  "Run BODY, then kill the space buffer of !new:s."
  (declare (indent 0))
  `(unwind-protect (save-window-excursion ,@body)
     (let ((buffer (neoment-space-test-space-buffer "!new:s")))
       (when buffer (kill-buffer buffer)))))

(ert-deftest neoment-space-create-body-private ()
  (neoment-space-test
    (let ((body (neoment-space--create-body
                 '(:name "Emacs" :topic "" :public nil :restricted nil :alias nil))))
      (should (equal (neoment-json-encode body)
                     (concat "{\"name\":\"Emacs\",\"preset\":\"private_chat\","
                             "\"visibility\":\"private\","
                             "\"creation_content\":{\"type\":\"m.space\"},"
                             "\"power_level_content_override\":{\"events_default\":100}}")))
      (should-not (assq 'topic body))
      (should-not (assq 'room_alias_name body))
      (should-not (assq 'initial_state body)))))

(ert-deftest neoment-space-create-body-public ()
  (neoment-space-test
    (let ((body (neoment-space--create-body
                 '(:name "Emacs" :topic "All about Emacs" :public t :alias "emacs-br"))))
      (should (equal (alist-get 'topic body) "All about Emacs"))
      (should (equal (alist-get 'preset body) "public_chat"))
      (should (equal (alist-get 'visibility body) "public"))
      (should (equal (alist-get 'room_alias_name body) "emacs-br"))
      (should (equal (neoment-json-get body 'creation_content 'type) "m.space"))
      (should (equal (neoment-json-get body 'power_level_content_override 'events_default)
                     100)))))

(ert-deftest neoment-space-create-body-parent ()
  (neoment-space-test
    (let ((body (neoment-space--create-body '(:name "Docs" :topic "" :public nil) "!sp:s")))
      (should (equal (neoment-json-encode (alist-get 'initial_state body))
                     (concat "[{\"type\":\"m.space.parent\",\"state_key\":\"!sp:s\","
                             "\"content\":{\"via\":[\"s\"],\"canonical\":true}}]"))))))

(ert-deftest neoment-space-create-body-restricted ()
  (neoment-space-test
    (let ((body (neoment-space--create-body
                 '(:name "Docs" :topic "" :public nil :restricted t :alias nil) "!sp:s")))
      (should (equal (neoment-json-encode body)
                     (concat "{\"name\":\"Docs\",\"preset\":\"private_chat\","
                             "\"visibility\":\"private\","
                             "\"creation_content\":{\"type\":\"m.space\"},"
                             "\"power_level_content_override\":{\"events_default\":100},"
                             "\"initial_state\":["
                             "{\"type\":\"m.space.parent\",\"state_key\":\"!sp:s\","
                             "\"content\":{\"via\":[\"s\"],\"canonical\":true}},"
                             "{\"type\":\"m.room.join_rules\",\"state_key\":\"\","
                             "\"content\":{\"join_rule\":\"restricted\","
                             "\"allow\":[{\"type\":\"m.room_membership\","
                             "\"room_id\":\"!sp:s\"}]}}]}"))))))

(ert-deftest neoment-space-read-new-space-private ()
  (neoment-space-test-answers '("  Emacs " "" ?i)
    (should (equal (neoment-space--read-new-space)
                   '(:name "Emacs" :topic "" :public nil :restricted nil :alias nil)))
    (should (equal prompts '("Space name: " "Space topic (empty to skip): "
                             "Space visibility:")))
    (should (equal offered '(((?i "invite only") (?p "public")))))))

(ert-deftest neoment-space-read-new-space-space-members ()
  (neoment-space-test-answers '("Docs" "" ?s)
    (should (equal (neoment-space--read-new-space "Neovim Brasil")
                   '(:name "Docs" :topic "" :public nil :restricted t :alias nil)))
    (should (equal offered '(((?s "space members" "Members of Neovim Brasil can join")
                              (?i "invite only") (?p "public")))))
    (should (equal prompts '("Space name: " "Space topic (empty to skip): "
                             "Space visibility:")))))

(ert-deftest neoment-space-read-new-space-public ()
  (neoment-space-test-answers '("Emacs" " All about Emacs " ?p " emacs-br ")
    (should (equal (neoment-space--read-new-space)
                   '(:name "Emacs" :topic "All about Emacs" :public t :restricted nil
                     :alias "emacs-br")))
    (should (equal (car (last prompts)) "Space address (e.g. my-space): "))))

(ert-deftest neoment-space-read-new-space-empty-name ()
  (neoment-space-test-answers '("   ")
    (let ((err (should-error (neoment-space--read-new-space) :type 'user-error)))
      (should (equal (cadr err) "The space name cannot be empty")))
    (should (equal prompts '("Space name: ")))))

(ert-deftest neoment-space-read-new-space-bad-address ()
  (dolist (address '("#emacs:s" "my space" "" "   " "emacs:s"))
    (neoment-space-test-answers (list "Emacs" "" ?p address)
      (let ((err (should-error (neoment-space--read-new-space) :type 'user-error)))
        (should (equal (cadr err)
                       "The space address must be a name like my-space, without # or :server"))))))

(ert-deftest neoment-space-create-logged-out ()
  (neoment-space-test
    (setq neoment--client nil)
    (neoment-space-test-no-prompt
      (cl-letf (((symbol-function 'read-string)
                 (lambda (&rest _) (ert-fail "Unexpected prompt"))))
        (neoment-create-space)))
    (should (neoment-test-message-p "Not logged in"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-space-create-success ()
  (neoment-space-test
    (neoment-space-test-cleanup
      (neoment-test-with-http
          (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
        (neoment-space-test-answers '("Emacs" "" ?i)
          (neoment-create-space)
          (should (equal offered '(((?i "invite only") (?p "public"))))))
        (let ((request (car (neoment-space-test-create-requests))))
          (should (eq (plist-get request :method) 'post))
          (should (equal (alist-get 'preset (plist-get request :json)) "private_chat")))
        (should (neoment-test-message-p "Creating space Emacs..."))
        (should (neoment-test-message-p "Created space Emacs"))
        (should (neoment-space-test-space-buffer "!new:s"))
        (should (seq-find (lambda (u) (string-search "/rooms/%21new%3As/hierarchy" u))
                          (neoment-test-request-urls)))))))

(ert-deftest neoment-space-create-success-minibuffer-busy ()
  (neoment-space-test
    (neoment-space-test-cleanup
      (neoment-test-with-http
          (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
        (let ((window (selected-window)))
          (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window)))
            (neoment-space-test-answers '("Emacs" "" ?i)
              (neoment-create-space)))
          (should (eq (selected-window) window)))
        (should (neoment-test-message-p "Created space Emacs"))
        (should (neoment-test-message-p
                 "Emacs not opened: minibuffer is busy; open it from the room list"))
        (should-not (neoment-space-test-space-buffer "!new:s"))))))

(ert-deftest neoment-space-create-alias-taken ()
  (neoment-space-test
    (neoment-space-test-cleanup
      (neoment-test-with-http
          (neoment-space-test-create-handler
           '(:error (:status 400 :errcode "M_ROOM_IN_USE" :error "Room alias already taken")))
        (neoment-space-test-answers '("Emacs" "All about Emacs" ?p "emacs-br")
          (neoment-create-space))
        (should (equal (alist-get 'room_alias_name
                                  (plist-get (car (neoment-space-test-create-requests)) :json))
                       "emacs-br"))
        (should (neoment-test-message-p "Error creating space: Room alias already taken"))
        (should-not (neoment-test-message-p "Created space Emacs"))
        (should-not (neoment-space-test-space-buffer "!new:s"))))))

(ert-deftest neoment-space-create-quit-at-visibility ()
  (neoment-space-test
    (neoment-space-test-answers '("Emacs" "" quit)
      (should (eq (condition-case nil (progn (neoment-create-space) 'done) (quit 'quit))
                  'quit)))
    (should-not neoment-test--requests)))

(ert-deftest neoment-space-create-no-room-id ()
  (neoment-space-test
    (neoment-space-test-cleanup
      (neoment-test-with-http (neoment-space-test-create-handler '(:ok nil))
        (let ((opened nil))
          (cl-letf (((symbol-function 'neoment-rooms-open-room)
                     (lambda (id &rest _) (push id opened))))
            (neoment-space-test-answers '("Emacs" "" ?i)
              (neoment-create-space)))
          (should-not opened))
        (should (neoment-test-message-p "Error creating space: No room id in the answer"))
        (should-not (neoment-test-message-p "Created space Emacs"))
        (should-not neoment-space--created)
        (should-not (seq-find (lambda (b) (eq (buffer-local-value 'major-mode b)
                                              'neoment-space-mode))
                              (buffer-list)))))))

;;;;; Create a subspace (C in a space buffer)

(ert-deftest neoment-space-create-subspace-key ()
  (should (eq (keymap-lookup neoment-space-mode-map "C") 'neoment-space-create-subspace))
  (should (eq (keymap-lookup neoment-space-mode-map "c s") 'neoment-space-create-subspace)))

(ert-deftest neoment-space-create-subspace-outside-space-buffer ()
  (neoment-space-test
    (with-temp-buffer
      (neoment-space-test-answers '()
        (let ((err (should-error (neoment-space-create-subspace) :type 'user-error)))
          (should (equal (cadr err) "Not in a space buffer")))
        (should-not prompts)))
    (should-not neoment-test--requests)))

(ert-deftest neoment-space-create-subspace-not-member ()
  (neoment-space-test-buffer (lambda (_) 'pending)
    (remhash "@me:s" (neoment-room-members (neoment-get-room "!sp:s")))
    (setq neoment-test--requests nil)
    (neoment-space-test-answers '()
      (neoment-space-create-subspace)
      (should-not prompts))
    (should (neoment-test-message-p "Join this space to create a subspace in it"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-space-create-subspace-unjoined-preview ()
  (neoment-space-test-unjoined '(:ok ((rooms . [])))
    (should-not (neoment-has-room "!abc:s"))
    (setq neoment-test--requests nil)
    (neoment-space-test-answers '()
      (neoment-space-create-subspace)
      (should-not prompts))
    (should (neoment-test-message-p "Join this space to create a subspace in it"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-space-create-subspace-in-just-created-space ()
  (neoment-space-test
    (neoment-space-test-cleanup
      (neoment-test-with-http
          (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
        (neoment-space-test-answers '("Emacs" "" ?i)
          (neoment-create-space))
        ;; Sync has not delivered the new space yet.
        (should-not (neoment-has-room "!new:s"))
        (setq neoment-test--requests nil)
        (with-current-buffer (neoment-space-test-space-buffer "!new:s")
          (neoment-space-test-answers '("Docs" "" ?i)
            (neoment-space-create-subspace)
            (should (equal prompts '("Space name: " "Space topic (empty to skip): "
                                     "Space visibility:")))))
        (should-not (neoment-test-message-p "Join this space to create a subspace in it"))
        (let ((create (car (neoment-space-test-create-requests))))
          (should (equal (neoment-json-encode
                          (alist-get 'initial_state (plist-get create :json)))
                         (concat "[{\"type\":\"m.space.parent\",\"state_key\":\"!new:s\","
                                 "\"content\":{\"via\":[\"s\"],\"canonical\":true}}]"))))
        (should (seq-find (lambda (u) (string-search "/rooms/%21new%3As/state/m.space.child/" u))
                          (neoment-test-request-urls)))))))

(ert-deftest neoment-space-create-subspace-parent-buffer-killed ()
  (neoment-space-test-cleanup
    (let ((create nil)
          (child nil))
      (neoment-space-test-buffer
          (lambda (args)
            (let ((url (plist-get args :url)))
              (cond ((string-search "/createRoom" url)
                     (setq create (plist-get args :callback))
                     'pending)
                    ((string-search "/state/m.space.child/" url)
                     (setq child (plist-get args :callback))
                     'pending)
                    (t 'pending))))
        (neoment-space-test-answers '("Docs" "" ?i)
          (neoment-space-create-subspace))
        (kill-buffer (current-buffer))
        (should create)
        (funcall create '(:ok ((room_id . "!new:s"))))
        (should child)
        (funcall child '(:ok ((event_id . "$e"))))
        (should (neoment-test-message-p "Created space Docs in Neovim Brasil"))
        (should (member "!new:s" (neoment-room-space-rooms (neoment-get-room "!sp:s"))))
        (should (neoment-space-test-space-buffer "!new:s"))))))

(ert-deftest neoment-space-create-subspace-no-permission ()
  (neoment-space-test-buffer (lambda (_) 'pending)
    (neoment-space-test-deny)
    (setq neoment-test--requests nil)
    (neoment-space-test-answers '()
      (neoment-space-create-subspace)
      (should-not prompts))
    (should (neoment-test-message-p
             "You do not have permission to manage rooms in this space"))
    (should-not neoment-test--requests)))

(ert-deftest neoment-space-create-subspace-added ()
  (neoment-space-test-cleanup
    (neoment-space-test-buffer
        (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
      (let ((refreshes 0))
        (cl-letf (((symbol-function 'neoment-rooms-schedule-refresh)
                   (lambda () (cl-incf refreshes))))
          (neoment-space-test-answers '("Docs" "" ?i)
            (neoment-space-create-subspace)))
        (should (= refreshes 1)))
      (let ((create (car (neoment-space-test-create-requests))))
        (should (equal (neoment-json-encode
                        (alist-get 'initial_state (plist-get create :json)))
                       (concat "[{\"type\":\"m.space.parent\",\"state_key\":\"!sp:s\","
                               "\"content\":{\"via\":[\"s\"],\"canonical\":true}}]"))))
      (let ((request (car (neoment-space-test-child-requests))))
        (should (eq (plist-get request :method) 'put))
        (should (string-suffix-p "/rooms/%21sp%3As/state/m.space.child/%21new%3As"
                                 (plist-get request :url)))
        (should (equal (neoment-space-test-body request) "{\"via\":[\"s\"]}")))
      (should (member "!new:s" (neoment-room-space-rooms (neoment-get-room "!sp:s"))))
      (should (neoment-test-message-p "Created space Docs in Neovim Brasil"))
      (should (= (seq-count (lambda (u) (string-search "/rooms/%21sp%3As/hierarchy" u))
                            (neoment-test-request-urls))
                 2))
      (should (neoment-space-test-space-buffer "!new:s"))
      (should (seq-find (lambda (u) (string-search "/rooms/%21new%3As/hierarchy" u))
                        (neoment-test-request-urls))))))

(ert-deftest neoment-space-create-subspace-added-minibuffer-busy ()
  (neoment-space-test-cleanup
    (neoment-space-test-buffer
        (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
      (let ((window (selected-window)))
        (cl-letf (((symbol-function 'active-minibuffer-window) (lambda () 'window)))
          (neoment-space-test-answers '("Docs" "" ?i)
            (neoment-space-create-subspace)))
        (should (eq (selected-window) window)))
      (should (member "!new:s" (neoment-room-space-rooms (neoment-get-room "!sp:s"))))
      (should (neoment-test-message-p "Created space Docs in Neovim Brasil"))
      ;; The parent is still reloaded.
      (should (= (seq-count (lambda (u) (string-search "/rooms/%21sp%3As/hierarchy" u))
                            (neoment-test-request-urls))
                 2))
      (should (neoment-test-message-p
               "Docs not opened: minibuffer is busy; open it from the room list"))
      (should-not (neoment-space-test-space-buffer "!new:s")))))

(ert-deftest neoment-space-create-subspace-space-members ()
  (neoment-space-test-cleanup
    (neoment-space-test-buffer
        (neoment-space-test-create-handler '(:ok ((room_id . "!new:s"))))
      (neoment-space-test-answers '("Docs" "" ?s)
        (neoment-space-create-subspace)
        (should (equal (mapcar #'car (car offered)) '(?s ?i ?p))))
      (let ((json (plist-get (car (neoment-space-test-create-requests)) :json)))
        (should (equal (alist-get 'preset json) "private_chat"))
        (should (equal (alist-get 'visibility json) "private"))
        (should-not (assq 'room_alias_name json))
        (should (equal (neoment-json-encode (alist-get 'initial_state json))
                       (concat "[{\"type\":\"m.space.parent\",\"state_key\":\"!sp:s\","
                               "\"content\":{\"via\":[\"s\"],\"canonical\":true}},"
                               "{\"type\":\"m.room.join_rules\",\"state_key\":\"\","
                               "\"content\":{\"join_rule\":\"restricted\","
                               "\"allow\":[{\"type\":\"m.room_membership\","
                               "\"room_id\":\"!sp:s\"}]}}]"))))
      (should (car (neoment-space-test-child-requests)))
      (should (neoment-test-message-p "Created space Docs in Neovim Brasil"))
      (should (neoment-space-test-space-buffer "!new:s")))))

(ert-deftest neoment-space-create-never-encrypted ()
  (let ((neoment-crypto-program "sh"))
    (neoment-space-test-buffer (lambda (_) 'pending)
      (dolist (case '((neoment-create-space ?i ?p) (neoment-space-create-subspace ?s ?i ?p)))
        (dolist (visibility (cdr case))
          (setq neoment-test--requests nil)
          (cl-letf* ((fail (lambda (prompt &rest _) (ert-fail (list "Unexpected prompt" prompt))))
                     ((symbol-function 'completing-read) fail)
                     ((symbol-function 'y-or-n-p) fail))
            (neoment-space-test-answers (append (list "Docs" "" visibility)
                                                (and (eq visibility ?p) '("docs")))
              (funcall (car case))))
          (let ((requests (neoment-space-test-create-requests)))
            (should (= (length requests) 1))
            (should-not (string-search "m.room.encryption"
                                       (neoment-space-test-body (car requests))))))))))

(ert-deftest neoment-space-create-subspace-child-refused ()
  (neoment-space-test-cleanup
    (neoment-space-test-buffer
        (neoment-space-test-create-handler '(:ok ((room_id . "!new:s")))
                                           '(:error (:status 403 :error "Forbidden")))
      (neoment-space-test-answers '("Docs" "" ?i)
        (neoment-space-create-subspace))
      (should (neoment-test-message-p
               "Created space Docs, but could not add it to Neovim Brasil: Forbidden"))
      (should-not (member "!new:s" (neoment-room-space-rooms (neoment-get-room "!sp:s"))))
      (should (neoment-space-test-space-buffer "!new:s")))))

(ert-deftest neoment-space-create-subspace-creation-fails ()
  (neoment-space-test-cleanup
    (neoment-space-test-buffer
        (neoment-space-test-create-handler '(:error (:status 400 :error "Bad request")))
      (neoment-space-test-answers '("Docs" "" ?i)
        (neoment-space-create-subspace))
      (should (neoment-test-message-p "Error creating space: Bad request"))
      (should-not (neoment-space-test-child-requests))
      (should-not (neoment-space-test-space-buffer "!new:s")))))

(provide 'neoment-space-info-test)
;;; neoment-space-info-test.el ends here

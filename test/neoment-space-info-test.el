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
                     '(:room-id "!geral:s" :via ("s") :is-space nil))))))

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
                (cl-letf (((symbol-function 'neoment-rooms-open-room) (lambda (id) (push id opened))))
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

(ert-deftest neoment-space-hierarchy-error ()
  (neoment-space-test
    (save-window-excursion
      (neoment-test-with-http (lambda (_) '(:error (:status 403 :error "Forbidden")))
        (let ((buffer (neoment-space-open "!sp:s")))
          (should (equal (with-current-buffer buffer (buffer-string)) "Loading space..."))
          (kill-buffer buffer)))
      (should (neoment-test-message-p "Failed to fetch space hierarchy: Forbidden")))))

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
      (cl-letf (((symbol-function 'neoment-media-download)
                 (lambda (mxc name callback)
                   (should (equal mxc "mxc://s/av"))
                   (should (equal name "Neovim_Brasil.png"))
                   (funcall callback '(:ok "/tmp/Neovim Brasil.png")))))
        (neoment-space-open-avatar))
      (should (equal (car opened) "/tmp/Neovim Brasil.png"))
      (should (eq (plist-get (cadr opened) :origin) 'avatar))
      (should (eq (plist-get (cadr opened) :type) 'image))
      (should (equal (plist-get (cadr opened) :mxc-url) "mxc://s/av"))
      (cl-letf (((symbol-function 'neoment-media-download)
                 (lambda (_mxc _name callback)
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
            (large (list (window-body-width window t) (window-body-height window t))))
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

;;;; 9.3 Room info

(ert-deftest neoment-room-info-layout ()
  (neoment-space-test
    (let ((room (neoment-get-room "!r:s")))
      (setf (neoment-room-name room) "dev"
            (neoment-room-topic room) "Daily"
            (neoment-room-is-favorite room) t
            (neoment-room-aliases room) '("#dev:s"))
      (neoment-room-add-space-child (neoment-get-room "!sp:s") "!r:s")
      (dolist (m '(("@me:s" . "Me") ("@bob:s" . "bob") ("@alice:s" . "Alice")))
        (puthash (car m) t (neoment-room-members room))
        (neoment-test-set-member-name "!r:s" (car m) (cdr m)))
      (puthash "@noname:s" t (neoment-room-members room))
      (let* ((text (neoment-room-info-render "!r:s" :width 30))
             (lines (split-string (substring-no-properties text) "\n")))
        (should (equal lines
                       (list (concat (make-string 12 ?─) " dev " (make-string 13 ?─))
                             "No image"
                             "Room Type: Room" ""
                             "Topic:" "Daily" ""
                             "Space: Neovim Brasil" ""
                             "Status:"
                             (concat " " (neoment-icon 'favorite) " Favorite   [a] toggle")
                             (concat "  " (neoment-icon 'low_priority) " Low Priority   [l] toggle")
                             (concat "  " (neoment-icon 'people) " Direct Message   [d] toggle")
                             ""
                             "── Links ──"
                             "Room ID: !r:s"
                             "Aliases:"
                             "  - #dev:s"
                             ""
                             "── Members (4) ── [Tab to expand]")))
        (should (eq (get-text-property (string-search "Favorite" text) 'face text)
                    'neoment-bubble-active-content))
        (should (eq (get-text-property (string-search "Low Priority" text) 'face text)
                    'neoment-comment)))
      (let ((lines (last (split-string (substring-no-properties
                                        (neoment-room-info-render "!r:s" :expanded t))
                                       "\n")
                         5)))
        (should (equal lines '("── Members (4) ──"
                               "  - @noname:s"
                               "  - Alice (@alice:s)"
                               "  - bob (@bob:s)"
                               "  - Me (@me:s)"))))
      (setf (neoment-room-avatar-url room) "mxc://s/av")
      (should (string-search "Room avatar [o] open with attachment handler"
                             (neoment-room-info-render "!r:s")))
      (setf (neoment-room-avatar-url room) "https://evil/x.png")
      (should (string-search "No image" (neoment-room-info-render "!r:s"))))
    ;; Invited room: no direct status line.
    (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
    (should-not (string-search "Direct Message" (neoment-room-info-render "!i:s")))))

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
    (save-window-excursion
      (setf (neoment-invited-room-name (neoment-get-invited-room "!i:s")) "inv")
      (let ((buffer (neoment-room-info-open "!i:s")))
        (with-current-buffer buffer
          (neoment-room-info-toggle-favorite)
          (should (neoment-test-message-p "Cannot modify status for invited rooms")))
        (kill-buffer buffer)))))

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

(provide 'neoment-space-info-test)
;;; neoment-space-info-test.el ends here
